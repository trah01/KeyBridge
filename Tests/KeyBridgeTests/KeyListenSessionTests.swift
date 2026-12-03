import Foundation
import Testing
@testable import KeyBridge

@Suite("Key Listen Session Tests", .serialized)
struct KeyListenSessionTests {
    @Test("Ignores detections while listening is inactive")
    func ignoresDetectionsWhenStopped() {
        var session = KeyListenSession()
        let delay = session.recordDetection(.control(.remote(.menu)))

        #expect(delay == nil)
        #expect(!session.isListening)
        #expect(session.eventSequence == 0)
        #expect(session.detectedTarget == nil)
        #expect(session.highlightIntensity == .none)
        #expect(session.highlightIntensity(for: .remote(.menu)) == .none)
    }

    @Test("Completes three-blink flash cycle and settles on detected control")
    func completesThreeBlinkFlashCycleToSettled() {
        var session = KeyListenSession()
        session.start()

        let target = InputControl.remote(.menu)
        let firstDelay = session.recordDetection(.control(target))
        #expect(firstDelay == 210)
        #expect(session.eventSequence == 1)
        #expect(session.detectedTarget == .control(target))
        #expect(session.highlightIntensity(for: target) == .flashOn)
        #expect(session.highlightIntensity(for: .remote(.ok)) == .none)

        let sequence = session.eventSequence
        var observedIntensities: [KeyHighlightIntensity] = [session.highlightIntensity(for: target)]
        var currentDelay = firstDelay

        while currentDelay != nil {
            currentDelay = session.advanceFlash(forSequence: sequence)
            observedIntensities.append(session.highlightIntensity(for: target))
        }

        #expect(observedIntensities == [.flashOn, .flashOff, .flashOn, .flashOff, .flashOn, .settled])
        #expect(session.highlightIntensity(for: target) == .settled)
        #expect(session.highlightIntensity(for: .remote(.back)) == .none)
    }

    @Test("Repressing the same control restarts flash cycle and ignores stale ticks")
    func repressingSameControlRestartsFlashAndInvalidatesStaleSequence() {
        var session = KeyListenSession()
        session.start()

        let control = InputControl.remote(.ok)
        _ = session.recordDetection(.control(control))
        #expect(session.eventSequence == 1)
        _ = session.advanceFlash(forSequence: 1)
        #expect(session.highlightIntensity(for: control) == .flashOff)

        let restartedDelay = session.recordDetection(.control(control))
        #expect(restartedDelay == 210)
        #expect(session.eventSequence == 2)
        #expect(session.highlightIntensity(for: control) == .flashOn)

        // 过期序列号的步进不得影响新一轮闪烁
        #expect(session.advanceFlash(forSequence: 1) == nil)
        #expect(session.highlightIntensity(for: control) == .flashOn)
    }

    @Test("Switching to another control clears the previous highlight immediately")
    func switchingControlsClearsPreviousHighlightImmediately() {
        var session = KeyListenSession()
        session.start()

        let first = InputControl.remote(.up)
        let second = InputControl.gamepad(.buttonA)

        _ = session.recordDetection(.control(first))
        #expect(session.highlightIntensity(for: first) == .flashOn)

        _ = session.recordDetection(.control(second))
        #expect(session.eventSequence == 2)
        #expect(session.highlightIntensity(for: first) == .none)
        #expect(session.highlightIntensity(for: second) == .flashOn)
        #expect(session.advanceFlash(forSequence: 1) == nil)
        #expect(session.highlightIntensity(for: second) == .flashOn)
    }

    @Test("Remote voice button settles banner target without blinking any mapping row")
    func remoteVoiceKeySetsBannerTargetWithoutRowBlink() {
        var session = KeyListenSession()
        session.start()

        let delay = session.recordDetection(.remoteVoiceKey)
        #expect(delay == nil)
        #expect(session.eventSequence == 1)
        #expect(session.detectedTarget == .remoteVoiceKey)
        #expect(session.highlightIntensity == .settled)

        for button in RemoteButton.allCases {
            #expect(session.highlightIntensity(for: .remote(button)) == .none)
        }
        for control in GamepadControl.allCases {
            #expect(session.highlightIntensity(for: .gamepad(control)) == .none)
        }
    }

    @Test("Stopping session clears highlight state and ignores late flash ticks")
    func stopClearsStateAndIgnoresLateTicks() {
        var session = KeyListenSession()
        session.start()

        let control = InputControl.remote(.tv)
        _ = session.recordDetection(.control(control))
        let sequence = session.eventSequence

        session.stop()
        #expect(!session.isListening)
        #expect(session.detectedTarget == nil)
        #expect(session.highlightIntensity == .none)
        #expect(session.highlightIntensity(for: control) == .none)
        #expect(session.advanceFlash(forSequence: sequence) == nil)
    }

    @MainActor
    @Test("KeyListenController drives full blink schedule and cancels superseded or stopped tasks")
    func controllerDrivesFlashScheduleAndCancelsPreviousWork() {
        var pendingSteps: [(delayMs: Int, item: DispatchWorkItem, action: @MainActor () -> Void)] = []
        let controller = KeyListenController { delayMs, action in
            let item = DispatchWorkItem {}
            pendingSteps.append((delayMs, item, action))
            return item
        }

        controller.setListening(true)
        let control = InputControl.remote(.home)
        controller.recordControlPress(control)

        #expect(controller.highlightIntensity(for: control) == .flashOn)
        #expect(pendingSteps.count == 1)
        #expect(pendingSteps[0].delayMs == 210)

        // 触发一次新的按键按下，验证旧调度任务被立即取消
        let firstItem = pendingSteps[0].item
        controller.recordControlPress(control)
        #expect(firstItem.isCancelled)
        #expect(pendingSteps.count == 2)

        // 完整驱动第二轮闪烁直至 settled
        var index = 1
        var observed: [KeyHighlightIntensity] = [controller.highlightIntensity(for: control)]
        while index < pendingSteps.count {
            let step = pendingSteps[index]
            index += 1
            if !step.item.isCancelled {
                step.action()
                observed.append(controller.highlightIntensity(for: control))
            }
        }
        #expect(observed == [.flashOn, .flashOff, .flashOn, .flashOff, .flashOn, .settled])

        // 再次按下并在中途停止监听，验证挂起任务被取消且状态清零
        controller.recordControlPress(.gamepad(.buttonX))
        let latestStep = pendingSteps.last
        #expect(latestStep != nil)
        controller.setListening(false)
        #expect(latestStep?.item.isCancelled == true)
        #expect(!controller.isListening)
        #expect(controller.session.detectedTarget == nil)
        #expect(controller.highlightIntensity(for: .gamepad(.buttonX)) == .none)
    }

    @Test("Provides stable row identifiers and localized target display names")
    func controlRowIDsAndLocalizedTargetNames() {
        #expect(InputControl.remote(.menu).rowID == "r_menu")
        #expect(InputControl.gamepad(.buttonA).rowID == "g_button_a")
        #expect(KeyListenTarget.remoteVoiceKey.rowID == nil)
        #expect(KeyListenTarget.remoteVoiceKey.controllerKind == .remote)
        #expect(KeyListenTarget.control(.gamepad(.buttonA)).controllerKind == .gamepad)

        let previousLanguage = L10n.activeLanguage
        defer {
            L10n.setLanguage(previousLanguage == .en ? .en : .zhHans)
        }

        L10n.setLanguage(.zhHans)
        #expect(KeyListenTarget.control(.remote(.menu)).displayName(gamepadStyle: .xbox) == "遥控器 · 菜单")
        #expect(KeyListenTarget.control(.gamepad(.buttonA)).displayName(gamepadStyle: .playStation) == "手柄 · × (Cross)")
        #expect(KeyListenTarget.remoteVoiceKey.displayName(gamepadStyle: .xbox) == "遥控器 · 语音键")

        L10n.setLanguage(.en)
        #expect(KeyListenTarget.control(.remote(.menu)).displayName(gamepadStyle: .xbox) == "Remote · Menu")
        #expect(KeyListenTarget.control(.gamepad(.buttonA)).displayName(gamepadStyle: .xbox) == "Gamepad · A")
        #expect(KeyListenTarget.remoteVoiceKey.displayName(gamepadStyle: .xbox) == "Remote · Voice Button")
    }
}
