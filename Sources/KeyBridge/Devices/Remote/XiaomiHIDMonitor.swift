import Foundation
import IOKit
import IOKit.hid

private func kbHIDDeviceMatched(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice
) {
    guard let context, result == kIOReturnSuccess else { return }
    let retained = Unmanaged.passRetained(device)
    let monitor = Unmanaged<XiaomiHIDMonitor>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async { [weak monitor] in
        let dev = retained.takeRetainedValue()
        monitor?.activateDevice(dev)
    }
}

private func kbHIDDeviceRemoved(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, device: IOHIDDevice
) {
    guard let context else { return }
    let retained = Unmanaged.passRetained(device)
    let monitor = Unmanaged<XiaomiHIDMonitor>.fromOpaque(context).takeUnretainedValue()
    DispatchQueue.main.async { [weak monitor] in
        let dev = retained.takeRetainedValue()
        monitor?.deactivateDevice(dev)
    }
}

private func kbHIDInputReport(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?,
    type: IOHIDReportType, reportID: UInt32, report: UnsafeMutablePointer<UInt8>,
    reportLength: CFIndex, timeStamp: UInt64
) {
    guard let context, let sender, result == kIOReturnSuccess, reportLength > 0 else { return }
    let monitor = Unmanaged<XiaomiHIDMonitor>.fromOpaque(context).takeUnretainedValue()
    let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
    monitor.handleRawReport(
        device: device, reportID: reportID,
        data: Data(bytes: report, count: reportLength),
        timestampNs: HIDReportClock.uptimeNanoseconds(fromMachTime: timeStamp)
    )
}

private func kbHIDInputValue(
    context: UnsafeMutableRawPointer?, result: IOReturn, sender: UnsafeMutableRawPointer?, value: IOHIDValue
) {
    guard let context, result == kIOReturnSuccess else { return }
    let monitor = Unmanaged<XiaomiHIDMonitor>.fromOpaque(context).takeUnretainedValue()
    let element = IOHIDValueGetElement(value)
    monitor.handleInputValue(device: IOHIDElementGetDevice(element), element: element, value: value)
}

/// 监听多品牌遥控器（小米 RC001/RC003、Apple Siri Remote、Chrome / Chromecast 与通用 HID 遥控器）。
final class XiaomiHIDMonitor {
    var onStatusChanged: (String, Bool) -> Void = { _, _ in }
    var onConnectedRemotesChanged: ([ConnectedRemoteInfo]) -> Void = { _ in }
    var onVoiceKeyPressed: () -> Void = {}
    var onVoiceKeyEdge: (Bool) -> Void = { _ in }
    var onButtonEvent: (RemoteButton, ButtonPressPhase, RemoteLayoutPreset?) -> Void = { _, _, _ in }
    var onActiveButtonsChanged: (Set<RemoteButton>) -> Void = { _ in }

    private struct DeviceRegistration {
        let device: IOHIDDevice
        let devicePtr: UInt
        let identifier: String
        let displayName: String
        let brand: RemoteBrand
        let matchedPreset: RemoteLayoutPreset?
        let isXiaomiRawReport: Bool
        let isExclusive: Bool
        let buffer: UnsafeMutablePointer<UInt8>?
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
    private var valueTrackers: [UInt: RemoteHIDValueTracker] = [:]
    private var deviceButtons: [UInt: Set<RemoteButton>] = [:]
    private var voiceKeyDown = false
    private var pressedButtons = Set<RemoteButton>()
    private var fallbackLayoutPreset: RemoteLayoutPreset = .xiaomiStandard

    var isVoiceKeyHeld: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return voiceKeyDown
    }

    func setFallbackLayoutPreset(_ preset: RemoteLayoutPreset) {
        stateLock.lock()
        fallbackLayoutPreset = preset
        stateLock.unlock()
    }

    func start() {
        stop()
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else {
            onStatusChanged(L10n.tr("需要「输入监控」权限", "Input Monitoring required"), false)
            return
        }
        _ = suppressor.start()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, RemoteHardwareCatalog.hidMatchingCriteria as CFArray)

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
        onStatusChanged(L10n.tr("等待遥控器按键信号…", "Waiting for remote…"), false)
        onConnectedRemotesChanged([])
        AppLogger.shared.write("REMOTE_HID started")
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
        if reportLoop.stop() { releaseRetiredBuffers() }
        commitButtonState(devicePtr: nil, nextDeviceButtons: nil, voiceDown: false, armSuppressor: false, sourcePreset: nil)
        onConnectedRemotesChanged([])
    }

    fileprivate func activateDevice(_ device: IOHIDDevice) {
        let vendorID = intProperty(device, key: kIOHIDVendorIDKey) ?? 0
        let productID = intProperty(device, key: kIOHIDProductIDKey) ?? 0
        let product = stringProperty(device, key: kIOHIDProductKey)
        let manufacturer = stringProperty(device, key: kIOHIDManufacturerKey)
        let usagePage = intProperty(device, key: kIOHIDPrimaryUsagePageKey) ?? 0
        let usage = intProperty(device, key: kIOHIDPrimaryUsageKey) ?? 0

        guard let classified = RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: vendorID, productID: productID, product: product,
            manufacturer: manufacturer, primaryUsagePage: usagePage, primaryUsage: usage
        ) else { return }

        let isExclusive: Bool
        if IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) == kIOReturnSuccess {
            isExclusive = true
        } else {
            let monitor = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            guard monitor == kIOReturnSuccess else {
                onStatusChanged(L10n.tr("遥控器打开失败 (错误码 \(monitor))", "Failed to open remote (\(monitor))"), false)
                return
            }
            isExclusive = false
        }

        let isXiaomiRaw = vendorID == HIDKeyMapper.xiaomiVendorID && productID == HIDKeyMapper.xiaomiProductID
        let trimmed = product?.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = (trimmed?.isEmpty == false ? trimmed : nil) ?? classified.preset?.shortName ?? classified.brand.displayName
        let serial = stringProperty(device, key: kIOHIDSerialNumberKey) ?? ""
        let identifier = serial.isEmpty ? "\(vendorID):\(productID):\(displayName)" : "\(vendorID):\(productID):\(serial)"

        registerPerDeviceCallback(
            device, identifier: identifier, displayName: displayName,
            brand: classified.brand, matchedPreset: classified.preset,
            isXiaomiRawReport: isXiaomiRaw, isExclusive: isExclusive
        )
        publishStatusAndDevices()
        AppLogger.shared.write("REMOTE_HID matched name=\(displayName) brand=\(classified.brand.rawValue) exclusive=\(isExclusive)")
    }

    fileprivate func deactivateDevice(_ device: IOHIDDevice) {
        let ptr = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        unregisterDevice(device)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        commitButtonState(devicePtr: ptr, nextDeviceButtons: nil, voiceDown: nil, armSuppressor: false, sourcePreset: nil)
        publishStatusAndDevices()
    }

    private func registerPerDeviceCallback(
        _ device: IOHIDDevice, identifier: String, displayName: String,
        brand: RemoteBrand, matchedPreset: RemoteLayoutPreset?,
        isXiaomiRawReport: Bool, isExclusive: Bool
    ) {
        let ptr = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !registrations.contains(where: { $0.devicePtr == ptr }) else { return }

        let context = Unmanaged.passUnretained(self).toOpaque()
        var buffer: UnsafeMutablePointer<UInt8>?
        var length: CFIndex = 0
        if isXiaomiRawReport {
            let maxLen = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? NSNumber)?.intValue ?? 64
            length = CFIndex(max(64, maxLen))
            let allocated = UnsafeMutablePointer<UInt8>.allocate(capacity: Int(length))
            allocated.initialize(repeating: 0, count: Int(length))
            buffer = allocated
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(device, allocated, length, kbHIDInputReport, context)
        } else {
            valueTrackers[ptr] = RemoteHIDValueTracker()
            IOHIDDeviceRegisterInputValueCallback(device, kbHIDInputValue, context)
        }

        let rl = scheduledRunLoop ?? RunLoop.main.getCFRunLoop()
        IOHIDDeviceScheduleWithRunLoop(device, rl, CFRunLoopMode.commonModes.rawValue)
        registrations.append(DeviceRegistration(
            device: device, devicePtr: ptr, identifier: identifier, displayName: displayName,
            brand: brand, matchedPreset: matchedPreset, isXiaomiRawReport: isXiaomiRawReport,
            isExclusive: isExclusive, buffer: buffer, length: length
        ))
    }

    private func unregisterDevice(_ device: IOHIDDevice) {
        let ptr = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        stateLock.lock()
        guard let idx = registrations.firstIndex(where: { $0.devicePtr == ptr }) else {
            stateLock.unlock()
            return
        }
        let reg = registrations.remove(at: idx)
        valueTrackers.removeValue(forKey: ptr)
        stateLock.unlock()

        detachCallbacks(for: reg)
        if let buf = reg.buffer {
            stateLock.lock()
            retiredBuffers.append((buf, reg.length))
            stateLock.unlock()
        }
    }

    private func unregisterAllDevices() {
        stateLock.lock()
        let current = registrations
        registrations.removeAll()
        valueTrackers.removeAll()
        stateLock.unlock()
        for reg in current {
            detachCallbacks(for: reg)
            IOHIDDeviceClose(reg.device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        let allocated = current.compactMap { reg in reg.buffer.map { ($0, reg.length) } }
        stateLock.lock()
        retiredBuffers.append(contentsOf: allocated)
        stateLock.unlock()
    }

    private func detachCallbacks(for reg: DeviceRegistration) {
        if reg.isXiaomiRawReport, let buf = reg.buffer {
            IOHIDDeviceRegisterInputReportWithTimeStampCallback(reg.device, buf, reg.length, nil, nil)
        } else {
            IOHIDDeviceRegisterInputValueCallback(reg.device, nil, nil)
        }
        if let rl = scheduledRunLoop {
            IOHIDDeviceUnscheduleFromRunLoop(reg.device, rl, CFRunLoopMode.commonModes.rawValue)
        }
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

    fileprivate func handleRawReport(device: IOHIDDevice, reportID: UInt32, data: Data, timestampNs: UInt64) {
        let ptr = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        let key = HIDReportDedupKey(devicePointer: ptr, reportID: reportID, data: data)
        stateLock.lock()
        let isRegistered = registrations.contains { $0.devicePtr == ptr && $0.isXiaomiRawReport }
        let dropped = !isRegistered || dedup.shouldDrop(key: key, timestampNs: timestampNs)
        stateLock.unlock()
        if dropped { return }

        guard let usages = RemoteHIDReportParser.usages(reportID: reportID, data: data) else { return }
        let nextDeviceButtons = RemoteButton.buttons(for: usages)
        let voiceDown = usages.contains(where: HIDKeyMapper.isVoiceUsage)
        commitButtonState(
            devicePtr: ptr,
            nextDeviceButtons: nextDeviceButtons,
            voiceDown: voiceDown,
            armSuppressor: true,
            sourcePreset: .xiaomiStandard
        )
    }

    fileprivate func handleInputValue(device: IOHIDDevice, element: IOHIDElement, value: IOHIDValue) {
        let elementType = IOHIDElementGetType(element)
        guard elementType == kIOHIDElementTypeInput_Button ||
              elementType == kIOHIDElementTypeInput_Misc ||
              elementType == kIOHIDElementTypeInput_ScanCodes else { return }

        let ptr = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        let cookie = UInt32(IOHIDElementGetCookie(element))
        let usagePage = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)
        let logicalMax = Int(IOHIDElementGetLogicalMax(element))
        let intValue = Int(IOHIDValueGetIntegerValue(value))
        let isRelative = IOHIDElementIsRelative(element)

        stateLock.lock()
        guard let reg = registrations.first(where: { $0.devicePtr == ptr && !$0.isXiaomiRawReport }),
              var tracker = valueTrackers[ptr] else {
            stateLock.unlock()
            return
        }
        let resolvedPreset = reg.matchedPreset ?? fallbackLayoutPreset
        let nextDeviceButtons = tracker.handleValue(
            cookie: cookie, usagePage: usagePage, usage: usage,
            logicalMax: logicalMax, intValue: intValue, isRelative: isRelative,
            preset: resolvedPreset
        )
        valueTrackers[ptr] = tracker
        stateLock.unlock()

        commitButtonState(
            devicePtr: ptr,
            nextDeviceButtons: nextDeviceButtons,
            voiceDown: nil,
            armSuppressor: !reg.isExclusive,
            sourcePreset: resolvedPreset
        )
    }

    private func commitButtonState(
        devicePtr: UInt?,
        nextDeviceButtons: Set<RemoteButton>?,
        voiceDown: Bool?,
        armSuppressor: Bool,
        sourcePreset: RemoteLayoutPreset?
    ) {
        stateLock.lock()
        var voiceEdge: Bool?
        if let voiceDown, voiceDown != voiceKeyDown {
            voiceKeyDown = voiceDown
            voiceEdge = voiceDown
        }
        if let devicePtr {
            if let nextDeviceButtons { deviceButtons[devicePtr] = nextDeviceButtons }
            else { deviceButtons.removeValue(forKey: devicePtr) }
        } else {
            deviceButtons.removeAll()
        }
        let prevAll = pressedButtons
        let nextAll = deviceButtons.values.reduce(into: Set<RemoteButton>()) { $0.formUnion($1) }
        pressedButtons = nextAll
        stateLock.unlock()

        let newlyPressed = nextAll.subtracting(prevAll)
        let newlyReleased = prevAll.subtracting(nextAll)
        guard voiceEdge != nil || !newlyPressed.isEmpty || !newlyReleased.isEmpty else { return }

        if armSuppressor {
            for btn in newlyPressed { suppressor.arm(button: btn, isDown: true) }
            for btn in newlyReleased { suppressor.arm(button: btn, isDown: false) }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let voiceEdge {
                self.onVoiceKeyEdge(voiceEdge)
                if voiceEdge { self.onVoiceKeyPressed() }
            }
            self.onActiveButtonsChanged(nextAll)
            for btn in newlyPressed { self.onButtonEvent(btn, .press, sourcePreset) }
            for btn in newlyReleased { self.onButtonEvent(btn, .release, sourcePreset) }
        }
    }

    private func publishStatusAndDevices() {
        stateLock.lock()
        let snapshot = registrations
        stateLock.unlock()

        var seen = Set<String>()
        let connected: [ConnectedRemoteInfo] = snapshot.compactMap { reg in
            guard seen.insert(reg.identifier).inserted else { return nil }
            return ConnectedRemoteInfo(
                id: "hid_\(reg.identifier)", name: reg.displayName,
                brand: reg.brand, matchedPreset: reg.matchedPreset,
                transport: .hid, batteryPercent: nil, isExclusive: reg.isExclusive
            )
        }
        onConnectedRemotesChanged(connected)

        if let first = connected.first {
            let mode = first.isExclusive ? L10n.tr("独占接管", "Exclusive") : L10n.tr("兼容接管", "Compatible")
            let suffix = connected.count > 1 ? " +\(connected.count - 1)" : ""
            onStatusChanged("\(first.name)\(suffix) (\(mode))", true)
        } else {
            onStatusChanged(L10n.tr("等待遥控器连接…", "Waiting for remote…"), false)
        }
    }

    private func intProperty(_ device: IOHIDDevice, key: String) -> Int? {
        (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue
    }

    private func stringProperty(_ device: IOHIDDevice, key: String) -> String? {
        IOHIDDeviceGetProperty(device, key as CFString) as? String
    }

    deinit { stop() }
}
