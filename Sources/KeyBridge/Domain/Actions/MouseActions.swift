import CoreGraphics
import Foundation

/// 前台活动窗口的预设光标落点区域（自动适配分栏播放器如 SenPlayer、Finder 等窗口尺寸）。
enum WindowCursorRegion: String, CaseIterable, Codable, Identifiable, Hashable {
    case leftSidebar = "left_sidebar"
    case rightPane = "right_pane"
    case center = "center"
    case topBar = "top_bar"
    case bottomBar = "bottom_bar"
    case toggleLeftRight = "toggle_left_right"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .leftSidebar: return L10n.tr("窗口左侧栏", "Window Left Sidebar")
        case .rightPane: return L10n.tr("窗口右侧区", "Window Right Pane")
        case .center: return L10n.tr("窗口中央", "Window Center")
        case .topBar: return L10n.tr("窗口顶部", "Window Top")
        case .bottomBar: return L10n.tr("窗口底部", "Window Bottom")
        case .toggleLeftRight: return L10n.tr("左右区切换", "Toggle Left/Right Pane")
        }
    }

    var shortLabel: String {
        switch self {
        case .leftSidebar: return L10n.tr("左栏", "Left Pane")
        case .rightPane: return L10n.tr("右区", "Right Pane")
        case .center: return L10n.tr("中央", "Center")
        case .topBar: return L10n.tr("顶部", "Top")
        case .bottomBar: return L10n.tr("底部", "Bottom")
        case .toggleLeftRight: return L10n.tr("切左右区", "Left↔Right")
        }
    }

    var systemImage: String {
        switch self {
        case .leftSidebar: return "sidebar.left"
        case .rightPane: return "rectangle.righthalf.inset.filled"
        case .center: return "dot.scope"
        case .topBar: return "rectangle.topthird.inset.filled"
        case .bottomBar: return "rectangle.bottomthird.inset.filled"
        case .toggleLeftRight: return "arrow.left.arrow.right.square"
        }
    }

    /// 根据活动窗口矩形（CoreGraphics 坐标系，Y 轴向下）计算目标光标位置。
    func resolvePoint(in rect: CGRect, currentCursor: CGPoint?) -> CGPoint {
        guard rect.width > 1, rect.height > 1 else {
            return currentCursor ?? CGPoint(x: rect.midX, y: rect.midY)
        }
        let sidebarOffsetX = Self.sidebarCenterOffset(windowWidth: rect.width)
        let rightPaneX = rect.minX + rect.width * 0.65
        let leftSidebarX = rect.minX + sidebarOffsetX

        switch self {
        case .leftSidebar:
            return CGPoint(x: leftSidebarX, y: rect.minY + rect.height * 0.50)
        case .rightPane:
            return CGPoint(x: rightPaneX, y: rect.minY + rect.height * 0.50)
        case .center:
            return CGPoint(x: rect.midX, y: rect.midY)
        case .topBar:
            return CGPoint(x: rect.midX, y: rect.minY + min(max(32, rect.height * 0.08), 80))
        case .bottomBar:
            return CGPoint(x: rect.midX, y: rect.maxY - min(max(36, rect.height * 0.10), 96))
        case .toggleLeftRight:
            let splitBoundaryX = rect.minX + min(rect.width * 0.34, 320)
            if let cursor = currentCursor, rect.contains(cursor), cursor.x < splitBoundaryX {
                return CGPoint(x: rightPaneX, y: rect.minY + rect.height * 0.50)
            }
            return CGPoint(x: leftSidebarX, y: rect.minY + rect.height * 0.50)
        }
    }

    private static func sidebarCenterOffset(windowWidth: CGFloat) -> CGFloat {
        if windowWidth < 400 {
            return windowWidth * 0.22
        }
        return min(max(48, windowWidth * 0.13), 145)
    }
}

/// 窗口快速排布目标。
enum WindowTilePreset: String, Codable, Equatable, Hashable {
    case leftHalf
    case rightHalf
    case maximize
    case center
}

/// 模拟鼠标点击或移动类型。
enum MouseClickKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case leftClick = "left_click"
    case doubleClick = "double_click"
    case rightClick = "right_click"
    case middleClick = "middle_click"
    case moveOnly = "move_only"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .leftClick: return L10n.tr("左键单击", "Left Click")
        case .doubleClick: return L10n.tr("左键双击", "Double Click")
        case .rightClick: return L10n.tr("右键单击", "Right Click")
        case .middleClick: return L10n.tr("中键点击", "Middle Click")
        case .moveOnly: return L10n.tr("仅移动光标", "Move Cursor Only")
        }
    }

    var shortLabel: String {
        switch self {
        case .leftClick: return L10n.tr("左键", "Left Click")
        case .doubleClick: return L10n.tr("双击", "2× Click")
        case .rightClick: return L10n.tr("右键", "Right Click")
        case .middleClick: return L10n.tr("中键", "Mid Click")
        case .moveOnly: return L10n.tr("移光标", "Move")
        }
    }

    var systemImage: String {
        switch self {
        case .leftClick: return "cursorarrow.click"
        case .doubleClick: return "cursorarrow.click.2"
        case .rightClick: return "contextualmenu.and.cursorarrow"
        case .middleClick: return "computermouse"
        case .moveOnly: return "cursorarrow.motionlines"
        }
    }
}

/// 鼠标点击或滚动的目标位置。
enum MouseTargetLocation: Codable, Equatable, Hashable {
    case currentCursor
    case windowRegion(WindowCursorRegion)
    case windowRelative(x: Double, y: Double)
    case screenPoint(x: Double, y: Double)

    var shortLabel: String {
        switch self {
        case .currentCursor:
            return L10n.tr("当前光标", "Cursor")
        case .windowRegion(let region):
            return region.shortLabel
        case .windowRelative(let x, let y):
            return "\(Int((Self.clampUnit(x) * 100).rounded()))%,\(Int((Self.clampUnit(y) * 100).rounded()))%"
        case .screenPoint(let x, let y):
            return "\(Int(x.rounded())),\(Int(y.rounded()))"
        }
    }

    static func clampUnit(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }
}

/// 可配置的模拟鼠标点击 / 定位动作。
struct MouseClickAction: Codable, Equatable, Hashable {
    var kind: MouseClickKind = .leftClick
    var target: MouseTargetLocation = .currentCursor
    var restoreCursor: Bool = false

    var summary: String {
        switch target {
        case .currentCursor:
            return kind.shortLabel
        default:
            if kind == .moveOnly {
                return L10n.tr("移至 \(target.shortLabel)", "Go \(target.shortLabel)")
            }
            return "\(target.shortLabel)·\(kind.shortLabel)"
        }
    }
}

/// 鼠标模拟滚动方向。
enum ScrollDirection: String, CaseIterable, Codable, Identifiable, Hashable {
    case up
    case down
    case left
    case right

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .up: return L10n.tr("向上滚动", "Scroll Up")
        case .down: return L10n.tr("向下滚动", "Scroll Down")
        case .left: return L10n.tr("向左滚动", "Scroll Left")
        case .right: return L10n.tr("向右滚动", "Scroll Right")
        }
    }

    var shortLabel: String {
        switch self {
        case .up: return L10n.tr("上滚", "Scroll ↑")
        case .down: return L10n.tr("下滚", "Scroll ↓")
        case .left: return L10n.tr("左滚", "Scroll ←")
        case .right: return L10n.tr("右滚", "Scroll →")
        }
    }

    var systemImage: String {
        switch self {
        case .up: return "arrow.up"
        case .down: return "arrow.down"
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        }
    }

    /// CoreGraphics 滚轮符号约定：wheel1 正值向上滚、wheel2 正值向左滚。
    var scrollSign: (x: Int32, y: Int32) {
        switch self {
        case .up: return (0, 1)
        case .down: return (0, -1)
        case .left: return (1, 0)
        case .right: return (-1, 0)
        }
    }
}

/// 鼠标模拟滚动事件模式。
enum ScrollMode: String, CaseIterable, Codable, Identifiable, Hashable {
    case smoothPixel = "smooth_pixel"
    case lineWheel = "line_wheel"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .smoothPixel: return L10n.tr("平滑滚动（推荐）", "Smooth Pixel")
        case .lineWheel: return L10n.tr("滚轮按行", "Line Wheel")
        }
    }
}

/// 可配置的模拟鼠标滚动动作（支持方向、平滑/按行、幅度与目标区域自动定位）。
struct MouseScrollAction: Codable, Equatable, Hashable {
    var direction: ScrollDirection = .down
    var mode: ScrollMode = .smoothPixel
    var amount: Int = 4
    var target: MouseTargetLocation = .currentCursor

    var clampedAmount: Int {
        min(max(amount, 1), 10)
    }

    var summary: String {
        let base = "\(direction.shortLabel)×\(clampedAmount)"
        switch target {
        case .currentCursor:
            return base
        default:
            return "\(target.shortLabel)·\(base)"
        }
    }
}

/// 多步组合动作的单个执行步骤。
enum ActionStepPayload: Codable, Equatable, Hashable {
    case preset(PresetAction)
    case shortcut(RecordedShortcut)
    case mouseClick(MouseClickAction)
    case mouseScroll(MouseScrollAction)
    case delayMs(Int)

    var summary: String {
        switch self {
        case .preset(let preset):
            return preset.shortLabel
        case .shortcut(let shortcut):
            return shortcut.displayText
        case .mouseClick(let click):
            return click.summary
        case .mouseScroll(let scroll):
            return scroll.summary
        case .delayMs(let ms):
            return "\(min(max(ms, 20), 3000))ms"
        }
    }
}

struct ActionSequenceStep: Codable, Equatable, Hashable, Identifiable {
    var id: UUID
    var payload: ActionStepPayload

    init(id: UUID = UUID(), payload: ActionStepPayload) {
        self.id = id
        self.payload = payload
    }

    static func == (lhs: ActionSequenceStep, rhs: ActionSequenceStep) -> Bool {
        lhs.payload == rhs.payload
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(payload)
    }
}

/// 多步宏组合动作（例如：移至窗口右侧区 → 延迟 60ms → 左键点击）。
struct ActionSequence: Codable, Equatable, Hashable {
    var name: String = ""
    var steps: [ActionSequenceStep] = []

    var summary: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if steps.isEmpty { return L10n.tr("空组合动作", "Empty Sequence") }
        let preview = steps.prefix(2).map(\.payload.summary).joined(separator: " → ")
        return steps.count > 2 ? "\(preview) +\(steps.count - 2)" : preview
    }

    static var moveToRightPaneAndClick: ActionSequence {
        ActionSequence(
            name: L10n.tr("移至右区并点击", "Right Pane & Click"),
            steps: [
                ActionSequenceStep(payload: .mouseClick(MouseClickAction(kind: .moveOnly, target: .windowRegion(.rightPane)))),
                ActionSequenceStep(payload: .delayMs(60)),
                ActionSequenceStep(payload: .mouseClick(MouseClickAction(kind: .leftClick, target: .currentCursor))),
            ]
        )
    }

    static var moveToLeftSidebarAndClick: ActionSequence {
        ActionSequence(
            name: L10n.tr("移至左栏并点击", "Left Sidebar & Click"),
            steps: [
                ActionSequenceStep(payload: .mouseClick(MouseClickAction(kind: .moveOnly, target: .windowRegion(.leftSidebar)))),
                ActionSequenceStep(payload: .delayMs(60)),
                ActionSequenceStep(payload: .mouseClick(MouseClickAction(kind: .leftClick, target: .currentCursor))),
            ]
        )
    }

    static var focusRightAndScrollDown: ActionSequence {
        ActionSequence(
            name: L10n.tr("右区向下滚动", "Scroll Right Pane Down"),
            steps: [
                ActionSequenceStep(payload: .mouseClick(MouseClickAction(kind: .moveOnly, target: .windowRegion(.rightPane)))),
                ActionSequenceStep(payload: .delayMs(40)),
                ActionSequenceStep(payload: .mouseScroll(MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 5))),
            ]
        )
    }
}
