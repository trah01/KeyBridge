import AppKit
import Combine
import Foundation

/// 全局应用状态协调层：聚合配置持久化、遥控器 BLE/HID、手柄、语音链路、前台应用监测、外观多语言与更新检测。
@MainActor
final class AppCoordinator: ObservableObject {
    @Published var config: AppConfig
    @Published var activeProfileID: UUID
    @Published var activeProfileSource: ProfileSwitchSource = .manual
    @Published var frontmostApp: FrontmostAppInfo?

    @Published var remoteBLEState: RemoteConnectionState = .stopped
    @Published var remoteBatteryPercent: Int?
    @Published var remoteHIDStatus: String = L10n.tr("未启动", "Stopped")
    @Published var remoteHIDReady: Bool = false
    @Published var activeRemoteButtons: Set<RemoteButton> = []

    @Published var connectedGamepads: [GamepadDeviceInfo] = []
    @Published var activeGamepadControls: Set<GamepadControl> = []

    @Published var outputDevices: [AudioDeviceInfo] = []
    @Published var physicalInputDevices: [AudioDeviceInfo] = []
    @Published var audioOutputStatus: String = L10n.tr("未配置", "Unconfigured")
    @Published var audioOutputReady: Bool = false
    @Published var liveAudioLevel: Float = 0
    @Published var voiceActiveSource: VoiceActiveSource = .idle
    @Published var voiceKeyMonitorRunning: Bool = false
    @Published var isPlayingTestTone: Bool = false

    @Published var permissions: PermissionSnapshot = .initial

    let settingsStore: SettingsStore
    let hudController = HUDWindowController()
    let updater = UpdateManager()

    private let bleBridge = XiaomiBLEBridge()
    private let hidMapper = HIDKeyMapper()
    private let hidMonitor = XiaomiHIDMonitor()
    private let gamepadMonitor = GamepadMonitor()
    private let stickEngine = AnalogStickEngine()
    private let frontmostMonitor = FrontmostAppMonitor()
    private let actionExecutor = ActionExecutor()
    private let voiceCoordinator = VoiceCoordinator()

    private var permissionTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var updaterCancellable: AnyCancellable?

    init(settingsStore: SettingsStore = SettingsStore()) {
        self.settingsStore = settingsStore
        var loaded = settingsStore.load()
        L10n.setLanguage(loaded.language)
        if loaded.voice.outputDeviceUID.isEmpty,
           let preferred = AudioDeviceCatalog.preferredVirtualOutputDevice() {
            loaded.voice.outputDeviceUID = preferred.uid
            settingsStore.save(loaded)
        }
        self.config = loaded
        self.activeProfileID = loaded.activeManualProfileID

        self.updaterCancellable = updater.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        wireCallbacks()
    }

    var activeProfile: MappingProfile {
        ProfileResolver.profile(id: activeProfileID, in: config)
            ?? ProfileResolver.defaultProfile(in: config)
            ?? config.profiles[0]
    }

    var preferredGamepadStyle: GamepadStyle {
        connectedGamepads.first?.style ?? .xbox
    }

    func start() {
        L10n.setLanguage(config.language)
        hudController.applyAppearance(config.appearanceMode)
        refreshAudioDevices()
        refreshPermissions()

        voiceCoordinator.applySettings(config.voice)
        stickEngine.updateSettings(config.gamepad)
        gamepadMonitor.updateSettings(config.gamepad)

        bleBridge.start(
            rememberedIdentifier: config.rememberedRemotePeripheralUUID.flatMap(UUID.init(uuidString:))
        )
        applyRemoteHIDPipeline()
        gamepadMonitor.start()
        frontmostMonitor.start()
        if let front = frontmostMonitor.currentApp {
            frontmostApp = front
            handleFrontmostAppChanged(front, showToast: false)
        }

        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemWake()
            }
        }

        if config.update.autoCheckOnLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                guard let self, self.config.update.autoCheckOnLaunch else { return }
                self.updater.checkForUpdates(manual: false)
            }
        }
    }

    func shutdown() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        hudController.dismiss()
        actionExecutor.cancelAll()
        frontmostMonitor.stop()
        gamepadMonitor.stop()
        stickEngine.stop()
        hidMonitor.stop()
        hidMapper.restore()
        bleBridge.stop()
        voiceCoordinator.shutdown()
    }

    // MARK: - 配置更新与持久化

    func mutateConfig(_ transform: (inout AppConfig) -> Void) {
        let oldConfig = config
        transform(&config)
        settingsStore.save(config)

        if oldConfig.language != config.language {
            L10n.setLanguage(config.language)
            applyRemoteHIDPipeline()
            voiceCoordinator.applySettings(config.voice)
            objectWillChange.send()
        }
        if oldConfig.appearanceMode != config.appearanceMode {
            hudController.applyAppearance(config.appearanceMode)
        }
        if oldConfig.voice != config.voice {
            voiceCoordinator.applySettings(config.voice)
        }
        if oldConfig.remoteMappingEnabled != config.remoteMappingEnabled ||
            oldConfig.voice.triggerKey != config.voice.triggerKey ||
            oldConfig.voice.triggerStyle != config.voice.triggerStyle {
            applyRemoteHIDPipeline()
        }
        if oldConfig.gamepad != config.gamepad {
            gamepadMonitor.updateSettings(config.gamepad)
            stickEngine.updateSettings(config.gamepad)
        }
        if oldConfig.switcher.autoSwitchByFrontmostApp != config.switcher.autoSwitchByFrontmostApp,
           let front = frontmostApp {
            handleFrontmostAppChanged(front, showToast: false)
        }
    }

    // MARK: - 方案管理与切换

    func selectProfileManually(_ profileID: UUID, showHUD: Bool) {
        guard config.profiles.contains(where: { $0.id == profileID }) else { return }
        activeProfileID = profileID
        activeProfileSource = .manual
        mutateConfig { $0.activeManualProfileID = profileID }

        if showHUD && config.switcher.showHUDOnManualSwitch {
            hudController.show(
                ProfileHUDPresentation(
                    profiles: config.profiles,
                    selectedProfileID: profileID,
                    source: .manual,
                    isCompactToast: false
                ),
                duration: config.switcher.hudDismissSeconds
            )
        }
    }

    func cycleNextProfile() {
        guard let nextID = ProfileResolver.nextProfileID(after: activeProfileID, in: config.profiles) else { return }
        selectProfileManually(nextID, showHUD: true)
    }

    func cyclePreviousProfile() {
        guard let prevID = ProfileResolver.previousProfileID(before: activeProfileID, in: config.profiles) else { return }
        selectProfileManually(prevID, showHUD: true)
    }

    func addProfile(name: String, iconName: String, boundApps: [AppBinding]) -> MappingProfile {
        let fallbackName = L10n.tr("新建方案", "New Profile")
        let created = MappingProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : name,
            iconName: iconName,
            isDefault: false,
            boundApps: boundApps
        )
        mutateConfig { $0.profiles.append(created) }
        return created
    }

    func updateProfile(_ updated: MappingProfile) {
        mutateConfig { cfg in
            guard let idx = cfg.profiles.firstIndex(where: { $0.id == updated.id }) else { return }
            cfg.profiles[idx] = updated
        }
    }

    func deleteProfile(id: UUID) {
        mutateConfig { cfg in
            guard cfg.profiles.count > 1,
                  let idx = cfg.profiles.firstIndex(where: { $0.id == id }),
                  !cfg.profiles[idx].isDefault
            else { return }
            cfg.profiles.remove(at: idx)
            if cfg.activeManualProfileID == id {
                cfg.activeManualProfileID = ProfileResolver.defaultProfile(in: cfg)?.id ?? cfg.profiles[0].id
            }
        }
        if activeProfileID == id {
            activeProfileID = config.activeManualProfileID
            activeProfileSource = .manual
        }
    }

    // MARK: - 设备与语音操作

    func reconnectRemote() {
        bleBridge.reconnectNow()
        applyRemoteHIDPipeline()
    }

    func refreshAudioDevices() {
        outputDevices = AudioDeviceCatalog.outputDevices()
        physicalInputDevices = AudioDeviceCatalog.physicalInputDevices()
        if config.voice.outputDeviceUID.isEmpty,
           let preferred = AudioDeviceCatalog.preferredVirtualOutputDevice() {
            mutateConfig { $0.voice.outputDeviceUID = preferred.uid }
        }
    }

    func refreshPermissions() {
        PermissionMonitor.shared.fetch { [weak self] snapshot in
            guard let self else { return }
            let changed = self.permissions != snapshot
            self.permissions = snapshot
            if changed {
                self.applyRemoteHIDPipeline()
                self.voiceCoordinator.refreshVoiceKeyMonitor()
            }
        }
    }

    func playVoiceTestTone() {
        guard !isPlayingTestTone else { return }
        isPlayingTestTone = true
        voiceCoordinator.playTestTone { [weak self] _ in
            self?.isPlayingTestTone = false
        }
    }

    // MARK: - 内部联动

    private func wireCallbacks() {
        bleBridge.delegate = self

        hidMonitor.onStatusChanged = { [weak self] text, ready in
            self?.remoteHIDStatus = text
            self?.remoteHIDReady = ready
        }
        hidMonitor.onActiveButtonsChanged = { [weak self] buttons in
            self?.activeRemoteButtons = buttons
        }
        hidMonitor.onVoiceKeyPressed = { [weak self] in
            guard let self, !self.bleBridge.state.isReady else { return }
            self.hudController.showVoiceDisconnected()
        }
        hidMonitor.onButtonEvent = { [weak self] button, phase in
            self?.actionExecutor.handle(control: .remote(button), phase: phase)
        }

        gamepadMonitor.onDevicesChanged = { [weak self] devices in
            self?.connectedGamepads = devices
        }
        gamepadMonitor.onActiveControlsChanged = { [weak self] controls in
            self?.activeGamepadControls = controls
        }
        gamepadMonitor.onControlEvent = { [weak self] control, phase in
            self?.actionExecutor.handle(control: .gamepad(control), phase: phase)
        }
        gamepadMonitor.onLeftStickMoved = { [weak self] x, y in
            self?.stickEngine.updateLeftStick(x: x, y: y)
        }
        gamepadMonitor.onRightStickMoved = { [weak self] x, y in
            self?.stickEngine.updateRightStick(x: x, y: y)
        }

        frontmostMonitor.onFrontmostAppChanged = { [weak self] info in
            self?.frontmostApp = info
            self?.handleFrontmostAppChanged(info, showToast: true)
        }

        hudController.onSelectProfile = { [weak self] id in
            self?.selectProfileManually(id, showHUD: false)
        }

        voiceCoordinator.onOutputStatusChanged = { [weak self] text, ready in
            self?.audioOutputStatus = text
            self?.audioOutputReady = ready
        }
        voiceCoordinator.onAudioLevelChanged = { [weak self] level in
            self?.liveAudioLevel = level
        }
        voiceCoordinator.onActiveSourceChanged = { [weak self] source in
            self?.voiceActiveSource = source
        }
        voiceCoordinator.onVoiceKeyMonitorStateChanged = { [weak self] running in
            self?.voiceKeyMonitorRunning = running
        }

        actionExecutor.resolveBinding = { [weak self] control in
            guard let self else { return ButtonGestureBinding() }
            switch control {
            case .remote(let btn):
                return ProfileResolver.resolveRemoteBinding(button: btn, activeProfileID: self.activeProfileID, in: self.config).binding
            case .gamepad(let pad):
                return ProfileResolver.resolveGamepadBinding(control: pad, activeProfileID: self.activeProfileID, in: self.config).binding
            }
        }
        actionExecutor.timingProvider = { [weak self] in
            self?.config.gestureTiming ?? GestureTimingSettings()
        }
        actionExecutor.onSwitchProfile = { [weak self] in self?.cycleNextProfile() }
        actionExecutor.onActivateProfile = { [weak self] id in self?.selectProfileManually(id, showHUD: true) }
        actionExecutor.onVoiceHoldChanged = { [weak self] _, pressed in self?.voiceCoordinator.gamepadVoiceHoldChanged(pressed: pressed) }
        actionExecutor.onVoiceToggle = { [weak self] in self?.voiceCoordinator.gamepadVoiceToggle() }
        actionExecutor.onHUDNavigationIntercept = { [weak self] control, phase in
            guard let self, self.hudController.isInteractiveSwitcherVisible else { return false }
            guard phase == .press else { return true }
            switch control {
            case .remote(.right), .remote(.down), .gamepad(.dpadRight), .gamepad(.dpadDown):
                self.cycleNextProfile()
                return true
            case .remote(.left), .remote(.up), .gamepad(.dpadLeft), .gamepad(.dpadUp):
                self.cyclePreviousProfile()
                return true
            case .remote(.ok), .remote(.back), .gamepad(.buttonA), .gamepad(.buttonB):
                self.hudController.dismiss()
                return true
            default:
                return false
            }
        }
    }

    private func applyRemoteHIDPipeline() {
        let neutralizeVoice = voiceCoordinator.shouldNeutralizeRemoteVoiceF5
        let neutralizeOrdinary = config.remoteMappingEnabled && permissions.inputMonitoring && permissions.accessibility
        _ = hidMapper.apply(neutralizeVoiceKey: neutralizeVoice, neutralizeOrdinaryKeys: neutralizeOrdinary)
        if config.remoteMappingEnabled {
            if permissions.inputMonitoring && permissions.accessibility {
                hidMonitor.start()
            } else {
                hidMonitor.stop()
                remoteHIDReady = false
                remoteHIDStatus = !permissions.inputMonitoring
                    ? L10n.tr("需要「输入监控」权限", "Input Monitoring required")
                    : L10n.tr("需要「辅助功能」权限", "Accessibility required")
            }
        } else {
            hidMonitor.stop()
            remoteHIDReady = false
            remoteHIDStatus = L10n.tr("按键映射已关闭", "Mapping disabled")
        }
    }

    private func handleFrontmostAppChanged(_ info: FrontmostAppInfo, showToast: Bool) {
        if info.bundleIdentifier == Bundle.main.bundleIdentifier { return }
        guard let decision = ProfileResolver.resolveForFrontmostApp(
            bundleIdentifier: info.bundleIdentifier,
            appName: info.displayName,
            config: config,
            currentActiveProfileID: activeProfileID
        ) else { return }

        activeProfileID = decision.profileID
        activeProfileSource = decision.source
        if showToast && config.switcher.showHUDOnAutoSwitch {
            hudController.show(
                ProfileHUDPresentation(
                    profiles: config.profiles,
                    selectedProfileID: decision.profileID,
                    source: decision.source,
                    isCompactToast: true
                ),
                duration: 1.15
            )
        }
    }

    private func handleSystemWake() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.applyRemoteHIDPipeline()
            self?.bleBridge.reconnectNow()
        }
    }
}

extension AppCoordinator: XiaomiBLEBridgeDelegate {
    nonisolated func bleBridge(_ bridge: XiaomiBLEBridge, didUpdateState state: RemoteConnectionState) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.remoteBLEState = state
            if case .ready(_, let id) = state {
                if self.config.rememberedRemotePeripheralUUID != id.uuidString {
                    self.mutateConfig { $0.rememberedRemotePeripheralUUID = id.uuidString }
                }
                self.applyRemoteHIDPipeline()
            }
        }
    }
    nonisolated func bleBridge(_ bridge: XiaomiBLEBridge, didUpdateBattery level: Int?) {
        Task { @MainActor [weak self] in self?.remoteBatteryPercent = level }
    }
    nonisolated func bleBridgeDidStartVoice(_ bridge: XiaomiBLEBridge) {
        Task { @MainActor [weak self] in self?.voiceCoordinator.remoteVoiceDidStart() }
    }
    nonisolated func bleBridgeDidStopVoice(_ bridge: XiaomiBLEBridge) {
        Task { @MainActor [weak self] in self?.voiceCoordinator.remoteVoiceDidStop() }
    }
    nonisolated func bleBridge(_ bridge: XiaomiBLEBridge, didDecodePCM samples: [Int16]) {
        Task { @MainActor [weak self] in self?.voiceCoordinator.remoteVoiceDidReceivePCM(samples) }
    }
}
