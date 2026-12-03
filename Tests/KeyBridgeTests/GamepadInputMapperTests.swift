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
