import Foundation
import GameController

/// 通过 macOS 原生 GameController 框架监听手柄（Xbox / PS5 DualSense / PS4）与 Apple Siri Remote MicroGamepad 通道。
@MainActor
final class GamepadMonitor {
    var onDevicesChanged: ([GamepadDeviceInfo]) -> Void = { _ in }
    var onControlEvent: (GamepadControl, ButtonPressPhase) -> Void = { _, _ in }
    var onActiveControlsChanged: (Set<GamepadControl>) -> Void = { _ in }
    var onLeftStickMoved: (Float, Float) -> Void = { _, _ in }
    var onRightStickMoved: (Float, Float) -> Void = { _, _ in }
    var onMicroRemotesChanged: ([ConnectedRemoteInfo]) -> Void = { _ in }
    var onMicroRemoteButtonEvent: (RemoteButton, ButtonPressPhase) -> Void = { _, _ in }
    var onMicroRemoteTouchMoved: (Float, Float, Bool) -> Void = { _, _, _ in }

    private var settings = GamepadSettings()
    private var forceListenEnabled = false
    private var connectObserver: NSObjectProtocol?
    private var disconnectObserver: NSObjectProtocol?
    private var batteryTimer: Timer?
    private var digitizers: [ObjectIdentifier: GamepadAnalogDigitizer] = [:]
    private var activeButtonsByController: [ObjectIdentifier: Set<GamepadControl>] = [:]
    private var activeMicroButtonsByController: [ObjectIdentifier: Set<RemoteButton>] = [:]
    private var isStarted = false

    private var isMonitoringActive: Bool {
        settings.enabled || forceListenEnabled
    }

    func updateSettings(_ newSettings: GamepadSettings) {
        let wasActive = isMonitoringActive
        settings = newSettings
        if isStarted && wasActive != isMonitoringActive && !isMonitoringActive {
            releaseAllControls()
            onLeftStickMoved(0, 0)
            onRightStickMoved(0, 0)
        }
    }

    func setForceListenEnabled(_ enabled: Bool) {
        guard forceListenEnabled != enabled else { return }
        forceListenEnabled = enabled
        if isStarted && !enabled {
            releaseAllControls()
            releaseAllMicroButtons()
            onLeftStickMoved(0, 0)
            onRightStickMoved(0, 0)
        }
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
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
        releaseAllMicroButtons()
        digitizers.removeAll()
        activeButtonsByController.removeAll()
        activeMicroButtonsByController.removeAll()
        onLeftStickMoved(0, 0)
        onRightStickMoved(0, 0)
        onMicroRemoteTouchMoved(0, 0, false)
        onDevicesChanged([])
        onMicroRemotesChanged([])
    }

    private func publishDevices() {
        let controllers = GCController.controllers()
        let gamepads = controllers
            .filter { $0.extendedGamepad != nil }
            .map(GamepadDeviceInfo.from(controller:))
        onDevicesChanged(gamepads)

        let remotes: [ConnectedRemoteInfo] = controllers.compactMap { controller in
            guard isMicroRemote(controller) else { return nil }
            let classified = RemoteHardwareCatalog.classifyMicroGamepad(
                vendorName: controller.vendorName,
                productCategory: controller.productCategory
            )
            let name = (controller.vendorName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
                $0.isEmpty ? nil : $0
            } ?? controller.productCategory
            var batteryPercent: Int?
            if let battery = controller.battery, battery.batteryLevel >= 0 {
                batteryPercent = Int((battery.batteryLevel * 100).rounded())
            }
            return ConnectedRemoteInfo(
                id: "gc_\(ObjectIdentifier(controller).hashValue)",
                name: name,
                brand: classified.brand,
                matchedPreset: classified.preset,
                transport: .microGamepad,
                batteryPercent: batteryPercent,
                isExclusive: false
            )
        }
        onMicroRemotesChanged(remotes)
    }

    private func isMicroRemote(_ controller: GCController) -> Bool {
        guard controller.extendedGamepad == nil, controller.microGamepad != nil else { return false }
        let combined = "\(controller.vendorName ?? "") \(controller.productCategory)".lowercased()
        return combined.contains("remote") || combined.contains("siri") || combined.contains("apple tv")
    }

    private func attach(controller: GCController) {
        let controllerID = ObjectIdentifier(controller)
        controller.handlerQueue = .main

        if let pad = controller.extendedGamepad {
            digitizers[controllerID] = GamepadAnalogDigitizer()
            activeButtonsByController[controllerID] = []
            attachExtendedGamepad(pad, controller: controller, controllerID: controllerID)
            AppLogger.shared.write("GAMEPAD attached name=\(controller.vendorName ?? controller.productCategory)")
        } else if isMicroRemote(controller), let micro = controller.microGamepad {
            activeMicroButtonsByController[controllerID] = []
            micro.reportsAbsoluteDpadValues = false
            bindMicroButton(micro.buttonA, button: .ok, controllerID: controllerID)
            bindMicroButton(micro.buttonX, button: .playPause, controllerID: controllerID)
            bindMicroButton(micro.buttonMenu, button: .back, controllerID: controllerID)
            micro.dpad.valueChangedHandler = { [weak self, weak micro] _, x, y in
                let isClicking = micro?.buttonA.isPressed ?? false
                self?.onMicroRemoteTouchMoved(x, y, isClicking)
            }
            AppLogger.shared.write("MICRO_REMOTE attached name=\(controller.vendorName ?? controller.productCategory)")
        }
    }

    private func attachExtendedGamepad(
        _ pad: GCExtendedGamepad,
        controller: GCController,
        controllerID: ObjectIdentifier
    ) {
        bindButton(pad.buttonA, control: .buttonA, controllerID: controllerID)
        bindButton(pad.buttonB, control: .buttonB, controllerID: controllerID)
        bindButton(pad.buttonX, control: .buttonX, controllerID: controllerID)
        bindButton(pad.buttonY, control: .buttonY, controllerID: controllerID)
        bindButton(pad.leftShoulder, control: .leftShoulder, controllerID: controllerID)
        bindButton(pad.rightShoulder, control: .rightShoulder, controllerID: controllerID)
        bindButton(pad.buttonMenu, control: .buttonMenu, controllerID: controllerID)
        if let options = pad.buttonOptions { bindButton(options, control: .buttonOptions, controllerID: controllerID) }
        if let l3 = pad.leftThumbstickButton { bindButton(l3, control: .leftThumbstickButton, controllerID: controllerID) }
        if let r3 = pad.rightThumbstickButton { bindButton(r3, control: .rightThumbstickButton, controllerID: controllerID) }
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
    }

    private func detach(controller: GCController) {
        clearHandlers(on: controller)
        let controllerID = ObjectIdentifier(controller)
        if let held = activeButtonsByController.removeValue(forKey: controllerID) {
            for control in held { onControlEvent(control, .release) }
        }
        if let heldMicro = activeMicroButtonsByController.removeValue(forKey: controllerID) {
            for button in heldMicro { onMicroRemoteButtonEvent(button, .release) }
        }
        if var digitizer = digitizers.removeValue(forKey: controllerID) {
            for edge in digitizer.reset() { onControlEvent(edge.control, edge.phase) }
        }
        onLeftStickMoved(0, 0)
        onRightStickMoved(0, 0)
        onMicroRemoteTouchMoved(0, 0, false)
        publishActiveControls()
    }

    private func clearHandlers(on controller: GCController) {
        if let pad = controller.extendedGamepad {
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
        if controller.extendedGamepad == nil, let micro = controller.microGamepad {
            micro.buttonA.pressedChangedHandler = nil
            micro.buttonX.pressedChangedHandler = nil
            micro.buttonMenu.pressedChangedHandler = nil
            micro.dpad.valueChangedHandler = nil
        }
    }

    private func bindButton(
        _ input: GCControllerButtonInput,
        control: GamepadControl,
        controllerID: ObjectIdentifier
    ) {
        input.pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self, self.isMonitoringActive else { return }
            var set = self.activeButtonsByController[controllerID] ?? []
            let changed = pressed ? set.insert(control).inserted : (set.remove(control) != nil)
            guard changed else { return }
            self.activeButtonsByController[controllerID] = set
            self.publishActiveControls()
            self.onControlEvent(control, pressed ? .press : .release)
        }
    }

    private func bindMicroButton(
        _ input: GCControllerButtonInput,
        button: RemoteButton,
        controllerID: ObjectIdentifier
    ) {
        input.pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self else { return }
            var set = self.activeMicroButtonsByController[controllerID] ?? []
            let changed = pressed ? set.insert(button).inserted : (set.remove(button) != nil)
            guard changed else { return }
            self.activeMicroButtonsByController[controllerID] = set
            self.onMicroRemoteButtonEvent(button, pressed ? .press : .release)
        }
    }

    private func handleTrigger(_ control: GamepadControl, value: Float, controllerID: ObjectIdentifier) {
        guard isMonitoringActive else { return }
        var digitizer = digitizers[controllerID] ?? GamepadAnalogDigitizer()
        if let edge = digitizer.updateTrigger(control, value: value) {
            digitizers[controllerID] = digitizer
            publishActiveControls()
            onControlEvent(edge.control, edge.phase)
        }
    }

    private func handleLeftStick(x: Float, y: Float, controllerID: ObjectIdentifier) {
        guard isMonitoringActive else { return }
        onLeftStickMoved((settings.leftStickMouseEnabled && !forceListenEnabled) ? x : 0, (settings.leftStickMouseEnabled && !forceListenEnabled) ? y : 0)
        var digitizer = digitizers[controllerID] ?? GamepadAnalogDigitizer()
        let edges = digitizer.updateLeftStick(x: x, y: y, digitalEnabled: forceListenEnabled || !settings.leftStickMouseEnabled)
        digitizers[controllerID] = digitizer
        if !edges.isEmpty {
            publishActiveControls()
            for edge in edges { onControlEvent(edge.control, edge.phase) }
        }
    }

    private func handleRightStick(x: Float, y: Float, controllerID: ObjectIdentifier) {
        guard isMonitoringActive else { return }
        onRightStickMoved((settings.rightStickScrollEnabled && !forceListenEnabled) ? x : 0, (settings.rightStickScrollEnabled && !forceListenEnabled) ? y : 0)
        var digitizer = digitizers[controllerID] ?? GamepadAnalogDigitizer()
        let edges = digitizer.updateRightStick(x: x, y: y, digitalEnabled: forceListenEnabled || !settings.rightStickScrollEnabled)
        digitizers[controllerID] = digitizer
        if !edges.isEmpty {
            publishActiveControls()
            for edge in edges { onControlEvent(edge.control, edge.phase) }
        }
    }

    private func publishActiveControls() {
        var combined = Set<GamepadControl>()
        for set in activeButtonsByController.values { combined.formUnion(set) }
        for digitizer in digitizers.values { combined.formUnion(digitizer.activeControls) }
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

    private func releaseAllMicroButtons() {
        for (id, held) in activeMicroButtonsByController {
            for button in held { onMicroRemoteButtonEvent(button, .release) }
            activeMicroButtonsByController[id] = []
        }
    }
}
