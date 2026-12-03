import CoreAudio
import Foundation

protocol DefaultInputSyncBackend: AnyObject {
    func defaultInputDevice() -> AudioDeviceInfo?
    func inputDevices() -> [AudioDeviceInfo]
    func physicalInputDevices() -> [AudioDeviceInfo]
    func isBuiltInDevice(_ deviceID: AudioDeviceID) -> Bool
    func setDefaultInputDevice(_ device: AudioDeviceInfo) -> Bool
}

final class CoreAudioDefaultInputBackend: DefaultInputSyncBackend {
    func defaultInputDevice() -> AudioDeviceInfo? {
        AudioDeviceCatalog.defaultInputDevice()
    }

    func inputDevices() -> [AudioDeviceInfo] {
        AudioDeviceCatalog.inputDevices()
    }

    func physicalInputDevices() -> [AudioDeviceInfo] {
        AudioDeviceCatalog.physicalInputDevices()
    }

    func isBuiltInDevice(_ deviceID: AudioDeviceID) -> Bool {
        AudioDeviceCatalog.transportType(for: deviceID) == kAudioDeviceTransportTypeBuiltIn
    }

    func setDefaultInputDevice(_ device: AudioDeviceInfo) -> Bool {
        AudioDeviceCatalog.setDefaultInputDevice(device) == noErr
    }
}

/// 对齐上游 SayAll 的系统默认输入设备自动托管机制：
/// - 豆包输入法等工具默认使用 `ime_auto_detect_microphone_id`（读取系统默认输入麦克风），而系统输出仍走蓝牙音箱（如 EDIFIER MR3BT）。
/// - 当虚拟声卡（MiRemoteV 2ch / BlackHole 2ch）就绪或开始收音时，自动记住用户原本的物理麦克风（如 K7），将系统默认输入切至虚拟声卡；
/// - 当软件退出或切换为未选虚拟声卡时，自动将系统默认输入恢复为用户原有的物理麦克风。
final class DefaultInputSyncManager {
    private let backend: DefaultInputSyncBackend

    init(backend: DefaultInputSyncBackend = CoreAudioDefaultInputBackend()) {
        self.backend = backend
    }

    func syncForVirtualOutput(virtualUID: String, rememberedPhysicalUID: inout String) {
        guard !virtualUID.isEmpty,
              let virtualInput = backend.inputDevices().first(where: { $0.uid == virtualUID }),
              virtualInput.isVirtualLoopbackDevice
        else { return }

        let current = backend.defaultInputDevice()
        if let current, !current.isVirtualLoopbackDevice, current.uid != virtualUID {
            rememberedPhysicalUID = current.uid
        } else if rememberedPhysicalUID.isEmpty,
                  let fallback = preferredFallbackPhysicalInput(excludingUID: virtualUID, preferredUID: nil) {
            rememberedPhysicalUID = fallback.uid
        }

        guard current?.uid != virtualUID else { return }
        if backend.setDefaultInputDevice(virtualInput) {
            AppLogger.shared.write(
                "DEFAULT_INPUT synced_to_virtual name=\(virtualInput.name) id=\(virtualInput.id) " +
                    "remembered_physical=\(rememberedPhysicalUID.isEmpty ? "none" : rememberedPhysicalUID)"
            )
        } else {
            AppLogger.shared.write("DEFAULT_INPUT sync_failed target=\(virtualInput.name)")
        }
    }

    func observeExternalDefaultInputChange(selectedVirtualUID: String, rememberedPhysicalUID: inout String) {
        guard let current = backend.defaultInputDevice(),
              current.uid != selectedVirtualUID,
              !current.isVirtualLoopbackDevice
        else { return }
        if rememberedPhysicalUID != current.uid {
            rememberedPhysicalUID = current.uid
            AppLogger.shared.write("DEFAULT_INPUT remembered_user_input name=\(current.name) uid=\(current.uid)")
        }
    }

    func restorePhysicalInputIfNeeded(virtualUID: String, rememberedPhysicalUID: String) {
        guard !virtualUID.isEmpty,
              backend.defaultInputDevice()?.uid == virtualUID
        else { return }
        guard let fallback = preferredFallbackPhysicalInput(
            excludingUID: virtualUID,
            preferredUID: rememberedPhysicalUID.isEmpty ? nil : rememberedPhysicalUID
        ) else { return }

        if backend.setDefaultInputDevice(fallback) {
            AppLogger.shared.write("DEFAULT_INPUT restored_physical name=\(fallback.name) id=\(fallback.id)")
        }
    }

    private func preferredFallbackPhysicalInput(
        excludingUID excludedUID: String,
        preferredUID: String?
    ) -> AudioDeviceInfo? {
        let candidates = backend.physicalInputDevices().filter { $0.uid != excludedUID }
        if let preferredUID,
           let matched = candidates.first(where: { $0.uid == preferredUID }) {
            return matched
        }
        return candidates.first { backend.isBuiltInDevice($0.id) } ?? candidates.first
    }
}

/// 监听 macOS CoreAudio 系统级音频设备列表与默认输入/输出路由变化，供声卡热恢复与默认输入托管复用。
final class CoreAudioRouteMonitor {
    var onChanged: (Set<String>) -> Void = { _ in }

    private let listenerQueue = DispatchQueue(label: "cn.trah.KeyBridge.audio-route-listener", qos: .utility)
    private var observedAddresses: [AudioObjectPropertyAddress] = []
    private lazy var listenerBlock: AudioObjectPropertyListenerBlock = { [weak self] count, addresses in
        self?.handlePropertiesChanged(count: count, addresses: addresses)
    }

    func start() {
        guard observedAddresses.isEmpty else { return }
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultSystemOutputDevice,
        ]
        for selector in selectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                listenerQueue,
                listenerBlock
            ) == noErr {
                observedAddresses.append(addr)
            }
        }
    }

    func stop() {
        for var addr in observedAddresses {
            _ = AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                listenerQueue,
                listenerBlock
            )
        }
        observedAddresses.removeAll()
    }

    private func handlePropertiesChanged(count: UInt32, addresses: UnsafePointer<AudioObjectPropertyAddress>) {
        var names = Set<String>()
        for i in 0..<Int(count) {
            switch addresses[i].mSelector {
            case kAudioHardwarePropertyDevices: names.insert("devices")
            case kAudioHardwarePropertyDefaultInputDevice: names.insert("default_input")
            case kAudioHardwarePropertyDefaultOutputDevice: names.insert("default_output")
            case kAudioHardwarePropertyDefaultSystemOutputDevice: names.insert("default_system_output")
            default: break
            }
        }
        guard !names.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onChanged(names)
        }
    }

    deinit {
        stop()
    }
}
