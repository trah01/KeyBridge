import CoreBluetooth
import Foundation

protocol XiaomiBLEBridgeDelegate: AnyObject {
    func bleBridge(_ bridge: XiaomiBLEBridge, didUpdateState state: RemoteConnectionState)
    func bleBridge(_ bridge: XiaomiBLEBridge, didUpdateBattery level: Int?)
    func bleBridgeDidStartVoice(_ bridge: XiaomiBLEBridge)
    func bleBridgeDidStopVoice(_ bridge: XiaomiBLEBridge, reason: ATVVStopReason)
    func bleBridge(_ bridge: XiaomiBLEBridge, didDecodePCM samples: [Int16])
}

/// 小米蓝牙语音遥控器（RC001 / RC003）BLE ATVV 语音与状态桥接。
final class XiaomiBLEBridge: NSObject {
    weak var delegate: XiaomiBLEBridgeDelegate?

    private let serviceUUID = CBUUID(string: ATVVProtocol.serviceUUID)
    private let transmitUUID = CBUUID(string: ATVVProtocol.transmitUUID)
    private let audioUUID = CBUUID(string: ATVVProtocol.audioUUID)
    private let controlUUID = CBUUID(string: ATVVProtocol.controlUUID)
    private let batteryServiceUUID = CBUUID(string: "180F")
    private let batteryLevelUUID = CBUUID(string: "2A19")
    private let deviceInfoServiceUUID = CBUUID(string: "180A")
    private let modelNumberUUID = CBUUID(string: "2A24")

    private var targetUUID: UUID?
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var transmitChar: CBCharacteristic?
    private var audioChar: CBCharacteristic?
    private var controlChar: CBCharacteristic?
    private var subscribedUUIDs = Set<CBUUID>()

    private var controlMachine = ATVVControlStateMachine()
    private var capabilitiesRequested = false
    private var decoder = IMAADPCMDecoder()
    private var accumulator = ATVVFrameAccumulator()
    private var pendingSync: (predictor: Int, stepIndex: Int)?
    private var lastStopAt: Date?
    private var lastAudioPacketAt: Date?
    private let edgeWatchdog = RemoteVoiceEdgeWatchdog()

    private var shouldRun = false
    private var failureCount = 0
    private var reconnectItem: DispatchWorkItem?
    private var initTimeoutItem: DispatchWorkItem?
    private var scanTimeoutItem: DispatchWorkItem?
    private var micOpenTimeoutItem: DispatchWorkItem?

    private(set) var state: RemoteConnectionState = .stopped {
        didSet {
            guard oldValue != state else { return }
            delegate?.bleBridge(self, didUpdateState: state)
        }
    }

    func start(rememberedIdentifier: UUID? = nil) {
        targetUUID = rememberedIdentifier
        shouldRun = true; failureCount = 0
        cancelTimers()
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else if central?.state == .poweredOn {
            beginDiscovery()
        }
    }

    func reconnectNow() {
        shouldRun = true; failureCount = 0
        cancelTimers()
        closeMicrophoneIfNeeded()
        if let central, let peripheral, peripheral.state != .disconnected {
            state = .reconnecting
            central.cancelPeripheralConnection(peripheral)
            return
        }
        resetPeripheral()
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else if central?.state == .poweredOn {
            beginDiscovery()
        }
    }

    func ensureActiveOrReconnect() {
        guard !state.isReady else { return }
        if case .connecting = state { return }
        if case .initializing = state { return }
        reconnectNow()
    }

    func notePhysicalVoiceButtonEdge(pressed: Bool) {
        edgeWatchdog.handleEdge(
            pressed: pressed,
            isReady: state.isReady,
            isStreaming: controlMachine.isStreaming,
            onProactiveOpenDue: { [weak self] in
                guard let self, self.state.isReady,
                      self.controlMachine.requestHostMicrophoneOpen(submitCommand: { [weak self] in self?.submitCommand($0) ?? false })
                else { return }
                self.armMicrophoneOpenTimeout()
                AppLogger.shared.write("BLE_ATVV host_proactive_mic_open")
            },
            onPostReleaseCheckDue: { [weak self] in
                guard let self, self.controlMachine.isStreaming,
                      Date().timeIntervalSince(self.lastAudioPacketAt ?? .distantPast) >= 0.85,
                      self.controlMachine.forceStopStaleStream(submitCommand: { [weak self] in self?.submitCommand($0) ?? false })
                else { return }
                AppLogger.shared.write("BLE_ATVV post_release_watchdog_stop")
                self.finishStreamingStop(reason: .remoteRelease)
            }
        )
    }

    func forgetTargetAndRescan() {
        targetUUID = nil
        reconnectNow()
    }

    func stop() {
        shouldRun = false
        cancelTimers()
        closeMicrophoneIfNeeded()
        central?.stopScan()
        if let central, let peripheral, peripheral.state != .disconnected {
            central.cancelPeripheralConnection(peripheral)
        }
        resetPeripheral()
        delegate?.bleBridge(self, didUpdateBattery: nil)
        state = .stopped
    }

    private func beginDiscovery() {
        guard shouldRun, let central, central.state == .poweredOn else { return }
        resetPeripheral()

        // 1) 优先直连记忆的外设 UUID
        if let targetUUID,
           let saved = central.retrievePeripherals(withIdentifiers: [targetUUID]).first,
           !RemoteBLECandidatePolicy.isRejectedName(saved.name) {
            connect(saved, using: central)
            return
        }

        // 2) 查询系统已配对/已连接的 ATVV 外设
        let connected = central.retrieveConnectedPeripherals(withServices: [serviceUUID])
        if let match = connected.first(where: { !RemoteBLECandidatePolicy.isRejectedName($0.name) }) {
            connect(match, using: central)
            return
        }

        // 3) 有限窗口扫描 BLE 广播
        state = .scanning
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.shouldRun, self.peripheral == nil else { return }
            self.central?.stopScan()
            self.scheduleReconnect(bypassTarget: true)
        }
        scanTimeoutItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: timeout)
    }

    private func connect(_ candidate: CBPeripheral, using central: CBCentralManager) {
        scanTimeoutItem?.cancel(); scanTimeoutItem = nil
        central.stopScan()
        peripheral = candidate; candidate.delegate = self
        state = .connecting
        central.connect(candidate, options: nil)
        AppLogger.shared.write("BLE connecting id=\(candidate.identifier.uuidString)")
    }

    private func scheduleReconnect(bypassTarget: Bool) {
        guard shouldRun else { return }
        cancelTimers()
        if bypassTarget { targetUUID = nil }
        resetPeripheral()
        failureCount += 1
        let delay = min(30.0, 2.0 * pow(1.6, Double(min(failureCount - 1, 5))))
        state = .reconnecting
        let item = DispatchWorkItem { [weak self] in self?.beginDiscovery() }
        reconnectItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelTimers() {
        reconnectItem?.cancel(); reconnectItem = nil
        initTimeoutItem?.cancel(); initTimeoutItem = nil
        scanTimeoutItem?.cancel(); scanTimeoutItem = nil
        edgeWatchdog.cancelAll()
        cancelMicOpenTimeout()
    }

    private func cancelMicOpenTimeout() {
        micOpenTimeoutItem?.cancel(); micOpenTimeoutItem = nil
    }

    private func resetPeripheral() {
        let wasStreaming = controlMachine.isStreaming
        cancelMicOpenTimeout()
        peripheral?.delegate = nil
        peripheral = nil
        transmitChar = nil; audioChar = nil; controlChar = nil
        subscribedUUIDs.removeAll()
        capabilitiesRequested = false
        controlMachine.reset()
        accumulator.reset()
        pendingSync = nil
        decoder.reset()
        if wasStreaming {
            lastStopAt = Date()
            delegate?.bleBridgeDidStopVoice(self, reason: .remoteRelease)
        }
    }

    private func submitCommand(_ data: Data) -> Bool {
        guard let peripheral, let transmitChar else { return false }
        let writeType: CBCharacteristicWriteType = transmitChar.properties.contains(.writeWithoutResponse)
            ? .withoutResponse : .withResponse
        if writeType == .withoutResponse && !peripheral.canSendWriteWithoutResponse { return false }
        peripheral.writeValue(data, for: transmitChar, type: writeType)
        return true
    }

    private func closeMicrophoneIfNeeded() {
        cancelMicOpenTimeout()
        controlMachine.closeMicrophoneIfNeeded { [weak self] cmd in self?.submitCommand(cmd) ?? false }
    }

    private func requestCapabilitiesIfReady() {
        guard !capabilitiesRequested, transmitChar != nil,
              let audioChar, let controlChar,
              subscribedUUIDs.contains(audioChar.uuid),
              subscribedUUIDs.contains(controlChar.uuid)
        else { return }
        capabilitiesRequested = submitCommand(ATVVProtocol.getCapabilitiesV10)
    }

    private func handleControl(_ data: Data) {
        let actions = controlMachine.handleControl(data) { [weak self] cmd in self?.submitCommand(cmd) ?? false }
        for action in actions {
            switch action {
            case .capabilitiesInvalid:
                scheduleReconnect(bypassTarget: true)
            case .capabilitiesUnsupportedSampleRate:
                state = .failed("遥控器音频采样率不受支持")
                scheduleReconnect(bypassTarget: true)
            case .capabilitiesReady(let parsed):
                initTimeoutItem?.cancel(); initTimeoutItem = nil
                failureCount = 0
                if let peripheral {
                    targetUUID = peripheral.identifier
                    let fallbackName = L10n.tr("蓝牙语音遥控器", "Bluetooth Voice Remote")
                    state = .ready(name: peripheral.name ?? fallbackName, identifier: peripheral.identifier)
                    AppLogger.shared.write("BLE ready frame=\(parsed.frameSize) version=\(parsed.version)")
                }
            case .sendCommand(_, let armMicOpenTimeout):
                AppLogger.shared.write("BLE_ATVV mic_open_sent")
                if armMicOpenTimeout { armMicrophoneOpenTimeout() }
            case .startStreaming:
                cancelMicOpenTimeout()
                edgeWatchdog.cancelHostMicOpen()
                prepareStreamingStart()
                AppLogger.shared.write("BLE_ATVV stream_started session=\(controlMachine.sessionID)")
                delegate?.bleBridgeDidStartVoice(self)
            case .stopStreaming(let reason):
                cancelMicOpenTimeout()
                edgeWatchdog.cancelPostReleaseStop()
                AppLogger.shared.write("BLE_ATVV stream_stopped reason=\(reason)")
                finishStreamingStop(reason: reason)
            case .updateSync(let predictor, let stepIndex):
                pendingSync = (predictor, stepIndex)
                accumulator.reset()
            }
        }
    }

    private func armMicrophoneOpenTimeout() {
        cancelMicOpenTimeout()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.controlMachine.handleMicOpenTimeout(submitCommand: { [weak self] in self?.submitCommand($0) ?? false }) {
                AppLogger.shared.write("BLE mic_open_timeout reset microphoneOpened=false")
            }
        }
        micOpenTimeoutItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: timeout)
    }

    private func handleAudio(_ data: Data) {
        guard controlMachine.capabilitiesConfirmed else { return }
        lastAudioPacketAt = Date()
        if !controlMachine.isStreaming {
            if let lastStopAt, Date().timeIntervalSince(lastStopAt) < 0.3 { return }
            guard controlMachine.beginImplicitStreamingIfAllowed() else { return }
            cancelMicOpenTimeout()
            prepareStreamingStart()
            AppLogger.shared.write("BLE_ATVV implicit_stream_started")
            delegate?.bleBridgeDidStartVoice(self)
        }
        let caps = controlMachine.capabilities
        let frames = accumulator.append(data, frameSize: caps.frameSize)
        for frame in frames {
            if let sync = pendingSync {
                decoder.reset(predictor: sync.predictor, stepIndex: sync.stepIndex)
                pendingSync = nil
            }
            let decoded = decoder.decode(frame)
            let smoothed = PCMPostprocessor.smooth(decoded)
            let samples = caps.sampleRate == 8_000
                ? PCMPostprocessor.upsample8kTo16k(smoothed)
                : smoothed
            delegate?.bleBridge(self, didDecodePCM: samples)
        }
    }

    private func prepareStreamingStart() {
        accumulator.reset()
        pendingSync = nil
        decoder.reset()
        lastStopAt = nil
    }

    private func finishStreamingStop(reason: ATVVStopReason) {
        accumulator.reset()
        pendingSync = nil
        lastStopAt = Date()
        delegate?.bleBridgeDidStopVoice(self, reason: reason)
    }
}

extension XiaomiBLEBridge: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if shouldRun { beginDiscovery() }
        case .poweredOff:
            resetPeripheral(); state = .bluetoothUnavailable("蓝牙已关闭")
        case .unauthorized:
            resetPeripheral(); state = .bluetoothUnavailable("未授予蓝牙权限")
        case .unsupported:
            state = .bluetoothUnavailable("当前设备不支持 BLE 蓝牙")
        case .resetting:
            resetPeripheral(); state = .bluetoothUnavailable("蓝牙正在重置…")
        default:
            state = .bluetoothUnavailable("正在初始化蓝牙…")
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard shouldRun, self.peripheral == nil else { return }
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let hasService = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.contains(serviceUUID) == true
        guard targetUUID == peripheral.identifier || RemoteBLECandidatePolicy.isAccepted(
            name: peripheral.name,
            advertisedName: advertisedName,
            hasATVVService: hasService
        ) else { return }
        connect(peripheral, using: central)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard self.peripheral === peripheral, shouldRun else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        state = .initializing
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, !self.controlMachine.capabilitiesConfirmed else { return }
            self.scheduleReconnect(bypassTarget: true)
        }
        initTimeoutItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: timeout)
        peripheral.discoverServices([serviceUUID, batteryServiceUUID, deviceInfoServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard self.peripheral === peripheral else { return }
        scheduleReconnect(bypassTarget: false)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard self.peripheral === peripheral else { return }
        delegate?.bleBridge(self, didUpdateBattery: nil)
        if shouldRun { scheduleReconnect(bypassTarget: false) } else { resetPeripheral(); state = .stopped }
    }
}

extension XiaomiBLEBridge: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard self.peripheral === peripheral else { return }
        guard error == nil, let services = peripheral.services,
              let atvv = services.first(where: { $0.uuid == serviceUUID }) else {
            scheduleReconnect(bypassTarget: true)
            return
        }
        peripheral.discoverCharacteristics([transmitUUID, audioUUID, controlUUID], for: atvv)
        if let battery = services.first(where: { $0.uuid == batteryServiceUUID }) {
            peripheral.discoverCharacteristics([batteryLevelUUID], for: battery)
        }
        if let info = services.first(where: { $0.uuid == deviceInfoServiceUUID }) {
            peripheral.discoverCharacteristics([modelNumberUUID], for: info)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard self.peripheral === peripheral, error == nil, let chars = service.characteristics else { return }
        for char in chars {
            switch char.uuid {
            case transmitUUID: transmitChar = char
            case audioUUID: audioChar = char; peripheral.setNotifyValue(true, for: char)
            case controlUUID: controlChar = char; peripheral.setNotifyValue(true, for: char)
            case batteryLevelUUID:
                peripheral.readValue(for: char)
                if char.properties.contains(.notify) { peripheral.setNotifyValue(true, for: char) }
            case modelNumberUUID: peripheral.readValue(for: char)
            default: break
            }
        }
        requestCapabilitiesIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard self.peripheral === peripheral, error == nil, characteristic.isNotifying else { return }
        subscribedUUIDs.insert(characteristic.uuid)
        requestCapabilitiesIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard self.peripheral === peripheral, error == nil, let data = characteristic.value else { return }
        switch characteristic.uuid {
        case controlUUID: handleControl(data)
        case audioUUID: handleAudio(data)
        case batteryLevelUUID:
            if let level = data.first { delegate?.bleBridge(self, didUpdateBattery: Int(min(100, level))) }
        case modelNumberUUID:
            if let model = String(data: data, encoding: .utf8), model.localizedCaseInsensitiveContains("ARN9") {
                decoder.lowNibbleFirst = true
            }
        default: break
        }
    }
}
