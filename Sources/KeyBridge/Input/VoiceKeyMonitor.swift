import AppKit
import CoreGraphics
import Foundation

/// 纯状态匹配器：检测物理键盘是否按下/松开目标语音触发键（支持单修饰键含 Ctrl/Shift、多修饰键组合及普通快捷键）。
struct VoiceTriggerMatcher {
    private(set) var target: VoiceTriggerKey
    private var heldModifiers: Set<StandaloneModifier> = []
    private var primaryKeyHeld: Bool = false
    private(set) var isActive: Bool = false

    init(target: VoiceTriggerKey) {
        self.target = target
    }

    mutating func updateTarget(_ newTarget: VoiceTriggerKey) {
        target = newTarget
        reset()
    }

    mutating func reset() {
        heldModifiers.removeAll()
        primaryKeyHeld = false
        isActive = false
    }

    /// 返回 `true` 表示按下边沿，`false` 表示抬起边沿，`nil` 表示状态未变化。
    mutating func handle(
        eventType: CGEventType,
        keyCode: UInt16,
        flags: CGEventFlags
    ) -> Bool? {
        if eventType == .flagsChanged, let modifier = StandaloneModifier.from(keyCode: keyCode) {
            if modifier.isPressed(in: flags) {
                heldModifiers.insert(modifier)
            } else {
                heldModifiers.remove(modifier)
            }
        }

        let nextActive: Bool
        switch target {
        case .singleModifier(let required):
            guard eventType == .flagsChanged else { return nil }
            nextActive = heldModifiers.contains(required)

        case .modifierChord(let requiredList):
            guard eventType == .flagsChanged, !requiredList.isEmpty else { return nil }
            let requiredSet = Set(requiredList)
            nextActive = requiredSet.isSubset(of: heldModifiers)

        case .shortcut(let shortcut):
            if eventType == .keyDown && keyCode == shortcut.keyCode {
                if matchesShortcutModifiers(shortcut: shortcut, flags: flags) {
                    primaryKeyHeld = true
                }
            } else if eventType == .keyUp && keyCode == shortcut.keyCode {
                primaryKeyHeld = false
            } else if eventType == .flagsChanged && primaryKeyHeld {
                if !matchesShortcutModifiers(shortcut: shortcut, flags: flags) {
                    primaryKeyHeld = false
                }
            }
            nextActive = primaryKeyHeld
        }

        guard nextActive != isActive else { return nil }
        isActive = nextActive
        return nextActive
    }

    private func matchesShortcutModifiers(shortcut: RecordedShortcut, flags: CGEventFlags) -> Bool {
        let required = shortcut.modifierFlags.intersection(RecordedShortcut.supportedModifiers)
        if required.contains(.control) != flags.contains(.maskControl) { return false }
        if required.contains(.option) != flags.contains(.maskAlternate) { return false }
        if required.contains(.shift) != flags.contains(.maskShift) { return false }
        if required.contains(.command) != flags.contains(.maskCommand) { return false }
        if required.contains(.function) && !flags.contains(.maskSecondaryFn) { return false }

        let raw = shortcut.modifierFlagsRawValue
        if (raw & UInt(NX_DEVICELCTLKEYMASK)) != 0 && !flags.contains(StandaloneModifier.leftControl.deviceSideFlag) { return false }
        if (raw & UInt(NX_DEVICERCTLKEYMASK)) != 0 && !flags.contains(StandaloneModifier.rightControl.deviceSideFlag) { return false }
        if (raw & UInt(NX_DEVICELALTKEYMASK)) != 0 && !flags.contains(StandaloneModifier.leftOption.deviceSideFlag) { return false }
        if (raw & UInt(NX_DEVICERALTKEYMASK)) != 0 && !flags.contains(StandaloneModifier.rightOption.deviceSideFlag) { return false }
        if (raw & UInt(NX_DEVICELSHIFTKEYMASK)) != 0 && !flags.contains(StandaloneModifier.leftShift.deviceSideFlag) { return false }
        if (raw & UInt(NX_DEVICERSHIFTKEYMASK)) != 0 && !flags.contains(StandaloneModifier.rightShift.deviceSideFlag) { return false }
        if (raw & UInt(NX_DEVICELCMDKEYMASK)) != 0 && !flags.contains(StandaloneModifier.leftCommand.deviceSideFlag) { return false }
        if (raw & UInt(NX_DEVICERCMDKEYMASK)) != 0 && !flags.contains(StandaloneModifier.rightCommand.deviceSideFlag) { return false }
        return true
    }
}

private func voiceKeyMonitorCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo {
        Unmanaged<VoiceKeyMonitor>.fromOpaque(userInfo)
            .takeUnretainedValue()
            .observe(type: type, event: event)
    }
    // 只读透传，绝不拦截或消费用户的键盘事件。
    return Unmanaged.passUnretained(event)
}

/// 监听物理键盘上的语音触发键（支持 Fn、左/右 Cmd、左/右 Opt、左/右 Ctrl、左/右 Shift、修饰键组合与常规快捷键）。
final class VoiceKeyMonitor {
    var onEdge: (Bool) -> Void = { _ in }

    private let lock = NSLock()
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var tapOwner: Unmanaged<VoiceKeyMonitor>?
    private var matcher = VoiceTriggerMatcher(target: .defaultKey)
    private var generation: UInt64 = 0

    @discardableResult
    func start(triggerKey: VoiceTriggerKey) -> Bool {
        lock.lock()
        let sameRunning = port != nil && matcher.target == triggerKey
        lock.unlock()
        if sameRunning { return true }
        stop()

        guard CGPreflightListenEventAccess() else {
            AppLogger.shared.write("VOICE_KEY_MONITOR start_failed reason=input_monitoring_denied")
            return false
        }

        lock.lock()
        matcher.updateTarget(triggerKey)
        lock.unlock()

        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) |
            CGEventMask(1 << CGEventType.keyDown.rawValue) |
            CGEventMask(1 << CGEventType.keyUp.rawValue)

        let owner = Unmanaged.passRetained(self)
        let context = owner.toOpaque()
        let createdPort = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: voiceKeyMonitorCallback,
            userInfo: context
        ) ?? CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: voiceKeyMonitorCallback,
            userInfo: context
        )

        guard let port = createdPort else {
            owner.release()
            AppLogger.shared.write("VOICE_KEY_MONITOR start_failed reason=tap_create_failed")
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
        AppLogger.shared.write("VOICE_KEY_MONITOR started trigger=\(triggerKey.displayText)")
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
        matcher.reset()
        generation &+= 1
        lock.unlock()

        let drained = EventTapPort.release(port: port, source: source)
        if drained { owner?.release() }
    }

    fileprivate func observe(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            lock.lock()
            let currentPort = port
            matcher.reset()
            lock.unlock()
            if let currentPort { CGEvent.tapEnable(tap: currentPort, enable: true) }
            return
        }
        guard type == .flagsChanged || type == .keyDown || type == .keyUp else { return }
        if event.getIntegerValueField(.eventSourceUserData) == KeyInjector.syntheticEventMarker {
            return
        }
        if type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags

        lock.lock()
        guard port != nil else {
            lock.unlock()
            return
        }
        let edge = matcher.handle(eventType: type, keyCode: keyCode, flags: flags)
        let currentGeneration = generation
        lock.unlock()

        if let pressed = edge {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let valid = self.generation == currentGeneration
                self.lock.unlock()
                if valid { self.onEdge(pressed) }
            }
        }
    }

    deinit { stop() }
}
