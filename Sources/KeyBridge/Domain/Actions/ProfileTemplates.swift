import Foundation

/// 新建按键方案时的预设模板（支持一键创建 SenPlayer 分栏影音、鼠标浏览与窗口桌面模板）。
enum ProfileTemplate: String, CaseIterable, Identifiable {
    case blank
    case senPlayerMedia = "senplayer_media"
    case mouseBrowser = "mouse_browser"
    case desktopWindows = "desktop_windows"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .blank: return L10n.tr("空白（继承默认）", "Blank (Inherit Default)")
        case .senPlayerMedia: return L10n.tr("SenPlayer / 分栏影音", "SenPlayer / Split Media")
        case .mouseBrowser: return L10n.tr("虚拟鼠标与网页", "Mouse & Web")
        case .desktopWindows: return L10n.tr("桌面与窗口管理", "Desktop & Windows")
        }
    }

    var subtitle: String {
        switch self {
        case .blank:
            return L10n.tr("仅覆写你需要改动的按键", "Override only the keys you need")
        case .senPlayerMedia:
            return L10n.tr("左栏/右区光标切换、平滑滚动、模拟点击与鼠标模式", "Left/right pane jump, smooth scroll, click & mouse mode")
        case .mouseBrowser:
            return L10n.tr("方向键平滑控光标，确定键点击，滑动与按键滚动页面", "Smooth 60Hz cursor, click, back & smooth scroll")
        case .desktopWindows:
            return L10n.tr("左右半屏、最大化、切换桌面与聚焦搜索", "Window tiling, spaces, Mission Control & Spotlight")
        }
    }

    var suggestedName: String {
        switch self {
        case .blank: return ""
        case .senPlayerMedia: return "SenPlayer"
        case .mouseBrowser: return L10n.tr("鼠标浏览", "Mouse & Web")
        case .desktopWindows: return L10n.tr("桌面窗口", "Desktop")
        }
    }

    var suggestedIcon: String {
        switch self {
        case .blank: return "square.stack.3d.up"
        case .senPlayerMedia: return "play.rectangle"
        case .mouseBrowser: return "cursorarrow.click.2"
        case .desktopWindows: return "macwindow"
        }
    }

    func makeProfile(
        name: String,
        iconName: String,
        boundApps: [AppBinding]
    ) -> MappingProfile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = suggestedName.isEmpty ? L10n.tr("新建方案", "New Profile") : suggestedName
        return MappingProfile(
            name: trimmed.isEmpty ? fallback : trimmed,
            iconName: iconName,
            isDefault: false,
            boundApps: boundApps,
            remoteBindings: remoteBindings,
            gamepadBindings: gamepadBindings
        )
    }

    private var remoteBindings: [RemoteButton: ButtonGestureBinding] {
        switch self {
        case .blank:
            return [:]

        case .senPlayerMedia:
            return [
                .up: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .down: ButtonGestureBinding(singleClick: .preset(.scrollDown)),
                .left: ButtonGestureBinding(
                    singleClick: .preset(.scrollLeft),
                    longPress: .preset(.cursorToWindowLeft)
                ),
                .right: ButtonGestureBinding(
                    singleClick: .preset(.scrollRight),
                    longPress: .preset(.cursorToWindowRight)
                ),
                .ok: ButtonGestureBinding(
                    singleClick: .preset(.mouseLeftClick),
                    doubleClick: .preset(.playPause),
                    longPress: .toggleMouseMode
                ),
                .back: ButtonGestureBinding(
                    singleClick: .preset(.escape),
                    doubleClick: .preset(.browserBack),
                    longPress: .preset(.mouseRightClick)
                ),
                .menu: ButtonGestureBinding(
                    singleClick: .preset(.cursorToggleLeftRight),
                    longPress: .toggleMouseMode
                ),
                .home: ButtonGestureBinding(
                    singleClick: .preset(.toggleFullScreen),
                    doubleClick: .preset(.showDesktop)
                ),
                .playPause: ButtonGestureBinding(singleClick: .preset(.playPause)),
                .volumeUp: ButtonGestureBinding(singleClick: .preset(.volumeUp)),
                .volumeDown: ButtonGestureBinding(singleClick: .preset(.volumeDown)),
                .swipeUp: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .swipeDown: ButtonGestureBinding(singleClick: .preset(.scrollDown)),
                .swipeLeft: ButtonGestureBinding(singleClick: .preset(.scrollLeft)),
                .swipeRight: ButtonGestureBinding(singleClick: .preset(.scrollRight)),
            ]

        case .mouseBrowser:
            return [
                .up: ButtonGestureBinding(singleClick: .preset(.mouseMoveUp)),
                .down: ButtonGestureBinding(singleClick: .preset(.mouseMoveDown)),
                .left: ButtonGestureBinding(singleClick: .preset(.mouseMoveLeft)),
                .right: ButtonGestureBinding(singleClick: .preset(.mouseMoveRight)),
                .ok: ButtonGestureBinding(
                    singleClick: .preset(.mouseLeftClick),
                    doubleClick: .preset(.mouseDoubleClick),
                    longPress: .preset(.mouseLeftHoldToggle)
                ),
                .back: ButtonGestureBinding(
                    singleClick: .preset(.browserBack),
                    longPress: .preset(.mouseRightClick)
                ),
                .menu: ButtonGestureBinding(
                    singleClick: .preset(.cursorToggleLeftRight),
                    doubleClick: .preset(.reload)
                ),
                .home: ButtonGestureBinding(singleClick: .preset(.nextTab)),
                .volumeUp: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .volumeDown: ButtonGestureBinding(singleClick: .preset(.scrollDown)),
                .swipeUp: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .swipeDown: ButtonGestureBinding(singleClick: .preset(.scrollDown)),
                .swipeLeft: ButtonGestureBinding(singleClick: .preset(.scrollLeft)),
                .swipeRight: ButtonGestureBinding(singleClick: .preset(.scrollRight)),
            ]

        case .desktopWindows:
            return [
                .up: ButtonGestureBinding(singleClick: .preset(.windowMaximize)),
                .down: ButtonGestureBinding(singleClick: .preset(.windowCenter)),
                .left: ButtonGestureBinding(singleClick: .preset(.windowLeftHalf)),
                .right: ButtonGestureBinding(singleClick: .preset(.windowRightHalf)),
                .ok: ButtonGestureBinding(singleClick: .preset(.spotlight)),
                .back: ButtonGestureBinding(singleClick: .preset(.minimizeWindow)),
                .menu: ButtonGestureBinding(singleClick: .preset(.missionControl)),
                .home: ButtonGestureBinding(singleClick: .preset(.showDesktop)),
            ]
        }
    }

    private var gamepadBindings: [GamepadControl: ButtonGestureBinding] {
        switch self {
        case .blank:
            return [:]

        case .senPlayerMedia:
            return [
                .dpadUp: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .dpadDown: ButtonGestureBinding(singleClick: .preset(.scrollDown)),
                .dpadLeft: ButtonGestureBinding(singleClick: .preset(.scrollLeft)),
                .dpadRight: ButtonGestureBinding(singleClick: .preset(.scrollRight)),
                .buttonA: ButtonGestureBinding(singleClick: .preset(.mouseLeftClick)),
                .buttonB: ButtonGestureBinding(singleClick: .preset(.escape)),
                .buttonX: ButtonGestureBinding(singleClick: .preset(.cursorToggleLeftRight)),
                .buttonY: ButtonGestureBinding(singleClick: .preset(.playPause)),
                .leftShoulder: ButtonGestureBinding(singleClick: .preset(.cursorToWindowLeft)),
                .rightShoulder: ButtonGestureBinding(singleClick: .preset(.cursorToWindowRight)),
                .leftThumbstickButton: ButtonGestureBinding(singleClick: .toggleMouseMode),
                .rightThumbstickButton: ButtonGestureBinding(singleClick: .preset(.mouseRightClick)),
            ]

        case .mouseBrowser:
            return [
                .dpadUp: ButtonGestureBinding(singleClick: .preset(.mouseMoveUp)),
                .dpadDown: ButtonGestureBinding(singleClick: .preset(.mouseMoveDown)),
                .dpadLeft: ButtonGestureBinding(singleClick: .preset(.mouseMoveLeft)),
                .dpadRight: ButtonGestureBinding(singleClick: .preset(.mouseMoveRight)),
                .buttonA: ButtonGestureBinding(singleClick: .preset(.mouseLeftClick)),
                .buttonB: ButtonGestureBinding(singleClick: .preset(.mouseRightClick)),
                .buttonX: ButtonGestureBinding(singleClick: .preset(.browserBack)),
                .buttonY: ButtonGestureBinding(singleClick: .preset(.mouseDoubleClick)),
                .leftShoulder: ButtonGestureBinding(singleClick: .preset(.previousTab)),
                .rightShoulder: ButtonGestureBinding(singleClick: .preset(.nextTab)),
            ]

        case .desktopWindows:
            return [
                .dpadUp: ButtonGestureBinding(singleClick: .preset(.windowMaximize)),
                .dpadDown: ButtonGestureBinding(singleClick: .preset(.windowCenter)),
                .dpadLeft: ButtonGestureBinding(singleClick: .preset(.windowLeftHalf)),
                .dpadRight: ButtonGestureBinding(singleClick: .preset(.windowRightHalf)),
                .leftShoulder: ButtonGestureBinding(singleClick: .preset(.spaceLeft)),
                .rightShoulder: ButtonGestureBinding(singleClick: .preset(.spaceRight)),
                .buttonA: ButtonGestureBinding(singleClick: .preset(.spotlight)),
                .buttonB: ButtonGestureBinding(singleClick: .preset(.missionControl)),
            ]
        }
    }
}
