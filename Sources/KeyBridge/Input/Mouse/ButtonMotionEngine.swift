import CoreGraphics
import Foundation

/// 60Hz 按键驱动连续运动引擎：为遥控器/手柄方向键提供丝滑加速鼠标光标移动与连续平滑滚动。
@MainActor
final class ButtonMotionEngine {
    nonisolated static let cursorInitialNudgePoints: CGFloat = 10
    nonisolated static let cursorHoldDelaySeconds: TimeInterval = 0.12
    nonisolated static let scrollHoldDelaySeconds: TimeInterval = 0.14

    private struct ActiveCursorMotion {
        let dx: CGFloat
        let dy: CGFloat
        let startedAt: TimeInterval
    }

    private struct ActiveScrollMotion {
        let action: MouseScrollAction
        let startedAt: TimeInterval
    }

    private var cursorMotions: [InputControl: ActiveCursorMotion] = [:]
    private var scrollMotions: [InputControl: ActiveScrollMotion] = [:]
    private var timer: DispatchSourceTimer?

    var hasActiveMotions: Bool {
        !cursorMotions.isEmpty || !scrollMotions.isEmpty
    }

    /// 开始某个按键的平滑光标移动（按下即微调一步，按住后进入 60Hz 平滑加速）。
    func beginCursorMove(control: InputControl, dx: CGFloat, dy: CGFloat) {
        let now = ProcessInfo.processInfo.systemUptime
        let wasEmpty = cursorMotions[control] == nil
        cursorMotions[control] = ActiveCursorMotion(dx: dx, dy: dy, startedAt: now)
        if wasEmpty {
            MouseInjector.moveCursor(
                byDeltaX: dx * Self.cursorInitialNudgePoints,
                deltaY: dy * Self.cursorInitialNudgePoints
            )
        }
        startTimerIfNeeded()
    }

    /// 开始某个按键的 60Hz 连续平滑滚动（按下即触发一次缓动滚动，按住后进入连续平滑滚动）。
    func beginSmoothScroll(control: InputControl, action: MouseScrollAction) {
        let now = ProcessInfo.processInfo.systemUptime
        let wasEmpty = scrollMotions[control] == nil
        scrollMotions[control] = ActiveScrollMotion(action: action, startedAt: now)
        if wasEmpty {
            _ = MouseInjector.performScroll(action, useSmoothTapBurst: true)
        }
        startTimerIfNeeded()
    }

    func endMotion(for control: InputControl) {
        cursorMotions.removeValue(forKey: control)
        scrollMotions.removeValue(forKey: control)
        if !hasActiveMotions {
            stopTimer()
        }
    }

    func stopAll() {
        cursorMotions.removeAll()
        scrollMotions.removeAll()
        stopTimer()
    }

    // MARK: - 纯数学加速曲线（便于单元测试）

    /// 根据按住时长计算单帧（60Hz）光标移动像素步长：起步精准微调，长按平滑加速。
    nonisolated static func cursorFrameSpeed(elapsedSeconds: TimeInterval) -> CGFloat {
        guard elapsedSeconds >= cursorHoldDelaySeconds else { return 0 }
        let hold = elapsedSeconds - cursorHoldDelaySeconds
        let progress = min(1.0, hold / 0.85)
        let eased = progress * progress * (3.0 - 2.0 * progress)
        return CGFloat(4.5 + eased * 14.5)
    }

    /// 根据档位（1...10）与按住时长计算单帧（60Hz）平滑滚动像素步长。
    nonisolated static func scrollFramePixels(amount: Int, elapsedSeconds: TimeInterval) -> Int32 {
        guard elapsedSeconds >= scrollHoldDelaySeconds else { return 0 }
        let clamped = Double(min(max(amount, 1), 10))
        let hold = elapsedSeconds - scrollHoldDelaySeconds
        let boost = 1.0 + min(0.75, hold * 0.9)
        return max(1, Int32((clamped * 2.4 * boost).rounded()))
    }

    // MARK: - 定时驱动

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + .milliseconds(16), repeating: .milliseconds(16), leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in
            self?.tick()
        }
        timer = source
        source.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        guard hasActiveMotions else {
            stopTimer()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime

        if !cursorMotions.isEmpty {
            var totalDX: CGFloat = 0
            var totalDY: CGFloat = 0
            var longestElapsed: TimeInterval = 0
            for motion in cursorMotions.values {
                totalDX += motion.dx
                totalDY += motion.dy
                longestElapsed = max(longestElapsed, now - motion.startedAt)
            }
            let speed = Self.cursorFrameSpeed(elapsedSeconds: longestElapsed)
            let length = hypot(totalDX, totalDY)
            if speed > 0 && length > 0.01 {
                let normX = (totalDX / length) * speed
                let normY = (totalDY / length) * speed
                MouseInjector.moveCursor(byDeltaX: normX, deltaY: normY)
            }
        }

        if !scrollMotions.isEmpty {
            var deltaX: Int32 = 0
            var deltaY: Int32 = 0
            for motion in scrollMotions.values {
                let step = Self.scrollFramePixels(
                    amount: motion.action.clampedAmount,
                    elapsedSeconds: now - motion.startedAt
                )
                guard step > 0 else { continue }
                let sign = motion.action.direction.scrollSign
                deltaX += sign.x * step
                deltaY += sign.y * step
            }
            if deltaX != 0 || deltaY != 0 {
                MouseInjector.postPixelScroll(deltaY: deltaY, deltaX: deltaX)
            }
        }
    }
}
