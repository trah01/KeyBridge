import CoreGraphics
import Foundation

/// 承载所有 CGEventTap 回调的独立高优先级 RunLoop 线程，防止主线程短时阻塞拖死系统输入。
final class EventTapRunLoop: @unchecked Sendable {
    static let shared = EventTapRunLoop()

    private static let keepAliveInterval: CFTimeInterval = 60 * 60 * 24 * 365 * 10
    static let defaultTimeout: DispatchTimeInterval = .milliseconds(500)

    private final class PendingOperation {
        private let lock = NSLock()
        private var body: (() -> Void)?
        let finished = DispatchSemaphore(value: 0)

        init(_ body: @escaping () -> Void) {
            self.body = body
        }

        func run() {
            lock.lock()
            let work = body
            body = nil
            lock.unlock()
            work?()
            finished.signal()
        }

        func cancel() {
            lock.lock()
            body = nil
            lock.unlock()
        }
    }

    private let lock = NSLock()
    private var storedRunLoop: CFRunLoop?

    var runLoop: CFRunLoop? {
        lock.lock()
        defer { lock.unlock() }
        return storedRunLoop
    }

    private init() {
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            let current = CFRunLoopGetCurrent()
            let timer = CFRunLoopTimerCreate(
                kCFAllocatorDefault,
                CFAbsoluteTimeGetCurrent() + Self.keepAliveInterval,
                Self.keepAliveInterval,
                0,
                0,
                { _, _ in },
                nil
            )
            CFRunLoopAddTimer(current, timer, .commonModes)
            lock.lock()
            storedRunLoop = current
            lock.unlock()
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "KeyBridge.EventTap"
        thread.qualityOfService = .userInteractive
        thread.stackSize = 1 << 20
        thread.start()
        _ = ready.wait(timeout: .now() + 5)
    }

    @discardableResult
    func performAndWait(
        timeout: DispatchTimeInterval = EventTapRunLoop.defaultTimeout,
        _ body: @escaping () -> Void
    ) -> Bool {
        guard let target = runLoop else { return false }
        if CFRunLoopGetCurrent() === target {
            body()
            return true
        }
        let operation = PendingOperation(body)
        CFRunLoopPerformBlock(target, CFRunLoopMode.commonModes.rawValue) {
            operation.run()
        }
        CFRunLoopWakeUp(target)
        guard operation.finished.wait(timeout: .now() + timeout) == .success else {
            operation.cancel()
            return false
        }
        return true
    }
}

/// 统一的 EventTap 激活与销毁工具，确保每次释放都执行 CFMachPortInvalidate 避免端口泄漏。
enum EventTapPort {
    @discardableResult
    static func activate(port: CFMachPort, source: CFRunLoopSource) -> Bool {
        CGEvent.tapEnable(tap: port, enable: false)
        let attached = EventTapRunLoop.shared.performAndWait {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        guard attached else {
            AppLogger.shared.write("EVENT_TAP activate_failed reason=runloop_timeout")
            return false
        }
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    @discardableResult
    static func release(port: CFMachPort?, source: CFRunLoopSource?) -> Bool {
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        let detached = EventTapRunLoop.shared.performAndWait {
            if let source {
                CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
            }
            if let port {
                CFMachPortInvalidate(port)
            }
        }
        if detached { return true }
        AppLogger.shared.write("EVENT_TAP release_timeout fallback=direct_invalidate")
        if let source { CFRunLoopSourceInvalidate(source) }
        if let port { CFMachPortInvalidate(port) }
        return false
    }
}
