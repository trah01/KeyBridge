import Foundation
import GameController

/// 通过 macOS 原生 GameController 框架监听 Xbox、PS5 DualSense、PS4 DualShock 等手柄（支持后台全局响应）。
@MainActor
final class GamepadMonitor {
    var onDevicesChanged: ([GamepadDeviceInfo]) -> Void = { _ in }
    var onControlEvent: (GamepadControl, ButtonPressPhase) -> Void = { _, _ in }
    var onActiveControlsChanged: (Set<GamepadControl>) -> Void = { _ in }
    var onLeftStickMoved: (Float, Float) -> Void = { _, _ in }
    var onRightStickMoved: (Float, Float) -> Void = { _, _ in }

    private var settings = GamepadSettings()
    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?
    private var batteryTimer: Timer?
    private var digitizers: [ObjectIdentifier: GamepadAnalogDigitizer] = [:]
    private var activeButtonsByController: [ObjectIdentifier: Set<GamepadControl>] = [:]
    private var isStarted = false

    func updateSettings(_ newSettings: GamepadSettings) {
        let wasEnabled = settings.enabled
        settings = newSettings
        if isStarted && wasEnabled != newSettings.enabled {
            if !newSettings.enabled {
                releaseAllControls()
                onLeftStickMoved(0, 0)
                onRightStickMoved(0, 0)
            }
        }
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        // 关键：允许 App 在后台/非激活状态持续接收 Xbox 与 PS5 手柄输入。
        GCController.shouldMonitorBackgroundEvents = true

        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            Task { @MainActor [weak self] in
                self?.attach(controller: controller)
                self?.publishDevices()
            }
        }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let controller = notification.object as? GCController else { return }
            Task { @MainActor [weak self] in
                self?.detach(controller: controller)
                self?.publishDevices()
            }
        }

        for controller in GCController.controllers() {
            attach(controller: controller)
        }
        publishDevices()

        batteryTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.publishDevices()
            }
        }
        AppLogger.shared.write("GAMEPAD monitor_started connected=\(GCController.controllers().count)")
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        if let connectObserver { NotificationCenter.default.removeObserver(connectObserver) }
        if let disconnectObserver { NotificationCenter.default.removeObserver(disconnectObserver) }
        connectObserver = nil
        disconnectObserver = nil
        batteryTimer?.invalidate()
        batteryTimer = nil

        for controller in GCController.controllers() {
            clearHandlers(on: controller)
        }
        releaseAllControls()
        digitizers.removeAll()
        activeButtonsByController.removeAll()
        onLeftStickMoved(0, 0)
        onRightStickMoved(0, 0)
        onDevicesChanged([])
    }

    private func publishDevices() {
        let devices = GCController.controllers().map(GamepadDeviceInfo.from(controller:))
        onDevicesChanged(devices)
    }

    private func attach(controller: GCController) {
        let controllerID = ObjectIdentifier(controller)
        digitizers[controllerID] = GamepadAnalogDigitizer()
        activeButtonsByController[controllerID] = []

        controller.handlerQueue = .main
        guard let pad = controller.extendedGamepad else { return }

        bindButton(pad.buttonA, control: .buttonA, controllerID: controllerID)
        bindButton(pad.buttonB, control: .buttonB, controllerID: controllerID)
        bindButton(pad.buttonX, control: .buttonX, controllerID: controllerID)
        bindButton(pad.buttonY, control: .buttonY, controllerID: controllerID)
        bindButton(pad.leftShoulder, control: .leftShoulder, controllerID: controllerID)
        bindButton(pad.rightShoulder, control: .rightShoulder, controllerID: controllerID)
        bindButton(pad.buttonMenu, control: .buttonMenu, controllerID: controllerID)
        if let options = pad.buttonOptions {
            bindButton(options, control: .buttonOptions, controllerID: controllerID)
        }
        if let l3 = pad.leftThumbstickButton {
            bindButton(l3, control: .leftThumbstickButton, controllerID: controllerID)
        }
        if let r3 = pad.rightThumbstickButton {
            bindButton(r3, control: .rightThumbstickButton, controllerID: controllerID)
        }
        bindButton(pad.dpad.up, control: .dpadUp, controllerID: controllerID)
        bindButton(pad.dpad.down, control: .dpadDown, controllerID: controllerID)
        bindButton(pad.dpad.left, control: .dpadLeft, controllerID: controllerID)
        bindButton(pad.dpad.right, control: .dpadRight, controllerID: controllerID)

        if let dualSense = controller.physicalInputProfile as? GCDualSenseGamepad {
            bindButton(dualSense.touchpadButton, control: .touchpadButton, controllerID: controllerID)
        } else if let dualShock = controller.physicalInputProfile as? GCDualShockGamepad {
            bindButton(dualShock.touchpadButton, control: .touchpadButton, controllerID: controllerID)
        }

        pad.leftTrigger.valueChangedHandler = { [weak self] _, value, _ in
            self?.handleTrigger(.leftTrigger, value: value, controllerID: controllerID)
        }
        pad.rightTrigger.valueChangedHandler = { [weak self] _, value, _ in
            self?.handleTrigger(.rightTrigger, value: value, controllerID: controllerID)
        }

        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.handleLeftStick(x: x, y: y, controllerID: controllerID)
        }
        pad.rightThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.handleRightStick(x: x, y: y, controllerID: controllerID)
        }

        AppLogger.shared.write("GAMEPAD attached name=\(controller.vendorName ?? controller.productCategory)")
    }

    private func detach(controller: GCController) {
        clearHandlers(on: controller)
        let controllerID = ObjectIdentifier(controller)
        if let held = activeButtonsByController.removeValue(forKey: controllerID) {
            for control in held {
                onControlEvent(control, .release)
            }
        }
        if var digitizer = digitizers.removeValue(forKey: controllerID) {
            for edge in digitizer.reset() {
                onControlEvent(edge.control, edge.phase)
            }
        }
        onLeftStickMoved(0, 0)
        onRightStickMoved(0, 0)
        publishActiveControls()
        AppLogger.shared.write("GAMEPAD detached name=\(controller.vendorName ?? controller.productCategory)")
    }

    private func clearHandlers(on controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        pad.buttonA.pressedChangedHandler = nil
        pad.buttonB.pressedChangedHandler = nil
        pad.buttonX.pressedChangedHandler = nil
        pad.buttonY.pressedChangedHandler = nil
        pad.leftShoulder.pressedChangedHandler = nil
        pad.rightShoulder.pressedChangedHandler = nil
        pad.buttonMenu.pressedChangedHandler = nil
        pad.buttonOptions?.pressedChangedHandler = nil
        pad.leftThumbstickButton?.pressedChangedHandler = nil
        pad.rightThumbstickButton?.pressedChangedHandler = nil
        pad.dpad.up.pressedChangedHandler = nil
        pad.dpad.down.pressedChangedHandler = nil
        pad.dpad.left.pressedChangedHandler = nil
        pad.dpad.right.pressedChangedHandler = nil
        pad.leftTrigger.valueChangedHandler = nil
        pad.rightTrigger.valueChangedHandler = nil
        pad.leftThumbstick.valueChangedHandler = nil
        pad.rightThumbstick.valueChangedHandler = nil
        if let dualSense = controller.physicalInputProfile as? GCDualSenseGamepad {
            dualSense.touchpadButton.pressedChangedHandler = nil
        } else if let dualShock = controller.physicalInputProfile as? GCDualShockGamepad {
            dualShock.touchpadButton.pressedChangedHandler = nil
        }
    }

    private func bindButton(
        _ input: GCControllerButtonInput,
        control: GamepadControl,
        controllerID: ObjectIdentifier
    ) {
        input.pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self, self.settings.enabled else { return }
            var set = self.activeButtonsByController[controllerID] ?? []
            let changed: Bool
            if pressed {
                changed = set.insert(control).inserted
            } else {
                changed = set.remove(control) != nil
            }
            guard changed else { return }
            self.activeButtonsByController[controllerID] = set
            self.publishActiveControls()
            self.onControlEvent(control, pressed ? .press : .release)
        }
    }

    private func handleTrigger(_ control: GamepadControl, value: Float, controllerID: ObjectIdentifier) {
        guard settings.enabled else { return }
        var digitizer = digitizers[controllerID] ?? GamepadAnalogDigitizer()
        if let edge = digitizer.updateTrigger(control, value: value) {
            digitizers[controllerID] = digitizer
            publishActiveControls()
            onControlEvent(edge.control, edge.phase)
        }
    }

    private func handleLeftStick(x: Float, y: Float, controllerID: ObjectIdentifier) {
        guard settings.enabled else { return }
        if settings.leftStickMouseEnabled {
            onLeftStickMoved(x, y)
        } else {
            onLeftStickMoved(0, 0)
        }
        var digitizer = digitizers[controllerID] ?? GamepadAnalogDigitizer()
        let edges = digitizer.updateLeftStick(x: x, y: y, digitalEnabled: !settings.leftStickMouseEnabled)
        digitizers[controllerID] = digitizer
        if !edges.isEmpty {
            publishActiveControls()
            for edge in edges {
                onControlEvent(edge.control, edge.phase)
            }
        }
    }

    private func handleRightStick(x: Float, y: Float, controllerID: ObjectIdentifier) {
        guard settings.enabled else { return }
        if settings.rightStickScrollEnabled {
            onRightStickMoved(x, y)
        } else {
            onRightStickMoved(0, 0)
        }
        var digitizer = digitizers[controllerID] ?? GamepadAnalogDigitizer()
        let edges = digitizer.updateRightStick(x: x, y: y, digitalEnabled: !settings.rightStickScrollEnabled)
        digitizers[controllerID] = digitizer
        if !edges.isEmpty {
            publishActiveControls()
            for edge in edges {
                onControlEvent(edge.control, edge.phase)
            }
        }
    }

    private func publishActiveControls() {
        var combined = Set<GamepadControl>()
        for set in activeButtonsByController.values {
            combined.formUnion(set)
        }
        for digitizer in digitizers.values {
            combined.formUnion(digitizer.activeControls)
        }
        onActiveControlsChanged(combined)
    }

    private func releaseAllControls() {
        for (id, held) in activeButtonsByController {
            for control in held { onControlEvent(control, .release) }
            activeButtonsByController[id] = []
        }
        for (id, var digitizer) in digitizers {
            for edge in digitizer.reset() { onControlEvent(edge.control, edge.phase) }
            digitizers[id] = digitizer
        }
        onActiveControlsChanged([])
    }
}
