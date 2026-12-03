import Foundation
import IOKit.hid

/// 小米 RC001/RC003 原始 Report ID=1 键盘页 Usage 列表解析。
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

/// 遥控器硬件型号与布局自动识别目录（严格排除键盘、鼠标、触控板、耳机和手柄）。
enum RemoteHardwareCatalog {
    static let googleVendorID = 0x18D1
    static let appleVendorID = 0x05AC
    static let appleBTVendorID = 0x004C

    static var hidMatchingCriteria: [[String: Any]] {
        [
            [
                kIOHIDVendorIDKey as String: HIDKeyMapper.xiaomiVendorID,
                kIOHIDProductIDKey as String: HIDKeyMapper.xiaomiProductID,
            ],
            [kIOHIDDeviceUsagePageKey as String: 0x0C, kIOHIDDeviceUsageKey as String: 0x01],
            [kIOHIDDeviceUsagePageKey as String: 0x01, kIOHIDDeviceUsageKey as String: 0x80],
            [kIOHIDVendorIDKey as String: appleVendorID, kIOHIDProductIDKey as String: 0x8240],
            [kIOHIDVendorIDKey as String: appleVendorID, kIOHIDProductIDKey as String: 0x8242],
        ]
    }

    private static let appleTouchSurfacePIDs: Set<Int> = [0x0266, 0x026D]
    private static let appleClickpadPIDs: Set<Int> = [0x0314, 0x0315, 0x8240, 0x8242]

    private static let explicitRemoteKeywords = [
        "siri remote",
        "apple tv remote",
        "apple remote",
        "apple ir",
        "chromecast",
        "google tv",
        "remote g10",
        "remoteg10",
        "g9n9n",
        "mi rc",
        "voice remote",
    ]

    private static let excludedPeripheralKeywords = [
        "keyboard",
        "keychron",
        "nuphy",
        "hhkb",
        "trackpad",
        "mouse",
        "magic keyboard",
        "magic mouse",
        "magic trackpad",
        "airpods",
        "beats",
        "earpods",
        "headphone",
        "headset",
        "buds",
        "speaker",
        "webcam",
        "xbox",
        "dualsense",
        "dualshock",
        "wireless controller",
        "joy-con",
        "pro controller",
        "internal",
        "backlight",
        "ambient",
        "bthid",
    ]

    static func classifyHIDDevice(
        vendorID: Int,
        productID: Int,
        product: String?,
        manufacturer: String?,
        primaryUsagePage: Int,
        primaryUsage: Int
    ) -> (brand: RemoteBrand, preset: RemoteLayoutPreset?)? {
        let combined = "\(manufacturer ?? "") \(product ?? "")"
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")

        let hasExplicitRemoteName = explicitRemoteKeywords.contains { combined.contains($0) }
        if !hasExplicitRemoteName && excludedPeripheralKeywords.contains(where: { combined.contains($0) }) {
            return nil
        }

        // 1. 小米蓝牙语音遥控器（RC001 / RC003）
        if vendorID == HIDKeyMapper.xiaomiVendorID && productID == HIDKeyMapper.xiaomiProductID {
            return (.xiaomi, .xiaomiStandard)
        }
        if vendorID == HIDKeyMapper.xiaomiVendorID &&
            (combined.contains("remote") || combined.contains("rc") || combined.contains("遥控")) {
            return (.xiaomi, .xiaomiStandard)
        }

        // 2. Apple Siri Remote / Apple TV Remote（区分第 1 代触控面与第 2/3 代方向环款）
        if vendorID == appleVendorID || vendorID == appleBTVendorID {
            if appleTouchSurfacePIDs.contains(productID) {
                return (.apple, .appleTouchSurface)
            }
            if appleClickpadPIDs.contains(productID) {
                return (.apple, .appleClickpad)
            }
            if combined.contains("siri remote") || combined.contains("apple tv remote") ||
                combined.contains("apple remote") || combined.contains("apple ir") {
                let isFirstGen = combined.contains("gen 1") || combined.contains("1st") || combined.contains("touch")
                return (.apple, isFirstGen ? .appleTouchSurface : .appleClickpad)
            }
        }

        // 3. Chrome / Chromecast / Google TV 遥控器（含 G10 / G9N9N）
        if combined.contains("chromecast") || combined.contains("google tv") ||
            combined.contains("remote g10") || combined.contains("remoteg10") || combined.contains("g9n9n") {
            return (.chrome, .chromeGoogleTV)
        }
        if vendorID == googleVendorID {
            let isGoogleAudioOrPhone = combined.contains("pixel") || combined.contains("phone") || combined.contains("audio")
            let isConsumerControl = primaryUsagePage == 0x0C && primaryUsage == 0x01
            if !isGoogleAudioOrPhone && (
                combined.contains("remote") || combined.contains("streamer") ||
                    combined.contains("tv") || combined.contains("g10") || isConsumerControl
            ) {
                return (.chrome, .chromeGoogleTV)
            }
        }

        // 4. 未知品牌遥控器：允许介入并标记为未识别布局，交由用户在首页选择布局方案
        if primaryUsagePage == 0x0C && primaryUsage == 0x01 &&
            (combined.contains("remote") || combined.contains("遥控")) {
            return (.generic, nil)
        }

        return nil
    }

    static func classifyBLEPeripheral(name: String?) -> (brand: RemoteBrand, preset: RemoteLayoutPreset?) {
        let normalized = (name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")

        if normalized.contains("chromecast") || normalized.contains("google tv") ||
            normalized.contains("g10") || normalized.contains("g9n9n") {
            return (.chrome, .chromeGoogleTV)
        }
        if normalized.contains("mi rc") || normalized.contains("xiaomi") || normalized.contains("小米") {
            return (.xiaomi, .xiaomiStandard)
        }
        return (.generic, nil)
    }

    static func classifyMicroGamepad(
        vendorName: String?,
        productCategory: String
    ) -> (brand: RemoteBrand, preset: RemoteLayoutPreset?) {
        let combined = "\(vendorName ?? "") \(productCategory)".lowercased()
        if combined.contains("1st") || combined.contains("gen 1") || combined.contains("touch") {
            return (.apple, .appleTouchSurface)
        }
        if combined.contains("siri") || combined.contains("apple") || combined.contains("remote") {
            return (.apple, .appleClickpad)
        }
        return (.generic, nil)
    }
}

/// 将 Consumer Control / Generic Desktop / Keyboard HID Usage 映射为统一 RemoteButton。
enum RemoteHIDUsageTable {
    static let consumerPage: UInt32 = 0x0C
    static let genericDesktopPage: UInt32 = 0x01
    static let keyboardPage: UInt32 = 0x07

    static func button(usagePage: UInt32, usage: UInt32, preset: RemoteLayoutPreset?) -> RemoteButton? {
        switch usagePage {
        case consumerPage:
            switch usage {
            case 0x0042: return .up
            case 0x0043: return .down
            case 0x0044: return .left
            case 0x0045: return .right
            case 0x0041, 0x0080: return .ok
            case 0x0040: return preset == .appleTouchSurface ? .back : .menu
            case 0x0224: return .back
            case 0x0223, 0x0060: return .home
            case 0x00CD, 0x00B0, 0x00B1: return .playPause
            case 0x00E9: return .volumeUp
            case 0x00EA: return .volumeDown
            case 0x00E2: return .mute
            case 0x0030, 0x0032: return .power
            case 0x0004, 0x00CF, 0x0221: return .siriOrVoice
            case 0x0077, 0x019E: return .youtube
            case 0x0078, 0x022A: return .netflix
            case 0x01BB, 0x0087, 0x0094: return .inputSource
            default: return nil
            }

        case genericDesktopPage:
            switch usage {
            case 0x0086: return .back
            case 0x0090: return .up
            case 0x0091: return .down
            case 0x0093: return .left
            case 0x0092: return .right
            case 0x0081, 0x0082: return .power
            default: return nil
            }

        case keyboardPage:
            guard usage <= UInt32(UInt16.max) else { return nil }
            return RemoteButton.usageMap[UInt16(usage)]

        default:
            return nil
        }
    }
}

/// 追踪单个标准 HID 遥控器（Apple / Chrome / Generic）的 1-bit 按键与 Selector Array 状态。
struct RemoteHIDValueTracker {
    private var bitButtons: Set<RemoteButton> = []
    private var arraySlotButtons: [UInt32: RemoteButton] = [:]

    var activeButtons: Set<RemoteButton> {
        bitButtons.union(arraySlotButtons.values)
    }

    mutating func handleValue(
        cookie: UInt32,
        usagePage: UInt32,
        usage: UInt32,
        logicalMax: Int,
        intValue: Int,
        isRelative: Bool = false,
        preset: RemoteLayoutPreset?
    ) -> Set<RemoteButton> {
        if isRelative { return activeButtons }
        if usagePage == RemoteHIDUsageTable.genericDesktopPage && (0x30...0x38).contains(usage) {
            return activeButtons
        }

        if logicalMax > 1 {
            if intValue > 0,
               let button = RemoteHIDUsageTable.button(
                   usagePage: usagePage,
                   usage: UInt32(intValue),
                   preset: preset
               ) {
                arraySlotButtons[cookie] = button
            } else {
                arraySlotButtons.removeValue(forKey: cookie)
            }
        } else {
            guard let button = RemoteHIDUsageTable.button(
                usagePage: usagePage,
                usage: usage,
                preset: preset
            ) else {
                return activeButtons
            }
            if intValue != 0 {
                bitButtons.insert(button)
            } else {
                bitButtons.remove(button)
            }
        }
        return activeButtons
    }

    mutating func reset() -> Set<RemoteButton> {
        let previous = activeButtons
        bitButtons.removeAll()
        arraySlotButtons.removeAll()
        return previous
    }
}
