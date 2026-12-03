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

    @Test("Short click 0x08 + 0x00 without 0x04 clears microphoneOpened so subsequent long press succeeds")
    func shortClickWithoutStreamStartDoesNotBlockLongPress() {
        var machine = ATVVControlStateMachine()
        var sentCommands: [Data] = []
        let submit: (Data) -> Bool = { cmd in
            sentCommands.append(cmd)
            return true
        }

        // 1. Capabilities handshake (v1.0, 16kHz)
        let capsActions = machine.handleControl(Data([0x0B, 0x01, 0x00, 0x02, 0x03, 0x00, 0x78]), submitCommand: submit)
        #expect(machine.capabilitiesConfirmed)
        #expect(capsActions.count == 1)

        // 2. User short-clicks voice button -> 0x08 arrives, MIC_OPEN (0x0C 0x00) sent
        let shortClickActions = machine.handleControl(Data([0x08, 0x02]), submitCommand: submit)
        #expect(machine.microphoneOpened)
        #expect(!machine.isStreaming)
        #expect(sentCommands == [Data([0x0C, 0x00])])
        #expect(shortClickActions == [.sendCommand(Data([0x0C, 0x00]), armMicOpenTimeout: true)])

        // 3. Remote immediately aborts with 0x00 before 0x04 AUDIO_START ever arrives
        let abortActions = machine.handleControl(Data([0x00, 0x02]), submitCommand: submit)
        #expect(abortActions.isEmpty)
        #expect(!machine.microphoneOpened)
        #expect(!machine.isStreaming)

        // 4. User now long-presses voice button -> 0x08 MUST send MIC_OPEN again and start streaming on 0x04
        let longPressActions = machine.handleControl(Data([0x08, 0x02]), submitCommand: submit)
        #expect(machine.microphoneOpened)
        #expect(sentCommands.count == 2)
        #expect(longPressActions == [.sendCommand(Data([0x0C, 0x00]), armMicOpenTimeout: true)])

        let startActions = machine.handleControl(Data([0x04, 0x01, 0x02, 0x07]), submitCommand: submit)
        #expect(machine.isStreaming)
        #expect(machine.sessionID == 0x07)
        #expect(startActions == [.startStreaming])
    }

    @Test("Unanswered MIC_OPEN after quick tap recovers via timeout so next long press works")
    func unansweredMicOpenRecoversViaTimeout() {
        var machine = ATVVControlStateMachine()
        var sentCommands: [Data] = []
        let submit: (Data) -> Bool = { cmd in
            sentCommands.append(cmd)
            return true
        }

        _ = machine.handleControl(Data([0x0B, 0x01, 0x00, 0x02, 0x03, 0x00, 0x78]), submitCommand: submit)
        _ = machine.handleControl(Data([0x08]), submitCommand: submit)
        #expect(machine.microphoneOpened)

        // Remote dropped 0x0C after instant tap without sending 0x04 or 0x00
        let timedOut = machine.handleMicOpenTimeout(submitCommand: submit)
        #expect(timedOut)
        #expect(!machine.microphoneOpened)
        #expect(sentCommands.last == Data([0x0D, 0x00]))

        // Subsequent long press succeeds cleanly
        let retry = machine.handleControl(Data([0x08]), submitCommand: submit)
        #expect(machine.microphoneOpened)
        #expect(retry == [.sendCommand(Data([0x0C, 0x00]), armMicOpenTimeout: true)])
    }

    @Test("Distinguishes ATVV 60s firmware timeout (0x00 0x08) from normal button release")
    func parsesStopReason() {
        #expect(ATVVStopReason.parse(Data([0x00, 0x08])) == .remoteTimeout)
        #expect(ATVVStopReason.parse(Data([0x00, 0x02])) == .remoteRelease)
        #expect(ATVVStopReason.parse(Data([0x00])) == .remoteRelease)
    }

    @Test("Recognizes both F5 (0x3E) and legacy i (0x0C) Xiaomi voice HID usages")
    func recognizesBothXiaomiVoiceUsages() {
        #expect(HIDKeyMapper.isVoiceUsage(0x003E))
        #expect(HIDKeyMapper.isVoiceUsage(0x000C))
        #expect(!HIDKeyMapper.isVoiceUsage(0x0028))
    }

    @Test("Dropped 0x00 stop packet does not deadlock subsequent 0x08 voice button press and supports watchdog stop")
    func droppedStopPacketRecoversOnNewPressAndWatchdog() {
        var machine = ATVVControlStateMachine()
        var sentCommands: [Data] = []
        let submit: (Data) -> Bool = { cmd in
            sentCommands.append(cmd)
            return true
        }

        _ = machine.handleControl(Data([0x0B, 0x01, 0x00, 0x02, 0x03, 0x00, 0x78]), submitCommand: submit)
        _ = machine.handleControl(Data([0x08, 0x02]), submitCommand: submit)
        _ = machine.handleControl(Data([0x04, 0x01, 0x02, 0x03]), submitCommand: submit)
        #expect(machine.isStreaming)

        // Simulate lost 0x00 packet over BLE, followed by a brand-new physical voice press sending 0x08:
        let recoveryActions = machine.handleControl(Data([0x08, 0x02]), submitCommand: submit)
        #expect(!machine.isStreaming)
        #expect(machine.microphoneOpened)
        #expect(recoveryActions == [
            .stopStreaming(.remoteRelease),
            .sendCommand(Data([0x0C, 0x00]), armMicOpenTimeout: true),
        ])

        // Start second stream, then simulate post-release inactivity watchdog when 0x00 never arrives:
        _ = machine.handleControl(Data([0x04, 0x01, 0x02, 0x04]), submitCommand: submit)
        #expect(machine.isStreaming)
        let forceStopped = machine.forceStopStaleStream(submitCommand: submit)
        #expect(forceStopped)
        #expect(!machine.isStreaming)
        #expect(!machine.microphoneOpened)
        #expect(sentCommands.last == Data([0x0D, 0x04]))
    }

    @Test("Host proactive microphone open sends 0x0C when HID voice button is held without 0x08")
    func hostProactiveMicrophoneOpenWhenIdle() {
        var machine = ATVVControlStateMachine()
        var sentCommands: [Data] = []
        let submit: (Data) -> Bool = { cmd in
            sentCommands.append(cmd)
            return true
        }

        _ = machine.handleControl(Data([0x0B, 0x01, 0x00, 0x02, 0x03, 0x00, 0x78]), submitCommand: submit)
        let opened = machine.requestHostMicrophoneOpen(submitCommand: submit)
        #expect(opened)
        #expect(machine.microphoneOpened)
        #expect(sentCommands == [Data([0x0C, 0x00])])
    }
}
