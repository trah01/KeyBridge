import AudioExceptionGuard
import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

/// 通过 AVAudioEngine 将 16 kHz 单声道语音写入选定的虚拟声卡（如 MiRemoteV 2ch / BlackHole 2ch），不改动系统默认输入输出。
final class VirtualAudioOutput {
    var onStatusChanged: (String, Bool) -> Void = { _, _ in }
    var onAudioLevel: (Float) -> Void = { _ in }

    private let engineQueue = DispatchQueue(label: "cn.trah.KeyBridge.audio-output", qos: .userInitiated)
    private let stateLock = NSLock()
    private let sourceFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var selectedDevice: AudioDeviceInfo?
    private var isReady = false
    private var volumeScale: Float = 1.0
    private var pendingBuffers = 0
    private var playbackGeneration: UInt64 = 0
    private var drainCompletions: [() -> Void] = []

    func setOutputVolumePercent(_ percent: Double) {
        let clamped = min(400, max(0, percent))
        stateLock.lock()
        volumeScale = Float(clamped / 100.0)
        stateLock.unlock()
    }

    func configure(deviceUID: String, completion: ((Bool) -> Void)? = nil) {
        engineQueue.async { [weak self] in
            guard let self else { return }
            self.teardownLocked()

            guard !deviceUID.isEmpty else {
                self.publishStatus(L10n.tr("未选择语音输出声卡", "No output device selected"), ready: false)
                DispatchQueue.main.async { completion?(false) }
                return
            }
            guard let device = AudioDeviceCatalog.outputDevices().first(where: { $0.uid == deviceUID }) else {
                self.publishStatus(L10n.tr("所选音频设备当前不可用", "Selected audio device unavailable"), ready: false)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            AudioDeviceCatalog.ensureVirtualDeviceAudible(device)

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: self.sourceFormat)

            guard let outputUnit = engine.outputNode.audioUnit else {
                engine.stop()
                self.publishStatus("无法打开 CoreAudio 输出单元", ready: false)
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
                DispatchQueue.main.async { completion?(false) }
                return
            }

            do {
                engine.prepare()
                try engine.start()
            } catch {
                engine.stop()
                self.publishStatus("启动音频引擎失败：\(error.localizedDescription)", ready: false)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            guard KBTryPlayAudioPlayerNode(player) else {
                engine.stop()
                self.publishStatus("播放器启动异常，请重新选择声卡", ready: false)
                DispatchQueue.main.async { completion?(false) }
                return
            }

            self.engine = engine
            self.player = player
            self.stateLock.lock()
            self.selectedDevice = device
            self.isReady = true
            self.stateLock.unlock()

            self.publishStatus(L10n.tr("输出就绪 · \(device.name)", "Output Ready · \(device.name)"), ready: true)
            AppLogger.shared.write("AUDIO_OUTPUT ready device=\(device.name)")
            DispatchQueue.main.async { completion?(true) }
        }
    }

    func stop() {
        engineQueue.async { [weak self] in
            self?.teardownLocked()
            self?.publishStatus(L10n.tr("音频输出已停止", "Audio output stopped"), ready: false)
        }
    }

    @discardableResult
    func enqueue(samples: [Int16]) -> Bool {
        guard !samples.isEmpty else { return false }
        stateLock.lock()
        let ready = isReady
        let scale = volumeScale
        let generation = playbackGeneration
        if ready { pendingBuffers += 1 }
        stateLock.unlock()
        guard ready else { return false }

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
            self.stateLock.unlock()
            guard stillCurrent, let player = self.player else {
                self.decrementPending(generation: generation)
                return
            }
            player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                self?.decrementPending(generation: generation)
            }
        }
        return true
    }

    /// 等待所有已入队的语音缓冲播放完成（避免松手后最后一个词被截断）。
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
        let ready = isReady
        stateLock.unlock()
        guard ready else {
            DispatchQueue.main.async { completion(false) }
            return
        }

        // 生成 0.35 秒柔和双音提示，验证虚拟声卡链路是否收到声音。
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

        guard enqueue(samples: samples) else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        drain(timeout: 1.0) {
            completion(true)
        }
    }

    private func decrementPending(generation: UInt64) {
        stateLock.lock()
        guard playbackGeneration == generation else {
            stateLock.unlock()
            return
        }
        pendingBuffers = max(0, pendingBuffers - 1)
        let shouldFinish = pendingBuffers == 0 && !drainCompletions.isEmpty
        let waiting = shouldFinish ? drainCompletions : []
        if shouldFinish { drainCompletions.removeAll() }
        stateLock.unlock()

        if shouldFinish {
            DispatchQueue.main.async { [weak self] in
                self?.onAudioLevel(0)
                waiting.forEach { $0() }
            }
        }
    }

    private func makeBuffer(
        samples: [Int16],
        scale: Float,
        rmsOut: (Float) -> Void
    ) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: sourceFormat,
            frameCapacity: AVAudioFrameCount(samples.count)
        ), let channel = buffer.floatChannelData?[0] else {
            return nil
        }

        var sumSquares: Float = 0
        for i in samples.indices {
            let normalized = Float(samples[i]) / Float(Int16.max)
            let scaled = max(-1.0, min(1.0, normalized * scale))
            channel[i] = scaled
            sumSquares += scaled * scaled
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let rms = sqrt(sumSquares / Float(max(1, samples.count)))
        rmsOut(min(1.0, rms * 3.5))
        return buffer
    }

    private func teardownLocked() {
        stateLock.lock()
        isReady = false
        selectedDevice = nil
        pendingBuffers = 0
        playbackGeneration &+= 1
        let waiting = drainCompletions
        drainCompletions.removeAll()
        stateLock.unlock()

        player?.stop()
        engine?.stop()
        player = nil
        engine = nil

        DispatchQueue.main.async { [weak self] in
            self?.onAudioLevel(0)
            waiting.forEach { $0() }
        }
    }

    private func publishStatus(_ text: String, ready: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.onStatusChanged(text, ready)
        }
    }

    deinit {
        player?.stop()
        engine?.stop()
    }
}
