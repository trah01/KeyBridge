import Foundation

struct VoiceSettings: Codable, Equatable {
    var outputDeviceUID: String = ""
    var outputVolumePercent: Double = 100
    var triggerKey: VoiceTriggerKey = .defaultKey
    var triggerStyle: VoiceTriggerStyle = .hold
    var macMicEnabled: Bool = false
    var macMicInputDeviceUID: String = ""
    /// 本机键盘语音键监测是否启用（支持 Fn/Cmd/Opt/Ctrl/Shift 及任意组合键）。
    var keyboardVoiceMonitorEnabled: Bool = true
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
    var autoSwitchByFrontmostApp: Bool = true
    var showHUDOnManualSwitch: Bool = true
    var showHUDOnAutoSwitch: Bool = true
    var hudDismissSeconds: Double = 1.4
    /// 全局方案切换专用遥控器按钮（在所有方案中生效，设为 nil 则按方案各自绑定）。
    var globalRemoteSwitchButton: RemoteButton? = .tv
    /// 全局方案切换专用手柄按钮（在所有方案中生效）。
    var globalGamepadSwitchControl: GamepadControl? = .buttonOptions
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
    var schemaVersion: Int = 2
    var remoteMappingEnabled: Bool = true
    var rememberedRemotePeripheralUUID: String?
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
        schemaVersion: Int = 2,
        remoteMappingEnabled: Bool = true,
        rememberedRemotePeripheralUUID: String? = nil,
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
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 2
        self.remoteMappingEnabled = try container.decodeIfPresent(Bool.self, forKey: .remoteMappingEnabled) ?? true
        self.rememberedRemotePeripheralUUID = try container.decodeIfPresent(String.self, forKey: .rememberedRemotePeripheralUUID)
        let decodedProfiles = try container.decodeIfPresent([MappingProfile].self, forKey: .profiles) ?? fallback.profiles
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
