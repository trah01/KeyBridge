import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// 负责所有模拟鼠标指针移动、点击、双击、拖拽与平滑/按行滚动事件注入。
enum MouseInjector {
    private static let stateLock = NSLock()
    nonisolated(unsafe) private static var leftButtonHeld = false
    nonisolated(unsafe) private static var lastVirtualClickTime: TimeInterval = 0
    nonisolated(unsafe) private static var lastVirtualClickPoint: CGPoint = .zero
    nonisolated(unsafe) private static var virtualClickCount: Int64 = 0

    static var isLeftButtonHeld: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return leftButtonHeld
    }

    static func moveCursor(byDeltaX deltaX: CGFloat, deltaY: CGFloat) {
        guard AXIsProcessTrusted(),
              let current = CGEvent(source: nil)?.location
        else { return }
        let next = WindowGeometryService.clampPointToDisplays(
            CGPoint(x: current.x + deltaX, y: current.y + deltaY)
        )
        postCursorMove(to: next, deltaX: deltaX, deltaY: deltaY)
    }

    @discardableResult
    static func moveCursor(to target: MouseTargetLocation) -> CGPoint? {
        guard AXIsProcessTrusted(),
              let destination = WindowGeometryService.resolveScreenPoint(for: target)
        else { return nil }
        let current = CGEvent(source: nil)?.location ?? destination
        postCursorMove(
            to: destination,
            deltaX: destination.x - current.x,
            deltaY: destination.y - current.y
        )
        return destination
    }

    /// 执行可配置的模拟鼠标点击或移动动作（支持单/双/右/中键、目标区域定位与点击后恢复原位置）。
    @discardableResult
    static func performClick(_ action: MouseClickAction) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let previous = CGEvent(source: nil)?.location
        guard let location = WindowGeometryService.resolveScreenPoint(
            for: action.target,
            currentCursor: previous
        ) else { return false }

        if let prev = previous, hypot(location.x - prev.x, location.y - prev.y) >= 1 {
            postCursorMove(to: location, deltaX: location.x - prev.x, deltaY: location.y - prev.y)
        }

        switch action.kind {
        case .moveOnly:
            return true
        case .leftClick:
            postButtonClick(button: .left, downType: .leftMouseDown, upType: .leftMouseUp, at: location, clickState: 1)
        case .doubleClick:
            postButtonClick(button: .left, downType: .leftMouseDown, upType: .leftMouseUp, at: location, clickState: 1)
            postButtonClick(button: .left, downType: .leftMouseDown, upType: .leftMouseUp, at: location, clickState: 2)
        case .rightClick:
            postButtonClick(button: .right, downType: .rightMouseDown, upType: .rightMouseUp, at: location, clickState: 1)
        case .middleClick:
            postButtonClick(
                button: .center,
                downType: .otherMouseDown,
                upType: .otherMouseUp,
                at: location,
                clickState: 1,
                buttonNumber: 2
            )
        }

        if action.restoreCursor, let prev = previous, action.target != .currentCursor {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(35)) {
                postCursorMove(to: prev, deltaX: prev.x - location.x, deltaY: prev.y - location.y)
            }
        }
        return true
    }

    /// 切换鼠标左键按住/拖拽状态（开启后任意光标移动均发送 leftMouseDragged）。
    @discardableResult
    static func toggleLeftButtonHold() -> Bool {
        guard AXIsProcessTrusted(),
              let location = CGEvent(source: nil)?.location
        else { return false }

        stateLock.lock()
        let nextHeld = !leftButtonHeld
        leftButtonHeld = nextHeld
        stateLock.unlock()

        let eventType: CGEventType = nextHeld ? .leftMouseDown : .leftMouseUp
        postMouseEdge(button: .left, type: eventType, at: location, clickState: 1)
        return nextHeld
    }

    /// 虚拟鼠标模式下按下/抬起原生左键（支持自动连续双击与按住拖拽）。
    static func setVirtualLeftButton(pressed: Bool) {
        guard AXIsProcessTrusted(),
              let location = CGEvent(source: nil)?.location
        else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let clickState: Int64
        stateLock.lock()
        if pressed {
            let interval = now - lastVirtualClickTime
            let distance = hypot(location.x - lastVirtualClickPoint.x, location.y - lastVirtualClickPoint.y)
            if interval <= NSEvent.doubleClickInterval && distance <= 8 {
                virtualClickCount = min(virtualClickCount + 1, 3)
            } else {
                virtualClickCount = 1
            }
            lastVirtualClickTime = now
            lastVirtualClickPoint = location
            leftButtonHeld = true
            clickState = virtualClickCount
        } else {
            leftButtonHeld = false
            clickState = max(1, virtualClickCount)
        }
        stateLock.unlock()

        postMouseEdge(
            button: .left,
            type: pressed ? .leftMouseDown : .leftMouseUp,
            at: location,
            clickState: clickState
        )
    }

    /// 安全释放可能仍处于按住状态的鼠标左键（切换模式、取消操作或退出应用时调用）。
    static func releaseLeftButtonIfHeld() {
        stateLock.lock()
        let wasHeld = leftButtonHeld
        leftButtonHeld = false
        stateLock.unlock()
        guard wasHeld, AXIsProcessTrusted(), let location = CGEvent(source: nil)?.location else { return }
        postMouseEdge(button: .left, type: .leftMouseUp, at: location, clickState: 1)
    }

    /// 执行一次模拟鼠标滚动（支持平滑像素缓动脉冲、按行滚轮及目标区域自动定位）。
    @discardableResult
    static func performScroll(_ action: MouseScrollAction, useSmoothTapBurst: Bool = true) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        if action.target != .currentCursor {
            _ = moveCursor(to: action.target)
        }

        let amount = Int32(action.clampedAmount)
        let sign = action.direction.scrollSign

        switch action.mode {
        case .lineWheel:
            let lines = max(1, amount)
            postLineScroll(deltaY: sign.y * lines, deltaX: sign.x * lines)
            return true

        case .smoothPixel:
            let totalPixels = Int32(amount * 16)
            if !useSmoothTapBurst {
                postPixelScroll(deltaY: sign.y * totalPixels, deltaX: sign.x * totalPixels)
                return true
            }
            // 分 4 帧缓出释放像素滚动，模拟触控板轻扫，兼容 SwiftUI / Catalyst (SenPlayer) / AppKit。
            let weights: [Double] = [0.34, 0.28, 0.22, 0.16]
            for (index, weight) in weights.enumerated() {
                let step = max(1, Int32((Double(totalPixels) * weight).rounded()))
                let dy = sign.y * step
                let dx = sign.x * step
                if index == 0 {
                    postPixelScroll(deltaY: dy, deltaX: dx)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(index * 14)) {
                        postPixelScroll(deltaY: dy, deltaX: dx)
                    }
                }
            }
            return true
        }
    }

    static func postLineScroll(deltaY: Int32, deltaX: Int32 = 0) {
        guard AXIsProcessTrusted(),
              let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(
                scrollWheelEvent2Source: source,
                units: .line,
                wheelCount: 2,
                wheel1: deltaY,
                wheel2: deltaX,
                wheel3: 0
              )
        else { return }
        event.setIntegerValueField(.eventSourceUserData, value: KeyInjector.syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }

    static func postPixelScroll(deltaY: Int32, deltaX: Int32 = 0) {
        guard AXIsProcessTrusted(),
              let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(
                scrollWheelEvent2Source: source,
                units: .pixel,
                wheelCount: 2,
                wheel1: deltaY,
                wheel2: deltaX,
                wheel3: 0
              )
        else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(deltaY))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(deltaX))
        event.setIntegerValueField(.eventSourceUserData, value: KeyInjector.syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }

    // MARK: - 内部事件构造

    private static func postCursorMove(to point: CGPoint, deltaX: CGFloat, deltaY: CGFloat) {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let held = isLeftButtonHeld
        let eventType: CGEventType = held ? .leftMouseDragged : .mouseMoved
        guard let move = CGEvent(
            mouseEventSource: source,
            mouseType: eventType,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else { return }
        move.setIntegerValueField(.mouseEventDeltaX, value: Int64(deltaX.rounded()))
        move.setIntegerValueField(.mouseEventDeltaY, value: Int64(deltaY.rounded()))
        move.setIntegerValueField(.eventSourceUserData, value: KeyInjector.syntheticEventMarker)
        move.post(tap: .cghidEventTap)
    }

    private static func postButtonClick(
        button: CGMouseButton,
        downType: CGEventType,
        upType: CGEventType,
        at location: CGPoint,
        clickState: Int64,
        buttonNumber: Int64? = nil
    ) {
        postMouseEdge(button: button, type: downType, at: location, clickState: clickState, buttonNumber: buttonNumber)
        postMouseEdge(button: button, type: upType, at: location, clickState: clickState, buttonNumber: buttonNumber)
    }

    private static func postMouseEdge(
        button: CGMouseButton,
        type: CGEventType,
        at location: CGPoint,
        clickState: Int64,
        buttonNumber: Int64? = nil
    ) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(
                mouseEventSource: source,
                mouseType: type,
                mouseCursorPosition: location,
                mouseButton: button
              )
        else { return }
        event.setIntegerValueField(.mouseEventClickState, value: clickState)
        if let buttonNumber {
            event.setIntegerValueField(.mouseEventButtonNumber, value: buttonNumber)
        }
        event.setIntegerValueField(.eventSourceUserData, value: KeyInjector.syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }
}
