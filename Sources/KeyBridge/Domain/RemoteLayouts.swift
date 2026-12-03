import Foundation

/// 遥控器品牌分类（用于设备识别展示与品牌图标选择）。
enum RemoteBrand: String, Codable, CaseIterable, Equatable, Hashable {
    case xiaomi
    case apple
    case chrome
    case generic

    var displayName: String {
        switch self {
        case .xiaomi: return L10n.tr("小米遥控器", "Xiaomi")
        case .apple: return "Apple"
        case .chrome: return "Chrome"
        case .generic: return L10n.tr("通用遥控器", "Generic")
        }
    }

    var systemImage: String {
        switch self {
        case .apple: return "appletvremote.gen4"
        case .xiaomi, .chrome, .generic: return "av.remote"
        }
    }
}

/// 遥控器布局识别模式：自动识别优先，识别不到或用户需要时可手动指定布局方案。
enum RemoteLayoutSelectionMode: String, CaseIterable, Codable, Identifiable, Hashable {
    case auto
    case manual

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return L10n.tr("自动识别", "Auto Detect")
        case .manual: return L10n.tr("手动选择布局", "Manual Layout")
        }
    }
}

/// 首页按键分组结构：不同遥控器布局拥有不同的分组与按键列表。
struct RemoteButtonGroup: Equatable, Identifiable {
    let id: String
    let title: String
    let buttons: [RemoteButton]
}

/// Apple Siri Remote 触控表面滑动手势模式（通过 GameController 相对触控位移识别）。
enum AppleTouchpadMode: String, CaseIterable, Codable, Identifiable, Hashable {
    case directionalSwipe = "directional_swipe"
    case smoothScroll = "smooth_scroll"
    case mouseCursor = "mouse_cursor"
    case off = "off"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .directionalSwipe: return L10n.tr("四向轻扫", "4-Way Swipe")
        case .smoothScroll: return L10n.tr("平滑滚动", "Smooth Scroll")
        case .mouseCursor: return L10n.tr("移动光标", "Mouse Pointer")
        case .off: return L10n.tr("关闭", "Off")
        }
    }
}

/// 预设遥控器按键布局方案（直接决定首页展示和绑定的实体按键集合）。
enum RemoteLayoutPreset: String, CaseIterable, Codable, CodingKeyRepresentable, Identifiable, Hashable {
    case xiaomiStandard = "xiaomi_standard"
    case appleClickpad = "apple_clickpad"
    case appleTouchSurface = "apple_touch_surface"
    case chromeGoogleTV = "chrome_google_tv"

    var id: String { rawValue }

    var brand: RemoteBrand {
        switch self {
        case .xiaomiStandard: return .xiaomi
        case .appleClickpad, .appleTouchSurface: return .apple
        case .chromeGoogleTV: return .chrome
        }
    }

    var displayName: String {
        switch self {
        case .xiaomiStandard:
            return L10n.tr("小米蓝牙语音遥控器", "Xiaomi Voice Remote")
        case .appleClickpad:
            return L10n.tr("Apple Siri Remote（方向环款）", "Apple Siri Remote (Clickpad)")
        case .appleTouchSurface:
            return L10n.tr("Apple Siri Remote（触控面无方向键款）", "Apple Siri Remote (Touch Surface)")
        case .chromeGoogleTV:
            return L10n.tr("Chrome / Chromecast 语音遥控器", "Chrome / Chromecast Remote")
        }
    }

    var shortName: String {
        switch self {
        case .xiaomiStandard: return L10n.tr("小米遥控器", "Xiaomi Remote")
        case .appleClickpad: return L10n.tr("Apple 遥控器 (方向环)", "Apple Remote (Ring)")
        case .appleTouchSurface: return L10n.tr("Apple 遥控器 (无方向键)", "Apple Remote (Touch)")
        case .chromeGoogleTV: return L10n.tr("Chrome 遥控器", "Chrome Remote")
        }
    }

    var layoutSummary: String {
        switch self {
        case .xiaomiStandard:
            return L10n.tr("含方向键 · 12 键 + BLE 语音", "D-Pad · 12 keys + BLE Voice")
        case .appleClickpad:
            return L10n.tr("第 2/3 代 · 含上下左右方向环 · 13 键", "2nd/3rd Gen · With D-Pad Ring · 13 keys")
        case .appleTouchSurface:
            return L10n.tr("第 1 代 · 无上下左右实体键 · 7 键", "1st Gen · No D-Pad Buttons · 7 keys")
        case .chromeGoogleTV:
            return L10n.tr("含方向键、语音与专属键 · 15 键", "D-Pad, Assistant & App Keys · 15 keys")
        }
    }

    var systemImage: String {
        switch self {
        case .appleTouchSurface: return "appletvremote.gen1"
        case .appleClickpad: return "appletvremote.gen4"
        case .xiaomiStandard, .chromeGoogleTV: return "av.remote"
        }
    }

    var hasDirectionalPad: Bool {
        switch self {
        case .appleTouchSurface: return false
        case .xiaomiStandard, .appleClickpad, .chromeGoogleTV: return true
        }
    }

    var groups: [RemoteButtonGroup] {
        groups(appleTouchpadMode: .directionalSwipe)
    }

    func groups(appleTouchpadMode: AppleTouchpadMode) -> [RemoteButtonGroup] {
        let swipeGroup = RemoteButtonGroup(
            id: "apple_touch_swipe",
            title: L10n.tr("触控面滑动手势", "Touchpad Swipes"),
            buttons: [.swipeUp, .swipeDown, .swipeLeft, .swipeRight]
        )

        switch self {
        case .xiaomiStandard:
            return [
                RemoteButtonGroup(
                    id: "xiaomi_nav",
                    title: L10n.tr("方向与核心操作", "Navigation & Primary"),
                    buttons: [.up, .down, .left, .right, .ok, .back]
                ),
                RemoteButtonGroup(
                    id: "xiaomi_sys",
                    title: L10n.tr("主页、系统与音量", "Home, System & Volume"),
                    buttons: [.home, .menu, .tv, .power, .volumeUp, .volumeDown]
                ),
            ]
        case .appleClickpad:
            var base = [
                RemoteButtonGroup(
                    id: "apple_ring_nav",
                    title: L10n.tr("方向环与核心操作", "Clickpad Ring & Primary"),
                    buttons: [.up, .down, .left, .right, .ok, .back]
                ),
                RemoteButtonGroup(
                    id: "apple_ring_sys",
                    title: L10n.tr("主页、媒体、Siri 与音量", "Home, Media, Siri & Volume"),
                    buttons: [.home, .playPause, .siriOrVoice, .power, .mute, .volumeUp, .volumeDown]
                ),
            ]
            if appleTouchpadMode == .directionalSwipe { base.append(swipeGroup) }
            return base
        case .appleTouchSurface:
            var base = [
                RemoteButtonGroup(
                    id: "apple_touch_nav",
                    title: L10n.tr("触控面与导航（无方向键）", "Touch Surface & Navigation"),
                    buttons: [.ok, .back, .home]
                ),
                RemoteButtonGroup(
                    id: "apple_touch_media",
                    title: L10n.tr("媒体、Siri 与音量", "Media, Siri & Volume"),
                    buttons: [.playPause, .siriOrVoice, .volumeUp, .volumeDown]
                ),
            ]
            if appleTouchpadMode == .directionalSwipe { base.append(swipeGroup) }
            return base
        case .chromeGoogleTV:
            return [
                RemoteButtonGroup(
                    id: "chrome_nav",
                    title: L10n.tr("方向与核心操作", "Navigation & Primary"),
                    buttons: [.up, .down, .left, .right, .ok, .back]
                ),
                RemoteButtonGroup(
                    id: "chrome_apps",
                    title: L10n.tr("主页、语音与专属快捷", "Home, Voice & Shortcuts"),
                    buttons: [.home, .siriOrVoice, .youtube, .netflix, .inputSource]
                ),
                RemoteButtonGroup(
                    id: "chrome_audio",
                    title: L10n.tr("电源与音量控制", "Power & Volume"),
                    buttons: [.power, .mute, .volumeUp, .volumeDown]
                ),
            ]
        }
    }

    var supportedButtons: [RemoteButton] {
        groups.flatMap(\.buttons)
    }

    func supportedButtons(appleTouchpadMode: AppleTouchpadMode) -> [RemoteButton] {
        groups(appleTouchpadMode: appleTouchpadMode).flatMap(\.buttons)
    }

    var physicalButtons: [RemoteButton] {
        supportedButtons(appleTouchpadMode: .off).filter { !$0.isTouchSwipe }
    }

    func supports(_ button: RemoteButton, appleTouchpadMode: AppleTouchpadMode = .directionalSwipe) -> Bool {
        supportedButtons(appleTouchpadMode: appleTouchpadMode).contains(button)
    }
}

/// 持久化遥控器识别模式、手动回退布局方案与 Apple 触控面手势设置。
struct RemoteDeviceSettings: Codable, Equatable {
    var selectionMode: RemoteLayoutSelectionMode = .auto
    var manualLayout: RemoteLayoutPreset = .xiaomiStandard
    var appleTouchpadMode: AppleTouchpadMode = .directionalSwipe
    var touchpadScrollSensitivity: Double = 5

    init(
        selectionMode: RemoteLayoutSelectionMode = .auto,
        manualLayout: RemoteLayoutPreset = .xiaomiStandard,
        appleTouchpadMode: AppleTouchpadMode = .directionalSwipe,
        touchpadScrollSensitivity: Double = 5
    ) {
        self.selectionMode = selectionMode
        self.manualLayout = manualLayout
        self.appleTouchpadMode = appleTouchpadMode
        self.touchpadScrollSensitivity = touchpadScrollSensitivity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        selectionMode = try container.decodeIfPresent(RemoteLayoutSelectionMode.self, forKey: .selectionMode) ?? .auto
        manualLayout = try container.decodeIfPresent(RemoteLayoutPreset.self, forKey: .manualLayout) ?? .xiaomiStandard
        appleTouchpadMode = try container.decodeIfPresent(AppleTouchpadMode.self, forKey: .appleTouchpadMode) ?? .directionalSwipe
        touchpadScrollSensitivity = try container.decodeIfPresent(Double.self, forKey: .touchpadScrollSensitivity) ?? 5
    }
}

enum RemoteTransportKind: String, Codable, Equatable {
    case hid
    case bleVoice
    case microGamepad

    var displayName: String {
        switch self {
        case .hid: return "HID"
        case .bleVoice: return "BLE Voice"
        case .microGamepad: return "GameController"
        }
    }
}

/// 运行时在线遥控器设备描述。
struct ConnectedRemoteInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let brand: RemoteBrand
    let matchedPreset: RemoteLayoutPreset?
    let transport: RemoteTransportKind
    var batteryPercent: Int?
    var isExclusive: Bool
}

/// 首页可展示与编辑的设备表面（遥控器按布局区分，手柄仅作为可选设备在连接后展示）。
enum ActiveDeviceSurface: Hashable, Identifiable {
    case remote(RemoteLayoutPreset)
    case gamepad

    var id: String {
        switch self {
        case .remote(let preset): return "remote_\(preset.rawValue)"
        case .gamepad: return "gamepad"
        }
    }

    var kind: ControllerKind {
        switch self {
        case .remote: return .remote
        case .gamepad: return .gamepad
        }
    }

    var remotePreset: RemoteLayoutPreset? {
        if case .remote(let preset) = self { return preset }
        return nil
    }

    func title(gamepadStyle: GamepadStyle) -> String {
        switch self {
        case .remote(let preset): return preset.shortName
        case .gamepad: return L10n.tr("手柄 (\(gamepadStyle.displayName))", "Gamepad (\(gamepadStyle.displayName))")
        }
    }

    var systemImage: String {
        switch self {
        case .remote(let preset): return preset.systemImage
        case .gamepad: return "gamecontroller"
        }
    }
}

enum RemoteRecognitionStatus: Equatable {
    case autoRecognized([ConnectedRemoteInfo])
    case autoUnidentified(deviceNames: [String], fallback: RemoteLayoutPreset)
    case autoSearching(fallback: RemoteLayoutPreset)
    case manual(RemoteLayoutPreset)
}

/// 纯逻辑：根据在线设备与用户设置决定生效的遥控器布局与首页可选设备表面。
enum DeviceSurfaceResolver {
    static func resolveRemoteLayouts(
        settings: RemoteDeviceSettings,
        connectedRemotes: [ConnectedRemoteInfo]
    ) -> (layouts: [RemoteLayoutPreset], status: RemoteRecognitionStatus) {
        if settings.selectionMode == .manual {
            return ([settings.manualLayout], .manual(settings.manualLayout))
        }

        var recognizedLayouts: [RemoteLayoutPreset] = []
        var recognizedDevices: [ConnectedRemoteInfo] = []
        for remote in connectedRemotes {
            guard let preset = remote.matchedPreset else { continue }
            recognizedDevices.append(remote)
            if !recognizedLayouts.contains(preset) {
                recognizedLayouts.append(preset)
            }
        }

        if !recognizedLayouts.isEmpty {
            return (recognizedLayouts, .autoRecognized(recognizedDevices))
        }

        if !connectedRemotes.isEmpty {
            return (
                [settings.manualLayout],
                .autoUnidentified(
                    deviceNames: connectedRemotes.map(\.name),
                    fallback: settings.manualLayout
                )
            )
        }

        return ([settings.manualLayout], .autoSearching(fallback: settings.manualLayout))
    }

    static func availableSurfaces(
        config: AppConfig,
        connectedRemotes: [ConnectedRemoteInfo],
        connectedGamepads: [GamepadDeviceInfo]
    ) -> [ActiveDeviceSurface] {
        var surfaces: [ActiveDeviceSurface] = []
        let hasActiveGamepad = config.gamepad.enabled && !connectedGamepads.isEmpty

        if config.remoteMappingEnabled || !hasActiveGamepad {
            let resolution = resolveRemoteLayouts(
                settings: config.remote,
                connectedRemotes: connectedRemotes
            )
            surfaces.append(contentsOf: resolution.layouts.map(ActiveDeviceSurface.remote))
        }

        if hasActiveGamepad {
            surfaces.append(.gamepad)
        }
        return surfaces
    }
}
