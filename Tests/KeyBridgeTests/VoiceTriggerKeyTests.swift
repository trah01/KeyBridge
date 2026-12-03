import CoreGraphics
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
}
