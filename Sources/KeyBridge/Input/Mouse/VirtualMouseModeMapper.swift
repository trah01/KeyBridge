import CoreGraphics
import Foundation

/// 虚拟鼠标模式下，将物理遥控器/手柄控件映射为鼠标交互语义（纯逻辑，便于单元测试）。
enum VirtualMouseCommand: Equatable {
    case cursorMove(dx: CGFloat, dy: CGFloat)
    case leftButton
    case rightClick
    case smoothScroll(ScrollDirection)
    case toggleLeftRightPane
    case passthrough
}

enum VirtualMouseModeMapper {
    static func command(for control: InputControl, binding: ButtonGestureBinding) -> VirtualMouseCommand {
        // 如果该物理键本身绑定了「切换虚拟鼠标模式」，始终交由正常手势识别器触发退出，避免卡在鼠标模式。
        if binding.containsAction({ $0 == .toggleMouseMode }) {
            return .passthrough
        }
        // 全局切方案键与直接语音键在鼠标模式下也保持原有功能。
        if binding.singleClick == .switchProfile || binding.singleClick == .triggerVoice {
            return .passthrough
        }

        switch control {
        case .remote(.up), .gamepad(.dpadUp), .gamepad(.leftStickUp):
            return .cursorMove(dx: 0, dy: -1)
        case .remote(.down), .gamepad(.dpadDown), .gamepad(.leftStickDown):
            return .cursorMove(dx: 0, dy: 1)
        case .remote(.left), .gamepad(.dpadLeft), .gamepad(.leftStickLeft):
            return .cursorMove(dx: -1, dy: 0)
        case .remote(.right), .gamepad(.dpadRight), .gamepad(.leftStickRight):
            return .cursorMove(dx: 1, dy: 0)
        case .remote(.ok), .gamepad(.buttonA):
            return .leftButton
        case .remote(.back), .gamepad(.buttonB):
            return .rightClick
        case .remote(.swipeUp), .gamepad(.rightStickUp):
            return .smoothScroll(.up)
        case .remote(.swipeDown), .gamepad(.rightStickDown):
            return .smoothScroll(.down)
        case .remote(.swipeLeft), .gamepad(.rightStickLeft):
            return .smoothScroll(.left)
        case .remote(.swipeRight), .gamepad(.rightStickRight):
            return .smoothScroll(.right)
        case .remote(.menu), .gamepad(.buttonX):
            return .toggleLeftRightPane
        default:
            return .passthrough
        }
    }
}
