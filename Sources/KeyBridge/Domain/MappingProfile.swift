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

enum PresetActionCategory: String, CaseIterable, Identifiable {
    case navigation = "导航与编辑"
    case windowAndApp = "窗口与系统"
    case media = "媒体与音量"
    case mouseAndScroll = "鼠标与滚动"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .navigation: return L10n.tr("导航与编辑", "Navigation & Edit")
        case .windowAndApp: return L10n.tr("窗口与系统", "Window & System")
        case .media: return L10n.tr("媒体与音量", "Media & Volume")
        case .mouseAndScroll: return L10n.tr("鼠标与滚动", "Mouse & Scroll")
        }
    }
}

enum PresetAction: String, CaseIterable, Codable, Identifiable, Hashable {
    case arrowUp, arrowDown, arrowLeft, arrowRight
    case returnKey, escape, deleteBackward, space, tab
    case copy, paste, cut, undo, redo, selectAll, save, find
    case appSwitcher, showDesktop, missionControl, spaceLeft, spaceRight
    case closeWindow, newTab, previousTab, nextTab, toggleFullScreen, screenshot
    case volumeUp, volumeDown, volumeMute, playPause, nextTrack, previousTrack
    case scrollUp, scrollDown, pageUp, pageDown
    case mouseLeftClick, mouseRightClick

    var id: String { rawValue }

    var category: PresetActionCategory {
        switch self {
        case .arrowUp, .arrowDown, .arrowLeft, .arrowRight,
             .returnKey, .escape, .deleteBackward, .space, .tab,
             .copy, .paste, .cut, .undo, .redo, .selectAll, .save, .find:
            return .navigation
        case .appSwitcher, .showDesktop, .missionControl, .spaceLeft, .spaceRight,
             .closeWindow, .newTab, .previousTab, .nextTab, .toggleFullScreen, .screenshot:
            return .windowAndApp
        case .volumeUp, .volumeDown, .volumeMute, .playPause, .nextTrack, .previousTrack:
            return .media
        case .scrollUp, .scrollDown, .pageUp, .pageDown, .mouseLeftClick, .mouseRightClick:
            return .mouseAndScroll
        }
    }

    var displayName: String {
        switch self {
        case .arrowUp: return L10n.tr("方向上 (↑)", "Up Arrow (↑)")
        case .arrowDown: return L10n.tr("方向下 (↓)", "Down Arrow (↓)")
        case .arrowLeft: return L10n.tr("方向左 (←)", "Left Arrow (←)")
        case .arrowRight: return L10n.tr("方向右 (→)", "Right Arrow (→)")
        case .returnKey: return L10n.tr("回车 (Return)", "Return")
        case .escape: return L10n.tr("返回 / Esc", "Escape")
        case .deleteBackward: return L10n.tr("退格 (Delete)", "Backspace (⌫)")
        case .space: return L10n.tr("空格 (Space)", "Space")
        case .tab: return L10n.tr("制表 (Tab)", "Tab")
        case .copy: return L10n.tr("复制 (⌘C)", "Copy (⌘C)")
        case .paste: return L10n.tr("粘贴 (⌘V)", "Paste (⌘V)")
        case .cut: return L10n.tr("剪切 (⌘X)", "Cut (⌘X)")
        case .undo: return L10n.tr("撤销 (⌘Z)", "Undo (⌘Z)")
        case .redo: return L10n.tr("重做 (⇧⌘Z)", "Redo (⇧⌘Z)")
        case .selectAll: return L10n.tr("全选 (⌘A)", "Select All (⌘A)")
        case .save: return L10n.tr("保存 (⌘S)", "Save (⌘S)")
        case .find: return L10n.tr("查找 (⌘F)", "Find (⌘F)")
        case .appSwitcher: return L10n.tr("切换应用 (⌘Tab)", "App Switcher (⌘Tab)")
        case .showDesktop: return L10n.tr("显示桌面", "Show Desktop")
        case .missionControl: return L10n.tr("调度中心", "Mission Control")
        case .spaceLeft: return L10n.tr("左侧桌面", "Previous Space")
        case .spaceRight: return L10n.tr("右侧桌面", "Next Space")
        case .closeWindow: return L10n.tr("关闭标签/窗口 (⌘W)", "Close Tab/Window (⌘W)")
        case .newTab: return L10n.tr("新建标签页 (⌘T)", "New Tab (⌘T)")
        case .previousTab: return L10n.tr("上一标签页 (⇧⌘[)", "Previous Tab (⇧⌘[)")
        case .nextTab: return L10n.tr("下一标签页 (⇧⌘])", "Next Tab (⇧⌘])")
        case .toggleFullScreen: return L10n.tr("切换全屏 (⌃⌘F)", "Full Screen (⌃⌘F)")
        case .screenshot: return L10n.tr("截屏 (⇧⌘4)", "Screenshot (⇧⌘4)")
        case .volumeUp: return L10n.tr("音量增", "Volume Up")
        case .volumeDown: return L10n.tr("音量减", "Volume Down")
        case .volumeMute: return L10n.tr("静音", "Mute")
        case .playPause: return L10n.tr("播放 / 暂停", "Play / Pause")
        case .nextTrack: return L10n.tr("下一曲", "Next Track")
        case .previousTrack: return L10n.tr("上一曲", "Previous Track")
        case .scrollUp: return L10n.tr("向上滚动", "Scroll Up")
        case .scrollDown: return L10n.tr("向下滚动", "Scroll Down")
        case .pageUp: return L10n.tr("向上翻页", "Page Up")
        case .pageDown: return L10n.tr("向下翻页", "Page Down")
        case .mouseLeftClick: return L10n.tr("鼠标左键点击", "Left Click")
        case .mouseRightClick: return L10n.tr("鼠标右键点击", "Right Click")
        }
    }

    var shortLabel: String {
        switch self {
        case .arrowUp: return "↑"
        case .arrowDown: return "↓"
        case .arrowLeft: return "←"
        case .arrowRight: return "→"
        case .returnKey: return "Return"
        case .escape: return "Esc"
        case .deleteBackward: return "⌫"
        case .space: return "Space"
        case .tab: return "Tab"
        case .copy: return "⌘C"
        case .paste: return "⌘V"
        case .cut: return "⌘X"
        case .undo: return "⌘Z"
        case .redo: return "⇧⌘Z"
        case .selectAll: return "⌘A"
        case .save: return "⌘S"
        case .find: return "⌘F"
        case .appSwitcher: return "⌘Tab"
        case .showDesktop: return L10n.tr("显示桌面", "Desktop")
        case .missionControl: return L10n.tr("调度中心", "Mission Ctrl")
        case .spaceLeft: return L10n.tr("左桌面", "Space ←")
        case .spaceRight: return L10n.tr("右桌面", "Space →")
        case .closeWindow: return "⌘W"
        case .newTab: return "⌘T"
        case .previousTab: return L10n.tr("上一标签", "Prev Tab")
        case .nextTab: return L10n.tr("下一标签", "Next Tab")
        case .toggleFullScreen: return L10n.tr("全屏", "Fullscreen")
        case .screenshot: return L10n.tr("截屏", "Screenshot")
        case .volumeUp: return L10n.tr("音量+", "Vol+")
        case .volumeDown: return L10n.tr("音量−", "Vol−")
        case .volumeMute: return L10n.tr("静音", "Mute")
        case .playPause: return L10n.tr("播放/暂停", "Play/Pause")
        case .nextTrack: return L10n.tr("下一曲", "Next")
        case .previousTrack: return L10n.tr("上一曲", "Prev")
        case .scrollUp: return L10n.tr("上滚", "Scroll ↑")
        case .scrollDown: return L10n.tr("下滚", "Scroll ↓")
        case .pageUp: return L10n.tr("上翻页", "PgUp")
        case .pageDown: return L10n.tr("下翻页", "PgDn")
        case .mouseLeftClick: return L10n.tr("左键", "Left Click")
        case .mouseRightClick: return L10n.tr("右键", "Right Click")
        }
    }

    var allowsRepeat: Bool {
        switch self {
        case .arrowUp, .arrowDown, .arrowLeft, .arrowRight,
             .deleteBackward, .volumeUp, .volumeDown,
             .scrollUp, .scrollDown, .pageUp, .pageDown:
            return true
        default:
            return false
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

    var isConfigured: Bool {
        self != .none
    }

    var allowsRepeat: Bool {
        switch self {
        case .preset(let preset): return preset.allowsRepeat
        case .shortcut(let shortcut): return shortcut.isRepeatableNavigationKey
        case .none, .openApp, .switchProfile, .activateProfile, .triggerVoice: return false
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
        "doc.text",
        "terminal",
        "music.note",
        "gamecontroller",
        "sparkles",
    ]
}
