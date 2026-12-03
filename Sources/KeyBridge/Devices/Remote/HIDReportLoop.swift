import Darwin
import Foundation

enum HIDReportClock {
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    static func uptimeNanoseconds(fromMachTime ticks: UInt64) -> UInt64 {
        let numer = UInt64(timebase.numer)
        let denom = UInt64(timebase.denom == 0 ? 1 : timebase.denom)
        guard numer != denom else { return ticks }
        let scaled = Double(ticks) * Double(numer) / Double(denom)
        guard scaled.isFinite, scaled > 0 else { return 0 }
        return scaled >= Double(UInt64.max) ? UInt64.max : UInt64(scaled)
    }
}

struct HIDReportDedupKey: Equatable {
    let devicePointer: UInt
    let reportID: UInt32
    let data: Data
}

/// macOS 27 同时投递 manager 回调与 per-device 回调；50ms 内相同原始报告仅处理一次。
struct HIDReportDeduplicator {
    private struct Entry {
        let key: HIDReportDedupKey
        let timestampNs: UInt64
    }

    static let duplicateWindowNs: UInt64 = 50_000_000
    private static let retentionNs: UInt64 = 250_000_000
    private var entries: [Entry] = []

    mutating func shouldDrop(key: HIDReportDedupKey, timestampNs: UInt64) -> Bool {
        entries.removeAll { Self.distance($0.timestampNs, timestampNs) > Self.retentionNs }
        if entries.contains(where: {
            $0.key == key && Self.distance($0.timestampNs, timestampNs) <= Self.duplicateWindowNs
        }) {
            return true
        }
        entries.append(Entry(key: key, timestampNs: timestampNs))
        if entries.count > 8 {
            entries.removeFirst(entries.count - 8)
        }
        return false
    }

    private static func distance(_ a: UInt64, _ b: UInt64) -> UInt64 {
        a >= b ? a - b : b - a
    }
}

/// 承载 IOHIDManager / IOHIDDevice 报告回调的独立高优先级 RunLoop 线程。
final class HIDReportRunLoop {
    private let lock = NSLock()
    private var runLoop: CFRunLoop?
    private var keepAliveSource: CFRunLoopSource?
    private var exitSignal: DispatchSemaphore?
    private var cancelled = true

    func start(timeout: TimeInterval = 2) -> CFRunLoop? {
        lock.lock()
        if let runLoop, !cancelled {
            lock.unlock()
            return runLoop
        }
        cancelled = false
        let exitSignal = DispatchSemaphore(value: 0)
        self.exitSignal = exitSignal
        lock.unlock()

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let current = CFRunLoopGetCurrent() else {
                ready.signal()
                exitSignal.signal()
                return
            }
            var ctx = CFRunLoopSourceContext(
                version: 0, info: nil, retain: nil, release: nil,
                copyDescription: nil, equal: nil, hash: nil,
                schedule: nil, cancel: nil, perform: { _ in }
            )
            let source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &ctx)
            guard let self else {
                ready.signal()
                exitSignal.signal()
                return
            }
            self.lock.lock()
            if self.cancelled {
                self.lock.unlock()
                ready.signal()
                exitSignal.signal()
                return
            }
            self.runLoop = current
            self.keepAliveSource = source
            if let source { CFRunLoopAddSource(current, source, .commonModes) }
            self.lock.unlock()

            ready.signal()
            CFRunLoopRun()

            self.lock.lock()
            if self.runLoop === current {
                self.runLoop = nil
                self.keepAliveSource = nil
            }
            self.lock.unlock()
            exitSignal.signal()
        }
        thread.name = "KeyBridge.HIDReports"
        thread.qualityOfService = .userInteractive
        thread.start()

        guard ready.wait(timeout: .now() + timeout) == .success else {
            _ = stop()
            return nil
        }
        lock.lock()
        let result = cancelled ? nil : runLoop
        lock.unlock()
        return result
    }

    @discardableResult
    func stop(waitTimeout: TimeInterval = 1) -> Bool {
        lock.lock()
        cancelled = true
        let target = runLoop
        let source = keepAliveSource
        let signal = exitSignal
        runLoop = nil
        keepAliveSource = nil
        exitSignal = nil
        lock.unlock()

        guard let target else {
            return signal.map { $0.wait(timeout: .now() + waitTimeout) == .success } ?? true
        }
        if let source {
            CFRunLoopRemoveSource(target, source, .commonModes)
        }
        CFRunLoopStop(target)
        CFRunLoopPerformBlock(target, CFRunLoopMode.commonModes.rawValue) {
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
        CFRunLoopWakeUp(target)
        return signal.map { $0.wait(timeout: .now() + waitTimeout) == .success } ?? true
    }

    deinit { _ = stop(waitTimeout: 0.5) }
}
