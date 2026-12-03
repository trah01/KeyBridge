import AudioExceptionGuard
import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

/// 采集本机物理麦克风并实时转码为 16 kHz Int16 单声道 PCM，送入虚拟音频输出。
final class MacMicCapture {
    private let queue = DispatchQueue(label: "cn.trah.KeyBridge.mac-mic", qos: .userInitiated)
    private let lock = NSLock()
    private var accepting = false
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var captureSession: AVCaptureSession?
    private var captureDelegate: CaptureOutputDelegate?
    private var onSamples: (([Int16]) -> Void)?

    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    func start(
        inputDevice: AudioDeviceInfo,
        onSamples: @escaping ([Int16]) -> Void,
        completion: @escaping (Bool, String?) -> Void
    ) {
        lock.lock()
        accepting = true
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            self.teardownOnQueue()

            let resolved = AudioDeviceCatalog.physicalInputDevices().first(where: { $0.uid == inputDevice.uid }) ?? inputDevice
            let transport = AudioDeviceCatalog.transportType(for: resolved.id)
            let isBluetooth = transport == kAudioDeviceTransportTypeBluetooth ||
                transport == kAudioDeviceTransportTypeBluetoothLE

            if isBluetooth {
                self.startAVCapture(device: resolved, onSamples: onSamples, completion: completion)
                return
            }

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            guard let unit = inputNode.audioUnit else {
                DispatchQueue.main.async { completion(false, "无法获取麦克风输入单元") }
                return
            }

            var deviceID = resolved.id
            let status = AudioUnitSetProperty(
                unit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &deviceID,
                UInt32(MemoryLayout<AudioDeviceID>.size)
            )
            let inputFormat = inputNode.outputFormat(forBus: 0)
            guard status == noErr,
                  inputFormat.sampleRate > 0,
                  inputFormat.channelCount > 0,
                  let converter = AVAudioConverter(from: inputFormat, to: self.targetFormat)
            else {
                DispatchQueue.main.async { completion(false, "麦克风格式初始化失败") }
                return
            }

            self.engine = engine
            self.converter = converter
            self.onSamples = onSamples

            let installed = KBTryInstallInputTap(inputNode, inputFormat) { [weak self] buffer, _ in
                self?.handleTapBuffer(buffer)
            }
            guard installed else {
                self.teardownOnQueue()
                DispatchQueue.main.async { completion(false, "无法挂载麦克风监听") }
                return
            }

            do {
                engine.prepare()
                try engine.start()
                DispatchQueue.main.async { completion(true, nil) }
            } catch {
                self.teardownOnQueue()
                DispatchQueue.main.async { completion(false, error.localizedDescription) }
            }
        }
    }

    func stop(completion: (() -> Void)? = nil) {
        lock.lock()
        accepting = false
        lock.unlock()

        queue.async { [weak self] in
            self?.teardownOnQueue()
            if let completion {
                DispatchQueue.main.async(execute: completion)
            }
        }
    }

    private func startAVCapture(
        device: AudioDeviceInfo,
        onSamples: @escaping ([Int16]) -> Void,
        completion: @escaping (Bool, String?) -> Void
    ) {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone],
            mediaType: .audio,
            position: .unspecified
        )
        guard let captureDevice = discovery.devices.first(where: { $0.uniqueID == device.uid })
            ?? discovery.devices.first(where: { $0.localizedName == device.name })
        else {
            DispatchQueue.main.async { completion(false, "找不到蓝牙麦克风设备") }
            return
        }

        let session = AVCaptureSession()
        session.beginConfiguration()
        do {
            let input = try AVCaptureDeviceInput(device: captureDevice)
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                DispatchQueue.main.async { completion(false, "无法添加蓝牙麦克风输入") }
                return
            }
            session.addInput(input)
        } catch {
            session.commitConfiguration()
            DispatchQueue.main.async { completion(false, error.localizedDescription) }
            return
        }

        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            DispatchQueue.main.async { completion(false, "无法配置音频输出") }
            return
        }
        session.addOutput(output)

        let delegate = CaptureOutputDelegate { [weak self] samples in
            self?.deliverIfAccepting(samples)
        }
        output.setSampleBufferDelegate(delegate, queue: queue)
        session.commitConfiguration()

        captureSession = session
        captureDelegate = delegate
        self.onSamples = onSamples
        session.startRunning()
        DispatchQueue.main.async { completion(session.isRunning, session.isRunning ? nil : "蓝牙麦克风启动失败") }
    }

    private func handleTapBuffer(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        lock.lock()
        let allowed = accepting
        lock.unlock()
        guard allowed else { return }

        guard let copy = copyBuffer(buffer) else { return }
        queue.async { [weak self] in
            self?.convertAndDeliver(copy)
        }
    }

    private func convertAndDeliver(_ input: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = 16_000.0 / max(1, input.format.sampleRate)
        let capacity = AVAudioFrameCount(ceil(Double(input.frameLength) * ratio)) + 256
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var supplied = false
        var error: NSError?
        _ = converter.convert(to: output, error: &error) { _, outStatus in
            if !supplied {
                supplied = true
                outStatus.pointee = .haveData
                return input
            }
            outStatus.pointee = .noDataNow
            return nil
        }
        guard error == nil, output.frameLength > 0, let ptr = output.int16ChannelData?[0] else { return }
        let samples = Array(UnsafeBufferPointer(start: ptr, count: Int(output.frameLength)))
        deliverIfAccepting(samples)
    }

    private func deliverIfAccepting(_ samples: [Int16]) {
        guard !samples.isEmpty else { return }
        lock.lock()
        let allowed = accepting
        lock.unlock()
        guard allowed else { return }
        let handler = onSamples
        DispatchQueue.main.async { handler?(samples) }
    }

    private func teardownOnQueue() {
        if let session = captureSession {
            session.stopRunning()
            captureSession = nil
            captureDelegate = nil
        }
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
        }
        converter = nil
        onSamples = nil
    }

    private func copyBuffer(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength) else {
            return nil
        }
        copy.frameLength = source.frameLength
        let srcList = UnsafeMutableAudioBufferListPointer(source.mutableAudioBufferList)
        let dstList = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        guard srcList.count == dstList.count else { return nil }
        for idx in srcList.indices {
            guard let src = srcList[idx].mData, let dst = dstList[idx].mData else { return nil }
            memcpy(dst, src, Int(min(srcList[idx].mDataByteSize, dstList[idx].mDataByteSize)))
        }
        return copy
    }

    deinit { stop() }
}

private final class CaptureOutputDelegate: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let onSamples: ([Int16]) -> Void

    init(onSamples: @escaping ([Int16]) -> Void) {
        self.onSamples = onSamples
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let frames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frames > 0 else { return }
        var blockBuffer: CMBlockBuffer?
        var list = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &list,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr, let data = list.mBuffers.mData else { return }
        let count = min(frames, Int(list.mBuffers.mDataByteSize) / MemoryLayout<Int16>.size)
        guard count > 0 else { return }
        let samples = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Int16.self), count: count))
        onSamples(samples)
    }
}
