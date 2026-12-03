import AppKit
import CoreGraphics
import Foundation

private func nativeSuppressorCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let suppressor = Unmanaged<NativeKeySuppressor>.fromOpaque(userInfo).takeUnretainedValue()
    return suppressor.shouldSuppress(type: type, event: event)
        ? nil
        : Unmanaged.passUnretained(event)
}

/// 兼容模式兜底拦截器：在非独占打开遥控器且原生事件未完全中和时，短时窗口内抑制对应的遥控器原生键盘/音量事件。
final class NativeKeySuppressor {
    private static let systemDefinedTypeRawValue: UInt32 = 14
    private static let suppressionWindow: TimeInterval = 0.4

    private struct PendingItem {
        let event: RemoteNativeEvent
        let isDown: Bool
        let expiresAt: TimeInterval
    }

    private let lock = NSLock()
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var tapOwner: Unmanaged<NativeKeySuppressor>?
    private var pending: [PendingItem] = []

    private(set) var isRunning = false

    @discardableResult
    func start() -> Bool {
        if isRunning { return true }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) |
            CGEventMask(1 << CGEventType.keyUp.rawValue) |
            CGEventMask(1 << Self.systemDefinedTypeRawValue)

        let owner = Unmanaged.passRetained(self)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: nativeSuppressorCallback,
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
        isRunning = true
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
        pending.removeAll()
        lock.unlock()

        let drained = EventTapPort.release(port: port, source: source)
        if drained { owner?.release() }
        isRunning = false
    }

    func arm(button: RemoteButton, isDown: Bool) {
        let events = button.nativeEvents
        guard !events.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        pending.removeAll { $0.expiresAt <= now }
        for ev in events {
            pending.append(PendingItem(event: ev, isDown: isDown, expiresAt: now + Self.suppressionWindow))
        }
        if pending.count > 32 {
            pending.removeFirst(pending.count - 32)
        }
        lock.unlock()
    }

    fileprivate func shouldSuppress(type: CGEventType, event: CGEvent) -> Bool {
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
        guard let descriptor = decode(type: type, event: event) else { return false }

        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        defer { lock.unlock() }
        pending.removeAll { $0.expiresAt <= now }
        guard let idx = pending.firstIndex(where: {
            $0.event == descriptor.event && $0.isDown == descriptor.isDown
        }) else {
            return false
        }
        pending.remove(at: idx)
        return true
    }

    private func decode(type: CGEventType, event: CGEvent) -> (event: RemoteNativeEvent, isDown: Bool)? {
        if type.rawValue == Self.systemDefinedTypeRawValue {
            guard let snapshot = event.copy(),
                  let appDefined = CGEventType(rawValue: UInt32(NSEvent.EventType.applicationDefined.rawValue))
            else { return nil }
            snapshot.type = appDefined
            guard let ns = NSEvent(cgEvent: snapshot), ns.subtype.rawValue == 8 else { return nil }
            let data1 = ns.data1
            let sysType = Int32((data1 & 0xFFFF_0000) >> 16)
            let state = (data1 & 0x0000_FF00) >> 8
            guard state == 0xA || state == 0xB else { return nil }
            return (.systemKey(type: sysType), state == 0xA)
        }
        switch type {
        case .keyDown:
            return (.keyboard(keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode))), true)
        case .keyUp:
            return (.keyboard(keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode))), false)
        default:
            return nil
        }
    }

    deinit { stop() }
}
