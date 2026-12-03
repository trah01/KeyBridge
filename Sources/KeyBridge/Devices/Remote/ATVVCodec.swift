import Foundation

enum ATVVProtocol {
    static let serviceUUID = "AB5E0001-5A21-4F05-BC7D-AF01F617B664"
    static let transmitUUID = "AB5E0002-5A21-4F05-BC7D-AF01F617B664"
    static let audioUUID = "AB5E0003-5A21-4F05-BC7D-AF01F617B664"
    static let controlUUID = "AB5E0004-5A21-4F05-BC7D-AF01F617B664"

    static let getCapabilitiesV10 = Data([0x0A, 0x01, 0x00, 0x00, 0x03, 0x03])

    static func supportsAudio(sampleRate: Double) -> Bool {
        sampleRate == 16_000 || sampleRate == 8_000
    }

    static func microphoneOpen(version: UInt16, codec: UInt8) -> Data {
        if version >= 0x0100 {
            return Data([0x0C, 0x00])
        }
        return Data([0x0C, 0x00, codec])
    }

    static func microphoneClose(version: UInt16, sessionID: UInt8) -> Data {
        if version >= 0x0100 {
            return Data([0x0D, sessionID])
        }
        return Data([0x0D])
    }
}

struct ATVVCapabilities: Equatable {
    let version: UInt16
    let codecs: UInt8
    let interaction: UInt8
    let frameSize: Int
    let selectedCodec: UInt8
    let sampleRate: Double

    static let defaultCapabilities = ATVVCapabilities(
        version: 0x0100,
        codecs: 0x02,
        interaction: 0x03,
        frameSize: 120,
        selectedCodec: 0x02,
        sampleRate: 16_000
    )

    static func parse(_ data: Data) -> ATVVCapabilities? {
        let bytes = Array(data)
        guard bytes.count >= 7, bytes[0] == 0x0B else { return nil }

        let version = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
        var codecs: UInt8
        var interaction: UInt8

        if version >= 0x0100 {
            codecs = bytes[3]
            interaction = bytes[4]
            if codecs == 0, bytes.count >= 9, bytes[4] & 0x03 != 0 {
                codecs = bytes[4]
                interaction = 0x03
            }
        } else {
            guard bytes.count >= 9 else { return nil }
            codecs = bytes[4]
            interaction = 0
        }

        let frameSize = Int(bytes[5]) << 8 | Int(bytes[6])
        let selectedCodec: UInt8 = (codecs & 0x02) != 0 ? 0x02 : 0x01
        return ATVVCapabilities(
            version: version,
            codecs: codecs,
            interaction: interaction,
            frameSize: frameSize == 0 ? 120 : frameSize,
            selectedCodec: selectedCodec,
            sampleRate: selectedCodec == 0x02 ? 16_000 : 8_000
        )
    }
}

/// IMA/DVI ADPCM 解码器（RC001/RC003 为高半字节优先，ARN9 固件为低半字节优先）。
final class IMAADPCMDecoder {
    private static let stepTable = [
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31,
        34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130,
        143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449,
        494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411,
        1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026,
        4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442,
        11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623,
        27086, 29794, 32767,
    ]
    private static let indexTable = [-1, -1, -1, -1, 2, 4, 6, 8]

    private(set) var predictor = 0
    private(set) var stepIndex = 0
    var lowNibbleFirst = false

    func reset(predictor: Int = 0, stepIndex: Int = 0) {
        self.predictor = min(32_767, max(-32_768, predictor))
        self.stepIndex = min(88, max(0, stepIndex))
    }

    func decode(_ data: Data) -> [Int16] {
        var samples: [Int16] = []
        samples.reserveCapacity(data.count * 2)
        for byte in data {
            if lowNibbleFirst {
                samples.append(decodeNibble(Int(byte & 0x0F)))
                samples.append(decodeNibble(Int(byte >> 4)))
            } else {
                samples.append(decodeNibble(Int(byte >> 4)))
                samples.append(decodeNibble(Int(byte & 0x0F)))
            }
        }
        return samples
    }

    private func decodeNibble(_ nibble: Int) -> Int16 {
        let step = Self.stepTable[stepIndex]
        var diff = step >> 3
        if nibble & 1 != 0 { diff += step >> 2 }
        if nibble & 2 != 0 { diff += step >> 1 }
        if nibble & 4 != 0 { diff += step }

        predictor += (nibble & 8) != 0 ? -diff : diff
        predictor = min(32_767, max(-32_768, predictor))
        stepIndex += Self.indexTable[nibble & 7]
        stepIndex = min(88, max(0, stepIndex))
        return Int16(predictor)
    }
}

struct ATVVFrameAccumulator {
    private(set) var pending = Data()

    mutating func append(_ data: Data, frameSize: Int) -> [Data] {
        guard frameSize > 0 else { return [] }
        pending.append(data)
        var frames: [Data] = []
        while pending.count >= frameSize {
            frames.append(pending.prefix(frameSize))
            pending.removeFirst(frameSize)
        }
        return frames
    }

    mutating func reset() {
        pending.removeAll(keepingCapacity: true)
    }
}

enum PCMPostprocessor {
    static func smooth(_ input: [Int16]) -> [Int16] {
        guard input.count >= 3 else { return input }
        var output = input
        for i in 1..<(input.count - 1) {
            let smoothed = (Int(input[i - 1]) + 2 * Int(input[i]) + Int(input[i + 1])) >> 2
            output[i] = Int16(min(32_767, max(-32_768, smoothed)))
        }
        return output
    }

    static func upsample8kTo16k(_ input: [Int16]) -> [Int16] {
        guard !input.isEmpty else { return [] }
        var output: [Int16] = []
        output.reserveCapacity(input.count * 2)
        for index in input.indices {
            let current = Int(input[index])
            output.append(Int16(current))
            if index + 1 < input.count {
                let next = Int(input[index + 1])
                output.append(Int16((current + next) / 2))
            } else {
                output.append(Int16(current))
            }
        }
        return output
    }
}

enum ATVVStopReason: Equatable {
    case remoteRelease
    case remoteTimeout

    static func parse(_ data: Data) -> ATVVStopReason {
        let bytes = Array(data)
        if bytes.count >= 2, bytes[0] == 0x00, bytes[1] == 0x08 {
            return .remoteTimeout
        }
        return .remoteRelease
    }
}

/// ATVV 控制报文确定性状态机：防止短按语音键在未收到 0x04 流开始时永久锁死 `microphoneOpened`。
struct ATVVControlStateMachine {
    enum Action: Equatable {
        case capabilitiesReady(ATVVCapabilities)
        case capabilitiesInvalid
        case capabilitiesUnsupportedSampleRate
        case sendCommand(Data, armMicOpenTimeout: Bool)
        case startStreaming
        case stopStreaming(ATVVStopReason)
        case updateSync(predictor: Int, stepIndex: Int)
    }

    private(set) var capabilities = ATVVCapabilities.defaultCapabilities
    private(set) var capabilitiesConfirmed = false
    private(set) var microphoneOpened = false
    private(set) var isStreaming = false
    private(set) var sessionID: UInt8 = 0

    mutating func reset() {
        capabilities = .defaultCapabilities
        capabilitiesConfirmed = false
        microphoneOpened = false
        isStreaming = false
        sessionID = 0
    }

    mutating func handleControl(_ data: Data, submitCommand: (Data) -> Bool) -> [Action] {
        let bytes = Array(data)
        guard let opcode = bytes.first else { return [] }

        switch opcode {
        case 0x0B:
            guard let parsed = ATVVCapabilities.parse(data) else {
                return [.capabilitiesInvalid]
            }
            guard ATVVProtocol.supportsAudio(sampleRate: parsed.sampleRate) else {
                return [.capabilitiesUnsupportedSampleRate]
            }
            capabilities = parsed
            capabilitiesConfirmed = true
            return [.capabilitiesReady(parsed)]

        case 0x08:
            guard capabilitiesConfirmed else { return [] }
            var actions: [Action] = []
            if isStreaming {
                isStreaming = false
                actions.append(.stopStreaming(.remoteRelease))
            }
            let cmd = ATVVProtocol.microphoneOpen(version: capabilities.version, codec: capabilities.selectedCodec)
            if submitCommand(cmd) {
                microphoneOpened = true
                actions.append(.sendCommand(cmd, armMicOpenTimeout: true))
            }
            return actions

        case 0x04:
            guard capabilitiesConfirmed else { return [] }
            if bytes.count >= 3 {
                let codec = bytes[2]
                capabilities = ATVVCapabilities(
                    version: capabilities.version,
                    codecs: capabilities.codecs,
                    interaction: bytes[1],
                    frameSize: capabilities.frameSize,
                    selectedCodec: codec,
                    sampleRate: codec == 0x02 ? 16_000 : 8_000
                )
            }
            guard ATVVProtocol.supportsAudio(sampleRate: capabilities.sampleRate) else { return [] }
            sessionID = bytes.count >= 4 ? bytes[3] : 0
            guard !isStreaming else { return [] }
            isStreaming = true
            return [.startStreaming]

        case 0x00:
            let reason = ATVVStopReason.parse(data)
            microphoneOpened = false
            guard isStreaming else { return [] }
            isStreaming = false
            return [.stopStreaming(reason)]

        case 0x0A:
            guard bytes.count >= 7 else { return [] }
            let predictorBits = UInt16(bytes[4]) << 8 | UInt16(bytes[5])
            return [.updateSync(predictor: Int(Int16(bitPattern: predictorBits)), stepIndex: Int(bytes[6]))]

        default:
            return []
        }
    }

    mutating func handleMicOpenTimeout(submitCommand: (Data) -> Bool) -> Bool {
        guard microphoneOpened, !isStreaming else { return false }
        microphoneOpened = false
        _ = submitCommand(ATVVProtocol.microphoneClose(version: capabilities.version, sessionID: sessionID))
        return true
    }

    mutating func beginImplicitStreamingIfAllowed() -> Bool {
        guard capabilitiesConfirmed, !isStreaming else { return false }
        isStreaming = true
        return true
    }

    mutating func requestHostMicrophoneOpen(submitCommand: (Data) -> Bool) -> Bool {
        guard capabilitiesConfirmed, !microphoneOpened, !isStreaming else { return false }
        let cmd = ATVVProtocol.microphoneOpen(version: capabilities.version, codec: capabilities.selectedCodec)
        guard submitCommand(cmd) else { return false }
        microphoneOpened = true
        return true
    }

    mutating func forceStopStaleStream(submitCommand: (Data) -> Bool) -> Bool {
        guard isStreaming else { return false }
        isStreaming = false
        microphoneOpened = false
        _ = submitCommand(ATVVProtocol.microphoneClose(version: capabilities.version, sessionID: sessionID))
        return true
    }

    mutating func closeMicrophoneIfNeeded(submitCommand: (Data) -> Bool) {
        guard microphoneOpened || isStreaming else { return }
        _ = submitCommand(ATVVProtocol.microphoneClose(version: capabilities.version, sessionID: sessionID))
        microphoneOpened = false
    }
}
