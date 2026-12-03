import Foundation

struct GamepadControlEdge: Equatable {
    let control: GamepadControl
    let phase: ButtonPressPhase
}

/// 纯逻辑：将模拟扳机（LT/RT、L2/R2）和摇杆轴值带回滞地转换为稳定的按下/抬起数字边沿。
struct GamepadAnalogDigitizer {
    static let triggerPressThreshold: Float = 0.45
    static let triggerReleaseThreshold: Float = 0.25
    static let stickPressThreshold: Float = 0.60
    static let stickReleaseThreshold: Float = 0.35

    private(set) var activeControls: Set<GamepadControl> = []

    mutating func updateTrigger(_ control: GamepadControl, value: Float) -> GamepadControlEdge? {
        let isHeld = activeControls.contains(control)
        if !isHeld && value >= Self.triggerPressThreshold {
            activeControls.insert(control)
            return GamepadControlEdge(control: control, phase: .press)
        }
        if isHeld && value <= Self.triggerReleaseThreshold {
            activeControls.remove(control)
            return GamepadControlEdge(control: control, phase: .release)
        }
        return nil
    }

    mutating func updateLeftStick(x: Float, y: Float, digitalEnabled: Bool) -> [GamepadControlEdge] {
        updateStick(
            x: x,
            y: y,
            digitalEnabled: digitalEnabled,
            up: .leftStickUp,
            down: .leftStickDown,
            left: .leftStickLeft,
            right: .leftStickRight
        )
    }

    mutating func updateRightStick(x: Float, y: Float, digitalEnabled: Bool) -> [GamepadControlEdge] {
        updateStick(
            x: x,
            y: y,
            digitalEnabled: digitalEnabled,
            up: .rightStickUp,
            down: .rightStickDown,
            left: .rightStickLeft,
            right: .rightStickRight
        )
    }

    mutating func reset() -> [GamepadControlEdge] {
        let edges = activeControls.map { GamepadControlEdge(control: $0, phase: .release) }
        activeControls.removeAll()
        return edges
    }

    private mutating func updateStick(
        x: Float,
        y: Float,
        digitalEnabled: Bool,
        up: GamepadControl,
        down: GamepadControl,
        left: GamepadControl,
        right: GamepadControl
    ) -> [GamepadControlEdge] {
        var edges: [GamepadControlEdge] = []
        let targets: [(GamepadControl, Float)] = [
            (up, digitalEnabled ? y : 0),
            (down, digitalEnabled ? -y : 0),
            (right, digitalEnabled ? x : 0),
            (left, digitalEnabled ? -x : 0),
        ]
        for (control, val) in targets {
            let isHeld = activeControls.contains(control)
            if !isHeld && val >= Self.stickPressThreshold {
                activeControls.insert(control)
                edges.append(GamepadControlEdge(control: control, phase: .press))
            } else if isHeld && val <= Self.stickReleaseThreshold {
                activeControls.remove(control)
                edges.append(GamepadControlEdge(control: control, phase: .release))
            }
        }
        return edges
    }
}
