import Foundation

/// 三路语音会话生命周期（小米遥控器 BLE ATVV、手柄语音按键、Mac 物理键盘本机麦克风直通）。
extension VoiceCoordinator {
    // MARK: - 路径 1：小米遥控器 BLE ATVV 语音

    func remoteVoiceDidStart() {
        environmentSnapshot = environmentProvider()
        if activeSource == .keyboardMacMic { preemptKeyboardMacMicForRemote() }
        guard activeSource == .idle else { return }

        activeSource = .remote
        pendingStartupSamples.removeAll(keepingCapacity: true)
        deferredRemoteStopReason = nil
        sessionPCMBatches = 0; sessionPCMSamples = 0; sessionPeakSample = 0
        syncDefaultInputIfNeeded()
        ensureOutputReadyForRemoteSession()

        if effectivePolicy.canSwitchKeyboardLayout {
            inputSourceManager.tracker.beginSession(owner: "remote", preferredIME: effectivePolicy.preferredIME)
        }
        if effectiveTriggerStyle == .tapToggle {
            tapController?.begin()
        } else if shouldNeutralizeRemoteVoiceF5 {
            softwareKeyHeld = triggerInjector(settings.triggerKey, true)
        }
        AppLogger.shared.write(
            "VOICE_REMOTE start style=\(effectiveTriggerStyle.rawValue) key=\(settings.triggerKey.displayText) " +
                "neutralizeF5=\(shouldNeutralizeRemoteVoiceF5) injected=\(softwareKeyHeld) awaitingAudio=\(awaitingRemoteOutputReady)"
        )
    }

    func remoteVoiceDidReceivePCM(_ samples: [Int16]) {
        guard activeSource == .remote, !samples.isEmpty else { return }
        sessionPCMBatches += 1
        sessionPCMSamples += samples.count
        for sample in samples {
            let mag = abs(Int(sample))
            if mag > sessionPeakSample { sessionPeakSample = mag }
        }

        if effectiveTriggerStyle == .tapToggle {
            tapController?.receive(samples)
        } else if awaitingRemoteOutputReady {
            appendStartupBuffer(samples)
        } else {
            enqueueOrBufferPCM(samples)
        }
    }

    func remoteVoiceDidStop(reason: ATVVStopReason = .remoteRelease) {
        guard activeSource == .remote else { return }
        AppLogger.shared.write(
            "VOICE_REMOTE stop reason=\(reason) batches=\(sessionPCMBatches) samples=\(sessionPCMSamples) " +
                "peak=\(sessionPeakSample) awaitingAudio=\(awaitingRemoteOutputReady)"
        )
        if effectiveTriggerStyle == .tapToggle {
            awaitingRemoteOutputReady = false
            deferredRemoteStopReason = nil
            pendingStartupSamples.removeAll(keepingCapacity: false)
            tapController?.end()
            inputSourceManager.tracker.endSession(owner: "remote")
            activeSource = .idle
            return
        }
        if awaitingRemoteOutputReady {
            deferredRemoteStopReason = reason
            return
        }
        completeRemoteVoiceStop(reason: reason)
    }

    // MARK: - 路径 2：手柄语音按键

    func gamepadVoiceHoldChanged(pressed: Bool) {
        pressed ? beginGamepadVoice() : endGamepadVoice()
    }

    func gamepadVoiceToggle() {
        activeSource == .gamepad ? endGamepadVoice() : beginGamepadVoice()
    }

    private func beginGamepadVoice() {
        guard activeSource == .idle else { return }
        environmentSnapshot = environmentProvider()
        syncDefaultInputIfNeeded()
        if !settings.outputDeviceUID.isEmpty && !audioOutput.isConfigured(for: settings.outputDeviceUID) {
            audioOutput.configure(deviceUID: settings.outputDeviceUID, completion: nil)
        }
        let style = effectiveTriggerStyle
        activeSource = .gamepad
        if effectivePolicy.canSwitchKeyboardLayout {
            inputSourceManager.tracker.beginSession(owner: "gamepad", preferredIME: effectivePolicy.preferredIME)
        }
        if style == .tapToggle {
            tapController?.begin()
        } else {
            softwareKeyHeld = triggerInjector(settings.triggerKey, true)
        }

        let started = startMacMic(onSamples: { [weak self] samples in
            guard let self, self.activeSource == .gamepad else { return }
            style == .tapToggle ? self.tapController?.receive(samples) : self.enqueueOrBufferPCM(samples)
        }, completion: { [weak self] ok, reason in
            guard let self, !ok else { return }
            AppLogger.shared.write("VOICE_GAMEPAD mic_failed reason=\(reason ?? "unknown")")
            self.endGamepadVoice()
        })
        if !started {
            releaseSoftwareTriggerIfNeeded()
            tapController?.shutdown()
            inputSourceManager.tracker.endSession(owner: "gamepad")
            activeSource = .idle
        }
    }

    private func endGamepadVoice() {
        guard activeSource == .gamepad else { return }
        let style = effectiveTriggerStyle
        stopMacMic { [weak self] in
            guard let self else { return }
            if style == .tapToggle {
                self.tapController?.end()
                self.inputSourceManager.tracker.endSession(owner: "gamepad")
                self.activeSource = .idle
            } else {
                self.audioOutput.drain(timeout: 0.65) { [weak self] in
                    guard let self else { return }
                    self.releaseSoftwareTriggerIfNeeded()
                    self.inputSourceManager.tracker.endSession(owner: "gamepad")
                    if self.activeSource == .gamepad { self.activeSource = .idle }
                }
            }
        }
    }

    // MARK: - 路径 3：物理键盘语音键监测

    func simulatePhysicalKeyboardVoiceEdgeForTesting(pressed: Bool) {
        handlePhysicalKeyboardVoiceEdge(pressed: pressed)
    }

    private var isRemoteHardwareVoiceRecentlyActive: Bool {
        if remoteHardwareVoiceHeld || activeSource == .remote { return true }
        return (ProcessInfo.processInfo.systemUptime - lastRemoteVoiceEdgeUptime) < 0.35
    }

    func handlePhysicalKeyboardVoiceEdge(pressed: Bool) {
        guard settings.macMicEnabled, !isRemoteHardwareVoiceRecentlyActive else { return }
        if effectiveTriggerStyle == .tapToggle {
            guard pressed else { return }
            keyboardToggleRecording.toggle()
            keyboardToggleRecording ? startKeyboardMacMic() : stopKeyboardMacMic()
        } else {
            pressed ? startKeyboardMacMic() : stopKeyboardMacMic()
        }
    }

    private func startKeyboardMacMic() {
        guard activeSource == .idle else { return }
        environmentSnapshot = environmentProvider()
        syncDefaultInputIfNeeded()
        if !settings.outputDeviceUID.isEmpty && !audioOutput.isConfigured(for: settings.outputDeviceUID) {
            audioOutput.configure(deviceUID: settings.outputDeviceUID, completion: nil)
        }
        activeSource = .keyboardMacMic
        if effectivePolicy.canSwitchKeyboardLayout {
            inputSourceManager.tracker.beginSession(owner: "keyboard", preferredIME: effectivePolicy.preferredIME)
        }
        let started = startMacMic(onSamples: { [weak self] samples in
            guard let self, self.activeSource == .keyboardMacMic else { return }
            self.enqueueOrBufferPCM(samples)
        }, completion: { [weak self] ok, _ in
            guard let self, !ok else { return }
            self.keyboardToggleRecording = false
            self.inputSourceManager.tracker.endSession(owner: "keyboard")
            if self.activeSource == .keyboardMacMic { self.activeSource = .idle }
        })
        if !started {
            keyboardToggleRecording = false
            inputSourceManager.tracker.endSession(owner: "keyboard")
            activeSource = .idle
        }
    }

    private func stopKeyboardMacMic() {
        guard activeSource == .keyboardMacMic else { return }
        stopMacMic { [weak self] in
            guard let self else { return }
            self.audioOutput.drain(timeout: 0.6) { [weak self] in
                self?.inputSourceManager.tracker.endSession(owner: "keyboard")
                if self?.activeSource == .keyboardMacMic { self?.activeSource = .idle }
            }
        }
    }

    func preemptKeyboardMacMicForRemote() {
        guard activeSource == .keyboardMacMic else { return }
        keyboardToggleRecording = false
        stopMacMic(nil)
        inputSourceManager.tracker.endSession(owner: "keyboard")
        activeSource = .idle
        AppLogger.shared.write("VOICE_REMOTE preempted keyboardMacMic")
    }

    private func ensureOutputReadyForRemoteSession() {
        let uid = settings.outputDeviceUID
        guard !uid.isEmpty else { awaitingRemoteOutputReady = false; return }
        if audioOutput.isConfigured(for: uid) {
            awaitingRemoteOutputReady = false
            return
        }
        awaitingRemoteOutputReady = true
        AppLogger.shared.write("VOICE_REMOTE rebinding_stale_output uid=\(uid)")
        audioOutput.configure(deviceUID: uid) { [weak self] ready in
            guard let self, self.awaitingRemoteOutputReady else { return }
            self.awaitingRemoteOutputReady = false
            if ready {
                self.flushPendingStartupSamplesIfNeeded()
            } else {
                self.pendingStartupSamples.removeAll(keepingCapacity: false)
            }
            if let stopReason = self.deferredRemoteStopReason {
                self.deferredRemoteStopReason = nil
                self.completeRemoteVoiceStop(reason: stopReason)
            }
        }
    }

    private func completeRemoteVoiceStop(reason: ATVVStopReason) {
        let shouldForceReleaseHardwareFn = (reason == .remoteTimeout && !shouldNeutralizeRemoteVoiceF5)
        audioOutput.drain(timeout: 0.7) { [weak self] in
            guard let self else { return }
            self.releaseSoftwareTriggerIfNeeded()
            if shouldForceReleaseHardwareFn {
                _ = self.triggerInjector(.singleModifier(.function), false)
            }
            self.inputSourceManager.tracker.endSession(owner: "remote")
            if self.activeSource == .remote { self.activeSource = .idle }
        }
    }

    func startMacMic(onSamples: @escaping ([Int16]) -> Void, completion: @escaping (Bool, String?) -> Void) -> Bool {
        if let customMacMicStarter { return customMacMicStarter(onSamples, completion) }
        guard let mic = resolvePhysicalMic() else {
            AppLogger.shared.write("VOICE_MAC_MIC start_failed reason=no_physical_mic")
            return false
        }
        macMicCapture.start(inputDevice: mic, onSamples: onSamples, completion: completion)
        return true
    }

    func stopMacMic(_ completion: (() -> Void)?) {
        if let customMacMicStopper { customMacMicStopper(completion); return }
        macMicCapture.stop(completion: completion)
    }

    private func resolvePhysicalMic() -> AudioDeviceInfo? {
        let all = AudioDeviceCatalog.physicalInputDevices()
        if !settings.macMicInputDeviceUID.isEmpty,
           let matched = all.first(where: { $0.uid == settings.macMicInputDeviceUID }) {
            return matched
        }
        return AudioDeviceCatalog.defaultPhysicalInputDevice()
    }
}
