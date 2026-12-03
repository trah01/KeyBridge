import Foundation

enum VoiceActiveSource: Equatable {
    case idle
    case remote
    case gamepad
    case keyboardMacMic

    var statusText: String {
        switch self {
        case .idle: return L10n.tr("待机", "Idle")
        case .remote: return L10n.tr("遥控器收音中", "Remote Mic Active")
        case .gamepad: return L10n.tr("手柄语音收音中", "Gamepad Mic Active")
        case .keyboardMacMic: return L10n.tr("本机麦克风收音中", "Mac Mic Active")
        }
    }
}

/// 统一协调三路语音输入，负责虚拟声卡健康自检与缓冲冲刷、系统默认输入自动托管、输入法切换及物理键盘防串扰。
@MainActor
final class VoiceCoordinator {
    typealias TriggerInjector = (VoiceTriggerKey, Bool) -> Bool
    typealias EnvironmentProvider = () -> VoiceEnvironmentSnapshot
    typealias MacMicStarter = (@escaping ([Int16]) -> Void, @escaping (Bool, String?) -> Void) -> Bool
    typealias MacMicStopper = (((() -> Void)?) -> Void)

    var onOutputStatusChanged: (String, Bool) -> Void = { _, _ in }
    var onAudioLevelChanged: (Float) -> Void = { _ in }
    var onActiveSourceChanged: (VoiceActiveSource) -> Void = { _ in }
    var onVoiceKeyMonitorStateChanged: (Bool) -> Void = { _ in }
    var onRememberedPhysicalInputChanged: (String) -> Void = { _ in }
    var onAudioHardwareRouteChanged: (Set<String>) -> Void = { _ in }

    let audioOutput: VoiceAudioOutputControlling
    let defaultInputSync: DefaultInputSyncManager?
    let macMicCapture = MacMicCapture()
    let voiceKeyMonitor = VoiceKeyMonitor()
    let inputSourceManager: VoiceInputSourceManager
    let triggerInjector: TriggerInjector
    let environmentProvider: EnvironmentProvider
    var customMacMicStarter: MacMicStarter?
    var customMacMicStopper: MacMicStopper?
    var tapController: VoiceTapController?

    var settings = VoiceSettings()
    var environmentSnapshot = VoiceEnvironmentSnapshot(
        enabledInputSourceIDs: [],
        runningBundleIDs: [],
        appleFnUsageType: 0
    )
    var activeSource: VoiceActiveSource = .idle {
        didSet {
            if oldValue != activeSource { onActiveSourceChanged(activeSource) }
        }
    }
    var softwareKeyHeld = false
    var keyboardToggleRecording = false
    var remoteHardwareVoiceHeld = false
    var lastRemoteVoiceEdgeUptime: TimeInterval = -100

    var pendingStartupSamples: [Int16] = []
    let maxPendingStartupSamples = 48_000
    var awaitingRemoteOutputReady = false
    var deferredRemoteStopReason: ATVVStopReason?
    var sessionPCMBatches = 0
    var sessionPCMSamples = 0
    var sessionPeakSample: Int = 0

    var currentActiveSource: VoiceActiveSource { activeSource }
    var effectivePolicy: VoiceEffectivePolicy {
        VoiceEffectivePolicy.resolve(settings: settings, environment: environmentSnapshot)
    }
    var effectiveTriggerStyle: VoiceTriggerStyle { effectivePolicy.effectiveStyle }

    /// 小米遥控器硬件 F5/0x0C 是否应被中和为 0（只要不是纯 Fn+Hold 模式，都必须中和为 0 改由软件注入）。
    var shouldNeutralizeRemoteVoiceF5: Bool {
        !(settings.triggerKey.usesHardwareFnMapping && effectiveTriggerStyle == .hold)
    }

    init(
        audioOutput: VoiceAudioOutputControlling = VirtualAudioOutput(),
        defaultInputSync: DefaultInputSyncManager? = DefaultInputSyncManager(),
        triggerInjector: @escaping TriggerInjector = { KeyInjector.setVoiceTrigger($0, isPressed: $1) },
        environmentProvider: @escaping EnvironmentProvider = { VoiceEnvironmentSnapshot.capture() },
        inputSourceBackend: VoiceInputSourceBackend = CarbonVoiceInputSourceBackend(),
        macMicStarter: MacMicStarter? = nil,
        macMicStopper: MacMicStopper? = nil
    ) {
        self.audioOutput = audioOutput
        self.defaultInputSync = defaultInputSync
        self.triggerInjector = triggerInjector
        self.environmentProvider = environmentProvider
        self.inputSourceManager = VoiceInputSourceManager(backend: inputSourceBackend)
        self.customMacMicStarter = macMicStarter
        self.customMacMicStopper = macMicStopper
        self.environmentSnapshot = environmentProvider()

        inputSourceManager.preferredIMEProvider = { [weak self] in
            guard let self, self.effectivePolicy.canSwitchKeyboardLayout else { return nil }
            return self.effectivePolicy.preferredIME
        }
        inputSourceManager.isHardwareFnAutoSwitchEnabled = { [weak self] in
            guard let self else { return false }
            return !self.shouldNeutralizeRemoteVoiceF5 && self.effectivePolicy.canSwitchKeyboardLayout
        }

        audioOutput.onStatusChanged = { [weak self] text, ready in
            guard let self else { return }
            if ready {
                self.syncDefaultInputIfNeeded()
                self.flushPendingStartupSamplesIfNeeded()
            }
            self.onOutputStatusChanged(text, ready)
        }
        audioOutput.onAudioLevel = { [weak self] level in
            self?.onAudioLevelChanged(level)
        }
        audioOutput.onHardwareRouteChanged = { [weak self] names in
            guard let self else { return }
            if names.contains("default_input") {
                var remembered = self.settings.rememberedPhysicalInputUID
                self.defaultInputSync?.observeExternalDefaultInputChange(
                    selectedVirtualUID: self.settings.outputDeviceUID,
                    rememberedPhysicalUID: &remembered
                )
                self.updateRememberedPhysicalUIDIfNeeded(remembered)
            }
            self.onAudioHardwareRouteChanged(names)
        }
        voiceKeyMonitor.onEdge = { [weak self] pressed in
            Task { @MainActor [weak self] in
                self?.handlePhysicalKeyboardVoiceEdge(pressed: pressed)
            }
        }
        rebuildTapController()
    }

    @discardableResult
    func refreshEnvironment() -> Bool {
        let previousNeutralize = shouldNeutralizeRemoteVoiceF5
        environmentSnapshot = environmentProvider()
        return previousNeutralize != shouldNeutralizeRemoteVoiceF5
    }

    func applySettings(_ newSettings: VoiceSettings, startGlobalFnMonitor: Bool = false) {
        let prevNeutralize = shouldNeutralizeRemoteVoiceF5
        let prevStyle = effectiveTriggerStyle
        let prevOutputUID = settings.outputDeviceUID
        let outputChanged = prevOutputUID != newSettings.outputDeviceUID
        let monitorKeyChanged = settings.triggerKey != newSettings.triggerKey ||
            settings.macMicEnabled != newSettings.macMicEnabled ||
            settings.keyboardVoiceMonitorEnabled != newSettings.keyboardVoiceMonitorEnabled

        environmentSnapshot = environmentProvider()
        settings = newSettings
        if prevStyle != effectiveTriggerStyle || prevNeutralize != shouldNeutralizeRemoteVoiceF5 {
            releaseSoftwareTriggerIfNeeded()
            tapController?.shutdown()
        }

        if outputChanged && newSettings.outputDeviceUID.isEmpty && !prevOutputUID.isEmpty {
            defaultInputSync?.restorePhysicalInputIfNeeded(
                virtualUID: prevOutputUID,
                rememberedPhysicalUID: newSettings.rememberedPhysicalInputUID
            )
            audioOutput.stop()
        } else {
            audioOutput.setOutputVolumePercent(newSettings.outputVolumePercent)
            if outputChanged || (!newSettings.outputDeviceUID.isEmpty && !audioOutput.isConfigured(for: newSettings.outputDeviceUID)) {
                audioOutput.configure(deviceUID: newSettings.outputDeviceUID, completion: nil)
            }
            syncDefaultInputIfNeeded()
        }

        if monitorKeyChanged { refreshVoiceKeyMonitor() }
        if startGlobalFnMonitor { inputSourceManager.startMonitoringFnEdges() }
    }

    func refreshVoiceKeyMonitor() {
        if settings.macMicEnabled && settings.keyboardVoiceMonitorEnabled {
            let started = voiceKeyMonitor.start(triggerKey: settings.triggerKey)
            onVoiceKeyMonitorStateChanged(started)
        } else {
            voiceKeyMonitor.stop()
            onVoiceKeyMonitorStateChanged(false)
        }
    }

    func playTestTone(completion: @escaping (Bool) -> Void) {
        syncDefaultInputIfNeeded()
        audioOutput.playTestTone(completion: completion)
    }

    func noteRemoteHardwareVoiceKeyEdge(pressed: Bool) {
        remoteHardwareVoiceHeld = pressed
        lastRemoteVoiceEdgeUptime = ProcessInfo.processInfo.systemUptime
        if pressed {
            environmentSnapshot = environmentProvider()
            if effectivePolicy.canSwitchKeyboardLayout {
                inputSourceManager.tracker.beginSession(owner: "remoteEdge", preferredIME: effectivePolicy.preferredIME)
            }
            if activeSource == .keyboardMacMic { preemptKeyboardMacMicForRemote() }
        } else {
            inputSourceManager.tracker.endSession(owner: "remoteEdge")
        }
    }

    func shutdown() {
        voiceKeyMonitor.stop()
        inputSourceManager.stop()
        stopMacMic(nil)
        tapController?.shutdown()
        releaseSoftwareTriggerIfNeeded()
        awaitingRemoteOutputReady = false
        deferredRemoteStopReason = nil
        pendingStartupSamples.removeAll(keepingCapacity: false)
        defaultInputSync?.restorePhysicalInputIfNeeded(
            virtualUID: settings.outputDeviceUID,
            rememberedPhysicalUID: settings.rememberedPhysicalInputUID
        )
        audioOutput.stop()
        activeSource = .idle
    }

    func syncDefaultInputIfNeeded() {
        guard !settings.outputDeviceUID.isEmpty else { return }
        var remembered = settings.rememberedPhysicalInputUID
        defaultInputSync?.syncForVirtualOutput(
            virtualUID: settings.outputDeviceUID,
            rememberedPhysicalUID: &remembered
        )
        updateRememberedPhysicalUIDIfNeeded(remembered)
    }

    func updateRememberedPhysicalUIDIfNeeded(_ newUID: String) {
        guard !newUID.isEmpty, settings.rememberedPhysicalInputUID != newUID else { return }
        settings.rememberedPhysicalInputUID = newUID
        onRememberedPhysicalInputChanged(newUID)
    }

    func flushPendingStartupSamplesIfNeeded() {
        guard !pendingStartupSamples.isEmpty else { return }
        if audioOutput.enqueue(samples: pendingStartupSamples) {
            pendingStartupSamples.removeAll(keepingCapacity: false)
        }
    }

    func appendStartupBuffer(_ samples: [Int16]) {
        pendingStartupSamples.append(contentsOf: samples)
        if pendingStartupSamples.count > maxPendingStartupSamples {
            pendingStartupSamples.removeFirst(pendingStartupSamples.count - maxPendingStartupSamples)
        }
    }

    func enqueueOrBufferPCM(_ samples: [Int16]) {
        if !audioOutput.enqueue(samples: samples) {
            appendStartupBuffer(samples)
        }
    }

    func releaseSoftwareTriggerIfNeeded() {
        guard softwareKeyHeld else { return }
        softwareKeyHeld = false
        _ = triggerInjector(settings.triggerKey, false)
    }

    func rebuildTapController() {
        tapController = VoiceTapController(
            setTriggerPressed: { [weak self] pressed in
                guard let self else { return false }
                return self.triggerInjector(self.settings.triggerKey, pressed)
            },
            enqueueAudio: { [weak self] samples in self?.enqueueOrBufferPCM(samples) },
            drainAudio: { [weak self] done in self?.audioOutput.drain(timeout: 0.75, completion: done) }
        )
    }
}
