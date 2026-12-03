import Darwin
import Foundation
import IOKit.hid
import IOKit.hidsystem

struct HIDUsageMapping: Equatable, Codable {
    static let sourceKey = "HIDKeyboardModifierMappingSrc"
    static let destinationKey = "HIDKeyboardModifierMappingDst"

    let source: UInt64
    let destination: UInt64

    init(source: UInt64, destination: UInt64) {
        self.source = source
        self.destination = destination
    }

    init?(property: [String: NSNumber]) {
        guard let src = property[Self.sourceKey],
              let dst = property[Self.destinationKey]
        else { return nil }
        source = src.uint64Value
        destination = dst.uint64Value
    }

    var property: [String: NSNumber] {
        [
            Self.sourceKey: NSNumber(value: source),
            Self.destinationKey: NSNumber(value: destination),
        ]
    }
}

/// 管理小米 RC001/RC003 的设备级 UserKeyMapping：
/// - 语音键 F5 (0x07/0x3E) 在 Fn-Hold 模式下映射为 Apple Fn (0xFF/0x03)，其余模式中和为 0；
/// - 自定义映射开启时，中和普通键与电源键（防止按电源键导致系统睡眠），并在退出/关闭时复原。
final class HIDKeyMapper {
    static let xiaomiVendorID = 0x2717
    static let xiaomiProductID = 0x32B8

    private static let mappingProperty = "UserKeyMapping" as CFString
    private static let recoveryDefaultsKey = "cn.trah.KeyBridge.hid-recovery.v1"

    static let voiceSourceUsage: UInt64 = 0x0000_0007_0000_003E
    static let legacyVoiceSourceUsage: UInt64 = 0x0000_0007_0000_000C
    static let voiceSourceUsages: Set<UInt64> = [voiceSourceUsage, legacyVoiceSourceUsage]
    static let appleFnDestination: UInt64 = 0x0000_00FF_0000_0003
    static let powerSourceUsage: UInt64 = 0x0000_0007_0000_0066

    static func isVoiceUsage(_ usage: UInt16) -> Bool {
        usage == 0x003E || usage == 0x000C
    }

    static let ordinarySourceUsages: Set<UInt64> = [
        0x0000_0007_0000_0028, // OK
        0x0000_0007_0000_0035, // TV
        0x0000_0007_0000_004A, // Home
        0x0000_0007_0000_004F, // Right
        0x0000_0007_0000_0050, // Left
        0x0000_0007_0000_0051, // Down
        0x0000_0007_0000_0052, // Up
        0x0000_0007_0000_0065, // Menu
        0x0000_0007_0000_0066, // Power
        0x0000_0007_0000_0080, // Vol+
        0x0000_0007_0000_0081, // Vol-
    ]

    private struct RecoveryRecord: Codable {
        let bootSession: String
        var originalsByRegistryID: [UInt64: [HIDUsageMapping]]
    }

    private var originalsByRegistryID: [UInt64: [HIDUsageMapping]] = [:]
    private let bootSession: String?
    private(set) var isApplied = false
    private(set) var isOrdinaryKeysNeutralized = false

    init() {
        bootSession = Self.systemBootSession()
        loadRecoveryIfSameBoot()
    }

    @discardableResult
    func apply(neutralizeVoiceKey: Bool, neutralizeOrdinaryKeys: Bool) -> Bool {
        let services = Self.matchingServices()
        guard !services.isEmpty else {
            isApplied = false
            isOrdinaryKeysNeutralized = false
            return false
        }

        let managedSources: Set<UInt64> = Self.ordinarySourceUsages.union(Self.voiceSourceUsages)
        let targetVoiceDst: UInt64 = neutralizeVoiceKey ? 0 : Self.appleFnDestination
        var appliedCount = 0

        for entry in services {
            let current = entry.read()
            if originalsByRegistryID[entry.registryID] == nil {
                originalsByRegistryID[entry.registryID] = current.filter { managedSources.contains($0.source) }
            }
            saveRecovery()

            var desired = current.filter { !managedSources.contains($0.source) }
            // 语音键策略（同时覆盖 F5 0x3E 与部分固件的 0x0C）
            for src in Self.voiceSourceUsages.sorted() {
                desired.append(HIDUsageMapping(source: src, destination: targetVoiceDst))
            }
            // 普通键与电源键策略
            if neutralizeOrdinaryKeys {
                for src in Self.ordinarySourceUsages.sorted() {
                    desired.append(HIDUsageMapping(source: src, destination: 0))
                }
            } else if let original = originalsByRegistryID[entry.registryID] {
                desired.append(contentsOf: original.filter { Self.ordinarySourceUsages.contains($0.source) })
            }

            if entry.write(desired) {
                let readback = entry.read()
                let verified = readback.contains { $0.source == Self.voiceSourceUsage && $0.destination == targetVoiceDst }
                if verified {
                    appliedCount += 1
                }
            }
        }

        isApplied = appliedCount > 0
        isOrdinaryKeysNeutralized = neutralizeOrdinaryKeys && appliedCount == services.count
        AppLogger.shared.write(
            "HID_KEY_MAPPER applied=\(appliedCount)/\(services.count) " +
                "voice_neutral=\(neutralizeVoiceKey) ordinary_neutral=\(isOrdinaryKeysNeutralized)"
        )
        return isApplied
    }

    func restore() {
        guard !originalsByRegistryID.isEmpty else {
            isApplied = false
            isOrdinaryKeysNeutralized = false
            return
        }
        let managedSources: Set<UInt64> = Self.ordinarySourceUsages.union(Self.voiceSourceUsages)
        for entry in Self.matchingServices() {
            guard let original = originalsByRegistryID[entry.registryID] else { continue }
            let current = entry.read()
            let restored = current.filter { !managedSources.contains($0.source) } + original
            if entry.write(restored) {
                originalsByRegistryID.removeValue(forKey: entry.registryID)
            }
        }
        saveRecovery()
        isApplied = false
        isOrdinaryKeysNeutralized = false
        AppLogger.shared.write("HID_KEY_MAPPER restored pending=\(originalsByRegistryID.count)")
    }

    private func loadRecoveryIfSameBoot() {
        guard let bootSession,
              let data = UserDefaults.standard.data(forKey: Self.recoveryDefaultsKey),
              let record = try? JSONDecoder().decode(RecoveryRecord.self, from: data),
              record.bootSession == bootSession
        else { return }
        originalsByRegistryID = record.originalsByRegistryID
    }

    private func saveRecovery() {
        guard let bootSession else { return }
        if originalsByRegistryID.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.recoveryDefaultsKey)
            return
        }
        let record = RecoveryRecord(bootSession: bootSession, originalsByRegistryID: originalsByRegistryID)
        if let data = try? JSONEncoder().encode(record) {
            UserDefaults.standard.set(data, forKey: Self.recoveryDefaultsKey)
        }
    }

    private struct ServiceHandle {
        let registryID: UInt64
        let owner: AnyObject
        let read: () -> [HIDUsageMapping]
        let write: ([HIDUsageMapping]) -> Bool
    }

    private static func matchingServices() -> [ServiceHandle] {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        var handles: [ServiceHandle] = []

        for service in services {
            let vendor = (IOHIDServiceClientCopyProperty(service, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue
            let product = (IOHIDServiceClientCopyProperty(service, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue
            guard vendor == xiaomiVendorID, product == xiaomiProductID else { continue }
            guard let registryID = (IOHIDServiceClientGetRegistryID(service) as? NSNumber)?.uint64Value else { continue }

            handles.append(ServiceHandle(
                registryID: registryID,
                owner: client,
                read: {
                    let raw = IOHIDServiceClientCopyProperty(service, mappingProperty) as? [[String: NSNumber]] ?? []
                    return raw.compactMap(HIDUsageMapping.init(property:))
                },
                write: { mappings in
                    IOHIDServiceClientSetProperty(
                        service,
                        mappingProperty,
                        mappings.map(\.property) as CFArray
                    )
                }
            ))
        }
        return handles
    }

    private static func systemBootSession() -> String? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }
}
