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

struct RemoteTouchEdge: Equatable {
    let button: RemoteButton
    let phase: ButtonPressPhase
}

/// 纯逻辑：基于 GCMicroGamepad 相对触控位移识别 Apple Siri Remote 四向轻扫或像素级平滑滚动。
struct RemoteTouchSwipeRecognizer {
    static let pressThreshold: Float = 0.52
    static let releaseThreshold: Float = 0.24

    private(set) var activeSwipe: RemoteButton?
    private var previousTouch: (x: Float, y: Float)?

    mutating func updateSwipe(x: Float, y: Float) -> [RemoteTouchEdge] {
        let magnitude = max(abs(x), abs(y))
        if let active = activeSwipe {
            guard magnitude <= Self.releaseThreshold else { return [] }
            activeSwipe = nil
            return [RemoteTouchEdge(button: active, phase: .release)]
        }

        guard magnitude >= Self.pressThreshold else { return [] }
        let direction: RemoteButton
        if abs(y) >= abs(x) {
            direction = y >= 0 ? .swipeUp : .swipeDown
        } else {
            direction = x >= 0 ? .swipeRight : .swipeLeft
        }
        activeSwipe = direction
        return [RemoteTouchEdge(button: direction, phase: .press)]
    }

    mutating func smoothScrollDelta(x: Float, y: Float, sensitivity: Double) -> (deltaX: Int32, deltaY: Int32)? {
        if x == 0 && y == 0 {
            previousTouch = nil
            return nil
        }
        guard let prev = previousTouch else {
            previousTouch = (x, y)
            return nil
        }

        let dx = Double(x - prev.x)
        let dy = Double(y - prev.y)
        previousTouch = (x, y)

        let clampedSensitivity = max(1, min(10, sensitivity))
        let scrollY = Int32((dy * clampedSensitivity * 18.0).rounded())
        let scrollX = Int32((-dx * clampedSensitivity * 15.0).rounded())
        guard abs(scrollX) >= 1 || abs(scrollY) >= 1 else { return nil }
        return (scrollX, scrollY)
    }

    mutating func mouseMoveDelta(x: Float, y: Float, sensitivity: Double) -> (deltaX: Double, deltaY: Double)? {
        if x == 0 && y == 0 {
            previousTouch = nil
            return nil
        }
        guard let prev = previousTouch else {
            previousTouch = (x, y)
            return nil
        }

        let dx = Double(x - prev.x)
        let dy = Double(y - prev.y)
        previousTouch = (x, y)

        let clampedSensitivity = max(1, min(10, sensitivity))
        let moveX = dx * clampedSensitivity * 34.0
        // MicroGamepad Y 轴向上为正，CoreGraphics 光标 Y 轴向下为正。
        let moveY = -dy * clampedSensitivity * 34.0
        guard abs(moveX) >= 0.4 || abs(moveY) >= 0.4 else { return nil }
        return (moveX, moveY)
    }

    mutating func reset() -> [RemoteTouchEdge] {
        previousTouch = nil
        guard let active = activeSwipe else { return [] }
        activeSwipe = nil
        return [RemoteTouchEdge(button: active, phase: .release)]
    }
}
