import CoreGraphics
import Foundation

enum PresetActionCategory: String, CaseIterable, Identifiable {
    case mouseAndScroll = "鼠标与滚动"
    case navigation = "导航与编辑"
    case windowAndApp = "窗口与系统"
    case media = "媒体与音量"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mouseAndScroll: return L10n.tr("鼠标与滚动", "Mouse & Scroll")
        case .navigation: return L10n.tr("导航与编辑", "Navigation & Edit")
        case .windowAndApp: return L10n.tr("窗口与系统", "Window & System")
        case .media: return L10n.tr("媒体与音量", "Media & Volume")
        }
    }
}

enum PresetAction: String, CaseIterable, Codable, Identifiable, Hashable {
    // 导航与编辑
    case arrowUp, arrowDown, arrowLeft, arrowRight
    case returnKey, escape, deleteBackward, space, tab, shiftTab
    case nextPane, previousPane, browserBack, browserForward, reload
    case homeKey, endKey, zoomIn, zoomOut, zoomReset
    case copy, paste, cut, undo, redo, selectAll, save, find

    // 窗口与系统
    case appSwitcher, switchAppWindow, showDesktop, missionControl, spaceLeft, spaceRight
    case closeWindow, newTab, previousTab, nextTab, toggleFullScreen, screenshot
    case hideApp, minimizeWindow, spotlight, lockScreen
    case windowLeftHalf, windowRightHalf, windowMaximize, windowCenter

    // 媒体与音量
    case volumeUp, volumeDown, volumeMute, playPause, nextTrack, previousTrack
    case fastForward, rewind, brightnessUp, brightnessDown

    // 鼠标与滚动
    case scrollUp, scrollDown, scrollLeft, scrollRight, fastScrollUp, fastScrollDown
    case pageUp, pageDown
    case mouseLeftClick, mouseDoubleClick, mouseRightClick, mouseMiddleClick, mouseLeftHoldToggle
    case mouseMoveUp, mouseMoveDown, mouseMoveLeft, mouseMoveRight
    case cursorToWindowLeft, cursorToWindowRight, cursorToWindowCenter, cursorToggleLeftRight

    var id: String { rawValue }

    var category: PresetActionCategory {
        switch self {
        case .arrowUp, .arrowDown, .arrowLeft, .arrowRight,
             .returnKey, .escape, .deleteBackward, .space, .tab, .shiftTab,
             .nextPane, .previousPane, .browserBack, .browserForward, .reload,
             .homeKey, .endKey, .zoomIn, .zoomOut, .zoomReset,
             .copy, .paste, .cut, .undo, .redo, .selectAll, .save, .find:
            return .navigation
        case .appSwitcher, .switchAppWindow, .showDesktop, .missionControl, .spaceLeft, .spaceRight,
             .closeWindow, .newTab, .previousTab, .nextTab, .toggleFullScreen, .screenshot,
             .hideApp, .minimizeWindow, .spotlight, .lockScreen,
             .windowLeftHalf, .windowRightHalf, .windowMaximize, .windowCenter:
            return .windowAndApp
        case .volumeUp, .volumeDown, .volumeMute, .playPause, .nextTrack, .previousTrack,
             .fastForward, .rewind, .brightnessUp, .brightnessDown:
            return .media
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight, .fastScrollUp, .fastScrollDown,
             .pageUp, .pageDown,
             .mouseLeftClick, .mouseDoubleClick, .mouseRightClick, .mouseMiddleClick, .mouseLeftHoldToggle,
             .mouseMoveUp, .mouseMoveDown, .mouseMoveLeft, .mouseMoveRight,
             .cursorToWindowLeft, .cursorToWindowRight, .cursorToWindowCenter, .cursorToggleLeftRight:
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
        case .shiftTab: return L10n.tr("反向焦点 (⇧Tab)", "Shift + Tab (⇧Tab)")
        case .nextPane: return L10n.tr("下一分区/标签 (⌃Tab)", "Next Pane (⌃Tab)")
        case .previousPane: return L10n.tr("上一分区/标签 (⌃⇧Tab)", "Prev Pane (⌃⇧Tab)")
        case .browserBack: return L10n.tr("页面后退 (⌘[)", "Navigate Back (⌘[)")
        case .browserForward: return L10n.tr("页面前进 (⌘])", "Navigate Forward (⌘])")
        case .reload: return L10n.tr("刷新页面 (⌘R)", "Reload (⌘R)")
        case .homeKey: return L10n.tr("跳至顶部 (Home)", "Jump to Top (Home)")
        case .endKey: return L10n.tr("跳至底部 (End)", "Jump to Bottom (End)")
        case .zoomIn: return L10n.tr("放大 (⌘+)", "Zoom In (⌘+)")
        case .zoomOut: return L10n.tr("缩小 (⌘-)", "Zoom Out (⌘-)")
        case .zoomReset: return L10n.tr("重置缩放 (⌘0)", "Reset Zoom (⌘0)")
        case .copy: return L10n.tr("复制 (⌘C)", "Copy (⌘C)")
        case .paste: return L10n.tr("粘贴 (⌘V)", "Paste (⌘V)")
        case .cut: return L10n.tr("剪切 (⌘X)", "Cut (⌘X)")
        case .undo: return L10n.tr("撤销 (⌘Z)", "Undo (⌘Z)")
        case .redo: return L10n.tr("重做 (⇧⌘Z)", "Redo (⇧⌘Z)")
        case .selectAll: return L10n.tr("全选 (⌘A)", "Select All (⌘A)")
        case .save: return L10n.tr("保存 (⌘S)", "Save (⌘S)")
        case .find: return L10n.tr("查找 (⌘F)", "Find (⌘F)")
        case .appSwitcher: return L10n.tr("切换应用 (⌘Tab)", "App Switcher (⌘Tab)")
        case .switchAppWindow: return L10n.tr("同应用切窗口 (⌘`)", "Switch Window (⌘`)")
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
        case .hideApp: return L10n.tr("隐藏应用 (⌘H)", "Hide App (⌘H)")
        case .minimizeWindow: return L10n.tr("最小化窗口 (⌘M)", "Minimize (⌘M)")
        case .spotlight: return L10n.tr("聚焦搜索 (⌘Space)", "Spotlight (⌘Space)")
        case .lockScreen: return L10n.tr("锁定屏幕 (⌃⌘Q)", "Lock Screen (⌃⌘Q)")
        case .windowLeftHalf: return L10n.tr("窗口靠左半屏", "Tile Window Left")
        case .windowRightHalf: return L10n.tr("窗口靠右半屏", "Tile Window Right")
        case .windowMaximize: return L10n.tr("窗口最大化", "Maximize Window")
        case .windowCenter: return L10n.tr("窗口居中", "Center Window")
        case .volumeUp: return L10n.tr("音量增", "Volume Up")
        case .volumeDown: return L10n.tr("音量减", "Volume Down")
        case .volumeMute: return L10n.tr("静音", "Mute")
        case .playPause: return L10n.tr("播放 / 暂停", "Play / Pause")
        case .nextTrack: return L10n.tr("下一曲", "Next Track")
        case .previousTrack: return L10n.tr("上一曲", "Previous Track")
        case .fastForward: return L10n.tr("媒体快进", "Fast Forward")
        case .rewind: return L10n.tr("媒体快退", "Rewind")
        case .brightnessUp: return L10n.tr("屏幕亮度增", "Brightness Up")
        case .brightnessDown: return L10n.tr("屏幕亮度减", "Brightness Down")
        case .scrollUp: return L10n.tr("向上滚动", "Scroll Up")
        case .scrollDown: return L10n.tr("向下滚动", "Scroll Down")
        case .scrollLeft: return L10n.tr("向左滚动", "Scroll Left")
        case .scrollRight: return L10n.tr("向右滚动", "Scroll Right")
        case .fastScrollUp: return L10n.tr("快速向上滚动", "Fast Scroll Up")
        case .fastScrollDown: return L10n.tr("快速向下滚动", "Fast Scroll Down")
        case .pageUp: return L10n.tr("向上翻页", "Page Up")
        case .pageDown: return L10n.tr("向下翻页", "Page Down")
        case .mouseLeftClick: return L10n.tr("鼠标左键单击", "Left Click")
        case .mouseDoubleClick: return L10n.tr("鼠标左键双击", "Double Click")
        case .mouseRightClick: return L10n.tr("鼠标右键单击", "Right Click")
        case .mouseMiddleClick: return L10n.tr("鼠标中键点击", "Middle Click")
        case .mouseLeftHoldToggle: return L10n.tr("左键拖拽开关", "Toggle Left Drag")
        case .mouseMoveUp: return L10n.tr("光标上移", "Cursor Up")
        case .mouseMoveDown: return L10n.tr("光标下移", "Cursor Down")
        case .mouseMoveLeft: return L10n.tr("光标左移", "Cursor Left")
        case .mouseMoveRight: return L10n.tr("光标右移", "Cursor Right")
        case .cursorToWindowLeft: return L10n.tr("光标移至窗口左栏", "Cursor → Left Sidebar")
        case .cursorToWindowRight: return L10n.tr("光标移至窗口右区", "Cursor → Right Pane")
        case .cursorToWindowCenter: return L10n.tr("光标移至窗口中央", "Cursor → Center")
        case .cursorToggleLeftRight: return L10n.tr("切换窗口左栏/右区", "Toggle Left/Right Pane")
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
        case .shiftTab: return "⇧Tab"
        case .nextPane: return "⌃Tab"
        case .previousPane: return "⌃⇧Tab"
        case .browserBack: return "⌘["
        case .browserForward: return "⌘]"
        case .reload: return "⌘R"
        case .homeKey: return "Home"
        case .endKey: return "End"
        case .zoomIn: return "⌘+"
        case .zoomOut: return "⌘-"
        case .zoomReset: return "⌘0"
        case .copy: return "⌘C"
        case .paste: return "⌘V"
        case .cut: return "⌘X"
        case .undo: return "⌘Z"
        case .redo: return "⇧⌘Z"
        case .selectAll: return "⌘A"
        case .save: return "⌘S"
        case .find: return "⌘F"
        case .appSwitcher: return "⌘Tab"
        case .switchAppWindow: return "⌘`"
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
        case .hideApp: return "⌘H"
        case .minimizeWindow: return "⌘M"
        case .spotlight: return L10n.tr("聚焦", "Spotlight")
        case .lockScreen: return L10n.tr("锁屏", "Lock")
        case .windowLeftHalf: return L10n.tr("左半屏", "Tile Left")
        case .windowRightHalf: return L10n.tr("右半屏", "Tile Right")
        case .windowMaximize: return L10n.tr("最大化", "Maximize")
        case .windowCenter: return L10n.tr("居中", "Center")
        case .volumeUp: return L10n.tr("音量+", "Vol+")
        case .volumeDown: return L10n.tr("音量−", "Vol−")
        case .volumeMute: return L10n.tr("静音", "Mute")
        case .playPause: return L10n.tr("播放/暂停", "Play/Pause")
        case .nextTrack: return L10n.tr("下一曲", "Next")
        case .previousTrack: return L10n.tr("上一曲", "Prev")
        case .fastForward: return L10n.tr("快进", "FF")
        case .rewind: return L10n.tr("快退", "Rewind")
        case .brightnessUp: return L10n.tr("亮度+", "Bright+")
        case .brightnessDown: return L10n.tr("亮度−", "Bright−")
        case .scrollUp: return L10n.tr("上滚", "Scroll ↑")
        case .scrollDown: return L10n.tr("下滚", "Scroll ↓")
        case .scrollLeft: return L10n.tr("左滚", "Scroll ←")
        case .scrollRight: return L10n.tr("右滚", "Scroll →")
        case .fastScrollUp: return L10n.tr("快上滚", "Fast ↑")
        case .fastScrollDown: return L10n.tr("快下滚", "Fast ↓")
        case .pageUp: return L10n.tr("上翻页", "PgUp")
        case .pageDown: return L10n.tr("下翻页", "PgDn")
        case .mouseLeftClick: return L10n.tr("左键", "Left Click")
        case .mouseDoubleClick: return L10n.tr("左键双击", "2× Click")
        case .mouseRightClick: return L10n.tr("右键", "Right Click")
        case .mouseMiddleClick: return L10n.tr("中键", "Mid Click")
        case .mouseLeftHoldToggle: return L10n.tr("左键拖拽", "Drag Toggle")
        case .mouseMoveUp: return L10n.tr("光标↑", "Move ↑")
        case .mouseMoveDown: return L10n.tr("光标↓", "Move ↓")
        case .mouseMoveLeft: return L10n.tr("光标←", "Move ←")
        case .mouseMoveRight: return L10n.tr("光标→", "Move →")
        case .cursorToWindowLeft: return L10n.tr("光标→左栏", "→ Left")
        case .cursorToWindowRight: return L10n.tr("光标→右区", "→ Right")
        case .cursorToWindowCenter: return L10n.tr("光标→中央", "→ Center")
        case .cursorToggleLeftRight: return L10n.tr("切左右区", "Left↔Right")
        }
    }

    var allowsRepeat: Bool {
        switch self {
        case .arrowUp, .arrowDown, .arrowLeft, .arrowRight,
             .deleteBackward, .volumeUp, .volumeDown, .brightnessUp, .brightnessDown,
             .scrollUp, .scrollDown, .scrollLeft, .scrollRight, .fastScrollUp, .fastScrollDown,
             .pageUp, .pageDown,
             .mouseMoveUp, .mouseMoveDown, .mouseMoveLeft, .mouseMoveRight:
            return true
        default:
            return false
        }
    }

    /// 按住时走 60Hz 平滑加速光标移动的方向向量。
    var continuousCursorVector: (dx: CGFloat, dy: CGFloat)? {
        switch self {
        case .mouseMoveUp: return (0, -1)
        case .mouseMoveDown: return (0, 1)
        case .mouseMoveLeft: return (-1, 0)
        case .mouseMoveRight: return (1, 0)
        default: return nil
        }
    }

    /// 对应平滑滚轮配置（用于 60Hz 按住持续平滑滚动）。
    var smoothScrollSpec: MouseScrollAction? {
        switch self {
        case .scrollUp: return MouseScrollAction(direction: .up, mode: .smoothPixel, amount: 4)
        case .scrollDown: return MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 4)
        case .scrollLeft: return MouseScrollAction(direction: .left, mode: .smoothPixel, amount: 4)
        case .scrollRight: return MouseScrollAction(direction: .right, mode: .smoothPixel, amount: 4)
        case .fastScrollUp: return MouseScrollAction(direction: .up, mode: .smoothPixel, amount: 8)
        case .fastScrollDown: return MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 8)
        default: return nil
        }
    }
}
