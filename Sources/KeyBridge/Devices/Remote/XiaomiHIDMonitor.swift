import Foundation
import IOKit.hid

enum RemoteHIDReportParser {
    static func usages(reportID: UInt32, data: Data) -> Set<UInt16>? {
        guard reportID == 1 else { return nil }
        var bytes = Array(data)
        if bytes.count == 7, bytes.first == UInt8(reportID) {
            bytes.removeFirst()
        }
        guard !bytes.isEmpty, bytes.count.isMultiple(of: 2) else { return nil }
        var result = Set<UInt16>()
        for idx in stride(from: 0, to: bytes.count, by: 2) {
            let usage = UInt16(bytes[idx]) | (UInt16(bytes[idx + 1]) << 8)
            if usage != 0 { result.insert(usage) }
        }
        return result
    }
}

private func kbHIDDeviceMatched(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<XiaomiHIDMonitor>.fromOpaque(context).takeUnretainedValue()
        .deviceMatched(result: result, device: device)
}

private func kbHIDDeviceRemoved(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    device: IOHIDDevice
) {
    guard let context else { return }
    Unmanaged<XiaomiHIDMonitor>.fromOpaque(context).takeUnretainedValue()
        .deviceRemoved(device: device)
}

private func kbHIDInputReport(
    context: UnsafeMutableRawPointer?,
    result: IOReturn,
    sender: UnsafeMutableRawPointer?,
    type: IOHIDReportType,
    reportID: UInt32,
    report: UnsafeMutablePointer<UInt8>,
    reportLength: CFIndex,
    timeStamp: UInt64
) {
    guard let context, let sender, result == kIOReturnSuccess, reportLength > 0 else { return }
    let monitor = Unmanaged<XiaomiHIDMonitor>.fromOpaque(context).takeUnretainedValue()
    let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
    let data = Data(bytes: report, count: reportLength)
    monitor.handleRawReport(
        device: device,
        reportID: reportID,
        data: data,
        timestampNs: HIDReportClock.uptimeNanoseconds(fromMachTime: timeStamp)
    )
}

/// 监听小米 RC001/RC003 原始 HID 报告，支持独占/非独占回退、macOS 27 双通道去重与按键边沿派发。
final class XiaomiHIDMonitor {
    var onStatusChanged: (String, Bool) -> Void = { _, _ in }
    var onVoiceKeyPressed: () -> Void = {}
    var onButtonEvent: (RemoteButton, ButtonPressPhase) -> Void = { _, _ in }
    var onActiveButtonsChanged: (Set<RemoteButton>) -> Void = { _ in }

    private struct DeviceRegistration {
        let device: IOHIDDevice
        let buffer: UnsafeMutablePointer<UInt8>
        let length: CFIndex
    }

    private let reportLoop = HIDReportRunLoop()
    private let suppressor = NativeKeySuppressor()
    private let stateLock = NSLock()
    private var dedup = HIDReportDeduplicator()
    private var manager: IOHIDManager?
    private var scheduledRunLoop: CFRunLoop?
    private var registrations: [DeviceRegistration] = []
    private var retiredBuffers: [(UnsafeMutablePointer<UInt8>, CFIndex)] = []
    private var voiceKeyDown = false
    private var pressedButtons = Set<RemoteButton>()
    private var deviceOpened = false

    func start() {
        stop()
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else {
            onStatusChanged(L10n.tr("需要「输入监控」权限", "Input Monitoring required"), false)
            return
        }
        _ = suppressor.start()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: HIDKeyMapper.xiaomiVendorID,
            kIOHIDProductIDKey as String: HIDKeyMapper.xiaomiProductID,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, kbHIDDeviceMatched, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, kbHIDDeviceRemoved, context)
        IOHIDManagerRegisterInputReportWithTimeStampCallback(manager, kbHIDInputReport, context)

        let runLoop = reportLoop.start() ?? RunLoop.main.getCFRunLoop()
        scheduledRunLoop = runLoop
        IOHIDManagerScheduleWithRunLoop(manager, runLoop, CFRunLoopMode.commonModes.rawValue)

        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, runLoop, CFRunLoopMode.commonModes.rawValue)
            _ = reportLoop.stop()
            suppressor.stop()
            onStatusChanged(L10n.tr("无法打开 HID 管理器 (错误码 \(openResult))", "Failed to open HID manager (\(openResult))"), false)
            return
        }

        self.manager = manager
        onStatusChanged(L10n.tr("等待小米遥控器按键信号…", "Waiting for Xiaomi remote…"), false)
        AppLogger.shared.write("XIAOMI_HID started")
    }

    func stop() {
        suppressor.stop()
        unregisterAllDevices()
        if let manager {
            let rl = scheduledRunLoop ?? RunLoop.main.getCFRunLoop()
            IOHIDManagerUnscheduleFromRunLoop(manager, rl, CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            self.manager = nil
        }
        scheduledRunLoop = nil
        if reportLoop.stop() {
            releaseRetiredBuffers()
        }
        releaseAllPressedButtons()
        deviceOpened = false
    }

    fileprivate func deviceMatched(result: IOReturn, device: IOHIDDevice) {
        guard result == kIOReturnSuccess else { return }
        let retained = Unmanaged.passRetained(device)
        DispatchQueue.main.async { [weak self] in
            let dev = retained.takeRetainedValue()
            self?.activateDevice(dev)
        }
    }

    fileprivate func deviceRemoved(device: IOHIDDevice) {
        let retained = Unmanaged.passRetained(device)
        DispatchQueue.main.async { [weak self] in
            let dev = retained.takeRetainedValue()
            self?.deactivateDevice(dev)
        }
    }

    private func activateDevice(_ device: IOHIDDevice) {
        let seize = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        let modeText: String
        if seize == kIOReturnSuccess {
            modeText = L10n.tr("已接管（独占模式）", "Captured (Exclusive)")
        } else {
            let monitor = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            guard monitor == kIOReturnSuccess else {
                onStatusChanged(L10n.tr("遥控器打开失败 (错误码 \(monitor))", "Failed to open remote (\(monitor))"), false)
                return
            }
            modeText = L10n.tr("已接管（兼容模式）", "Captured (Compatible)")
        }

        registerPerDeviceCallback(device)
        deviceOpened = true
        onStatusChanged(modeText, true)
        AppLogger.shared.write("XIAOMI_HID device_matched mode=\(modeText)")
    }

    private func deactivateDevice(_ device: IOHIDDevice) {
        unregisterDevice(device)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        releaseAllPressedButtons()
        if registrations.isEmpty {
            deviceOpened = false
            onStatusChanged(L10n.tr("遥控器已断开", "Remote disconnected"), false)
        }
    }

    /// macOS 27 必须同时注册 per-device 回调，因为写入 UserKeyMapping 后 manager 回调可能停止投递。
    private func registerPerDeviceCallback(_ device: IOHIDDevice) {
        let ptr = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !registrations.contains(where: {
            UInt(bitPattern: Unmanaged.passUnretained($0.device).toOpaque()) == ptr
        }) else { return }

        let maxLen = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? NSNumber)?.intValue ?? 64
        let length = CFIndex(max(64, maxLen))
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: Int(length))
        buffer.initialize(repeating: 0, count: Int(length))

        IOHIDDeviceRegisterInputReportWithTimeStampCallback(
            device,
            buffer,
            length,
            kbHIDInputReport,
            Unmanaged.passUnretained(self).toOpaque()
        )
        let rl = scheduledRunLoop ?? RunLoop.main.getCFRunLoop()
        IOHIDDeviceScheduleWithRunLoop(device, rl, CFRunLoopMode.commonModes.rawValue)
        registrations.append(DeviceRegistration(device: device, buffer: buffer, length: length))
    }

    private func unregisterDevice(_ device: IOHIDDevice) {
        let ptr = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        stateLock.lock()
        guard let idx = registrations.firstIndex(where: {
            UInt(bitPattern: Unmanaged.passUnretained($0.device).toOpaque()) == ptr
        }) else {
            stateLock.unlock()
            return
        }
        let reg = registrations.remove(at: idx)
        stateLock.unlock()

        IOHIDDeviceRegisterInputReportWithTimeStampCallback(reg.device, reg.buffer, reg.length, nil, nil)
        if let rl = scheduledRunLoop {
            IOHIDDeviceUnscheduleFromRunLoop(reg.device, rl, CFRunLoopMode.commonModes.rawValue)
        }
        stateLock.lock()
        retiredBuffers.append((reg.buffer, reg.length))
        stateLock.unlock()
    }

    private func unregisterAllDevices() {
        stateLock.lock()
        let current = registrations
        registrations.removeAll()
        stateLock.unlock()
        for reg in current {
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(reg.device, reg.buffer, reg.length, nil, nil)
            if let rl = scheduledRunLoop {
                IOHIDDeviceUnscheduleFromRunLoop(reg.device, rl, CFRunLoopMode.commonModes.rawValue)
            }
            IOHIDDeviceClose(reg.device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        stateLock.lock()
        retiredBuffers.append(contentsOf: current.map { ($0.buffer, $0.length) })
        stateLock.unlock()
    }

    private func releaseRetiredBuffers() {
        stateLock.lock()
        let buffers = retiredBuffers
        retiredBuffers.removeAll()
        stateLock.unlock()
        for (buf, len) in buffers {
            buf.deinitialize(count: Int(len))
            buf.deallocate()
        }
    }

    fileprivate func handleRawReport(
        device: IOHIDDevice,
        reportID: UInt32,
        data: Data,
        timestampNs: UInt64
    ) {
        let key = HIDReportDedupKey(
            devicePointer: UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque()),
            reportID: reportID,
            data: data
        )
        stateLock.lock()
        let dropped = dedup.shouldDrop(key: key, timestampNs: timestampNs)
        stateLock.unlock()
        if dropped { return }

        guard let usages = RemoteHIDReportParser.usages(reportID: reportID, data: data) else { return }
        let nextButtons = RemoteButton.buttons(for: usages)

        // 尽早在 HID 回调线程登记事件抑制，抢在系统原生音量/按键事件之前。
        stateLock.lock()
        let voiceDown = usages.contains(UInt16(truncatingIfNeeded: HIDKeyMapper.voiceSourceUsage))
        let voicePressed = voiceDown && !voiceKeyDown
        voiceKeyDown = voiceDown
        let prevButtons = pressedButtons
        pressedButtons = nextButtons
        stateLock.unlock()

        let newlyPressed = nextButtons.subtracting(prevButtons)
        let newlyReleased = prevButtons.subtracting(nextButtons)
        guard voicePressed || !newlyPressed.isEmpty || !newlyReleased.isEmpty else { return }

        for btn in newlyPressed { suppressor.arm(button: btn, isDown: true) }
        for btn in newlyReleased { suppressor.arm(button: btn, isDown: false) }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if voicePressed { self.onVoiceKeyPressed() }
            self.onActiveButtonsChanged(nextButtons)
            for btn in newlyPressed { self.onButtonEvent(btn, .press) }
            for btn in newlyReleased { self.onButtonEvent(btn, .release) }
        }
    }

    private func releaseAllPressedButtons() {
        stateLock.lock()
        let prev = pressedButtons
        pressedButtons.removeAll()
        voiceKeyDown = false
        stateLock.unlock()
        guard !prev.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.onActiveButtonsChanged([])
            for btn in prev { self.onButtonEvent(btn, .release) }
        }
    }

    deinit { stop() }
}
