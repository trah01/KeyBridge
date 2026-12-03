import Testing
@testable import KeyBridge

@Suite("Gamepad Input & Style Tests")
struct GamepadInputMapperTests {
    @Test("Classifies Xbox, PS5 DualSense, and generic controllers")
    func styleClassification() {
        #expect(GamepadDeviceInfo.classifyStyle(
            vendorName: "Xbox Wireless Controller",
            productCategory: "Xbox One",
            isDualSense: false,
            isDualShock: false
        ) == .xbox)

        #expect(GamepadDeviceInfo.classifyStyle(
            vendorName: "DualSense Wireless Controller",
            productCategory: "DualSense",
            isDualSense: true,
            isDualShock: false
        ) == .playStation)

        #expect(GamepadDeviceInfo.classifyStyle(
            vendorName: "Generic Pad",
            productCategory: "Extended Gamepad",
            isDualSense: false,
            isDualShock: false
        ) == .generic)
    }

    @Test("Displays style-specific labels for Xbox vs PlayStation")
    func styleLabels() {
        #expect(GamepadControl.buttonA.displayName(style: .xbox) == "A")
        #expect(GamepadControl.buttonA.displayName(style: .playStation) == "× (Cross)")
        #expect(GamepadControl.leftShoulder.displayName(style: .xbox) == "LB")
        #expect(GamepadControl.leftShoulder.displayName(style: .playStation) == "L1")
    }

    @Test("Applies hysteresis to analog triggers to prevent chatter")
    func triggerHysteresis() {
        var digitizer = GamepadAnalogDigitizer()
        let low = digitizer.updateTrigger(.rightTrigger, value: 0.30)
        let press = digitizer.updateTrigger(.rightTrigger, value: 0.50)
        let midHold = digitizer.updateTrigger(.rightTrigger, value: 0.30)
        let release = digitizer.updateTrigger(.rightTrigger, value: 0.20)
        #expect(low == nil)
        #expect(press == GamepadControlEdge(control: .rightTrigger, phase: .press))
        #expect(midHold == nil)
        #expect(release == GamepadControlEdge(control: .rightTrigger, phase: .release))
    }

    @Test("Digitizes left stick with deadzone and releases when disabled")
    func stickDigitization() {
        var digitizer = GamepadAnalogDigitizer()
        let dead = digitizer.updateLeftStick(x: 0.2, y: 0.4, digitalEnabled: true)
        let pushed = digitizer.updateLeftStick(x: 0.8, y: 0.0, digitalEnabled: true)
        let released = digitizer.updateLeftStick(x: 0.8, y: 0.0, digitalEnabled: false)
        #expect(dead.isEmpty)
        #expect(pushed == [GamepadControlEdge(control: .leftStickRight, phase: .press)])
        #expect(released == [GamepadControlEdge(control: .leftStickRight, phase: .release)])
    }

    @Test("Analog stick shaping respects deadzone")
    func stickShaping() {
        #expect(AnalogStickEngine.shapedAxis(0.15, deadzone: 0.22) == 0)
        #expect(AnalogStickEngine.shapedAxis(-0.15, deadzone: 0.22) == 0)
        #expect(AnalogStickEngine.shapedAxis(1.0, deadzone: 0.22) == 1.0)
        #expect(AnalogStickEngine.shapedAxis(-1.0, deadzone: 0.22) == -1.0)
    }
}

@Suite("Remote Hardware Auto-Detection & HID Usage Tests")
struct RemoteHardwareDetectionTests {
    @Test("Classifies Xiaomi, Apple (1st gen vs 2nd/3rd gen), Chrome/G10, and unknown remotes")
    func remoteClassification() {
        let xiaomi = RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x2717,
            productID: 0x32B8,
            product: "Xiaomi RC",
            manufacturer: "Xiaomi",
            primaryUsagePage: 0x01,
            primaryUsage: 0x06
        )
        #expect(xiaomi?.brand == .xiaomi)
        #expect(xiaomi?.preset == .xiaomiStandard)

        let appleTouch = RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x05AC,
            productID: 0x0266,
            product: "Siri Remote",
            manufacturer: "Apple Inc.",
            primaryUsagePage: 0x0C,
            primaryUsage: 0x01
        )
        #expect(appleTouch?.brand == .apple)
        #expect(appleTouch?.preset == .appleTouchSurface)

        let appleRing = RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x05AC,
            productID: 0x0315,
            product: "Siri Remote",
            manufacturer: "Apple Inc.",
            primaryUsagePage: 0x0C,
            primaryUsage: 0x01
        )
        #expect(appleRing?.brand == .apple)
        #expect(appleRing?.preset == .appleClickpad)

        let chrome = RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x18D1,
            productID: 0x9400,
            product: "Chromecast Remote",
            manufacturer: "Google",
            primaryUsagePage: 0x0C,
            primaryUsage: 0x01
        )
        #expect(chrome?.brand == .chrome)
        #expect(chrome?.preset == .chromeGoogleTV)

        let generic = RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x1234,
            productID: 0x5678,
            product: "Living Room TV Remote",
            manufacturer: "Generic",
            primaryUsagePage: 0x0C,
            primaryUsage: 0x01
        )
        #expect(generic?.brand == .generic)
        #expect(generic?.preset == nil)
    }

    @Test("Never hijacks keyboards, trackpads, mice, headphones, or gamepads")
    func excludesNonRemotePeripherals() {
        #expect(RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x05AC,
            productID: 0x0267,
            product: "Magic Keyboard",
            manufacturer: "Apple Inc.",
            primaryUsagePage: 0x0C,
            primaryUsage: 0x01
        ) == nil)

        #expect(RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x05AC,
            productID: 0x0265,
            product: "Magic Trackpad",
            manufacturer: "Apple Inc.",
            primaryUsagePage: 0x0C,
            primaryUsage: 0x01
        ) == nil)

        #expect(RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x05AC,
            productID: 0x2014,
            product: "AirPods Pro",
            manufacturer: "Apple Inc.",
            primaryUsagePage: 0x0C,
            primaryUsage: 0x01
        ) == nil)

        #expect(RemoteHardwareCatalog.classifyHIDDevice(
            vendorID: 0x054C,
            productID: 0x0CE6,
            product: "DualSense Wireless Controller",
            manufacturer: "Sony",
            primaryUsagePage: 0x01,
            primaryUsage: 0x05
        ) == nil)
    }

    @Test("Tracks both bitwise 1-bit HID inputs and Selector Array consumer codes")
    func hidValueTrackerModes() {
        var tracker = RemoteHIDValueTracker()

        // Apple Siri Remote 1-bit clickpad ring & select & back & Siri button
        #expect(tracker.handleValue(
            cookie: 1,
            usagePage: RemoteHIDUsageTable.consumerPage,
            usage: 0x0042,
            logicalMax: 1,
            intValue: 1,
            preset: .appleClickpad
        ) == [.up])
        #expect(tracker.handleValue(
            cookie: 2,
            usagePage: RemoteHIDUsageTable.consumerPage,
            usage: 0x0004,
            logicalMax: 1,
            intValue: 1,
            preset: .appleClickpad
        ) == [.up, .siriOrVoice])
        #expect(tracker.handleValue(
            cookie: 1,
            usagePage: RemoteHIDUsageTable.consumerPage,
            usage: 0x0042,
            logicalMax: 1,
            intValue: 0,
            preset: .appleClickpad
        ) == [.siriOrVoice])
        _ = tracker.reset()

        // Chromecast Selector Array consumer inputs
        #expect(tracker.handleValue(
            cookie: 10,
            usagePage: RemoteHIDUsageTable.consumerPage,
            usage: 0,
            logicalMax: 0x029C,
            intValue: 0x0223,
            preset: .chromeGoogleTV
        ) == [.home])
        #expect(tracker.handleValue(
            cookie: 10,
            usagePage: RemoteHIDUsageTable.consumerPage,
            usage: 0,
            logicalMax: 0x029C,
            intValue: 0,
            preset: .chromeGoogleTV
        ).isEmpty)

        // Relative pointer axis values must never trigger remote buttons
        #expect(tracker.handleValue(
            cookie: 20,
            usagePage: RemoteHIDUsageTable.genericDesktopPage,
            usage: 0x30,
            logicalMax: 127,
            intValue: 0x86,
            isRelative: true,
            preset: .appleTouchSurface
        ).isEmpty)
    }

    @Test("Recognizes Apple Siri Remote 4-way touchpad swipes and smooth scroll deltas")
    func appleTouchpadSwipeAndSmoothScroll() {
        var recognizer = RemoteTouchSwipeRecognizer()

        // Below threshold produces no edge
        #expect(recognizer.updateSwipe(x: 0.2, y: 0.3).isEmpty)

        // Vertical swipe locks onto swipeUp until dropping below releaseThreshold
        #expect(recognizer.updateSwipe(x: 0.2, y: 0.72) == [RemoteTouchEdge(button: .swipeUp, phase: .press)])
        #expect(recognizer.updateSwipe(x: 0.8, y: 0.4) == []) // axis stays locked while magnitude > releaseThreshold
        #expect(recognizer.updateSwipe(x: 0.0, y: 0.1) == [RemoteTouchEdge(button: .swipeUp, phase: .release)])

        // Horizontal swipe right
        #expect(recognizer.updateSwipe(x: 0.65, y: -0.1) == [RemoteTouchEdge(button: .swipeRight, phase: .press)])
        #expect(recognizer.reset() == [RemoteTouchEdge(button: .swipeRight, phase: .release)])

        // Smooth scroll: first contact anchors baseline (nil), subsequent deltas scroll, (0,0) resets
        #expect(recognizer.smoothScrollDelta(x: 0.1, y: 0.2, sensitivity: 5) == nil)
        let delta = recognizer.smoothScrollDelta(x: 0.1, y: 0.4, sensitivity: 5)
        #expect(delta?.deltaY == 18)
        #expect(delta?.deltaX == 0)
        #expect(recognizer.smoothScrollDelta(x: 0, y: 0, sensitivity: 5) == nil)
        #expect(recognizer.smoothScrollDelta(x: 0.5, y: 0.5, sensitivity: 5) == nil)
    }
}
