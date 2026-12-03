import Foundation

/// 按键监听识别到的物理目标（可映射到绑定行的遥控器/手柄控件，或走独立语音链路的语音键）。
enum KeyListenTarget: Equatable, Hashable {
    case control(InputControl)
    case remoteVoiceKey

    var control: InputControl? {
        switch self {
        case .control(let input): return input
        case .remoteVoiceKey: return nil
        }
    }

    var rowID: String? {
        control?.rowID
    }

    var controllerKind: ControllerKind {
        switch self {
        case .control(let input): return input.kind
        case .remoteVoiceKey: return .remote
        }
    }

    func displayName(gamepadStyle: GamepadStyle, remoteLayout: RemoteLayoutPreset? = nil) -> String {
        switch self {
        case .control(.remote(let button)):
            let name = button.displayName(in: remoteLayout)
            return L10n.tr("遥控器 · \(name)", "Remote · \(name)")
        case .control(.gamepad(let control)):
            let name = control.displayName(style: gamepadStyle)
            return L10n.tr("手柄 · \(name)", "Gamepad · \(name)")
        case .remoteVoiceKey:
            return L10n.tr("遥控器 · 语音键", "Remote · Voice Button")
        }
    }
}

/// 绑定行当前的监听高亮与闪烁阶段。
enum KeyHighlightIntensity: Equatable {
    case none
    case flashOn
    case flashOff
    case settled
}

/// 单步闪烁调度节点：描述当前阶段强度与保持时长（0ms 表示停留在终态）。
struct KeyListenFlashStep: Equatable {
    let intensity: KeyHighlightIntensity
    let durationMs: Int
}

/// 纯状态机：管理「按键监听」模式的启停、识别结果去旧与三连闪烁时序步进。
struct KeyListenSession: Equatable {
    static let defaultFlashSchedule: [KeyListenFlashStep] = [
        KeyListenFlashStep(intensity: .flashOn, durationMs: 210),
        KeyListenFlashStep(intensity: .flashOff, durationMs: 140),
        KeyListenFlashStep(intensity: .flashOn, durationMs: 210),
        KeyListenFlashStep(intensity: .flashOff, durationMs: 140),
        KeyListenFlashStep(intensity: .flashOn, durationMs: 230),
        KeyListenFlashStep(intensity: .settled, durationMs: 0),
    ]

    private(set) var isListening: Bool = false
    private(set) var detectedTarget: KeyListenTarget?
    private(set) var highlightIntensity: KeyHighlightIntensity = .none
    private(set) var eventSequence: UInt64 = 0
    private(set) var stepIndex: Int = 0

    mutating func start() {
        isListening = true
        detectedTarget = nil
        highlightIntensity = .none
        stepIndex = 0
    }

    mutating func stop() {
        isListening = false
        detectedTarget = nil
        highlightIntensity = .none
        stepIndex = 0
    }

    /// 记录一次新按键按下；返回第一步闪烁持续时间（ms），无后续步进则返回 nil。
    mutating func recordDetection(_ target: KeyListenTarget) -> Int? {
        guard isListening else { return nil }
        eventSequence &+= 1
        detectedTarget = target
        stepIndex = 0

        switch target {
        case .remoteVoiceKey:
            highlightIntensity = .settled
            return nil
        case .control:
            guard let first = Self.defaultFlashSchedule.first else {
                highlightIntensity = .settled
                return nil
            }
            highlightIntensity = first.intensity
            return first.durationMs > 0 ? first.durationMs : nil
        }
    }

    /// 推进同一次按键序列的闪烁阶段；序列号过期或已停止时返回 nil。
    mutating func advanceFlash(forSequence sequence: UInt64) -> Int? {
        guard isListening, sequence == eventSequence else { return nil }
        let nextIndex = stepIndex + 1
        guard nextIndex < Self.defaultFlashSchedule.count else { return nil }
        stepIndex = nextIndex
        let step = Self.defaultFlashSchedule[nextIndex]
        highlightIntensity = step.intensity
        return step.durationMs > 0 ? step.durationMs : nil
    }

    func highlightIntensity(for control: InputControl) -> KeyHighlightIntensity {
        detectedTarget == .control(control) ? highlightIntensity : .none
    }
}
