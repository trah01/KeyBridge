import Testing
@testable import KeyBridge

@Suite("Gesture Recognizer Tests")
struct GestureRecognizerTests {
    @Test("Triggers immediately on press and starts repeat when no double/long configured")
    func immediateSingleWithRepeat() {
        var recognizer = GestureRecognizer<RemoteButton>()
        let downCmds = recognizer.handle(
            .press,
            control: .up,
            recognizesDoubleClick: false,
            recognizesLongPress: false,
            allowsImmediateRepeat: true
        )
        #expect(downCmds == [.trigger(.up, .singleClick), .startRepeat(.up)])

        let upCmds = recognizer.handle(
            .release,
            control: .up,
            recognizesDoubleClick: false,
            recognizesLongPress: false,
            allowsImmediateRepeat: true
        )
        #expect(upCmds == [.stopRepeat(.up)])
    }

    @Test("Recognizes double click within timeout window")
    func doubleClickRecognition() {
        var recognizer = GestureRecognizer<RemoteButton>()
        let c1 = recognizer.press(.ok, recognizesDoubleClick: true, recognizesLongPress: false, allowsImmediateRepeat: false)
        let c2 = recognizer.release(.ok)
        let c3 = recognizer.press(.ok, recognizesDoubleClick: true, recognizesLongPress: false, allowsImmediateRepeat: false)
        let c4 = recognizer.release(.ok)
        #expect(c1.isEmpty)
        #expect(c2 == [.scheduleDoubleClickTimeout(.ok)])
        #expect(c3 == [.cancelDoubleClickTimeout(.ok)])
        #expect(c4 == [.trigger(.ok, .doubleClick)])
    }

    @Test("Falls back to single click when double click times out")
    func singleClickAfterTimeout() {
        var recognizer = GestureRecognizer<RemoteButton>()
        _ = recognizer.press(.ok, recognizesDoubleClick: true, recognizesLongPress: false, allowsImmediateRepeat: false)
        _ = recognizer.release(.ok)
        let timedOut = recognizer.doubleClickTimedOut(.ok)
        #expect(timedOut == [.trigger(.ok, .singleClick)])
    }

    @Test("Long press fires on timeout and suppresses single click on release")
    func longPressRecognition() {
        var recognizer = GestureRecognizer<RemoteButton>()
        let down = recognizer.press(.menu, recognizesDoubleClick: false, recognizesLongPress: true, allowsImmediateRepeat: false)
        let longFired = recognizer.longPressTimedOut(.menu)
        let up = recognizer.release(.menu)
        #expect(down == [.scheduleLongPressTimeout(.menu)])
        #expect(longFired == [.trigger(.menu, .longPress)])
        #expect(up == [.cancelLongPressTimeout(.menu)])
    }
}
