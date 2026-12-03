import Foundation

/// 「点按切换」模式控制器（兼容 Typeless、豆包免按模式等）：
/// 按住说话开始时缓存 pre-roll → 发送开始短点按 → 灌入音频；松手时等待排空 → 发送结束短点按。
@MainActor
final class VoiceTapController {
    enum Phase: Equatable {
        case idle
        case starting(UInt64)
        case active(UInt64)
        case draining(UInt64)
        case stopping(UInt64)
    }

    private let startDelay: TimeInterval
    private let tapDuration: TimeInterval
    private let maxPreRollSamples: Int
    private let setTriggerPressed: (Bool) -> Bool
    private let enqueueAudio: ([Int16]) -> Void
    private let drainAudio: (@escaping () -> Void) -> Void

    private(set) var phase: Phase = .idle
    private var generation: UInt64 = 0
    private var preRoll: [Int16] = []
    private var endedEarly = false
    private var triggerCurrentlyPressed = false
    private var scheduledItems: [DispatchWorkItem] = []

    init(
        startDelay: TimeInterval = 0.15,
        tapDuration: TimeInterval = 0.12,
        maxPreRollSamples: Int = 64_000,
        setTriggerPressed: @escaping (Bool) -> Bool,
        enqueueAudio: @escaping ([Int16]) -> Void,
        drainAudio: @escaping (@escaping () -> Void) -> Void
    ) {
        self.startDelay = startDelay
        self.tapDuration = tapDuration
        self.maxPreRollSamples = maxPreRollSamples
        self.setTriggerPressed = setTriggerPressed
        self.enqueueAudio = enqueueAudio
        self.drainAudio = drainAudio
    }

    func begin() {
        guard phase == .idle else { return }
        generation &+= 1
        let gen = generation
        phase = .starting(gen)
        preRoll.removeAll(keepingCapacity: true)
        endedEarly = false

        schedule(after: startDelay) { [weak self] in
            self?.sendStartTap(generation: gen)
        }
    }

    func receive(_ samples: [Int16]) {
        guard !samples.isEmpty else { return }
        switch phase {
        case .starting:
            preRoll.append(contentsOf: samples)
            if preRoll.count > maxPreRollSamples {
                preRoll.removeFirst(preRoll.count - maxPreRollSamples)
            }
        case .active:
            enqueueAudio(samples)
        default:
            break
        }
    }

    func end() {
        switch phase {
        case .starting:
            endedEarly = true
        case .active(let gen):
            endedEarly = true
            beginDrain(generation: gen)
        default:
            break
        }
    }

    func shutdown() {
        generation &+= 1
        cancelScheduled()
        if triggerCurrentlyPressed {
            _ = setTriggerPressed(false)
            triggerCurrentlyPressed = false
        }
        switch phase {
        case .active, .draining:
            _ = setTriggerPressed(true)
            _ = setTriggerPressed(false)
        default:
            break
        }
        phase = .idle
        preRoll.removeAll(keepingCapacity: false)
        endedEarly = false
    }

    private func sendStartTap(generation gen: UInt64) {
        guard phase == .starting(gen), generation == gen else { return }
        performTap(generation: gen) { [weak self] ok in
            guard let self, self.phase == .starting(gen), self.generation == gen else { return }
            guard ok else {
                self.resetToIdle()
                return
            }
            self.phase = .active(gen)
            if !self.preRoll.isEmpty {
                self.enqueueAudio(self.preRoll)
                self.preRoll.removeAll(keepingCapacity: false)
            }
            if self.endedEarly {
                self.beginDrain(generation: gen)
            }
        }
    }

    private func beginDrain(generation gen: UInt64) {
        guard phase == .active(gen), generation == gen else { return }
        phase = .draining(gen)
        drainAudio { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.phase == .draining(gen), self.generation == gen else { return }
                self.phase = .stopping(gen)
                self.performTap(generation: gen) { [weak self] _ in
                    guard let self, self.phase == .stopping(gen), self.generation == gen else { return }
                    self.resetToIdle()
                }
            }
        }
    }

    private func performTap(generation gen: UInt64, completion: @escaping (Bool) -> Void) {
        guard setTriggerPressed(true) else {
            completion(false)
            return
        }
        triggerCurrentlyPressed = true
        schedule(after: tapDuration) { [weak self] in
            guard let self, self.generation == gen else { return }
            let ok = self.setTriggerPressed(false)
            self.triggerCurrentlyPressed = !ok
            completion(ok)
        }
    }

    private func schedule(after delay: TimeInterval, block: @escaping () -> Void) {
        let item = DispatchWorkItem(block: block)
        scheduledItems.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelScheduled() {
        scheduledItems.forEach { $0.cancel() }
        scheduledItems.removeAll()
    }

    private func resetToIdle() {
        cancelScheduled()
        if triggerCurrentlyPressed {
            _ = setTriggerPressed(false)
            triggerCurrentlyPressed = false
        }
        phase = .idle
        preRoll.removeAll(keepingCapacity: false)
        endedEarly = false
    }
}
