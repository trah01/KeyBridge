import AppKit
import CoreGraphics
import Foundation

enum ShortcutCaptureResult: Equatable {
    case singleModifier(StandaloneModifier)
    case modifierChord([StandaloneModifier])
    case shortcut(RecordedShortcut)

    var asVoiceTriggerKey: VoiceTriggerKey {
        switch self {
        case .singleModifier(let m): return .singleModifier(m)
        case .modifierChord(let mods): return .modifierChord(mods)
        case .shortcut(let s): return .shortcut(s)
        }
    }

    var asRecordedShortcut: RecordedShortcut? {
        switch self {
        case .singleModifier(let m): return m.asShortcut
        case .shortcut(let s): return s
        case .modifierChord: return nil
        }
    }
}

private func shortcutRecorderCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let recorder = Unmanaged<ShortcutRecorder>.fromOpaque(userInfo).takeUnretainedValue()
    return recorder.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
}

/// 快捷键录制器：支持单修饰键（含左右 Ctrl/Shift/Opt/Cmd/Fn）、多修饰键组合（如 Ctrl+Shift）与常规快捷键。
final class ShortcutRecorder {
    var onLiveModifiersChanged: ([StandaloneModifier]) -> Void = { _ in }
    var onCapture: (ShortcutCaptureResult) -> Void = { _ in }
    var onCancel: () -> Void = {}

    private let allowModifierChord: Bool
    private let lock = NSLock()
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var tapOwner: Unmanaged<ShortcutRecorder>?
    private var didCapture = false
    private var pressedModifiers: Set<StandaloneModifier> = []
    private var peakModifiers: Set<StandaloneModifier> = []

    init(allowModifierChord: Bool = true) {
        self.allowModifierChord = allowModifierChord
    }

    @discardableResult
    func start() -> Bool {
        stop()
        guard KeyInjector.isAccessibilityTrusted else { return false }

        lock.lock()
        didCapture = false
        pressedModifiers.removeAll()
        peakModifiers.removeAll()
        lock.unlock()

        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) |
            CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        let owner = Unmanaged.passRetained(self)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: shortcutRecorderCallback,
            userInfo: owner.toOpaque()
        ) else {
            owner.release()
            return false
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            if EventTapPort.release(port: port, source: nil) { owner.release() }
            return false
        }
        guard EventTapPort.activate(port: port, source: source) else {
            if EventTapPort.release(port: port, source: source) { owner.release() }
            return false
        }

        lock.lock()
        self.port = port
        self.source = source
        self.tapOwner = owner
        lock.unlock()
        return true
    }

    func stop() {
        lock.lock()
        let port = self.port
        let source = self.source
        let owner = self.tapOwner
        self.port = nil
        self.source = nil
        self.tapOwner = nil
        pressedModifiers.removeAll()
        peakModifiers.removeAll()
        lock.unlock()

        let drained = EventTapPort.release(port: port, source: source)
        if drained { owner?.release() }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let currentPort = port
            lock.unlock()
            if let currentPort { CGEvent.tapEnable(tap: currentPort, enable: true) }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == KeyInjector.syntheticEventMarker {
            return false
        }
        if type == .flagsChanged {
            return handleFlagsChanged(event)
        }
        guard type == .keyDown else { return false }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        lock.lock()
        if didCapture {
            lock.unlock()
            return true
        }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            lock.unlock()
            return true
        }
        // 单独按 Esc 取消录制（带修饰键的 Esc 仍允许作为快捷键录制）。
        if keyCode == 53 && pressedModifiers.isEmpty {
            didCapture = true
            lock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.stop()
                self?.onCancel()
            }
            return true
        }
        guard let copy = event.copy() else {
            lock.unlock()
            return false
        }
        didCapture = true
        pressedModifiers.removeAll()
        peakModifiers.removeAll()
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.stop()
            guard let nsEvent = NSEvent(cgEvent: copy) else {
                self.onCancel()
                return
            }
            let shortcut = RecordedShortcut(event: nsEvent)
            self.onCapture(.shortcut(shortcut))
        }
        return true
    }

    private func handleFlagsChanged(_ event: CGEvent) -> Bool {
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        guard let modifier = StandaloneModifier.from(keyCode: keyCode) else { return false }
        let isDown = modifier.isPressed(in: event.flags)

        lock.lock()
        if didCapture {
            lock.unlock()
            return true
        }
        if isDown {
            pressedModifiers.insert(modifier)
            peakModifiers.formUnion(pressedModifiers)
            let live = pressedModifiers.sorted { $0.sortOrder < $1.sortOrder }
            lock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.onLiveModifiersChanged(live)
            }
            return true
        }

        pressedModifiers.remove(modifier)
        let live = pressedModifiers.sorted { $0.sortOrder < $1.sortOrder }
        var captured: ShortcutCaptureResult?
        if pressedModifiers.isEmpty && !peakModifiers.isEmpty {
            let ordered = peakModifiers.sorted { $0.sortOrder < $1.sortOrder }
            if ordered.count == 1, let only = ordered.first {
                didCapture = true
                captured = .singleModifier(only)
            } else if allowModifierChord && ordered.count >= 2 {
                didCapture = true
                captured = .modifierChord(ordered)
            }
            peakModifiers.removeAll()
        }
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.onLiveModifiersChanged(live)
            if let captured {
                self.stop()
                self.onCapture(captured)
            }
        }
        return true
    }

    deinit { stop() }
}
