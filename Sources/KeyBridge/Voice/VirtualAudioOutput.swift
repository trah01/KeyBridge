import AudioExceptionGuard
import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

protocol VoiceAudioOutputControlling: AnyObject {
    var onStatusChanged: (String, Bool) -> Void { get set }
    var onAudioLevel: (Float) -> Void { get set }
    var onHardwareRouteChanged: (Set<String>) -> Void { get set }

    func setOutputVolumePercent(_ percent: Double)
    func isConfigured(for deviceUID: String) -> Bool
    func configure(deviceUID: String, completion: ((Bool) -> Void)?)
    func stop()
    @discardableResult func enqueue(samples: [Int16]) -> Bool
    func drain(timeout: TimeInterval, completion: @escaping () -> Void)
    func playTestTone(completion: @escaping (Bool) -> Void)
}

/// 通过 AVAudioEngine 将 16 kHz 单声道语音写入选定的虚拟声卡（如 MiRemoteV 2ch / BlackHole 2ch），
/// 并在系统蓝牙音箱/输出路由切换导致引擎停摆时自动重建音频图。
final class VirtualAudioOutput: VoiceAudioOutputControlling {
    var onStatusChanged: (String, Bool) -> Void = { _, _ in }
    var onAudioLevel: (Float) -> Void = { _ in }
    var onHardwareRouteChanged: (Set<String>) -> Void = { _ in }

    private let engineQueue = DispatchQueue(label: "cn.trah.KeyBridge.audio-output", qos: .userInitiated)
    private let routeMonitor = CoreAudioRouteMonitor()
    private let stateLock = NSLock()
    private let sourceFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var outputUnit: AudioUnit?
    private var engineConfigObserver: NSObjectProtocol?
    private var selectedDevice: AudioDeviceInfo?
    private var desiredDeviceUID = ""
    private var isReady = false
    private var volumeScale: Float = 1.0
    private var pendingBuffers = 0
    private var playbackGeneration: UInt64 = 0
    private var drainCompletions: [() -> Void] = []

    private var recoveryWorkItem: DispatchWorkItem?
    private var recoveryGeneration: UInt64 = 0
    private var recoveryAttempt = 0
    private let retryDelays: [TimeInterval] = [0.8, 1.8, 3.5]

    init() {
        routeMonitor.onChanged = { [weak self] names in
            guard let self else { return }
            self.onHardwareRouteChanged(names)
            if names.contains("devices") || names.contains("default_output") || names.contains("default_system_output") {
                self.scheduleAutoRecovery(reason: "route_\(names.sorted().joined(separator: "_"))", delay: 0.55)
            }
        }
    }

    func setOutputVolumePercent(_ percent: Double) {
        let clamped = min(400, max(0, percent))
        stateLock.lock()
        volumeScale = Float(clamped / 100.0)
        stateLock.unlock()
    }

    func isConfigured(for deviceUID: String) -> Bool {
        guard !deviceUID.isEmpty else { return false }
        stateLock.lock()
        let ready = isReady && selectedDevice?.uid == deviceUID
        let expectedID = selectedDevice?.id
        let eng = engine
        let ply = player
        let unit = outputUnit
        stateLock.unlock()

        guard ready, let expectedID, let eng, let ply, let unit else { return false }
        return eng.isRunning && ply.isPlaying && Self.currentOutputDeviceID(unit) == expectedID
    }

    func configure(deviceUID: String, completion: ((Bool) -> Void)? = nil) {
        stateLock.lock()
        desiredDeviceUID = deviceUID
        recoveryGeneration &+= 1
        recoveryAttempt = 0
        recoveryWorkItem?.cancel()
        recoveryWorkItem = nil
        stateLock.unlock()

        if !deviceUID.isEmpty { routeMonitor.start() }
        performConfigure(deviceUID: deviceUID, reason: "configure", isAutoRetry: false, completion: completion)
    }

    func stop() {
        stateLock.lock()
        desiredDeviceUID = ""
        recoveryGeneration &+= 1
        recoveryAttempt = 0
        recoveryWorkItem?.cancel()
        recoveryWorkItem = nil
        stateLock.unlock()

        routeMonitor.stop()
        engineQueue.async { [weak self] in
            self?.teardownOnEngineQueue()
            self?.publishStatus(L10n.tr("音频输出已停止", "Audio output stopped"), ready: false)
        }
    }

    @discardableResult
    func enqueue(samples: [Int16]) -> Bool {
        guard !samples.isEmpty else { return false }
        stateLock.lock()
        let targetUID = desiredDeviceUID
        let scale = volumeScale
        let generation = playbackGeneration
        stateLock.unlock()

        guard isConfigured(for: targetUID) else {
            stateLock.lock()
            let wasReady = isReady
            isReady = false
            stateLock.unlock()
            if wasReady {
                publishStatus(L10n.tr("正在恢复声卡连接…", "Rebinding audio output…"), ready: false)
            }
            if !targetUID.isEmpty {
                scheduleAutoRecovery(reason: "enqueue_unhealthy", delay: 0.05)
            }
            return false
        }

        stateLock.lock()
        pendingBuffers += 1
        stateLock.unlock()

        guard let buffer = makeBuffer(samples: samples, scale: scale, rmsOut: { [weak self] rms in
            DispatchQueue.main.async { self?.onAudioLevel(rms) }
        }) else {
            decrementPending(generation: generation)
            return false
        }

        engineQueue.async { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let stillCurrent = self.playbackGeneration == generation
            let ply = self.player
            let eng = self.engine
            self.stateLock.unlock()
            guard stillCurrent, let player = ply, let engine = eng, engine.isRunning, player.isPlaying else {
                self.decrementPending(generation: generation)
                self.scheduleAutoRecovery(reason: "schedule_buffer_stopped", delay: 0.05)
                return
            }
            player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                self?.decrementPending(generation: generation)
            }
        }
        return true
    }

    func drain(timeout: TimeInterval = 0.75, completion: @escaping () -> Void) {
        stateLock.lock()
        if pendingBuffers == 0 {
            stateLock.unlock()
            DispatchQueue.main.async {
                self.onAudioLevel(0)
                completion()
            }
            return
        }
        drainCompletions.append(completion)
        let expectedGen = playbackGeneration
        stateLock.unlock()

        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            guard self.playbackGeneration == expectedGen, !self.drainCompletions.isEmpty else {
                self.stateLock.unlock()
                return
            }
            let waiting = self.drainCompletions
            self.drainCompletions.removeAll()
            self.stateLock.unlock()
            self.onAudioLevel(0)
            waiting.forEach { $0() }
        }
    }

    func playTestTone(completion: @escaping (Bool) -> Void) {
        stateLock.lock()
        let targetUID = desiredDeviceUID
        stateLock.unlock()

        let emitTone: () -> Void = { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let sampleRate = 16_000.0
            let count = Int(sampleRate * 0.35)
            var samples = [Int16](repeating: 0, count: count)
            for i in 0..<count {
                let t = Double(i) / sampleRate
                let freq = t < 0.16 ? 523.25 : 659.25
                let env = min(1.0, min(t * 25, (0.35 - t) * 20))
                let value = sin(2.0 * .pi * freq * t) * 0.28 * env
                samples[i] = Int16(clamping: Int(value * Double(Int16.max)))
            }
            guard self.enqueue(samples: samples) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            self.drain(timeout: 1.0) { completion(true) }
        }

        if isConfigured(for: targetUID) {
            emitTone()
        } else if !targetUID.isEmpty {
            configure(deviceUID: targetUID) { ok in
                guard ok else { completion(false); return }
                emitTone()
            }
        } else {
            DispatchQueue.main.async { completion(false) }
        }
    }

    // MARK: - 引擎图构建与自动恢复

    private func performConfigure(
        deviceUID: String,
        reason: String,
        isAutoRetry: Bool,
        completion: ((Bool) -> Void)?
    ) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.teardownOnEngineQueue()

            guard !deviceUID.isEmpty else {
                self.publishStatus(L10n.tr("未选择语音输出声卡", "No output device selected"), ready: false)
                DispatchQueue.main.async { completion?(false) }
                return
            }
            guard let device = AudioDeviceCatalog.outputDevices().first(where: { $0.uid == deviceUID }) else {
                self.publishStatus(L10n.tr("所选音频设备当前不可用", "Selected audio device unavailable"), ready: false)
                AppLogger.shared.write("AUDIO_OUTPUT unavailable uid=\(deviceUID) reason=\(reason)")
                self.scheduleRetryIfNeeded(reason: reason)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            AudioDeviceCatalog.ensureVirtualDeviceAudible(device)

            // 关键顺序：先把 outputUnit 绑定到目标虚拟声卡（如 48kHz MiRemoteV 2ch），
            // 再读取硬件采样率显式连接 mainMixerNode -> outputNode，防止继承蓝牙音箱 44.1kHz 导致无声。
            let engine = AVAudioEngine()
            guard let outputUnit = engine.outputNode.audioUnit else {
                engine.stop()
                self.publishStatus("无法打开 CoreAudio 输出单元", ready: false)
                self.scheduleRetryIfNeeded(reason: reason)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            var deviceID = device.id
            let status = AudioUnitSetProperty(
                outputUnit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &deviceID,
                UInt32(MemoryLayout<AudioDeviceID>.size)
            )
            guard status == noErr else {
                engine.stop()
                self.publishStatus("绑定输出设备失败 (OSStatus \(status))", ready: false)
                AppLogger.shared.write("AUDIO_OUTPUT bind_failed device=\(device.name) status=\(status)")
                self.scheduleRetryIfNeeded(reason: reason)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let hwFormat = engine.outputNode.outputFormat(forBus: 0)
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: self.sourceFormat)
            if hwFormat.sampleRate > 0 && hwFormat.channelCount > 0 {
                engine.connect(engine.mainMixerNode, to: engine.outputNode, format: hwFormat)
            }

            do {
                engine.prepare()
                try engine.start()
            } catch {
                engine.stop()
                self.publishStatus("启动音频引擎失败：\(error.localizedDescription)", ready: false)
                AppLogger.shared.write("AUDIO_OUTPUT start_failed error=\(error.localizedDescription) reason=\(reason)")
                self.scheduleRetryIfNeeded(reason: reason)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            guard KBTryPlayAudioPlayerNode(player) else {
                player.stop(); engine.stop()
                self.publishStatus("播放器启动异常，请重新选择声卡", ready: false)
                self.scheduleRetryIfNeeded(reason: reason)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let boundID = Self.currentOutputDeviceID(outputUnit)
            guard engine.isRunning, player.isPlaying, boundID == device.id else {
                player.stop(); engine.stop()
                self.publishStatus("声卡输出状态校验未通过，正在重试…", ready: false)
                AppLogger.shared.write("AUDIO_OUTPUT verify_failed running=\(engine.isRunning) playing=\(player.isPlaying) bound=\(boundID ?? 0)")
                self.scheduleRetryIfNeeded(reason: reason)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            let observer = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: engine,
                queue: nil
            ) { [weak self] _ in
                self?.scheduleAutoRecovery(reason: "engine_config_change", delay: 0.45)
            }

            let inSR = engine.outputNode.inputFormat(forBus: 0).sampleRate
            self.stateLock.lock()
            self.engine = engine; self.player = player; self.outputUnit = outputUnit
            self.engineConfigObserver = observer; self.selectedDevice = device; self.isReady = true
            if isAutoRetry { self.recoveryAttempt = 0 }
            self.stateLock.unlock()

            self.publishStatus(L10n.tr("输出就绪 · \(device.name)", "Output Ready · \(device.name)"), ready: true)
            AppLogger.shared.write("AUDIO_OUTPUT ready device=\(device.name) id=\(device.id) inSR=\(Int(inSR)) outSR=\(Int(hwFormat.sampleRate)) reason=\(reason)")
            DispatchQueue.main.async { completion?(true) }
        }
    }

    private func scheduleAutoRecovery(reason: String, delay: TimeInterval) {
        stateLock.lock()
        guard !desiredDeviceUID.isEmpty else { stateLock.unlock(); return }
        recoveryGeneration &+= 1
        let gen = recoveryGeneration
        recoveryWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let currentUID = self.desiredDeviceUID
            let sameGen = self.recoveryGeneration == gen
            self.stateLock.unlock()
            guard sameGen, !currentUID.isEmpty, !self.isConfigured(for: currentUID) else { return }
            AppLogger.shared.write("AUDIO_OUTPUT auto_recovery reason=\(reason) uid=\(currentUID)")
            self.performConfigure(deviceUID: currentUID, reason: reason, isAutoRetry: true, completion: nil)
        }
        recoveryWorkItem = item
        stateLock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func scheduleRetryIfNeeded(reason: String) {
        stateLock.lock()
        guard !desiredDeviceUID.isEmpty, recoveryAttempt < retryDelays.count else { stateLock.unlock(); return }
        let delay = retryDelays[recoveryAttempt]
        recoveryAttempt += 1
        stateLock.unlock()
        scheduleAutoRecovery(reason: "retry_\(reason)", delay: delay)
    }

    private static func currentOutputDeviceID(_ unit: AudioUnit) -> AudioDeviceID? {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &deviceID, &size) == noErr,
              deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private func decrementPending(generation: UInt64) {
        stateLock.lock()
        guard playbackGeneration == generation else { stateLock.unlock(); return }
        pendingBuffers = max(0, pendingBuffers - 1)
        let shouldFinish = pendingBuffers == 0 && !drainCompletions.isEmpty
        let waiting = shouldFinish ? drainCompletions : []
        if shouldFinish { drainCompletions.removeAll() }
        stateLock.unlock()
        if shouldFinish {
            DispatchQueue.main.async { [weak self] in self?.onAudioLevel(0); waiting.forEach { $0() } }
        }
    }

    private func makeBuffer(samples: [Int16], scale: Float, rmsOut: (Float) -> Void) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        var sumSquares: Float = 0
        for i in samples.indices {
            let scaled = max(-1.0, min(1.0, (Float(samples[i]) / Float(Int16.max)) * scale))
            channel[i] = scaled
            sumSquares += scaled * scaled
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        rmsOut(min(1.0, sqrt(sumSquares / Float(max(1, samples.count))) * 3.5))
        return buffer
    }

    private func teardownOnEngineQueue() {
        stateLock.lock()
        isReady = false; selectedDevice = nil; pendingBuffers = 0; playbackGeneration &+= 1
        let observer = engineConfigObserver; engineConfigObserver = nil
        let ply = player; let eng = engine
        player = nil; engine = nil; outputUnit = nil
        let waiting = drainCompletions; drainCompletions.removeAll()
        stateLock.unlock()

        if let observer { NotificationCenter.default.removeObserver(observer) }
        ply?.stop(); eng?.stop()
        DispatchQueue.main.async { [weak self] in self?.onAudioLevel(0); waiting.forEach { $0() } }
    }

    private func publishStatus(_ text: String, ready: Bool) {
        DispatchQueue.main.async { [weak self] in self?.onStatusChanged(text, ready) }
    }

    deinit {
        routeMonitor.stop()
        if let observer = engineConfigObserver { NotificationCenter.default.removeObserver(observer) }
        player?.stop(); engine?.stop()
    }
}
