import CoreGraphics
import Foundation

enum ButtonTrigger: String, CaseIterable, Codable, Identifiable, Hashable {
    case singleClick = "single_click"
    case doubleClick = "double_click"
    case longPress = "long_press"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .singleClick: return L10n.tr("单击", "Single Click")
        case .doubleClick: return L10n.tr("双击", "Double Click")
        case .longPress: return L10n.tr("长按", "Long Press")
        }
    }
}

struct AppBinding: Codable, Equatable, Hashable, Identifiable {
    var bundleIdentifier: String
    var displayName: String
    var applicationPath: String?

    var id: String { bundleIdentifier }
}

enum MappedAction: Codable, Equatable, Hashable {
    case none
    case preset(PresetAction)
    case shortcut(RecordedShortcut)
    case openApp(AppBinding)
    case switchProfile
    case activateProfile(UUID)
    case triggerVoice
    case mouseClick(MouseClickAction)
    case mouseScroll(MouseScrollAction)
    case actionSequence(ActionSequence)
    case toggleMouseMode

    var isConfigured: Bool {
        self != .none
    }

    var allowsRepeat: Bool {
        switch self {
        case .preset(let preset): return preset.allowsRepeat
        case .shortcut(let shortcut): return shortcut.isRepeatableNavigationKey
        case .mouseScroll: return true
        case .none, .openApp, .switchProfile, .activateProfile, .triggerVoice,
             .mouseClick, .actionSequence, .toggleMouseMode:
            return false
        }
    }

    /// 60Hz 连续光标移动方向（仅对光标方向预设生效）。
    var continuousCursorVector: (dx: CGFloat, dy: CGFloat)? {
        if case .preset(let preset) = self {
            return preset.continuousCursorVector
        }
        return nil
    }

    /// 60Hz 连续平滑滚动配置（适用于平滑滚动预设与自定义平滑滚轮动作）。
    var continuousSmoothScroll: MouseScrollAction? {
        switch self {
        case .preset(let preset):
            return preset.smoothScrollSpec
        case .mouseScroll(let scroll) where scroll.mode == .smoothPixel:
            return scroll
        default:
            return nil
        }
    }

    var isEmphasizedBadge: Bool {
        switch self {
        case .switchProfile, .triggerVoice, .toggleMouseMode:
            return true
        default:
            return false
        }
    }

    func summary(profiles: [MappingProfile] = []) -> String {
        switch self {
        case .none:
            return L10n.tr("未设置", "Unassigned")
        case .preset(let preset):
            return preset.shortLabel
        case .shortcut(let shortcut):
            return shortcut.displayText
        case .openApp(let app):
            return L10n.tr("打开 \(app.displayName)", "Open \(app.displayName)")
        case .switchProfile:
            return L10n.tr("切换按键方案", "Switch Profile")
        case .activateProfile(let id):
            let name = profiles.first(where: { $0.id == id })?.name ?? L10n.tr("指定方案", "Profile")
            return L10n.tr("切至 \(name)", "Switch to \(name)")
        case .triggerVoice:
            return L10n.tr("语音输入", "Voice Input")
        case .mouseClick(let click):
            return click.summary
        case .mouseScroll(let scroll):
            return scroll.summary
        case .actionSequence(let sequence):
            return sequence.summary
        case .toggleMouseMode:
            return L10n.tr("虚拟鼠标模式", "Mouse Mode")
        }
    }
}

struct ButtonGestureBinding: Codable, Equatable, Hashable {
    var singleClick: MappedAction
    var doubleClick: MappedAction
    var longPress: MappedAction

    init(
        singleClick: MappedAction = .none,
        doubleClick: MappedAction = .none,
        longPress: MappedAction = .none
    ) {
        self.singleClick = singleClick
        self.doubleClick = doubleClick
        self.longPress = longPress
    }

    subscript(_ trigger: ButtonTrigger) -> MappedAction {
        get {
            switch trigger {
            case .singleClick: return singleClick
            case .doubleClick: return doubleClick
            case .longPress: return longPress
            }
        }
        set {
            switch trigger {
            case .singleClick: singleClick = newValue
            case .doubleClick: doubleClick = newValue
            case .longPress: longPress = newValue
            }
        }
    }

    var isEmpty: Bool {
        singleClick == .none && doubleClick == .none && longPress == .none
    }

    func containsAction(_ predicate: (MappedAction) -> Bool) -> Bool {
        predicate(singleClick) || predicate(doubleClick) || predicate(longPress)
    }
}

struct MappingProfile: Codable, Equatable, Identifiable {
    let id: UUID
    var name: String
    var iconName: String
    var isDefault: Bool
    var boundApps: [AppBinding]
    var remoteBindings: [RemoteButton: ButtonGestureBinding]
    var gamepadBindings: [GamepadControl: ButtonGestureBinding]

    init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "square.stack.3d.up",
        isDefault: Bool = false,
        boundApps: [AppBinding] = [],
        remoteBindings: [RemoteButton: ButtonGestureBinding] = [:],
        gamepadBindings: [GamepadControl: ButtonGestureBinding] = [:]
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.isDefault = isDefault
        self.boundApps = boundApps
        self.remoteBindings = remoteBindings
        self.gamepadBindings = gamepadBindings
    }

    static let availableIcons: [String] = [
        "square.stack.3d.up",
        "desktopcomputer",
        "chevron.left.forwardslash.chevron.right",
        "play.rectangle",
        "safari",
        "cursorarrow.click.2",
        "macwindow",
        "tv",
        "film",
        "doc.text",
        "terminal",
        "music.note",
        "gamecontroller",
        "slider.horizontal.3",
        "sparkles",
    ]
}
