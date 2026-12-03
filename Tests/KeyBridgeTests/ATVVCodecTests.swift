import Foundation
import Testing
@testable import KeyBridge

@Suite("ATVV Codec & HID Report Tests")
struct ATVVCodecTests {
    @Test("Parses ATVV v1.0 16kHz capabilities")
    func parseV10Capabilities() {
        let data = Data([0x0B, 0x01, 0x00, 0x02, 0x03, 0x00, 0x78])
        let caps = ATVVCapabilities.parse(data)
        #expect(caps?.version == 0x0100)
        #expect(caps?.selectedCodec == 0x02)
        #expect(caps?.sampleRate == 16_000)
        #expect(caps?.frameSize == 120)
        #expect(ATVVProtocol.supportsAudio(sampleRate: caps?.sampleRate ?? 0))
    }

    @Test("Supports 8kHz capabilities and upsamples audio to 16kHz")
    func parse8kHzCapabilities() {
        let data = Data([0x0B, 0x01, 0x00, 0x01, 0x03, 0x00, 0x78])
        let caps = ATVVCapabilities.parse(data)
        #expect(caps?.sampleRate == 8_000)
        #expect(ATVVProtocol.supportsAudio(sampleRate: caps?.sampleRate ?? 0))
        #expect(PCMPostprocessor.upsample8kTo16k([100, 200, 400]) == [100, 150, 200, 300, 400, 400])
    }

    @Test("Accepts both Xiaomi and Chromecast/G10 voice remotes in BLE candidate policy")
    func bleCandidatePolicyAcceptsXiaomiAndChrome() {
        #expect(RemoteBLECandidatePolicy.isAccepted(name: "Mi RC", advertisedName: nil, hasATVVService: false))
        #expect(RemoteBLECandidatePolicy.isAccepted(name: "Chromecast Remote", advertisedName: nil, hasATVVService: true))
        #expect(RemoteBLECandidatePolicy.isAccepted(name: "Remote G10", advertisedName: nil, hasATVVService: true))
    }

    @Test("ADPCM decodes high-nibble and low-nibble order differently")
    func adpcmNibbleOrder() {
        let input = Data([0x3A, 0xF1, 0x08])
        let highFirst = IMAADPCMDecoder()
        highFirst.lowNibbleFirst = false
        let lowFirst = IMAADPCMDecoder()
        lowFirst.lowNibbleFirst = true

        let outHigh = highFirst.decode(input)
        let outLow = lowFirst.decode(input)
        #expect(outHigh.count == 6)
        #expect(outLow.count == 6)
        #expect(outHigh != outLow)
    }

    @Test("Frame accumulator splits fixed-size frames and retains remainder")
    func frameAccumulator() {
        var acc = ATVVFrameAccumulator()
        let firstBatch = acc.append(Data(repeating: 1, count: 4), frameSize: 6)
        #expect(firstBatch.isEmpty)
        let frames = acc.append(Data(repeating: 2, count: 10), frameSize: 6)
        #expect(frames.count == 2)
        #expect(frames[0].count == 6)
        #expect(frames[1].count == 6)
        #expect(acc.pending.count == 2)
    }

    @Test("Remote HID parser decodes prefixed and raw reports")
    func remoteHIDParser() {
        // 7-byte report with reportID=1 prefix + OK(0x0028) + UP(0x0052) + 0
        let prefixed = Data([0x01, 0x28, 0x00, 0x52, 0x00, 0x00, 0x00])
        let usages = RemoteHIDReportParser.usages(reportID: 1, data: prefixed)
        #expect(usages == [0x28, 0x52])
        #expect(RemoteButton.buttons(for: usages ?? []) == [.ok, .up])

        // Non-report-1 ignored
        #expect(RemoteHIDReportParser.usages(reportID: 2, data: prefixed) == nil)
    }

    @Test("macOS 27 dual-path HID deduplicator drops duplicates within 50ms window")
    func hidDeduplicator() {
        var dedup = HIDReportDeduplicator()
        let key = HIDReportDedupKey(devicePointer: 0x100, reportID: 1, data: Data([0x28, 0x00]))
        let first = dedup.shouldDrop(key: key, timestampNs: 1_000_000_000)
        let second = dedup.shouldDrop(key: key, timestampNs: 1_020_000_000)
        let third = dedup.shouldDrop(key: key, timestampNs: 1_080_000_000)
        #expect(!first)
        #expect(second)
        #expect(!third)
    }
}
