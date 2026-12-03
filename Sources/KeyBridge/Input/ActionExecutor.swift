import Foundation

/// 统一管理遥控器与手柄的按键手势定时、按住连发与动作派发（全部在主线程执行）。
@MainActor
final class ActionExecutor {
    var resolveBinding: (InputControl) -> ButtonGestureBinding = { _ in ButtonGestureBinding() }
    var timingProvider: () -> GestureTimingSettings = { GestureTimingSettings() }
    var onSwitchProfile: () -> Void = {}
    var onActivateProfile: (UUID) -> Void = { _ in }
    var onVoiceHoldChanged: (InputControl, Bool) -> Void = { _, _ in }
    var onVoiceToggle: () -> Void = {}
    var onHUDNavigationIntercept: (InputControl, ButtonPressPhase) -> Bool = { _, _ in false }

    private var recognizer = GestureRecognizer<InputControl>()
    private var doubleClickTimers: [InputControl: DispatchWorkItem] = [:]
    private var longPressTimers: [InputControl: DispatchWorkItem] = [:]
    private var repeatTimers: [InputControl: DispatchSourceTimer] = [:]
    private var heldVoiceControls: Set<InputControl> = []

    func handle(control: InputControl, phase: ButtonPressPhase) {
        // 如果方案切换 HUD 正在显示，允许方向键/确定键直接在 HUD 中导航选择。
        if onHUDNavigationIntercept(control, phase) {
            return
        }

        let binding = resolveBinding(control)

        // 若该键的单击直接绑定为「语音输入」，且没有双击/长按冲突，则按住即说、松手即停。
        if binding.singleClick == .triggerVoice && !binding.doubleClick.isConfigured && !binding.longPress.isConfigured {
            handleDirectVoiceControl(control, phase: phase)
            return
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
                let action = resolveBinding(control)[trigger]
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
            let action = self.resolveBinding(control).singleClick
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
        }
    }
}
