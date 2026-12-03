import Foundation

enum ButtonPressPhase: Equatable {
    case press
    case release
}

/// 纯状态机：识别单击、双击与长按，支持零延迟直发（未配置双击/长按时按下即可响应或连发）。
struct GestureRecognizer<Control: Hashable> {
    enum Command: Equatable {
        case scheduleDoubleClickTimeout(Control)
        case cancelDoubleClickTimeout(Control)
        case scheduleLongPressTimeout(Control)
        case cancelLongPressTimeout(Control)
        case startRepeat(Control)
        case stopRepeat(Control)
        case trigger(Control, ButtonTrigger)
    }

    private struct State {
        var isPressed: Bool = true
        var isSecondPress: Bool = false
        var waitingForSecondPress: Bool = false
        var longPressTriggered: Bool = false
        var immediateTriggered: Bool = false
        let recognizesDoubleClick: Bool
        let recognizesLongPress: Bool
        let allowsImmediateRepeat: Bool
    }

    private var states: [Control: State] = [:]

    func isPressed(_ control: Control) -> Bool {
        states[control]?.isPressed == true
    }

    mutating func handle(
        _ phase: ButtonPressPhase,
        control: Control,
        recognizesDoubleClick: Bool,
        recognizesLongPress: Bool,
        allowsImmediateRepeat: Bool
    ) -> [Command] {
        switch phase {
        case .press:
            return press(
                control,
                recognizesDoubleClick: recognizesDoubleClick,
                recognizesLongPress: recognizesLongPress,
                allowsImmediateRepeat: allowsImmediateRepeat
            )
        case .release:
            return release(control)
        }
    }

    mutating func press(
        _ control: Control,
        recognizesDoubleClick: Bool,
        recognizesLongPress: Bool,
        allowsImmediateRepeat: Bool
    ) -> [Command] {
        if var state = states[control] {
            guard state.waitingForSecondPress else { return [] }
            state.isPressed = true
            state.isSecondPress = true
            state.waitingForSecondPress = false
            states[control] = state

            var commands: [Command] = [.cancelDoubleClickTimeout(control)]
            if state.recognizesLongPress {
                commands.append(.scheduleLongPressTimeout(control))
            }
            return commands
        }

        // 未配置双击和长按时，按下立即触发（手感最干脆，且支持长按连发）。
        if !recognizesDoubleClick && !recognizesLongPress {
            var state = State(
                recognizesDoubleClick: false,
                recognizesLongPress: false,
                allowsImmediateRepeat: allowsImmediateRepeat
            )
            state.immediateTriggered = true
            states[control] = state
            var commands: [Command] = [.trigger(control, .singleClick)]
            if allowsImmediateRepeat {
                commands.append(.startRepeat(control))
            }
            return commands
        }

        let state = State(
            recognizesDoubleClick: recognizesDoubleClick,
            recognizesLongPress: recognizesLongPress,
            allowsImmediateRepeat: allowsImmediateRepeat
        )
        states[control] = state
        return recognizesLongPress ? [.scheduleLongPressTimeout(control)] : []
    }

    mutating func release(_ control: Control) -> [Command] {
        guard var state = states[control], state.isPressed else { return [] }
        state.isPressed = false

        var commands: [Command] = []
        if state.allowsImmediateRepeat {
            commands.append(.stopRepeat(control))
        }
        if state.recognizesLongPress {
            commands.append(.cancelLongPressTimeout(control))
        }
        if state.immediateTriggered || state.longPressTriggered {
            states.removeValue(forKey: control)
            return commands
        }
        if state.isSecondPress {
            states.removeValue(forKey: control)
            commands.append(.trigger(control, .doubleClick))
            return commands
        }
        if state.recognizesDoubleClick {
            state.waitingForSecondPress = true
            states[control] = state
            commands.append(.scheduleDoubleClickTimeout(control))
            return commands
        }

        states.removeValue(forKey: control)
        commands.append(.trigger(control, .singleClick))
        return commands
    }

    mutating func doubleClickTimedOut(_ control: Control) -> [Command] {
        guard let state = states[control], state.waitingForSecondPress, !state.isPressed else {
            return []
        }
        states.removeValue(forKey: control)
        return [.trigger(control, .singleClick)]
    }

    mutating func longPressTimedOut(_ control: Control) -> [Command] {
        guard var state = states[control], state.isPressed, state.recognizesLongPress else {
            return []
        }
        state.longPressTriggered = true
        states[control] = state
        return [.trigger(control, .longPress)]
    }

    mutating func reset() -> [Command] {
        var commands: [Command] = []
        for (control, state) in states {
            if state.allowsImmediateRepeat { commands.append(.stopRepeat(control)) }
            if state.recognizesLongPress { commands.append(.cancelLongPressTimeout(control)) }
            if state.waitingForSecondPress { commands.append(.cancelDoubleClickTimeout(control)) }
        }
        states.removeAll()
        return commands
    }
}
