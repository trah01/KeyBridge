import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// 捕获光标在活动窗口内归一化位置的结果（用于 3 秒倒计时取点）。
struct CapturedCursorTarget: Equatable {
    let relativeX: Double
    let relativeY: Double
    let screenX: Double
    let screenY: Double
    let appName: String?
}

/// 前台窗口边界读取、目标坐标换算与基于辅助功能的窗口排布。
enum WindowGeometryService {
    /// 获取当前前台应用焦点窗口的 CoreGraphics 坐标系矩形（Y 轴向下）。
    static func frontmostWindowFrame() -> CGRect? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = frontApp.processIdentifier

        if AXIsProcessTrusted(), let axWindow = focusedAXWindow(pid: pid), let rect = windowFrame(of: axWindow) {
            return rect
        }

        if let cgRect = frontmostCGWindowFrame(pid: pid) {
            return cgRect
        }

        return activeDisplayBounds(containing: CGEvent(source: nil)?.location)
    }

    /// 将 MouseTargetLocation 解析为可直接注入的屏幕全局坐标。
    static func resolveScreenPoint(
        for target: MouseTargetLocation,
        currentCursor: CGPoint? = CGEvent(source: nil)?.location,
        windowFrame: CGRect? = nil,
        displayBounds: CGRect? = nil
    ) -> CGPoint? {
        let cursor = currentCursor
        switch target {
        case .currentCursor:
            return cursor

        case .windowRegion(let region):
            let bounds = windowFrame ?? frontmostWindowFrame() ?? displayBounds ?? activeDisplayBounds(containing: cursor)
            guard let bounds else { return cursor }
            return clampPointToDisplays(region.resolvePoint(in: bounds, currentCursor: cursor))

        case .windowRelative(let x, let y):
            let bounds = windowFrame ?? frontmostWindowFrame() ?? displayBounds ?? activeDisplayBounds(containing: cursor)
            guard let bounds else { return cursor }
            let rx = CGFloat(MouseTargetLocation.clampUnit(x))
            let ry = CGFloat(MouseTargetLocation.clampUnit(y))
            let point = CGPoint(x: bounds.minX + bounds.width * rx, y: bounds.minY + bounds.height * ry)
            return clampPointToDisplays(point)

        case .screenPoint(let x, let y):
            return clampPointToDisplays(CGPoint(x: x, y: y))
        }
    }

    /// 捕获当前光标位置及其相对当前前台窗口的百分比坐标。
    static func captureCurrentCursorTarget() -> CapturedCursorTarget? {
        guard let cursor = CGEvent(source: nil)?.location else { return nil }
        let frontApp = NSWorkspace.shared.frontmostApplication
        let frame = frontmostWindowFrame() ?? activeDisplayBounds(containing: cursor) ?? CGDisplayBounds(CGMainDisplayID())
        let rx = frame.width > 1 ? MouseTargetLocation.clampUnit(Double((cursor.x - frame.minX) / frame.width)) : 0.5
        let ry = frame.height > 1 ? MouseTargetLocation.clampUnit(Double((cursor.y - frame.minY) / frame.height)) : 0.5
        return CapturedCursorTarget(
            relativeX: rx,
            relativeY: ry,
            screenX: Double(cursor.x),
            screenY: Double(cursor.y),
            appName: frontApp?.localizedName
        )
    }

    /// 计算窗口排布在可视屏幕区域内的目标矩形（纯逻辑，便于单元测试）。
    static func tilingFrame(for preset: WindowTilePreset, inVisibleFrame visible: CGRect) -> CGRect {
        switch preset {
        case .leftHalf:
            return CGRect(
                x: visible.minX.rounded(),
                y: visible.minY.rounded(),
                width: (visible.width * 0.5).rounded(),
                height: visible.height.rounded()
            )
        case .rightHalf:
            let halfWidth = (visible.width * 0.5).rounded()
            return CGRect(
                x: (visible.minX + halfWidth).rounded(),
                y: visible.minY.rounded(),
                width: (visible.width - halfWidth).rounded(),
                height: visible.height.rounded()
            )
        case .maximize:
            return CGRect(
                x: visible.minX.rounded(),
                y: visible.minY.rounded(),
                width: visible.width.rounded(),
                height: visible.height.rounded()
            )
        case .center:
            let width = min(max(visible.width * 0.72, 720), visible.width).rounded()
            let height = min(max(visible.height * 0.78, 520), visible.height).rounded()
            return CGRect(
                x: (visible.midX - width * 0.5).rounded(),
                y: (visible.midY - height * 0.5).rounded(),
                width: width,
                height: height
            )
        }
    }

    /// 对前台焦点窗口执行左半屏 / 右半屏 / 最大化 / 居中排布。
    @discardableResult
    static func applyWindowTile(_ preset: WindowTilePreset) -> Bool {
        guard AXIsProcessTrusted(),
              let frontApp = NSWorkspace.shared.frontmostApplication,
              let axWindow = focusedAXWindow(pid: frontApp.processIdentifier)
        else { return false }

        let currentRect = windowFrame(of: axWindow)
        guard let visible = cgVisibleFrame(containing: currentRect) else { return false }
        let target = tilingFrame(for: preset, inVisibleFrame: visible)

        var pos = CGPoint(x: target.origin.x, y: target.origin.y)
        var size = CGSize(width: target.size.width, height: target.size.height)
        guard let posVal = AXValueCreate(.cgPoint, &pos),
              let sizeVal = AXValueCreate(.cgSize, &size)
        else { return false }

        let setPos = AXUIElementSetAttributeValue(axWindow, kAXPositionAttribute as CFString, posVal)
        let setSize = AXUIElementSetAttributeValue(axWindow, kAXSizeAttribute as CFString, sizeVal)
        // 部分应用调整尺寸后会微调原点，再同步一次位置确保精确贴边。
        _ = AXUIElementSetAttributeValue(axWindow, kAXPositionAttribute as CFString, posVal)
        return setPos == .success || setSize == .success
    }

    static func clampPointToDisplays(_ point: CGPoint) -> CGPoint {
        let bounds = allActiveDisplayBounds()
        guard !bounds.isEmpty else { return point }
        if bounds.contains(where: { $0.contains(point) }) {
            return point
        }
        let union = bounds.reduce(CGRect.null) { $0.union($1) }
        guard !union.isNull else { return point }
        return CGPoint(
            x: min(max(point.x, union.minX), union.maxX - 1),
            y: min(max(point.y, union.minY), union.maxY - 1)
        )
    }

    static func activeDisplayBounds(containing point: CGPoint?) -> CGRect? {
        let bounds = allActiveDisplayBounds()
        if let point, let hit = bounds.first(where: { $0.contains(point) }) {
            return hit
        }
        return bounds.first ?? CGDisplayBounds(CGMainDisplayID())
    }

    // MARK: - 内部辅助

    private static func allActiveDisplayBounds() -> [CGRect] {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return []
        }
        var displays = Array(repeating: CGDirectDisplayID(0), count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displays, &displayCount) == .success else {
            return []
        }
        return displays.prefix(Int(displayCount)).map(CGDisplayBounds)
    }

    private static func focusedAXWindow(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        for attr in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var ref: CFTypeRef?
            if AXUIElementCopyAttributeValue(app, attr as CFString, &ref) == .success,
               let cfRef = ref,
               CFGetTypeID(cfRef) == AXUIElementGetTypeID() {
                return unsafeBitCast(cfRef, to: AXUIElement.self)
            }
        }
        return nil
    }

    private static func windowFrame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posCF = posRef, CFGetTypeID(posCF) == AXValueGetTypeID(),
              let sizeCF = sizeRef, CFGetTypeID(sizeCF) == AXValueGetTypeID()
        else { return nil }

        let posValue = unsafeBitCast(posCF, to: AXValue.self)
        let sizeValue = unsafeBitCast(sizeCF, to: AXValue.self)
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue, .cgPoint, &origin),
              AXValueGetValue(sizeValue, .cgSize, &size),
              size.width > 1, size.height > 1
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func frontmostCGWindowFrame(pid: pid_t) -> CGRect? {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        for info in windows {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  rect.width >= 80, rect.height >= 80
            else { continue }
            return rect
        }
        return nil
    }

    private static func cgVisibleFrame(containing windowRect: CGRect?) -> CGRect? {
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        let targetPoint: CGPoint? = windowRect.map { CGPoint(x: $0.midX, y: $0.midY) }
            ?? CGEvent(source: nil)?.location

        let chosenScreen: NSScreen = {
            guard let pt = targetPoint else { return NSScreen.main ?? screens[0] }
            for screen in screens {
                if let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                   CGDisplayBounds(displayID).contains(pt) {
                    return screen
                }
            }
            return NSScreen.main ?? screens[0]
        }()

        let visible = chosenScreen.visibleFrame
        return CGRect(
            x: visible.origin.x,
            y: primaryHeight - visible.maxY,
            width: visible.width,
            height: visible.height
        )
    }
}
