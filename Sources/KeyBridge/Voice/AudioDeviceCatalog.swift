import CoreAudio
import Foundation

struct AudioDeviceInfo: Identifiable, Equatable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String

    var isRecommendedVirtualDevice: Bool {
        uid == "MiRemoteV2ch_UID" || name == "MiRemoteV 2ch" ||
            uid == "BlackHole2ch_UID" || name == "BlackHole 2ch"
    }

    var isVirtualLoopbackDevice: Bool {
        if isRecommendedVirtualDevice { return true }
        let lower = name.lowercased()
        if lower.contains("miremotev") || lower.contains("blackhole") ||
            lower.contains("loopback") || lower.contains("vb-cable") || lower.contains("soundflower") {
            return true
        }
        return AudioDeviceCatalog.transportType(for: id) == kAudioDeviceTransportTypeVirtual
    }
}

enum AudioDeviceCatalog {
    static func outputDevices() -> [AudioDeviceInfo] {
        enumerateDevices(scope: kAudioDevicePropertyScopeOutput)
            .sorted { lhs, rhs in
                if lhs.isRecommendedVirtualDevice != rhs.isRecommendedVirtualDevice {
                    return lhs.isRecommendedVirtualDevice
                }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    /// 仅供语音回路选择的虚拟声卡列表（过滤蓝牙音箱/扬声器等物理输出，防止误选导致输入法收不到声音）。
    static func virtualOutputDevices(includingSelectedUID selectedUID: String = "") -> [AudioDeviceInfo] {
        outputDevices().filter { device in
            device.isVirtualLoopbackDevice || (!selectedUID.isEmpty && device.uid == selectedUID)
        }
    }

    static func inputDevices() -> [AudioDeviceInfo] {
        enumerateDevices(scope: kAudioDevicePropertyScopeInput)
    }

    static func physicalInputDevices() -> [AudioDeviceInfo] {
        inputDevices().filter { device in
            guard !device.isVirtualLoopbackDevice else { return false }
            let transport = transportType(for: device.id)
            return transport != kAudioDeviceTransportTypeVirtual &&
                transport != kAudioDeviceTransportTypeAggregate &&
                transport != kAudioDeviceTransportTypeContinuityCaptureWired &&
                transport != kAudioDeviceTransportTypeContinuityCaptureWireless
        }
    }

    static func defaultInputDevice() -> AudioDeviceInfo? {
        guard let defaultID = defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice) else {
            return nil
        }
        return inputDevices().first(where: { $0.id == defaultID })
    }

    static func defaultOutputDevice() -> AudioDeviceInfo? {
        guard let defaultID = defaultDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice) else {
            return nil
        }
        return outputDevices().first(where: { $0.id == defaultID })
    }

    @discardableResult
    static func setDefaultInputDevice(_ device: AudioDeviceInfo) -> OSStatus {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = device.id
        return AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &deviceID
        )
    }

    static func defaultPhysicalInputDevice() -> AudioDeviceInfo? {
        let inputs = physicalInputDevices()
        if let defaultID = defaultDeviceID(selector: kAudioHardwarePropertyDefaultInputDevice),
           let matched = inputs.first(where: { $0.id == defaultID }) {
            return matched
        }
        return inputs.first { transportType(for: $0.id) == kAudioDeviceTransportTypeBuiltIn }
            ?? inputs.first
    }

    static func preferredVirtualOutputDevice() -> AudioDeviceInfo? {
        let all = outputDevices()
        return all.first(where: \.isRecommendedVirtualDevice)
            ?? all.first(where: \.isVirtualLoopbackDevice)
    }

    /// 保证虚拟声卡（MiRemoteV 2ch / BlackHole 2ch）的输入输出通道未静音且音量为 100%。
    static func ensureVirtualDeviceAudible(_ device: AudioDeviceInfo) {
        guard device.isRecommendedVirtualDevice else { return }
        let scopes: [AudioObjectPropertyScope] = [
            kAudioDevicePropertyScopeOutput,
            kAudioDevicePropertyScopeInput,
        ]
        for scope in scopes {
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain
            )
            var unmuted: UInt32 = 0
            if AudioObjectHasProperty(device.id, &muteAddr) {
                AudioObjectSetPropertyData(
                    device.id,
                    &muteAddr,
                    0,
                    nil,
                    UInt32(MemoryLayout<UInt32>.size),
                    &unmuted
                )
            }

            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain
            )
            var full: Float32 = 1.0
            if AudioObjectHasProperty(device.id, &volAddr) {
                AudioObjectSetPropertyData(
                    device.id,
                    &volAddr,
                    0,
                    nil,
                    UInt32(MemoryLayout<Float32>.size),
                    &full
                )
            }
        }
    }

    static func transportType(for deviceID: AudioDeviceID) -> AudioDevicePropertyID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport = AudioDevicePropertyID(0)
        var size = UInt32(MemoryLayout<AudioDevicePropertyID>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport) == noErr else {
            return nil
        }
        return transport
    }

    private static func defaultDeviceID(selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else {
            return nil
        }
        return deviceID
    }

    private static func enumerateDevices(scope: AudioObjectPropertyScope) -> [AudioDeviceInfo] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size
        ) == noErr else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }
        var ids = Array(repeating: AudioDeviceID(0), count: count)
        let status = ids.withUnsafeMutableBufferPointer { buf -> OSStatus in
            guard let base = buf.baseAddress else { return OSStatus(-1) }
            return AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &size,
                base
            )
        }
        guard status == noErr else { return [] }

        var seen = Set<String>()
        return ids.compactMap { deviceID -> AudioDeviceInfo? in
            guard channelCount(for: deviceID, scope: scope) > 0,
                  let uid = stringProperty(deviceID, selector: kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix("CADefaultDeviceAggregate-"),
                  let name = stringProperty(deviceID, selector: kAudioObjectPropertyName),
                  seen.insert(uid).inserted
            else { return nil }
            return AudioDeviceInfo(id: deviceID, uid: uid, name: name)
        }
    }

    private static func channelCount(for deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= UInt32(MemoryLayout<AudioBufferList>.size)
        else { return 0 }

        let raw = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, raw) == noErr else {
            return 0
        }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func stringProperty(
        _ deviceID: AudioDeviceID,
        selector: AudioObjectPropertySelector
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanaged: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &unmanaged) == noErr,
              let value = unmanaged?.takeRetainedValue()
        else { return nil }
        return value as String
    }
}
