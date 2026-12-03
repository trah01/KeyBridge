import Combine
import Foundation

/// 主线程闪烁时序控制器：驱动「按键监听」状态机并在重复按下或停止监听时取消过期调度任务。
@MainActor
final class KeyListenController: ObservableObject {
    typealias StepScheduler = (Int, @escaping @MainActor () -> Void) -> DispatchWorkItem

    @Published private(set) var session = KeyListenSession()

    private let scheduleStep: StepScheduler
    private var flashWorkItem: DispatchWorkItem?

    init(scheduleStep: @escaping StepScheduler = KeyListenController.defaultScheduleStep) {
        self.scheduleStep = scheduleStep
    }

    var isListening: Bool {
        session.isListening
    }

    func setListening(_ enabled: Bool) {
        guard enabled != session.isListening else { return }
        flashWorkItem?.cancel()
        flashWorkItem = nil
        if enabled {
            session.start()
        } else {
            session.stop()
        }
    }

    func recordControlPress(_ control: InputControl) {
        recordDetection(.control(control))
    }

    func recordVoiceKeyPress() {
        recordDetection(.remoteVoiceKey)
    }

    func highlightIntensity(for control: InputControl) -> KeyHighlightIntensity {
        session.highlightIntensity(for: control)
    }

    private func recordDetection(_ target: KeyListenTarget) {
        guard session.isListening else { return }
        flashWorkItem?.cancel()
        flashWorkItem = nil

        if let nextDelayMs = session.recordDetection(target) {
            scheduleNext(delayMs: nextDelayMs, sequence: session.eventSequence)
        }
    }

    private func scheduleNext(delayMs: Int, sequence: UInt64) {
        flashWorkItem = scheduleStep(delayMs) { [weak self] in
            guard let self else { return }
            self.flashWorkItem = nil
            if let nextDelayMs = self.session.advanceFlash(forSequence: sequence) {
                self.scheduleNext(delayMs: nextDelayMs, sequence: sequence)
            }
        }
    }

    nonisolated static func defaultScheduleStep(delayMs: Int, action: @escaping @MainActor () -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem {
            MainActor.assumeIsolated {
                action()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delayMs), execute: item)
        return item
    }
}
