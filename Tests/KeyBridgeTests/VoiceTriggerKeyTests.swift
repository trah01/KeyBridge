import CoreGraphics
import Foundation
import IOKit.hidsystem
import Testing
@testable import KeyBridge

@Suite("Voice Trigger Key & Ctrl/Shift Monitor Tests")
struct VoiceTriggerKeyTests {
    @Test("Supports Left/Right Control and Left/Right Shift modifiers with distinct side masks")
    func controlAndShiftModifiers() {
        #expect(StandaloneModifier.leftControl.keyCode == 59)
        #expect(StandaloneModifier.rightControl.keyCode == 62)
        #expect(StandaloneModifier.leftShift.keyCode == 56)
        #expect(StandaloneModifier.rightShift.keyCode == 60)

        let leftCtrlFlags = StandaloneModifier.leftControl.eventFlags
        #expect(StandaloneModifier.leftControl.isPressed(in: leftCtrlFlags))
        #expect(!StandaloneModifier.rightControl.isPressed(in: leftCtrlFlags))

        let rightShiftFlags = StandaloneModifier.rightShift.eventFlags
        #expect(StandaloneModifier.rightShift.isPressed(in: rightShiftFlags))
        #expect(!StandaloneModifier.leftShift.isPressed(in: rightShiftFlags))
    }

    @Test("Matcher detects single Left Control press and release without right Control false trigger")
    func singleLeftControlMatching() {
        var matcher = VoiceTriggerMatcher(target: .singleModifier(.leftControl))

        // Press Right Control -> must NOT activate
        let rightDown = matcher.handle(
            eventType: .flagsChanged,
            keyCode: StandaloneModifier.rightControl.keyCode,
            flags: StandaloneModifier.rightControl.eventFlags
        )
        #expect(rightDown == nil)

        // Press Left Control -> activates
        let leftDown = matcher.handle(
            eventType: .flagsChanged,
            keyCode: StandaloneModifier.leftControl.keyCode,
            flags: StandaloneModifier.leftControl.eventFlags
        )
        #expect(leftDown == true)

        // Release Left Control -> deactivates
        let leftUp = matcher.handle(
            eventType: .flagsChanged,
            keyCode: StandaloneModifier.leftControl.keyCode,
            flags: []
        )
        #expect(leftUp == false)
    }

    @Test("Matcher detects Ctrl + Shift modifier chord press and release")
    func controlShiftChordMatching() {
        var matcher = VoiceTriggerMatcher(target: .modifierChord([.leftControl, .leftShift]))

        let ctrlFlags = StandaloneModifier.leftControl.eventFlags
        let bothFlags = ctrlFlags.union(StandaloneModifier.leftShift.eventFlags)

        let onlyCtrl = matcher.handle(eventType: .flagsChanged, keyCode: 59, flags: ctrlFlags)
        let bothPressed = matcher.handle(eventType: .flagsChanged, keyCode: 56, flags: bothFlags)
        let shiftReleased = matcher.handle(eventType: .flagsChanged, keyCode: 56, flags: ctrlFlags)
        #expect(onlyCtrl == nil)
        #expect(bothPressed == true)
        #expect(shiftReleased == false)
    }

    @Test("Matcher detects Ctrl + Space custom shortcut")
    func controlSpaceShortcutMatching() {
        let shortcut = RecordedShortcut(keyCode: 49, modifierFlags: .control, keyLabel: "Space")
        var matcher = VoiceTriggerMatcher(target: .shortcut(shortcut))

        let ctrlFlags: CGEventFlags = [.maskControl, CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK))]
        let bareSpace = matcher.handle(eventType: .keyDown, keyCode: 49, flags: [])
        let ctrlSpaceDown = matcher.handle(eventType: .keyDown, keyCode: 49, flags: ctrlFlags)
        let ctrlSpaceUp = matcher.handle(eventType: .keyUp, keyCode: 49, flags: ctrlFlags)
        #expect(bareSpace == nil)
        #expect(ctrlSpaceDown == true)
        #expect(ctrlSpaceUp == false)
    }

    @Test("Auto voice tool policy selects Hold + IME switch for Doubao/WeType and TapToggle for Typeless")
    func autoVoiceToolPolicyResolution() {
        let baseSettings = VoiceSettings()

        let doubaoEnv = VoiceEnvironmentSnapshot(
            enabledInputSourceIDs: ["com.apple.keylayout.ABC", "com.bytedance.inputmethod.doubaoime.pinyin"],
            runningBundleIDs: ["com.typeless.app"],
            appleFnUsageType: 0
        )
        let doubaoPolicy = VoiceEffectivePolicy.resolve(settings: baseSettings, environment: doubaoEnv)
        #expect(doubaoPolicy.effectiveStyle == .hold)
        #expect(doubaoPolicy.preferredIME == .doubao)

        let typelessOnlyEnv = VoiceEnvironmentSnapshot(
            enabledInputSourceIDs: ["com.apple.keylayout.ABC"],
            runningBundleIDs: ["ai.typeless.desktop"],
            appleFnUsageType: 0
        )
        let typelessPolicy = VoiceEffectivePolicy.resolve(settings: baseSettings, environment: typelessOnlyEnv)
        #expect(typelessPolicy.effectiveStyle == .tapToggle)
        #expect(typelessPolicy.preferredIME == nil)
    }

    @MainActor
    @Test("Input source tracker switches from ABC to Doubao on voice start and restores ABC on release")
    func inputSourceSwitchAndRestore() {
        final class FakeIMEBackend: VoiceInputSourceBackend {
            var currentID: String? = "com.apple.keylayout.ABC"
            var availableIDs: [String] = [
                "com.apple.keylayout.ABC",
                "com.bytedance.inputmethod.doubaoime.pinyin",
            ]

            func currentInputSourceID() -> String? { currentID }

            func selectInputSource(idPrefix: String) -> Bool {
                guard let match = availableIDs.first(where: { $0.hasPrefix(idPrefix) }) else { return false }
                currentID = match
                return true
            }

            func selectExactInputSource(id: String) -> Bool {
                guard availableIDs.contains(id) else { return false }
                currentID = id
                return true
            }
        }

        let backend = FakeIMEBackend()
        let tracker = VoiceInputSourceSessionTracker(backend: backend)

        tracker.beginSession(owner: "remote", preferredIME: .doubao)
        #expect(backend.currentID == "com.bytedance.inputmethod.doubaoime.pinyin")

        tracker.endSession(owner: "remote")
        #expect(backend.currentID == "com.apple.keylayout.ABC")
    }

    @MainActor
    @Test("Remote hardware Fn suppresses keyboard MacMic hijack and preempts raced keyboardMacMic session")
    func remoteVoiceSuppressesAndPreemptsMacMicHijack() {
        var triggerEvents: [(VoiceTriggerKey, Bool)] = []
        var macMicStartedCount = 0
        var macMicStoppedCount = 0

        let coordinator = VoiceCoordinator(
            triggerInjector: { key, pressed in
                triggerEvents.append((key, pressed))
                return true
            },
            environmentProvider: {
                VoiceEnvironmentSnapshot(
                    enabledInputSourceIDs: ["com.bytedance.inputmethod.doubaoime.pinyin"],
                    runningBundleIDs: [],
                    appleFnUsageType: 0
                )
            },
            macMicStarter: { _, completion in
                macMicStartedCount += 1
                completion(true, nil)
                return true
            },
            macMicStopper: { done in
                macMicStoppedCount += 1
                done?()
            }
        )

        var settings = VoiceSettings()
        settings.macMicEnabled = true
        settings.keyboardVoiceMonitorEnabled = false
        coordinator.applySettings(settings)

        // Case A: Remote hardware voice edge arrives first -> physical keyboard Fn edge must be ignored
        coordinator.noteRemoteHardwareVoiceKeyEdge(pressed: true)
        coordinator.simulatePhysicalKeyboardVoiceEdgeForTesting(pressed: true)
        #expect(coordinator.currentActiveSource == .idle)
        #expect(macMicStartedCount == 0)

        coordinator.remoteVoiceDidStart()
        #expect(coordinator.currentActiveSource == .remote)
        coordinator.noteRemoteHardwareVoiceKeyEdge(pressed: false)
        coordinator.remoteVoiceDidStop(reason: .remoteRelease)
        #expect(triggerEvents.isEmpty)

        // Case B: Keyboard MacMic started first due to race, then remote ATVV voice starts -> must preempt!
        let secondCoordinator = VoiceCoordinator(
            triggerInjector: { key, pressed in
                triggerEvents.append((key, pressed))
                return true
            },
            environmentProvider: {
                VoiceEnvironmentSnapshot(
                    enabledInputSourceIDs: ["com.bytedance.inputmethod.doubaoime.pinyin"],
                    runningBundleIDs: [],
                    appleFnUsageType: 0
                )
            },
            macMicStarter: { _, completion in
                macMicStartedCount += 1
                completion(true, nil)
                return true
            },
            macMicStopper: { done in
                macMicStoppedCount += 1
                done?()
            }
        )
        secondCoordinator.applySettings(settings)
        secondCoordinator.simulatePhysicalKeyboardVoiceEdgeForTesting(pressed: true)
        #expect(secondCoordinator.currentActiveSource == .keyboardMacMic)

        secondCoordinator.remoteVoiceDidStart()
        #expect(secondCoordinator.currentActiveSource == .remote)
        #expect(macMicStoppedCount == 1)
    }

    @MainActor
    @Test("Remote 60s firmware timeout emits synthetic Fn release in hardware Hold mode")
    func remoteFirmwareTimeoutReleasesFnInHardwareHoldMode() async throws {
        var triggerEvents: [(VoiceTriggerKey, Bool)] = []
        let coordinator = VoiceCoordinator(
            triggerInjector: { key, pressed in
                triggerEvents.append((key, pressed))
                return true
            },
            environmentProvider: {
                VoiceEnvironmentSnapshot(
                    enabledInputSourceIDs: ["com.bytedance.inputmethod.doubaoime.pinyin"],
                    runningBundleIDs: [],
                    appleFnUsageType: 0
                )
            }
        )
        coordinator.applySettings(VoiceSettings())
        #expect(!coordinator.shouldNeutralizeRemoteVoiceF5)

        coordinator.remoteVoiceDidStart()
        coordinator.remoteVoiceDidStop(reason: .remoteTimeout)
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(triggerEvents.count == 1)
        #expect(triggerEvents.first?.0 == .singleModifier(.function))
        #expect(triggerEvents.first?.1 == false)
        #expect(coordinator.currentActiveSource == .idle)
    }

    @Test("Managed default input switches macOS DefaultInput to MiRemoteV 2ch and restores physical mic K7 on stop")
    func managedDefaultInputSyncAndRestore() {
        final class FakeDefaultInputBackend: DefaultInputSyncBackend {
            let k7 = AudioDeviceInfo(id: 98, uid: "K7_UID", name: "K7")
            let miRemote = AudioDeviceInfo(id: 52, uid: "MiRemoteV2ch_UID", name: "MiRemoteV 2ch")
            var currentDefault: AudioDeviceInfo?
            var setHistory: [String] = []

            init() {
                currentDefault = k7
            }

            func defaultInputDevice() -> AudioDeviceInfo? { currentDefault }
            func inputDevices() -> [AudioDeviceInfo] { [k7, miRemote] }
            func physicalInputDevices() -> [AudioDeviceInfo] { [k7] }
            func isBuiltInDevice(_ deviceID: UInt32) -> Bool { false }
            func setDefaultInputDevice(_ device: AudioDeviceInfo) -> Bool {
                currentDefault = device
                setHistory.append(device.uid)
                return true
            }
        }

        let backend = FakeDefaultInputBackend()
        let manager = DefaultInputSyncManager(backend: backend)
        var rememberedUID = ""

        // 1. Virtual output MiRemoteV 2ch becomes active -> remembers K7 and switches DefaultInput to MiRemoteV 2ch
        manager.syncForVirtualOutput(virtualUID: "MiRemoteV2ch_UID", rememberedPhysicalUID: &rememberedUID)
        #expect(rememberedUID == "K7_UID")
        #expect(backend.currentDefault?.uid == "MiRemoteV2ch_UID")
        #expect(backend.setHistory == ["MiRemoteV2ch_UID"])

        // 2. Shutdown / release -> restores DefaultInput back to K7
        manager.restorePhysicalInputIfNeeded(virtualUID: "MiRemoteV2ch_UID", rememberedPhysicalUID: rememberedUID)
        #expect(backend.currentDefault?.uid == "K7_UID")
        #expect(backend.setHistory == ["MiRemoteV2ch_UID", "K7_UID"])
    }

    @MainActor
    @Test("Stale virtual audio output rebinds on remoteVoiceDidStart, buffers PCM, and defers stop until flushed")
    func staleVirtualAudioRebindsAndFlushesBufferedPCM() {
        final class FakeAudioOutput: VoiceAudioOutputControlling {
            var onStatusChanged: (String, Bool) -> Void = { _, _ in }
            var onAudioLevel: (Float) -> Void = { _ in }
            var onHardwareRouteChanged: (Set<String>) -> Void = { _ in }

            var healthy = false
            var configuredUID = ""
            var configureCallCount = 0
            var pendingConfigureCompletion: ((Bool) -> Void)?
            var enqueuedBatches: [[Int16]] = []
            var drainCallCount = 0

            func setOutputVolumePercent(_ percent: Double) {}
            func isConfigured(for deviceUID: String) -> Bool {
                healthy && configuredUID == deviceUID
            }
            func configure(deviceUID: String, completion: ((Bool) -> Void)?) {
                configureCallCount += 1
                configuredUID = deviceUID
                pendingConfigureCompletion = completion
            }
            func stop() {
                healthy = false
            }
            func enqueue(samples: [Int16]) -> Bool {
                guard healthy else { return false }
                enqueuedBatches.append(samples)
                return true
            }
            func drain(timeout: TimeInterval, completion: @escaping () -> Void) {
                drainCallCount += 1
                completion()
            }
            func playTestTone(completion: @escaping (Bool) -> Void) {
                completion(healthy)
            }
            func finishAsyncConfigure(success: Bool) {
                healthy = success
                onStatusChanged("输出就绪 · MiRemoteV 2ch", success)
                pendingConfigureCompletion?(success)
                pendingConfigureCompletion = nil
            }
        }

        let fakeAudio = FakeAudioOutput()
        var triggerEvents: [(VoiceTriggerKey, Bool)] = []
        let coordinator = VoiceCoordinator(
            audioOutput: fakeAudio,
            defaultInputSync: nil,
            triggerInjector: { key, pressed in
                triggerEvents.append((key, pressed))
                return true
            },
            environmentProvider: {
                VoiceEnvironmentSnapshot(
                    enabledInputSourceIDs: ["com.apple.keylayout.ABC"],
                    runningBundleIDs: ["com.bytedance.inputmethod.doubaoime"],
                    appleFnUsageType: 0
                )
            }
        )

        var settings = VoiceSettings(
            outputDeviceUID: "MiRemoteV2ch_UID",
            triggerKey: .singleModifier(.rightControl),
            triggerStyle: .hold,
            voiceTool: .doubao
        )
        coordinator.applySettings(settings)
        // Initial configure succeeded, then Bluetooth EDIFIER MR3BT route switch made engine unhealthy:
        fakeAudio.finishAsyncConfigure(success: true)
        fakeAudio.healthy = false

        // User presses Xiaomi remote voice button and speaks before async rebind completes:
        coordinator.remoteVoiceDidStart()
        #expect(fakeAudio.configureCallCount == 2)
        #expect(triggerEvents.count == 1)
        #expect(triggerEvents.first?.0 == .singleModifier(.rightControl))
        #expect(triggerEvents.first?.1 == true)

        coordinator.remoteVoiceDidReceivePCM([1200, -1200, 2400])
        #expect(fakeAudio.enqueuedBatches.isEmpty)

        // User releases button just before CoreAudio finishes rebinding:
        coordinator.remoteVoiceDidStop(reason: .remoteRelease)
        // Key must still be held until buffered PCM flushes and drains!
        #expect(triggerEvents.count == 1)

        // Async rebind completes -> buffered PCM flushes to MiRemoteV 2ch, drains, then releases RightControl!
        fakeAudio.finishAsyncConfigure(success: true)
        #expect(fakeAudio.enqueuedBatches == [[1200, -1200, 2400]])
        #expect(fakeAudio.drainCallCount == 1)
        #expect(triggerEvents.count == 2)
        #expect(triggerEvents.last?.0 == .singleModifier(.rightControl))
        #expect(triggerEvents.last?.1 == false)
        #expect(coordinator.currentActiveSource == .idle)

        // Also verify Doubao global desktop mode summary does not falsely claim keyboard layout switching:
        settings.voiceTool = .doubao
        let policy = coordinator.effectivePolicy
        #expect(!policy.canSwitchKeyboardLayout)
    }
}
