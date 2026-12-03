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
    @Published var hidRemotes: [ConnectedRemoteInfo] = []
    @Published var microRemotes: [ConnectedRemoteInfo] = []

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
    @Published var voiceEnvironment: VoiceEnvironmentSnapshot = .capture()

    @Published var permissions: PermissionSnapshot = .initial
    @Published var isMouseModeActive: Bool = false
    @Published var keybindingsNotice: (message: String, isError: Bool)? = nil

    let settingsStore: SettingsStore
    let hudController = HUDWindowController()
    let updater = UpdateManager()
    let keyListen = KeyListenController()

    let bleBridge = XiaomiBLEBridge()
    let hidMapper = HIDKeyMapper()
    let hidMonitor = XiaomiHIDMonitor()
    private let gamepadMonitor = GamepadMonitor()
    private let stickEngine = AnalogStickEngine()
    private let frontmostMonitor = FrontmostAppMonitor()
    let actionExecutor = ActionExecutor()
    let voiceCoordinator = VoiceCoordinator()

    private var permissionTimer: Timer?
    private var wakeObservers: [NSObjectProtocol] = []
    var wakeRetryItems: [DispatchWorkItem] = []
    private var updaterCancellable: AnyCancellable?
    var lastEventRemoteLayout: RemoteLayoutPreset?
    var touchSwipeRecognizer = RemoteTouchSwipeRecognizer()

    init(settingsStore: SettingsStore = SettingsStore()) {
        self.settingsStore = settingsStore
        var loaded = settingsStore.load()
        L10n.setLanguage(loaded.language)
        if let preferred = AudioDeviceCatalog.preferredVirtualOutputDevice() {
            let currentSelected = AudioDeviceCatalog.outputDevices().first(where: { $0.uid == loaded.voice.outputDeviceUID })
            if loaded.voice.outputDeviceUID.isEmpty || (currentSelected != nil && currentSelected?.isVirtualLoopbackDevice == false) {
                loaded.voice.outputDeviceUID = preferred.uid
                settingsStore.save(loaded)
            }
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

        voiceCoordinator.applySettings(config.voice, startGlobalFnMonitor: true)
        voiceEnvironment = voiceCoordinator.environmentSnapshot
        stickEngine.updateSettings(config.gamepad)
        gamepadMonitor.updateSettings(config.gamepad)

        bleBridge.start(
            rememberedIdentifier: config.rememberedRemotePeripheralUUID.flatMap(UUID.init(uuidString:))
        )
        applyRemoteHIDPipeline()
        gamepadMonitor.start()
        frontmostMonitor.start()
        startKeybindingsWatcher()
        if let front = frontmostMonitor.currentApp {
            frontmostApp = front
            handleFrontmostAppChanged(front, showToast: false)
        }

        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissions()
            }
        }

        let workspaceNC = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            let token = workspaceNC.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleWakeRecovery()
                }
            }
            wakeObservers.append(token)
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
        wakeRetryItems.forEach { $0.cancel() }
        wakeRetryItems.removeAll()
        for token in wakeObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        wakeObservers.removeAll()
        setKeyListening(false)
        stopKeybindingsWatcher()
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
            voiceCoordinator.applySettings(config.voice, startGlobalFnMonitor: true)
            voiceEnvironment = voiceCoordinator.environmentSnapshot
            applyRemoteHIDPipeline()
            objectWillChange.send()
        }
        if oldConfig.appearanceMode != config.appearanceMode {
            hudController.applyAppearance(config.appearanceMode)
        }
        if oldConfig.voice != config.voice {
            voiceCoordinator.applySettings(config.voice, startGlobalFnMonitor: true)
            voiceEnvironment = voiceCoordinator.environmentSnapshot
        }
        if oldConfig.remote != config.remote {
            hidMonitor.setFallbackLayoutPreset(primaryRemoteLayout)
            if oldConfig.remote.appleTouchpadMode != config.remote.appleTouchpadMode {
                cancelActiveTouchSwipe()
            }
        }
        if oldConfig.remoteMappingEnabled != config.remoteMappingEnabled ||
            oldConfig.voice.triggerKey != config.voice.triggerKey ||
            oldConfig.voice.triggerStyle != config.voice.triggerStyle ||
            oldConfig.voice.voiceTool != config.voice.voiceTool {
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

    // MARK: - 按键监听

    func setKeyListening(_ enabled: Bool) {
        guard enabled != keyListen.isListening else { return }
        cancelActiveTouchSwipe()
        if enabled {
            keyListen.setListening(true)
            gamepadMonitor.setForceListenEnabled(true)
            actionExecutor.cancelAll()
            stickEngine.updateLeftStick(x: 0, y: 0)
            stickEngine.updateRightStick(x: 0, y: 0)
            hudController.dismiss()
        } else {
            gamepadMonitor.setForceListenEnabled(false)
            keyListen.setListening(false)
        }
        if !config.remoteMappingEnabled {
            applyRemoteHIDPipeline()
        }
    }

    func handleControlEvent(_ control: InputControl, phase: ButtonPressPhase) {
        if keyListen.isListening {
            if phase == .press {
                keyListen.recordControlPress(control)
            }
            return
        }
        actionExecutor.handle(control: control, phase: phase)
    }

    // MARK: - 设备与语音操作

    func reconnectRemote() {
        bleBridge.reconnectNow()
        applyRemoteHIDPipeline()
    }

    func refreshAudioDevices() {
        if let preferred = AudioDeviceCatalog.preferredVirtualOutputDevice() {
            let currentSelected = AudioDeviceCatalog.outputDevices().first(where: { $0.uid == config.voice.outputDeviceUID })
            if config.voice.outputDeviceUID.isEmpty || (currentSelected != nil && currentSelected?.isVirtualLoopbackDevice == false) {
                mutateConfig { $0.voice.outputDeviceUID = preferred.uid }
            }
        }
        outputDevices = AudioDeviceCatalog.virtualOutputDevices(includingSelectedUID: config.voice.outputDeviceUID)
        physicalInputDevices = AudioDeviceCatalog.physicalInputDevices()
    }

    func refreshPermissions() {
        let neutralizeChanged = voiceCoordinator.refreshEnvironment()
        if voiceEnvironment != voiceCoordinator.environmentSnapshot {
            voiceEnvironment = voiceCoordinator.environmentSnapshot
        }
        PermissionMonitor.shared.fetch { [weak self] snapshot in
            guard let self else { return }
            let changed = self.permissions != snapshot
            self.permissions = snapshot
            if changed || neutralizeChanged {
                self.applyRemoteHIDPipeline()
            }
            if changed {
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
        hidMonitor.onConnectedRemotesChanged = { [weak self] remotes in
            self?.hidRemotes = remotes
        }
        hidMonitor.onActiveButtonsChanged = { [weak self] hidButtons in
            guard let self else { return }
            let activeSwipes = self.activeRemoteButtons.filter(\.isTouchSwipe)
            self.activeRemoteButtons = hidButtons.union(activeSwipes)
        }
        hidMonitor.onVoiceKeyEdge = { [weak self] pressed in
            guard let self, !self.keyListen.isListening else { return }
            self.voiceCoordinator.noteRemoteHardwareVoiceKeyEdge(pressed: pressed)
            self.bleBridge.notePhysicalVoiceButtonEdge(pressed: pressed)
        }
        hidMonitor.onVoiceKeyPressed = { [weak self] in
            guard let self else { return }
            if self.keyListen.isListening {
                self.keyListen.recordVoiceKeyPress()
                return
            }
            guard !self.bleBridge.state.isReady else { return }
            self.bleBridge.ensureActiveOrReconnect()
            self.hudController.showVoiceDisconnected()
        }
        hidMonitor.onButtonEvent = { [weak self] button, phase, sourcePreset in
            guard let self else { return }
            if let sourcePreset {
                self.lastEventRemoteLayout = sourcePreset
            }
            if phase == .press && !button.isTouchSwipe {
                self.cancelActiveTouchSwipe()
            }
            self.handleControlEvent(.remote(button), phase: phase)
        }

        gamepadMonitor.onDevicesChanged = { [weak self] devices in
            self?.connectedGamepads = devices
        }
        gamepadMonitor.onMicroRemotesChanged = { [weak self] remotes in
            self?.microRemotes = remotes
        }
        gamepadMonitor.onMicroRemoteButtonEvent = { [weak self] button, phase in
            self?.handleMicroRemoteButtonEvent(button, phase: phase)
        }
        gamepadMonitor.onMicroRemoteTouchMoved = { [weak self] x, y, isClicking in
            self?.handleMicroRemoteTouchMoved(x: x, y: y, isClicking: isClicking)
        }
        gamepadMonitor.onActiveControlsChanged = { [weak self] controls in
            self?.activeGamepadControls = controls
        }
        gamepadMonitor.onControlEvent = { [weak self] control, phase in
            self?.handleControlEvent(.gamepad(control), phase: phase)
        }
        gamepadMonitor.onLeftStickMoved = { [weak self] x, y in
            guard let self, !self.keyListen.isListening else { return }
            self.stickEngine.updateLeftStick(x: x, y: y)
        }
        gamepadMonitor.onRightStickMoved = { [weak self] x, y in
            guard let self, !self.keyListen.isListening else { return }
            self.stickEngine.updateRightStick(x: x, y: y)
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
        voiceCoordinator.onRememberedPhysicalInputChanged = { [weak self] uid in
            guard let self, self.config.voice.rememberedPhysicalInputUID != uid else { return }
            self.config.voice.rememberedPhysicalInputUID = uid
            self.settingsStore.save(self.config)
        }
        voiceCoordinator.onAudioHardwareRouteChanged = { [weak self] _ in
            self?.refreshAudioDevices()
        }

        actionExecutor.resolveBinding = { [weak self] control in
            guard let self else { return ButtonGestureBinding() }
            switch control {
            case .remote(let btn):
                let layout = self.lastEventRemoteLayout ?? self.primaryRemoteLayout
                return ProfileResolver.resolveRemoteBinding(
                    button: btn,
                    layout: layout,
                    activeProfileID: self.activeProfileID,
                    in: self.config
                ).binding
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
        actionExecutor.onMouseModeChanged = { [weak self] enabled in self?.handleMouseModeChanged(enabled) }
        actionExecutor.onLeftDragStateChanged = { [weak self] held in self?.handleLeftDragStateChanged(held) }
        actionExecutor.onHUDNavigationIntercept = { [weak self] control, phase in
            guard let self, self.hudController.isInteractiveSwitcherVisible else { return false }
            guard phase == .press else { return true }
            switch control {
            case .remote(.right), .remote(.down), .remote(.swipeRight), .remote(.swipeDown),
                 .gamepad(.dpadRight), .gamepad(.dpadDown):
                self.cycleNextProfile()
                return true
            case .remote(.left), .remote(.up), .remote(.swipeLeft), .remote(.swipeUp),
                 .gamepad(.dpadLeft), .gamepad(.dpadUp):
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
}
