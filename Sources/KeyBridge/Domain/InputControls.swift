import Foundation

enum ControllerKind: String, CaseIterable, Codable, Identifiable {
    case remote
    case gamepad

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .remote: return L10n.tr("遥控器", "Remote")
        case .gamepad: return L10n.tr("手柄", "Gamepad")
        }
    }

    var systemImage: String {
        switch self {
        case .remote: return "av.remote"
        case .gamepad: return "gamecontroller"
        }
    }
}

enum GamepadStyle: String, Codable, Equatable {
    case xbox
    case playStation
    case generic

    var displayName: String {
        switch self {
        case .xbox: return "Xbox"
        case .playStation: return "PlayStation"
        case .generic: return L10n.tr("通用手柄", "Generic")
        }
    }
}

enum GamepadControlGroup: String, CaseIterable, Identifiable {
    case faceButtons
    case dpad
    case shoulders
    case systemAndThumbsticks
    case leftStick
    case rightStick

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .faceButtons: return L10n.tr("动作键", "Face Buttons")
        case .dpad: return L10n.tr("十字键", "D-Pad")
        case .shoulders: return L10n.tr("肩键与扳机", "Shoulders & Triggers")
        case .systemAndThumbsticks: return L10n.tr("功能与摇杆按压", "System & Thumbsticks")
        case .leftStick: return L10n.tr("左摇杆方向", "Left Stick Directions")
        case .rightStick: return L10n.tr("右摇杆方向", "Right Stick Directions")
        }
    }
}

/// 小米蓝牙语音遥控器（RC001 / RC003）普通实体按键（语音键 F5 走独立语音链路）。
enum RemoteButton: String, CaseIterable, Codable, Identifiable, Hashable {
    case power
    case up
    case down
    case left
    case right
    case ok
    case back
    case home
    case menu
    case tv
    case volumeUp = "volume_up"
    case volumeDown = "volume_down"

    var id: String { rawValue }

    var hidUsage: UInt16 {
        switch self {
        case .power: return 0x66
        case .up: return 0x52
        case .down: return 0x51
        case .left: return 0x50
        case .right: return 0x4F
        case .ok: return 0x28
        case .back: return 0xF1
        case .home: return 0x4A
        case .menu: return 0x65
        case .tv: return 0x35
        case .volumeUp: return 0x80
        case .volumeDown: return 0x81
        }
    }

    var displayName: String {
        switch self {
        case .power: return L10n.tr("电源", "Power")
        case .up: return L10n.tr("方向上", "Up")
        case .down: return L10n.tr("方向下", "Down")
        case .left: return L10n.tr("方向左", "Left")
        case .right: return L10n.tr("方向右", "Right")
        case .ok: return L10n.tr("确定 (OK)", "OK")
        case .back: return L10n.tr("返回", "Back")
        case .home: return L10n.tr("主页", "Home")
        case .menu: return L10n.tr("菜单", "Menu")
        case .tv: return "TV"
        case .volumeUp: return L10n.tr("音量 +", "Volume +")
        case .volumeDown: return L10n.tr("音量 −", "Volume −")
        }
    }

    var shortLabel: String {
        switch self {
        case .power: return L10n.tr("电源", "Power")
        case .up: return L10n.tr("上", "Up")
        case .down: return L10n.tr("下", "Down")
        case .left: return L10n.tr("左", "Left")
        case .right: return L10n.tr("右", "Right")
        case .ok: return "OK"
        case .back: return L10n.tr("返回", "Back")
        case .home: return L10n.tr("主页", "Home")
        case .menu: return L10n.tr("菜单", "Menu")
        case .tv: return "TV"
        case .volumeUp: return L10n.tr("音量+", "Vol+")
        case .volumeDown: return L10n.tr("音量−", "Vol−")
        }
    }

    var systemImage: String {
        switch self {
        case .power: return "power"
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .ok: return "circle.circle"
        case .back: return "arrow.uturn.backward"
        case .home: return "house"
        case .menu: return "line.3.horizontal"
        case .tv: return "tv"
        case .volumeUp: return "speaker.plus"
        case .volumeDown: return "speaker.minus"
        }
    }

    var nativeEvents: Set<RemoteNativeEvent> {
        switch self {
        case .ok: return [.keyboard(keyCode: 36)]
        case .tv: return [.keyboard(keyCode: 10), .keyboard(keyCode: 50)]
        case .home: return [.keyboard(keyCode: 115)]
        case .right: return [.keyboard(keyCode: 124)]
        case .left: return [.keyboard(keyCode: 123)]
        case .down: return [.keyboard(keyCode: 125)]
        case .up: return [.keyboard(keyCode: 126)]
        case .menu: return [.keyboard(keyCode: 110)]
        case .power: return [.keyboard(keyCode: 90)]
        case .volumeUp: return [.systemKey(type: 0)]
        case .volumeDown: return [.systemKey(type: 1)]
        case .back: return []
        }
    }

    static let usageMap: [UInt16: RemoteButton] = Dictionary(
        uniqueKeysWithValues: allCases.map { ($0.hidUsage, $0) }
    )

    static func buttons(for usages: Set<UInt16>) -> Set<RemoteButton> {
        Set(usages.compactMap { usageMap[$0] })
    }
}

enum RemoteNativeEvent: Hashable {
    case keyboard(keyCode: UInt16)
    case systemKey(type: Int32)
}

/// Xbox / PS5 DualSense / 通用标准手柄可映射控件。
enum GamepadControl: String, CaseIterable, Codable, Identifiable, Hashable {
    case buttonA = "button_a"
    case buttonB = "button_b"
    case buttonX = "button_x"
    case buttonY = "button_y"
    case dpadUp = "dpad_up"
    case dpadDown = "dpad_down"
    case dpadLeft = "dpad_left"
    case dpadRight = "dpad_right"
    case leftShoulder = "left_shoulder"
    case rightShoulder = "right_shoulder"
    case leftTrigger = "left_trigger"
    case rightTrigger = "right_trigger"
    case leftThumbstickButton = "l3"
    case rightThumbstickButton = "r3"
    case buttonMenu = "menu"
    case buttonOptions = "options"
    case touchpadButton = "touchpad"
    case leftStickUp = "ls_up"
    case leftStickDown = "ls_down"
    case leftStickLeft = "ls_left"
    case leftStickRight = "ls_right"
    case rightStickUp = "rs_up"
    case rightStickDown = "rs_down"
    case rightStickLeft = "rs_left"
    case rightStickRight = "rs_right"

    var id: String { rawValue }

    var group: GamepadControlGroup {
        switch self {
        case .buttonA, .buttonB, .buttonX, .buttonY:
            return .faceButtons
        case .dpadUp, .dpadDown, .dpadLeft, .dpadRight:
            return .dpad
        case .leftShoulder, .rightShoulder, .leftTrigger, .rightTrigger:
            return .shoulders
        case .leftThumbstickButton, .rightThumbstickButton, .buttonMenu, .buttonOptions, .touchpadButton:
            return .systemAndThumbsticks
        case .leftStickUp, .leftStickDown, .leftStickLeft, .leftStickRight:
            return .leftStick
        case .rightStickUp, .rightStickDown, .rightStickLeft, .rightStickRight:
            return .rightStick
        }
    }

    var groupTitle: String {
        group.displayName
    }

    func displayName(style: GamepadStyle) -> String {
        switch (self, style) {
        case (.buttonA, .playStation): return "× (Cross)"
        case (.buttonB, .playStation): return "○ (Circle)"
        case (.buttonX, .playStation): return "□ (Square)"
        case (.buttonY, .playStation): return "△ (Triangle)"
        case (.buttonA, _): return "A"
        case (.buttonB, _): return "B"
        case (.buttonX, _): return "X"
        case (.buttonY, _): return "Y"
        case (.dpadUp, _): return L10n.tr("十字键 上", "D-Pad Up")
        case (.dpadDown, _): return L10n.tr("十字键 下", "D-Pad Down")
        case (.dpadLeft, _): return L10n.tr("十字键 左", "D-Pad Left")
        case (.dpadRight, _): return L10n.tr("十字键 右", "D-Pad Right")
        case (.leftShoulder, .playStation): return "L1"
        case (.rightShoulder, .playStation): return "R1"
        case (.leftTrigger, .playStation): return "L2"
        case (.rightTrigger, .playStation): return "R2"
        case (.leftShoulder, _): return "LB"
        case (.rightShoulder, _): return "RB"
        case (.leftTrigger, _): return "LT"
        case (.rightTrigger, _): return "RT"
        case (.leftThumbstickButton, .playStation): return L10n.tr("L3 (左摇杆按下)", "L3 (Left Stick Click)")
        case (.rightThumbstickButton, .playStation): return L10n.tr("R3 (右摇杆按下)", "R3 (Right Stick Click)")
        case (.leftThumbstickButton, _): return L10n.tr("LS (左摇杆按下)", "LS (Left Stick Click)")
        case (.rightThumbstickButton, _): return L10n.tr("RS (右摇杆按下)", "RS (Right Stick Click)")
        case (.buttonMenu, .playStation): return "Options"
        case (.buttonOptions, .playStation): return "Create"
        case (.buttonMenu, _): return "Menu"
        case (.buttonOptions, _): return "View"
        case (.touchpadButton, _): return L10n.tr("触控板按下 (PS5)", "Touchpad Click (PS5)")
        case (.leftStickUp, _): return L10n.tr("左摇杆 上", "Left Stick Up")
        case (.leftStickDown, _): return L10n.tr("左摇杆 下", "Left Stick Down")
        case (.leftStickLeft, _): return L10n.tr("左摇杆 左", "Left Stick Left")
        case (.leftStickRight, _): return L10n.tr("左摇杆 右", "Left Stick Right")
        case (.rightStickUp, _): return L10n.tr("右摇杆 上", "Right Stick Up")
        case (.rightStickDown, _): return L10n.tr("右摇杆 下", "Right Stick Down")
        case (.rightStickLeft, _): return L10n.tr("右摇杆 左", "Right Stick Left")
        case (.rightStickRight, _): return L10n.tr("右摇杆 右", "Right Stick Right")
        }
    }

    var isAnalogDirection: Bool {
        switch self {
        case .leftStickUp, .leftStickDown, .leftStickLeft, .leftStickRight,
             .rightStickUp, .rightStickDown, .rightStickLeft, .rightStickRight:
            return true
        default:
            return false
        }
    }
}

/// 统一的物理输入标识（跨遥控器与手柄，用于手势识别与方案切换）。
enum InputControl: Hashable, Codable {
    case remote(RemoteButton)
    case gamepad(GamepadControl)

    var kind: ControllerKind {
        switch self {
        case .remote: return .remote
        case .gamepad: return .gamepad
        }
    }
}
