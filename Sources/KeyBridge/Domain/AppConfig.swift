import Foundation

struct VoiceSettings: Codable, Equatable {
    var outputDeviceUID: String = ""
    var outputVolumePercent: Double = 100
    var triggerKey: VoiceTriggerKey = .defaultKey
    var triggerStyle: VoiceTriggerStyle = .hold
    var voiceTool: VoiceToolMode = .auto
    var macMicEnabled: Bool = false
    var macMicInputDeviceUID: String = ""
    /// 本机键盘语音键监测是否启用（支持 Fn/Cmd/Opt/Ctrl/Shift 及任意组合键）。
    var keyboardVoiceMonitorEnabled: Bool = true
    /// 自动托管虚拟声卡为系统默认输入前记忆的物理麦克风 UID（退出或停用时自动恢复，对齐 SayAll）。
    var rememberedPhysicalInputUID: String = ""

    init(
        outputDeviceUID: String = "",
        outputVolumePercent: Double = 100,
        triggerKey: VoiceTriggerKey = .defaultKey,
        triggerStyle: VoiceTriggerStyle = .hold,
        voiceTool: VoiceToolMode = .auto,
        macMicEnabled: Bool = false,
        macMicInputDeviceUID: String = "",
        keyboardVoiceMonitorEnabled: Bool = true,
        rememberedPhysicalInputUID: String = ""
    ) {
        self.outputDeviceUID = outputDeviceUID
        self.outputVolumePercent = outputVolumePercent
        self.triggerKey = triggerKey
        self.triggerStyle = triggerStyle
        self.voiceTool = voiceTool
        self.macMicEnabled = macMicEnabled
        self.macMicInputDeviceUID = macMicInputDeviceUID
        self.keyboardVoiceMonitorEnabled = keyboardVoiceMonitorEnabled
        self.rememberedPhysicalInputUID = rememberedPhysicalInputUID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        outputDeviceUID = try container.decodeIfPresent(String.self, forKey: .outputDeviceUID) ?? ""
        outputVolumePercent = try container.decodeIfPresent(Double.self, forKey: .outputVolumePercent) ?? 100
        triggerKey = try container.decodeIfPresent(VoiceTriggerKey.self, forKey: .triggerKey) ?? .defaultKey
        triggerStyle = try container.decodeIfPresent(VoiceTriggerStyle.self, forKey: .triggerStyle) ?? .hold
        voiceTool = try container.decodeIfPresent(VoiceToolMode.self, forKey: .voiceTool) ?? .auto
        macMicEnabled = try container.decodeIfPresent(Bool.self, forKey: .macMicEnabled) ?? false
        macMicInputDeviceUID = try container.decodeIfPresent(String.self, forKey: .macMicInputDeviceUID) ?? ""
        keyboardVoiceMonitorEnabled = try container.decodeIfPresent(Bool.self, forKey: .keyboardVoiceMonitorEnabled) ?? true
        rememberedPhysicalInputUID = try container.decodeIfPresent(String.self, forKey: .rememberedPhysicalInputUID) ?? ""
    }

    var isRecommendedRemoteDefault: Bool {
        triggerKey == .defaultKey &&
            triggerStyle == .hold &&
            voiceTool == .auto &&
            !macMicEnabled
    }

    mutating func resetRemoteVoiceDefaults() {
        triggerKey = .defaultKey
        triggerStyle = .hold
        voiceTool = .auto
        macMicEnabled = false
        keyboardVoiceMonitorEnabled = true
    }
}

struct GamepadSettings: Codable, Equatable {
    var enabled: Bool = true
    var leftStickMouseEnabled: Bool = false
    var rightStickScrollEnabled: Bool = true
    var mouseSensitivity: Double = 14
    var scrollSensitivity: Double = 5
    var stickDeadzone: Double = 0.22
}

struct SwitcherSettings: Codable, Equatable {
    static let defaultGlobalSwitchButtons: [RemoteLayoutPreset: RemoteButton] = [
        .xiaomiStandard: .tv,
        .chromeGoogleTV: .inputSource,
    ]

    var autoSwitchByFrontmostApp: Bool = true
    var showHUDOnManualSwitch: Bool = true
    var showHUDOnAutoSwitch: Bool = true
    var hudDismissSeconds: Double = 1.4
    /// 按遥控器布局独立记忆的全局切方案键（未设置时按各自方案默认配置）。
    var globalRemoteSwitchButtonsByLayout: [RemoteLayoutPreset: RemoteButton] = Self.defaultGlobalSwitchButtons
    /// 全局方案切换专用手柄按钮（在所有方案中生效）。
    var globalGamepadSwitchControl: GamepadControl? = .buttonOptions

    var globalRemoteSwitchButton: RemoteButton? {
        get { globalRemoteSwitchButtonsByLayout[.xiaomiStandard] }
        set { setGlobalSwitchButton(newValue, for: .xiaomiStandard) }
    }

    func globalSwitchButton(for layout: RemoteLayoutPreset) -> RemoteButton? {
        globalRemoteSwitchButtonsByLayout[layout]
    }

    mutating func setGlobalSwitchButton(_ button: RemoteButton?, for layout: RemoteLayoutPreset) {
        if let button {
            globalRemoteSwitchButtonsByLayout[layout] = button
        } else {
            globalRemoteSwitchButtonsByLayout.removeValue(forKey: layout)
        }
    }

    enum CodingKeys: String, CodingKey {
        case autoSwitchByFrontmostApp
        case showHUDOnManualSwitch
        case showHUDOnAutoSwitch
        case hudDismissSeconds
        case globalRemoteSwitchButtonsByLayout
        case globalRemoteSwitchButton
        case globalGamepadSwitchControl
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        autoSwitchByFrontmostApp = try container.decodeIfPresent(Bool.self, forKey: .autoSwitchByFrontmostApp) ?? true
        showHUDOnManualSwitch = try container.decodeIfPresent(Bool.self, forKey: .showHUDOnManualSwitch) ?? true
        showHUDOnAutoSwitch = try container.decodeIfPresent(Bool.self, forKey: .showHUDOnAutoSwitch) ?? true
        hudDismissSeconds = try container.decodeIfPresent(Double.self, forKey: .hudDismissSeconds) ?? 1.4
        if container.contains(.globalGamepadSwitchControl) {
            globalGamepadSwitchControl = try container.decode(GamepadControl?.self, forKey: .globalGamepadSwitchControl)
        } else {
            globalGamepadSwitchControl = .buttonOptions
        }

        if let byLayout = try container.decodeIfPresent([RemoteLayoutPreset: RemoteButton].self, forKey: .globalRemoteSwitchButtonsByLayout) {
            globalRemoteSwitchButtonsByLayout = byLayout
        } else {
            globalRemoteSwitchButtonsByLayout = Self.defaultGlobalSwitchButtons
            if container.contains(.globalRemoteSwitchButton) {
                let legacy = try container.decode(RemoteButton?.self, forKey: .globalRemoteSwitchButton)
                setGlobalSwitchButton(legacy, for: .xiaomiStandard)
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(autoSwitchByFrontmostApp, forKey: .autoSwitchByFrontmostApp)
        try container.encode(showHUDOnManualSwitch, forKey: .showHUDOnManualSwitch)
        try container.encode(showHUDOnAutoSwitch, forKey: .showHUDOnAutoSwitch)
        try container.encode(hudDismissSeconds, forKey: .hudDismissSeconds)
        try container.encode(globalRemoteSwitchButtonsByLayout, forKey: .globalRemoteSwitchButtonsByLayout)
        try container.encode(globalGamepadSwitchControl, forKey: .globalGamepadSwitchControl)
    }
}

struct GestureTimingSettings: Codable, Equatable {
    var doubleClickWindowMs: Int = 260
    var longPressThresholdMs: Int = 480
    var repeatInitialDelayMs: Int = 340
    var repeatIntervalMs: Int = 95
}

struct UpdateSettings: Codable, Equatable {
    var autoCheckOnLaunch: Bool = true
}

struct AppConfig: Codable, Equatable {
    var schemaVersion: Int = 4
    var remoteMappingEnabled: Bool = true
    var rememberedRemotePeripheralUUID: String?
    var remote: RemoteDeviceSettings = RemoteDeviceSettings()
    var activeManualProfileID: UUID
    var profiles: [MappingProfile]
    var voice: VoiceSettings = VoiceSettings()
    var gamepad: GamepadSettings = GamepadSettings()
    var switcher: SwitcherSettings = SwitcherSettings()
    var gestureTiming: GestureTimingSettings = GestureTimingSettings()
    var showDockIcon: Bool = false
    var appearanceMode: AppearanceMode = .system
    var language: AppLanguage = .system
    var update: UpdateSettings = UpdateSettings()

    init(
        schemaVersion: Int = 4,
        remoteMappingEnabled: Bool = true,
        rememberedRemotePeripheralUUID: String? = nil,
        remote: RemoteDeviceSettings = RemoteDeviceSettings(),
        activeManualProfileID: UUID,
        profiles: [MappingProfile],
        voice: VoiceSettings = VoiceSettings(),
        gamepad: GamepadSettings = GamepadSettings(),
        switcher: SwitcherSettings = SwitcherSettings(),
        gestureTiming: GestureTimingSettings = GestureTimingSettings(),
        showDockIcon: Bool = false,
        appearanceMode: AppearanceMode = .system,
        language: AppLanguage = .system,
        update: UpdateSettings = UpdateSettings()
    ) {
        self.schemaVersion = schemaVersion
        self.remoteMappingEnabled = remoteMappingEnabled
        self.rememberedRemotePeripheralUUID = rememberedRemotePeripheralUUID
        self.remote = remote
        self.activeManualProfileID = activeManualProfileID
        self.profiles = profiles
        self.voice = voice
        self.gamepad = gamepad
        self.switcher = switcher
        self.gestureTiming = gestureTiming
        self.showDockIcon = showDockIcon
        self.appearanceMode = appearanceMode
        self.language = language
        self.update = update
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = Self.makeDefault()
        let rawVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 2
        self.schemaVersion = max(4, rawVersion)
        self.remoteMappingEnabled = try container.decodeIfPresent(Bool.self, forKey: .remoteMappingEnabled) ?? true
        self.rememberedRemotePeripheralUUID = try container.decodeIfPresent(String.self, forKey: .rememberedRemotePeripheralUUID)
        self.remote = try container.decodeIfPresent(RemoteDeviceSettings.self, forKey: .remote) ?? RemoteDeviceSettings()
        var decodedProfiles = try container.decodeIfPresent([MappingProfile].self, forKey: .profiles) ?? fallback.profiles
        if rawVersion < 4 {
            Self.seedMissingNewRemoteDefaults(in: &decodedProfiles)
        }
        self.profiles = decodedProfiles
        self.activeManualProfileID = try container.decodeIfPresent(UUID.self, forKey: .activeManualProfileID)
            ?? decodedProfiles.first?.id
            ?? fallback.activeManualProfileID
        self.voice = try container.decodeIfPresent(VoiceSettings.self, forKey: .voice) ?? VoiceSettings()
        self.gamepad = try container.decodeIfPresent(GamepadSettings.self, forKey: .gamepad) ?? GamepadSettings()
        self.switcher = try container.decodeIfPresent(SwitcherSettings.self, forKey: .switcher) ?? SwitcherSettings()
        self.gestureTiming = try container.decodeIfPresent(GestureTimingSettings.self, forKey: .gestureTiming) ?? GestureTimingSettings()
        self.showDockIcon = try container.decodeIfPresent(Bool.self, forKey: .showDockIcon) ?? false
        self.appearanceMode = try container.decodeIfPresent(AppearanceMode.self, forKey: .appearanceMode) ?? .system
        self.language = try container.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .system
        self.update = try container.decodeIfPresent(UpdateSettings.self, forKey: .update) ?? UpdateSettings()
    }

    private static func seedMissingNewRemoteDefaults(in profiles: inout [MappingProfile]) {
        let additions: [RemoteButton: ButtonGestureBinding] = [
            .playPause: ButtonGestureBinding(singleClick: .preset(.playPause)),
            .mute: ButtonGestureBinding(singleClick: .preset(.volumeMute)),
            .siriOrVoice: ButtonGestureBinding(singleClick: .triggerVoice),
            .swipeUp: ButtonGestureBinding(singleClick: .preset(.arrowUp)),
            .swipeDown: ButtonGestureBinding(singleClick: .preset(.arrowDown)),
            .swipeLeft: ButtonGestureBinding(singleClick: .preset(.arrowLeft)),
            .swipeRight: ButtonGestureBinding(singleClick: .preset(.arrowRight)),
        ]
        for index in profiles.indices where profiles[index].isDefault {
            for (button, binding) in additions where profiles[index].remoteBindings[button] == nil {
                profiles[index].remoteBindings[button] = binding
            }
        }
    }

    static func makeDefault() -> AppConfig {
        let generalID = UUID()
        let mediaID = UUID()

        let generalProfile = MappingProfile(
            id: generalID,
            name: L10n.tr("通用默认", "Default"),
            iconName: "desktopcomputer",
            isDefault: true,
            boundApps: [],
            remoteBindings: [
                .up: ButtonGestureBinding(singleClick: .preset(.arrowUp)),
                .down: ButtonGestureBinding(singleClick: .preset(.arrowDown)),
                .left: ButtonGestureBinding(singleClick: .preset(.arrowLeft)),
                .right: ButtonGestureBinding(singleClick: .preset(.arrowRight)),
                .ok: ButtonGestureBinding(singleClick: .preset(.returnKey)),
                .back: ButtonGestureBinding(singleClick: .preset(.deleteBackward)),
                .home: ButtonGestureBinding(singleClick: .preset(.showDesktop)),
                .menu: ButtonGestureBinding(singleClick: .preset(.appSwitcher)),
                .tv: ButtonGestureBinding(singleClick: .switchProfile),
                .power: ButtonGestureBinding(singleClick: .preset(.escape)),
                .volumeUp: ButtonGestureBinding(singleClick: .preset(.volumeUp)),
                .volumeDown: ButtonGestureBinding(singleClick: .preset(.volumeDown)),
                .playPause: ButtonGestureBinding(singleClick: .preset(.playPause)),
                .mute: ButtonGestureBinding(singleClick: .preset(.volumeMute)),
                .siriOrVoice: ButtonGestureBinding(singleClick: .triggerVoice),
                .swipeUp: ButtonGestureBinding(singleClick: .preset(.arrowUp)),
                .swipeDown: ButtonGestureBinding(singleClick: .preset(.arrowDown)),
                .swipeLeft: ButtonGestureBinding(singleClick: .preset(.arrowLeft)),
                .swipeRight: ButtonGestureBinding(singleClick: .preset(.arrowRight)),
            ],
            gamepadBindings: [
                .dpadUp: ButtonGestureBinding(singleClick: .preset(.arrowUp)),
                .dpadDown: ButtonGestureBinding(singleClick: .preset(.arrowDown)),
                .dpadLeft: ButtonGestureBinding(singleClick: .preset(.arrowLeft)),
                .dpadRight: ButtonGestureBinding(singleClick: .preset(.arrowRight)),
                .buttonA: ButtonGestureBinding(singleClick: .preset(.returnKey)),
                .buttonB: ButtonGestureBinding(singleClick: .preset(.escape)),
                .buttonX: ButtonGestureBinding(singleClick: .preset(.deleteBackward)),
                .buttonY: ButtonGestureBinding(singleClick: .preset(.space)),
                .leftShoulder: ButtonGestureBinding(singleClick: .preset(.previousTab)),
                .rightShoulder: ButtonGestureBinding(singleClick: .preset(.nextTab)),
                .leftTrigger: ButtonGestureBinding(singleClick: .preset(.volumeDown)),
                .rightTrigger: ButtonGestureBinding(singleClick: .preset(.volumeUp)),
                .buttonMenu: ButtonGestureBinding(singleClick: .preset(.playPause)),
                .buttonOptions: ButtonGestureBinding(singleClick: .switchProfile),
                .touchpadButton: ButtonGestureBinding(singleClick: .triggerVoice),
            ]
        )

        let mediaProfile = MappingProfile(
            id: mediaID,
            name: L10n.tr("影音浏览", "Media & Web"),
            iconName: "play.rectangle",
            isDefault: false,
            boundApps: [],
            remoteBindings: [
                .up: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .down: ButtonGestureBinding(singleClick: .preset(.scrollDown)),
                .left: ButtonGestureBinding(singleClick: .preset(.previousTrack)),
                .right: ButtonGestureBinding(singleClick: .preset(.nextTrack)),
                .ok: ButtonGestureBinding(singleClick: .preset(.playPause)),
                .back: ButtonGestureBinding(singleClick: .preset(.escape)),
                .swipeUp: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .swipeDown: ButtonGestureBinding(singleClick: .preset(.scrollDown)),
                .swipeLeft: ButtonGestureBinding(singleClick: .preset(.previousTrack)),
                .swipeRight: ButtonGestureBinding(singleClick: .preset(.nextTrack)),
            ],
            gamepadBindings: [
                .buttonA: ButtonGestureBinding(singleClick: .preset(.playPause)),
                .buttonB: ButtonGestureBinding(singleClick: .preset(.escape)),
                .leftShoulder: ButtonGestureBinding(singleClick: .preset(.previousTrack)),
                .rightShoulder: ButtonGestureBinding(singleClick: .preset(.nextTrack)),
            ]
        )

        return AppConfig(
            activeManualProfileID: generalID,
            profiles: [generalProfile, mediaProfile]
        )
    }
}
