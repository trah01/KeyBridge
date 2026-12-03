import CoreBluetooth
import Foundation

protocol XiaomiBLEBridgeDelegate: AnyObject {
    func bleBridge(_ bridge: XiaomiBLEBridge, didUpdateState state: RemoteConnectionState)
    func bleBridge(_ bridge: XiaomiBLEBridge, didUpdateBattery level: Int?)
    func bleBridgeDidStartVoice(_ bridge: XiaomiBLEBridge)
    func bleBridgeDidStopVoice(_ bridge: XiaomiBLEBridge)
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

    private var capabilities = ATVVCapabilities.defaultCapabilities
    private var capabilitiesRequested = false
    private var capabilitiesConfirmed = false
    private var decoder = IMAADPCMDecoder()
    private var accumulator = ATVVFrameAccumulator()
    private var pendingSync: (predictor: Int, stepIndex: Int)?
    private var isStreaming = false
    private var microphoneOpened = false
    private var sessionID: UInt8 = 0
    private var lastStopAt: Date?

    private var shouldRun = false
    private var failureCount = 0
    private var reconnectItem: DispatchWorkItem?
    private var initTimeoutItem: DispatchWorkItem?
    private var scanTimeoutItem: DispatchWorkItem?

    private(set) var state: RemoteConnectionState = .stopped {
        didSet {
            guard oldValue != state else { return }
            delegate?.bleBridge(self, didUpdateState: state)
        }
    }

    func start(rememberedIdentifier: UUID? = nil) {
        targetUUID = rememberedIdentifier
        shouldRun = true
        failureCount = 0
        cancelTimers()
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else if central?.state == .poweredOn {
            beginDiscovery()
        }
    }

    func reconnectNow() {
        shouldRun = true
        failureCount = 0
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
        scanTimeoutItem?.cancel()
        scanTimeoutItem = nil
        central.stopScan()
        peripheral = candidate
        candidate.delegate = self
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
        let item = DispatchWorkItem { [weak self] in
            self?.beginDiscovery()
        }
        reconnectItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelTimers() {
        reconnectItem?.cancel()
        reconnectItem = nil
        initTimeoutItem?.cancel()
        initTimeoutItem = nil
        scanTimeoutItem?.cancel()
        scanTimeoutItem = nil
    }

    private func resetPeripheral() {
        if isStreaming {
            stopStreaming()
        }
        peripheral?.delegate = nil
        peripheral = nil
        transmitChar = nil
        audioChar = nil
        controlChar = nil
        subscribedUUIDs.removeAll()
        capabilitiesRequested = false
        capabilitiesConfirmed = false
        microphoneOpened = false
        accumulator.reset()
        pendingSync = nil
        decoder.reset()
    }

    private func submitCommand(_ data: Data) -> Bool {
        guard let peripheral, let transmitChar else { return false }
        let writeType: CBCharacteristicWriteType = transmitChar.properties.contains(.writeWithoutResponse)
            ? .withoutResponse
            : .withResponse
        if writeType == .withoutResponse && !peripheral.canSendWriteWithoutResponse {
            return false
        }
        peripheral.writeValue(data, for: transmitChar, type: writeType)
        return true
    }

    private func closeMicrophoneIfNeeded() {
        guard microphoneOpened || isStreaming else { return }
        _ = submitCommand(ATVVProtocol.microphoneClose(version: capabilities.version, sessionID: sessionID))
        microphoneOpened = false
    }

    private func requestCapabilitiesIfReady() {
        guard !capabilitiesRequested,
              transmitChar != nil,
              let audioChar,
              let controlChar,
              subscribedUUIDs.contains(audioChar.uuid),
              subscribedUUIDs.contains(controlChar.uuid)
        else { return }
        capabilitiesRequested = submitCommand(ATVVProtocol.getCapabilitiesV10)
    }

    private func handleControl(_ data: Data) {
        let bytes = Array(data)
        guard let opcode = bytes.first else { return }

        switch opcode {
        case 0x0B:
            guard let parsed = ATVVCapabilities.parse(data) else {
                scheduleReconnect(bypassTarget: true)
                return
            }
            guard ATVVProtocol.supportsAudio(sampleRate: parsed.sampleRate) else {
                state = .failed("遥控器仅支持 8 kHz 编码，暂不兼容")
                scheduleReconnect(bypassTarget: true)
                return
            }
            capabilities = parsed
            capabilitiesConfirmed = true
            initTimeoutItem?.cancel()
            initTimeoutItem = nil
            failureCount = 0
            if let peripheral {
                targetUUID = peripheral.identifier
                let fallbackName = L10n.tr("蓝牙语音遥控器", "Bluetooth Voice Remote")
                state = .ready(name: peripheral.name ?? fallbackName, identifier: peripheral.identifier)
                AppLogger.shared.write("BLE ready frame=\(parsed.frameSize) version=\(parsed.version)")
            }

        case 0x08:
            guard capabilitiesConfirmed, !microphoneOpened, !isStreaming else { return }
            if submitCommand(ATVVProtocol.microphoneOpen(version: capabilities.version, codec: capabilities.selectedCodec)) {
                microphoneOpened = true
            }

        case 0x04:
            guard capabilitiesConfirmed else { return }
            if bytes.count >= 3 {
                let codec = bytes[2]
                capabilities = ATVVCapabilities(
                    version: capabilities.version,
                    codecs: capabilities.codecs,
                    interaction: bytes[1],
                    frameSize: capabilities.frameSize,
                    selectedCodec: codec,
                    sampleRate: codec == 0x02 ? 16_000 : 8_000
                )
            }
            guard ATVVProtocol.supportsAudio(sampleRate: capabilities.sampleRate) else { return }
            sessionID = bytes.count >= 4 ? bytes[3] : 0
            startStreaming()

        case 0x00:
            stopStreaming()

        case 0x0A:
            guard bytes.count >= 7 else { return }
            let predictorBits = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
            pendingSync = (Int(Int16(bitPattern: predictorBits)), Int(bytes[6]))
            accumulator.reset()

        default:
            break
        }
    }

    private func handleAudio(_ data: Data) {
        guard capabilitiesConfirmed else { return }
        if !isStreaming {
            if let lastStopAt, Date().timeIntervalSince(lastStopAt) < 0.3 { return }
            startStreaming()
        }
        let frames = accumulator.append(data, frameSize: capabilities.frameSize)
        for frame in frames {
            if let sync = pendingSync {
                decoder.reset(predictor: sync.predictor, stepIndex: sync.stepIndex)
                pendingSync = nil
            }
            let decoded = decoder.decode(frame)
            let smoothed = PCMPostprocessor.smooth(decoded)
            let samples = capabilities.sampleRate == 8_000
                ? PCMPostprocessor.upsample8kTo16k(smoothed)
                : smoothed
            delegate?.bleBridge(self, didDecodePCM: samples)
        }
    }

    private func startStreaming() {
        accumulator.reset()
        pendingSync = nil
        decoder.reset()
        lastStopAt = nil
        guard !isStreaming else { return }
        isStreaming = true
        delegate?.bleBridgeDidStartVoice(self)
    }

    private func stopStreaming() {
        guard isStreaming else { return }
        isStreaming = false
        microphoneOpened = false
        accumulator.reset()
        pendingSync = nil
        lastStopAt = Date()
        delegate?.bleBridgeDidStopVoice(self)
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
            guard let self, !self.capabilitiesConfirmed else { return }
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
