import CoreGraphics
import Foundation

/// 60Hz 手柄摇杆模拟引擎：左摇杆平滑移动鼠标光标，右摇杆平滑滚动页面。
final class AnalogStickEngine {
    private let lock = NSLock()
    private var leftAxis = CGPoint.zero
    private var rightAxis = CGPoint.zero
    private var settings = GamepadSettings()
    private var timer: DispatchSourceTimer?

    func updateSettings(_ newSettings: GamepadSettings) {
        lock.lock()
        settings = newSettings
        let needsTimer = newSettings.enabled && (newSettings.leftStickMouseEnabled || newSettings.rightStickScrollEnabled)
        lock.unlock()
        if needsTimer {
            startIfNeeded()
        } else {
            stop()
        }
    }

    func updateLeftStick(x: Float, y: Float) {
        lock.lock()
        leftAxis = CGPoint(x: CGFloat(x), y: CGFloat(y))
        lock.unlock()
    }

    func updateRightStick(x: Float, y: Float) {
        lock.lock()
        rightAxis = CGPoint(x: CGFloat(x), y: CGFloat(y))
        lock.unlock()
    }

    func resetAxes() {
        lock.lock()
        leftAxis = .zero
        rightAxis = .zero
        lock.unlock()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        resetAxes()
    }

    private func startIfNeeded() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        source.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in
            self?.tick()
        }
        timer = source
        source.resume()
    }

    private func tick() {
        lock.lock()
        let cfg = settings
        let left = leftAxis
        let right = rightAxis
        lock.unlock()

        guard cfg.enabled else { return }
        let deadzone = CGFloat(max(0.05, min(0.7, cfg.stickDeadzone)))

        if cfg.leftStickMouseEnabled {
            let dx = Self.shapedAxis(left.x, deadzone: deadzone) * CGFloat(cfg.mouseSensitivity)
            // GameController Y 轴向上为正，CoreGraphics 屏幕坐标向下为正。
            let dy = -Self.shapedAxis(left.y, deadzone: deadzone) * CGFloat(cfg.mouseSensitivity)
            if abs(dx) >= 0.5 || abs(dy) >= 0.5 {
                KeyInjector.postMouseMove(deltaX: dx, deltaY: dy)
            }
        }

        if cfg.rightStickScrollEnabled {
            let scrollY = Self.shapedAxis(right.y, deadzone: deadzone) * CGFloat(cfg.scrollSensitivity) * 4.5
            let scrollX = -Self.shapedAxis(right.x, deadzone: deadzone) * CGFloat(cfg.scrollSensitivity) * 3.5
            if abs(scrollY) >= 1 || abs(scrollX) >= 1 {
                KeyInjector.postSmoothScroll(deltaY: Int32(scrollY.rounded()), deltaX: Int32(scrollX.rounded()))
            }
        }
    }

    static func shapedAxis(_ raw: CGFloat, deadzone: CGFloat) -> CGFloat {
        let magnitude = abs(raw)
        guard magnitude > deadzone else { return 0 }
        let normalized = min(1, (magnitude - deadzone) / max(0.01, 1 - deadzone))
        // 轻微二次曲线让微调更精准，推到底更迅速。
        let curved = normalized * normalized * 0.65 + normalized * 0.35
        return raw >= 0 ? curved : -curved
    }

    deinit { stop() }
}
