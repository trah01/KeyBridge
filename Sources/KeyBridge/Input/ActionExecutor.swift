import Foundation

/// 统一管理遥控器与手柄的按键手势定时、60Hz 连续光标/滚动、虚拟鼠标模式、多步组合动作与派发（全部在主线程执行）。
@MainActor
final class ActionExecutor {
    var resolveBinding: (InputControl) -> ButtonGestureBinding = { _ in ButtonGestureBinding() }
    var timingProvider: () -> GestureTimingSettings = { GestureTimingSettings() }
    var onSwitchProfile: () -> Void = {}
    var onActivateProfile: (UUID) -> Void = { _ in }
    var onVoiceHoldChanged: (InputControl, Bool) -> Void = { _, _ in }
    var onVoiceToggle: () -> Void = {}
    var onHUDNavigationIntercept: (InputControl, ButtonPressPhase) -> Bool = { _, _ in false }
    var onMouseModeChanged: (Bool) -> Void = { _ in }
    var onLeftDragStateChanged: (Bool) -> Void = { _ in }

    private(set) var isMouseModeActive: Bool = false

    private var recognizer = GestureRecognizer<InputControl>()
    private let motionEngine = ButtonMotionEngine()
    private var doubleClickTimers: [InputControl: DispatchWorkItem] = [:]
    private var longPressTimers: [InputControl: DispatchWorkItem] = [:]
    private var repeatTimers: [InputControl: DispatchSourceTimer] = [:]
    private var heldVoiceControls: Set<InputControl> = []
    private var sequenceTask: Task<Void, Never>?

    func toggleMouseMode() {
        setMouseMode(!isMouseModeActive)
    }

    func setMouseMode(_ enabled: Bool) {
        guard isMouseModeActive != enabled else { return }
        isMouseModeActive = enabled
        motionEngine.stopAll()
        MouseInjector.releaseLeftButtonIfHeld()
        onMouseModeChanged(enabled)
    }

    func handle(control: InputControl, phase: ButtonPressPhase) {
        // 如果方案切换 HUD 正在显示，允许方向键/确定键直接在 HUD 中导航选择。
        if onHUDNavigationIntercept(control, phase) {
            return
        }

        let binding = effectiveBinding(for: control)

        if isMouseModeActive {
            let command = VirtualMouseModeMapper.command(for: control, binding: binding)
            if handleVirtualMouseCommand(command, control: control, phase: phase) {
                return
            }
        }

        // 若该键的单击直接绑定为「语音输入」，且没有双击/长按冲突，则按住即说、松手即停。
        if binding.singleClick == .triggerVoice && !binding.doubleClick.isConfigured && !binding.longPress.isConfigured {
            handleDirectVoiceControl(control, phase: phase)
            return
        }

        // 若该键单击直接绑定为光标移动或平滑滚动，且无双击/长按冲突，走 60Hz 丝滑连续运动引擎。
        if !binding.doubleClick.isConfigured && !binding.longPress.isConfigured {
            if let vec = binding.singleClick.continuousCursorVector {
                switch phase {
                case .press: motionEngine.beginCursorMove(control: control, dx: vec.dx, dy: vec.dy)
                case .release: motionEngine.endMotion(for: control)
                }
                return
            }
            if let scroll = binding.singleClick.continuousSmoothScroll {
                switch phase {
                case .press: motionEngine.beginSmoothScroll(control: control, action: scroll)
                case .release: motionEngine.endMotion(for: control)
                }
                return
            }
        }

        let commands = recognizer.handle(
            phase,
            control: control,
            recognizesDoubleClick: binding.doubleClick.isConfigured,
            recognizesLongPress: binding.longPress.isConfigured,
            allowsImmediateRepeat: binding.singleClick.allowsRepeat
        )
        execute(commands: commands)
    }

    func cancelAll() {
        sequenceTask?.cancel()
        sequenceTask = nil
        motionEngine.stopAll()
        MouseInjector.releaseLeftButtonIfHeld()

        let voiceControls = heldVoiceControls
        heldVoiceControls.removeAll()
        for control in voiceControls {
            onVoiceHoldChanged(control, false)
        }
        let commands = recognizer.reset()
        execute(commands: commands)
        doubleClickTimers.values.forEach { $0.cancel() }
        doubleClickTimers.removeAll()
        longPressTimers.values.forEach { $0.cancel() }
        longPressTimers.removeAll()
        repeatTimers.values.forEach { $0.cancel() }
        repeatTimers.removeAll()
    }

    private func effectiveBinding(for control: InputControl) -> ButtonGestureBinding {
        var binding = resolveBinding(control)
        if isMouseModeActive,
           (control == .remote(.ok) || control == .gamepad(.buttonA)),
           binding.containsAction({ $0 == .toggleMouseMode }),
           binding.singleClick != .toggleMouseMode {
            binding.singleClick = .preset(.mouseLeftClick)
        }
        return binding
    }

    private func handleVirtualMouseCommand(
        _ command: VirtualMouseCommand,
        control: InputControl,
        phase: ButtonPressPhase
    ) -> Bool {
        switch command {
        case .cursorMove(let dx, let dy):
            switch phase {
            case .press: motionEngine.beginCursorMove(control: control, dx: dx, dy: dy)
            case .release: motionEngine.endMotion(for: control)
            }
            return true
        case .leftButton:
            MouseInjector.setVirtualLeftButton(pressed: phase == .press)
            return true
        case .rightClick:
            if phase == .press {
                _ = MouseInjector.performClick(MouseClickAction(kind: .rightClick))
            }
            return true
        case .smoothScroll(let direction):
            switch phase {
            case .press:
                motionEngine.beginSmoothScroll(
                    control: control,
                    action: MouseScrollAction(direction: direction, mode: .smoothPixel, amount: 4)
                )
            case .release:
                motionEngine.endMotion(for: control)
            }
            return true
        case .toggleLeftRightPane:
            if phase == .press {
                _ = MouseInjector.moveCursor(to: .windowRegion(.toggleLeftRight))
            }
            return true
        case .passthrough:
            return false
        }
    }

    private func handleDirectVoiceControl(_ control: InputControl, phase: ButtonPressPhase) {
        switch phase {
        case .press:
            guard heldVoiceControls.insert(control).inserted else { return }
            onVoiceHoldChanged(control, true)
        case .release:
            guard heldVoiceControls.remove(control) != nil else { return }
            onVoiceHoldChanged(control, false)
        }
    }

    private func execute(commands: [GestureRecognizer<InputControl>.Command]) {
        let timing = timingProvider()
        for command in commands {
            switch command {
            case .scheduleDoubleClickTimeout(let control):
                doubleClickTimers[control]?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.doubleClickTimers.removeValue(forKey: control)
                    let next = self.recognizer.doubleClickTimedOut(control)
                    self.execute(commands: next)
                }
                doubleClickTimers[control] = item
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + .milliseconds(timing.doubleClickWindowMs),
                    execute: item
                )

            case .cancelDoubleClickTimeout(let control):
                doubleClickTimers.removeValue(forKey: control)?.cancel()

            case .scheduleLongPressTimeout(let control):
                longPressTimers[control]?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.longPressTimers.removeValue(forKey: control)
                    let next = self.recognizer.longPressTimedOut(control)
                    self.execute(commands: next)
                }
                longPressTimers[control] = item
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + .milliseconds(timing.longPressThresholdMs),
                    execute: item
                )

            case .cancelLongPressTimeout(let control):
                longPressTimers.removeValue(forKey: control)?.cancel()

            case .startRepeat(let control):
                startRepeatTimer(for: control, timing: timing)

            case .stopRepeat(let control):
                repeatTimers.removeValue(forKey: control)?.cancel()

            case .trigger(let control, let trigger):
                let action = effectiveBinding(for: control)[trigger]
                perform(action: action)
            }
        }
    }

    private func startRepeatTimer(for control: InputControl, timing: GestureTimingSettings) {
        repeatTimers.removeValue(forKey: control)?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now() + .milliseconds(timing.repeatInitialDelayMs),
            repeating: .milliseconds(timing.repeatIntervalMs),
            leeway: .milliseconds(10)
        )
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let action = self.effectiveBinding(for: control).singleClick
            guard action.allowsRepeat else {
                self.repeatTimers.removeValue(forKey: control)?.cancel()
                return
            }
            self.perform(action: action)
        }
        repeatTimers[control] = timer
        timer.resume()
    }

    private func perform(action: MappedAction) {
        switch action {
        case .none:
            break
        case .preset(.mouseLeftHoldToggle):
            let held = MouseInjector.toggleLeftButtonHold()
            onLeftDragStateChanged(held)
        case .preset(let preset):
            _ = KeyInjector.performPreset(preset)
        case .shortcut(let shortcut):
            _ = KeyInjector.postShortcut(shortcut)
        case .openApp(let app):
            KeyInjector.openApplication(app)
        case .switchProfile:
            onSwitchProfile()
        case .activateProfile(let id):
            onActivateProfile(id)
        case .triggerVoice:
            onVoiceToggle()
        case .mouseClick(let click):
            _ = MouseInjector.performClick(click)
        case .mouseScroll(let scroll):
            _ = MouseInjector.performScroll(scroll)
        case .actionSequence(let sequence):
            runSequence(sequence)
        case .toggleMouseMode:
            toggleMouseMode()
        }
    }

    private func runSequence(_ sequence: ActionSequence) {
        sequenceTask?.cancel()
        guard !sequence.steps.isEmpty else { return }
        sequenceTask = Task { @MainActor in
            for step in sequence.steps {
                guard !Task.isCancelled else { return }
                switch step.payload {
                case .preset(.mouseLeftHoldToggle):
                    let held = MouseInjector.toggleLeftButtonHold()
                    onLeftDragStateChanged(held)
                case .preset(let preset):
                    _ = KeyInjector.performPreset(preset)
                case .shortcut(let shortcut):
                    _ = KeyInjector.postShortcut(shortcut)
                case .mouseClick(let click):
                    _ = MouseInjector.performClick(click)
                case .mouseScroll(let scroll):
                    _ = MouseInjector.performScroll(scroll, useSmoothTapBurst: false)
                case .delayMs(let ms):
                    let clamped = UInt64(min(max(ms, 20), 3000))
                    try? await Task.sleep(nanoseconds: clamped * 1_000_000)
                }
            }
        }
    }
}
