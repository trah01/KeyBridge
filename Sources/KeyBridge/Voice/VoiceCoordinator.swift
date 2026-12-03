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

/// 统一协调三路语音输入：
/// 1. 遥控器 ATVV 语音流 -> 虚拟声卡 + 触发键（Fn 硬件映射或 Ctrl/Shift/Cmd/Opt/组合键软件注入）
/// 2. 手柄自定义语音键 -> 本机麦克风 -> 虚拟声卡 + 软件触发键
/// 3. 本机键盘语音键监测（完整支持 Fn/Cmd/Opt/Ctrl/Shift 及组合键）-> 本机麦克风 -> 虚拟声卡
@MainActor
final class VoiceCoordinator {
    var onOutputStatusChanged: (String, Bool) -> Void = { _, _ in }
    var onAudioLevelChanged: (Float) -> Void = { _ in }
    var onActiveSourceChanged: (VoiceActiveSource) -> Void = { _ in }
    var onVoiceKeyMonitorStateChanged: (Bool) -> Void = { _ in }

    let audioOutput = VirtualAudioOutput()
    private let macMicCapture = MacMicCapture()
    private let voiceKeyMonitor = VoiceKeyMonitor()
    private var tapController: VoiceTapController?

    private var settings = VoiceSettings()
    private var activeSource: VoiceActiveSource = .idle {
        didSet {
            if oldValue != activeSource {
                onActiveSourceChanged(activeSource)
            }
        }
    }
    private var softwareKeyHeld = false
    private var keyboardToggleRecording = false

    init() {
        audioOutput.onStatusChanged = { [weak self] text, ready in
            self?.onOutputStatusChanged(text, ready)
        }
        audioOutput.onAudioLevel = { [weak self] level in
            self?.onAudioLevelChanged(level)
        }
        voiceKeyMonitor.onEdge = { [weak self] pressed in
            Task { @MainActor [weak self] in
                self?.handlePhysicalKeyboardVoiceEdge(pressed: pressed)
            }
        }
        rebuildTapController()
    }

    /// 小米遥控器硬件 F5 是否应被中和（只要不是纯 Fn+Hold 模式，都必须中和为 0 改由软件发射目标快捷键）。
    var shouldNeutralizeRemoteVoiceF5: Bool {
        !(settings.triggerKey.usesHardwareFnMapping && settings.triggerStyle == .hold)
    }

    func applySettings(_ newSettings: VoiceSettings) {
        let outputChanged = settings.outputDeviceUID != newSettings.outputDeviceUID
        let monitorKeyChanged = settings.triggerKey != newSettings.triggerKey ||
            settings.macMicEnabled != newSettings.macMicEnabled ||
            settings.keyboardVoiceMonitorEnabled != newSettings.keyboardVoiceMonitorEnabled

        if settings.triggerStyle != newSettings.triggerStyle || settings.triggerKey != newSettings.triggerKey {
            releaseSoftwareTriggerIfNeeded()
            tapController?.shutdown()
        }

        settings = newSettings
        audioOutput.setOutputVolumePercent(newSettings.outputVolumePercent)

        if outputChanged || !newSettings.outputDeviceUID.isEmpty {
            audioOutput.configure(deviceUID: newSettings.outputDeviceUID)
        }
        if monitorKeyChanged {
            refreshVoiceKeyMonitor()
        }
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
        audioOutput.playTestTone(completion: completion)
    }

    // MARK: - 路径 1：小米遥控器 BLE ATVV 语音

    func remoteVoiceDidStart() {
        guard activeSource == .idle else { return }
        activeSource = .remote

        if settings.triggerStyle == .tapToggle {
            tapController?.begin()
        } else if shouldNeutralizeRemoteVoiceF5 {
            softwareKeyHeld = KeyInjector.setVoiceTrigger(settings.triggerKey, isPressed: true)
        }
    }

    func remoteVoiceDidReceivePCM(_ samples: [Int16]) {
        guard activeSource == .remote else { return }
        if settings.triggerStyle == .tapToggle {
            tapController?.receive(samples)
        } else {
            _ = audioOutput.enqueue(samples: samples)
        }
    }

    func remoteVoiceDidStop() {
        guard activeSource == .remote else { return }
        if settings.triggerStyle == .tapToggle {
            tapController?.end()
            activeSource = .idle
            return
        }
        audioOutput.drain(timeout: 0.7) { [weak self] in
            guard let self else { return }
            self.releaseSoftwareTriggerIfNeeded()
            if self.activeSource == .remote {
                self.activeSource = .idle
            }
        }
    }

    // MARK: - 路径 2：手柄语音按键（使用本机麦克风 + 触发配置快捷键）

    func gamepadVoiceHoldChanged(pressed: Bool) {
        if pressed {
            beginGamepadVoice()
        } else {
            endGamepadVoice()
        }
    }

    func gamepadVoiceToggle() {
        if activeSource == .gamepad {
            endGamepadVoice()
        } else {
            beginGamepadVoice()
        }
    }

    private func beginGamepadVoice() {
        guard activeSource == .idle else { return }
        guard let mic = resolvePhysicalMic() else {
            AppLogger.shared.write("VOICE_GAMEPAD start_failed reason=no_physical_mic")
            return
        }
        activeSource = .gamepad
        if settings.triggerStyle == .tapToggle {
            tapController?.begin()
        } else {
            softwareKeyHeld = KeyInjector.setVoiceTrigger(settings.triggerKey, isPressed: true)
        }

        macMicCapture.start(inputDevice: mic, onSamples: { [weak self] samples in
            guard let self, self.activeSource == .gamepad else { return }
            if self.settings.triggerStyle == .tapToggle {
                self.tapController?.receive(samples)
            } else {
                _ = self.audioOutput.enqueue(samples: samples)
            }
        }, completion: { [weak self] ok, reason in
            guard let self, !ok else { return }
            AppLogger.shared.write("VOICE_GAMEPAD mic_failed reason=\(reason ?? "unknown")")
            self.endGamepadVoice()
        })
    }

    private func endGamepadVoice() {
        guard activeSource == .gamepad else { return }
        macMicCapture.stop { [weak self] in
            guard let self else { return }
            if self.settings.triggerStyle == .tapToggle {
                self.tapController?.end()
                self.activeSource = .idle
            } else {
                self.audioOutput.drain(timeout: 0.65) { [weak self] in
                    guard let self else { return }
                    self.releaseSoftwareTriggerIfNeeded()
                    if self.activeSource == .gamepad {
                        self.activeSource = .idle
                    }
                }
            }
        }
    }

    // MARK: - 路径 3：物理键盘语音键监测（支持 Fn/Cmd/Opt/Ctrl/Shift 及任意组合键）

    private func handlePhysicalKeyboardVoiceEdge(pressed: Bool) {
        guard settings.macMicEnabled else { return }

        if settings.triggerStyle == .tapToggle {
            guard pressed else { return }
            keyboardToggleRecording.toggle()
            if keyboardToggleRecording {
                startKeyboardMacMic()
            } else {
                stopKeyboardMacMic()
            }
        } else {
            if pressed {
                startKeyboardMacMic()
            } else {
                stopKeyboardMacMic()
            }
        }
    }

    private func startKeyboardMacMic() {
        guard activeSource == .idle, let mic = resolvePhysicalMic() else { return }
        activeSource = .keyboardMacMic
        macMicCapture.start(inputDevice: mic, onSamples: { [weak self] samples in
            guard let self, self.activeSource == .keyboardMacMic else { return }
            _ = self.audioOutput.enqueue(samples: samples)
        }, completion: { [weak self] ok, _ in
            if !ok {
                self?.keyboardToggleRecording = false
                if self?.activeSource == .keyboardMacMic {
                    self?.activeSource = .idle
                }
            }
        })
    }

    private func stopKeyboardMacMic() {
        guard activeSource == .keyboardMacMic else { return }
        macMicCapture.stop { [weak self] in
            guard let self else { return }
            self.audioOutput.drain(timeout: 0.6) { [weak self] in
                if self?.activeSource == .keyboardMacMic {
                    self?.activeSource = .idle
                }
            }
        }
    }

    func shutdown() {
        voiceKeyMonitor.stop()
        macMicCapture.stop()
        tapController?.shutdown()
        releaseSoftwareTriggerIfNeeded()
        audioOutput.stop()
        activeSource = .idle
    }

    private func resolvePhysicalMic() -> AudioDeviceInfo? {
        let all = AudioDeviceCatalog.physicalInputDevices()
        if !settings.macMicInputDeviceUID.isEmpty,
           let matched = all.first(where: { $0.uid == settings.macMicInputDeviceUID }) {
            return matched
        }
        return AudioDeviceCatalog.defaultPhysicalInputDevice()
    }

    private func releaseSoftwareTriggerIfNeeded() {
        guard softwareKeyHeld else { return }
        softwareKeyHeld = false
        _ = KeyInjector.setVoiceTrigger(settings.triggerKey, isPressed: false)
    }

    private func rebuildTapController() {
        tapController = VoiceTapController(
            setTriggerPressed: { [weak self] pressed in
                guard let self else { return false }
                return KeyInjector.setVoiceTrigger(self.settings.triggerKey, isPressed: pressed)
            },
            enqueueAudio: { [weak self] samples in
                _ = self?.audioOutput.enqueue(samples: samples)
            },
            drainAudio: { [weak self] done in
                self?.audioOutput.drain(timeout: 0.75, completion: done)
            }
        )
    }
}
