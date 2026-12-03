import CoreGraphics
import Foundation

/// 在线遥控器与手柄设备聚合、布局自动识别结果及首页可展示设备表面计算。
extension AppCoordinator {
    var connectedRemotes: [ConnectedRemoteInfo] {
        var result = hidRemotes

        for micro in microRemotes {
            if let existingIndex = result.firstIndex(where: { $0.brand == micro.brand }) {
                if result[existingIndex].batteryPercent == nil {
                    result[existingIndex].batteryPercent = micro.batteryPercent
                }
            } else {
                result.append(micro)
            }
        }

        if case .ready(let name, let identifier) = remoteBLEState {
            let classified = RemoteHardwareCatalog.classifyBLEPeripheral(name: name)
            if let existingIndex = result.firstIndex(where: { $0.brand == classified.brand || ($0.brand == .generic && classified.brand == .generic) }) {
                if result[existingIndex].batteryPercent == nil {
                    result[existingIndex].batteryPercent = remoteBatteryPercent
                }
                if result[existingIndex].matchedPreset == nil, let blePreset = classified.preset {
                    let old = result[existingIndex]
                    result[existingIndex] = ConnectedRemoteInfo(
                        id: old.id,
                        name: old.name,
                        brand: classified.brand,
                        matchedPreset: blePreset,
                        transport: old.transport,
                        batteryPercent: old.batteryPercent,
                        isExclusive: old.isExclusive
                    )
                }
            } else {
                result.append(ConnectedRemoteInfo(
                    id: "ble_\(identifier.uuidString)",
                    name: name,
                    brand: classified.brand,
                    matchedPreset: classified.preset,
                    transport: .bleVoice,
                    batteryPercent: remoteBatteryPercent,
                    isExclusive: false
                ))
            }
        }

        return result
    }

    var hasAnyConnectedRemote: Bool {
        !connectedRemotes.isEmpty || remoteHIDReady || remoteBLEState.isReady
    }

    var remoteLayoutResolution: (layouts: [RemoteLayoutPreset], status: RemoteRecognitionStatus) {
        DeviceSurfaceResolver.resolveRemoteLayouts(
            settings: config.remote,
            connectedRemotes: connectedRemotes
        )
    }

    var primaryRemoteLayout: RemoteLayoutPreset {
        remoteLayoutResolution.layouts.first ?? config.remote.manualLayout
    }

    var activeRemoteButtonsInCurrentLayouts: [RemoteButton] {
        var seen = Set<RemoteButton>()
        var ordered: [RemoteButton] = []
        for layout in remoteLayoutResolution.layouts {
            for button in layout.physicalButtons where seen.insert(button).inserted {
                ordered.append(button)
            }
        }
        return ordered
    }

    var availableDeviceSurfaces: [ActiveDeviceSurface] {
        DeviceSurfaceResolver.availableSurfaces(
            config: config,
            connectedRemotes: connectedRemotes,
            connectedGamepads: connectedGamepads
        )
    }

    var shouldShowGamepadInUI: Bool {
        config.gamepad.enabled && !connectedGamepads.isEmpty
    }

    var isMicroRemoteFallbackEnabled: Bool {
        (config.remoteMappingEnabled || keyListen.isListening) &&
            !hidRemotes.contains(where: { $0.brand == .apple })
    }

    func handleMicroRemoteButtonEvent(_ button: RemoteButton, phase: ButtonPressPhase) {
        guard isMicroRemoteFallbackEnabled else { return }
        lastEventRemoteLayout = microRemotes.first?.matchedPreset ?? primaryRemoteLayout
        if phase == .press {
            cancelActiveTouchSwipe()
            activeRemoteButtons.insert(button)
        } else {
            activeRemoteButtons.remove(button)
        }
        handleControlEvent(.remote(button), phase: phase)
    }

    func handleMicroRemoteTouchMoved(x: Float, y: Float, isClicking: Bool) {
        let canProcess = config.remoteMappingEnabled || keyListen.isListening
        guard canProcess else {
            cancelActiveTouchSwipe()
            return
        }
        let hasActivePhysicalKey = activeRemoteButtons.contains { !$0.isTouchSwipe }
        if isClicking || hasActivePhysicalKey {
            cancelActiveTouchSwipe()
            return
        }

        switch config.remote.appleTouchpadMode {
        case .off:
            cancelActiveTouchSwipe()
        case .smoothScroll:
            cancelActiveTouchSwipe()
            guard !keyListen.isListening else { return }
            if let delta = touchSwipeRecognizer.smoothScrollDelta(
                x: x,
                y: y,
                sensitivity: config.remote.touchpadScrollSensitivity
            ) {
                KeyInjector.postSmoothScroll(deltaY: delta.deltaY, deltaX: delta.deltaX)
            }
        case .mouseCursor:
            cancelActiveTouchSwipe()
            guard !keyListen.isListening else { return }
            if let delta = touchSwipeRecognizer.mouseMoveDelta(
                x: x,
                y: y,
                sensitivity: config.remote.touchpadScrollSensitivity
            ) {
                KeyInjector.postMouseMove(deltaX: CGFloat(delta.deltaX), deltaY: CGFloat(delta.deltaY))
            }
        case .directionalSwipe:
            let edges = touchSwipeRecognizer.updateSwipe(x: x, y: y)
            guard !edges.isEmpty else { return }
            lastEventRemoteLayout = microRemotes.first?.matchedPreset ?? .appleTouchSurface
            for edge in edges {
                if edge.phase == .press {
                    activeRemoteButtons.insert(edge.button)
                } else {
                    activeRemoteButtons.remove(edge.button)
                }
                handleControlEvent(.remote(edge.button), phase: edge.phase)
            }
        }
    }

    func cancelActiveTouchSwipe() {
        for edge in touchSwipeRecognizer.reset() {
            activeRemoteButtons.remove(edge.button)
            handleControlEvent(.remote(edge.button), phase: edge.phase)
        }
    }

    func applyRemoteHIDPipeline() {
        let neutralizeVoice = voiceCoordinator.shouldNeutralizeRemoteVoiceF5
        let shouldMonitorRemote = config.remoteMappingEnabled || keyListen.isListening
        let neutralizeOrdinary = shouldMonitorRemote && permissions.inputMonitoring && permissions.accessibility
        _ = hidMapper.apply(neutralizeVoiceKey: neutralizeVoice, neutralizeOrdinaryKeys: neutralizeOrdinary)
        hidMonitor.setFallbackLayoutPreset(primaryRemoteLayout)
        if shouldMonitorRemote {
            if permissions.inputMonitoring && permissions.accessibility {
                hidMonitor.start()
            } else {
                hidMonitor.stop()
                hidRemotes = []
                remoteHIDReady = false
                remoteHIDStatus = !permissions.inputMonitoring
                    ? L10n.tr("需要「输入监控」权限", "Input Monitoring required")
                    : L10n.tr("需要「辅助功能」权限", "Accessibility required")
            }
        } else {
            hidMonitor.stop()
            hidRemotes = []
            remoteHIDReady = false
            remoteHIDStatus = L10n.tr("按键映射已关闭", "Mapping disabled")
        }
    }

    func resetVoiceSettingsToRecommended() {
        mutateConfig { $0.voice.resetRemoteVoiceDefaults() }
    }

    func scheduleWakeRecovery() {
        wakeRetryItems.forEach { $0.cancel() }
        wakeRetryItems.removeAll()
        bleBridge.ensureActiveOrReconnect()

        for delay in [0.5, 2.0, 5.0] {
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.voiceActiveSource == .idle {
                    let neutralizeVoice = self.voiceCoordinator.shouldNeutralizeRemoteVoiceF5
                    let shouldMonitorRemote = self.config.remoteMappingEnabled || self.keyListen.isListening
                    let neutralizeOrdinary = shouldMonitorRemote && self.permissions.inputMonitoring && self.permissions.accessibility
                    _ = self.hidMapper.apply(
                        neutralizeVoiceKey: neutralizeVoice,
                        neutralizeOrdinaryKeys: neutralizeOrdinary
                    )
                }
                self.bleBridge.ensureActiveOrReconnect()
            }
            wakeRetryItems.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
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
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.keyListen.isListening {
                self.keyListen.recordVoiceKeyPress()
                return
            }
            self.voiceCoordinator.remoteVoiceDidStart()
        }
    }

    nonisolated func bleBridgeDidStopVoice(_ bridge: XiaomiBLEBridge, reason: ATVVStopReason) {
        Task { @MainActor [weak self] in
            guard let self, !self.keyListen.isListening else { return }
            self.voiceCoordinator.remoteVoiceDidStop(reason: reason)
        }
    }

    nonisolated func bleBridge(_ bridge: XiaomiBLEBridge, didDecodePCM samples: [Int16]) {
        Task { @MainActor [weak self] in
            guard let self, !self.keyListen.isListening else { return }
            self.voiceCoordinator.remoteVoiceDidReceivePCM(samples)
        }
    }
}
