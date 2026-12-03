import AppKit
import Carbon
import Foundation

enum PreferredVoiceIME: String, CaseIterable, Equatable {
    case doubao = "com.bytedance.inputmethod.doubaoime"
    case wetype = "com.tencent.inputmethod.wetype"

    var displayName: String {
        switch self {
        case .doubao: return L10n.tr("豆包输入法", "Doubao IME")
        case .wetype: return L10n.tr("微信输入法", "WeType IME")
        }
    }
}

/// 采集当前 macOS 语音输入外部环境（已启用输入法、Typeless/SayAll 进程、系统地球键冲突）。
struct VoiceEnvironmentSnapshot: Equatable {
    var enabledInputSourceIDs: Set<String>
    var runningBundleIDs: Set<String>
    var appleFnUsageType: Int

    static let sayAllBundleID = "com.hd838a.RemoteMic"

    var hasDoubaoIME: Bool {
        hasEnabledIMEInputSource(.doubao) ||
            runningBundleIDs.contains { $0.hasPrefix(PreferredVoiceIME.doubao.rawValue) }
    }

    var hasWeTypeIME: Bool {
        hasEnabledIMEInputSource(.wetype) ||
            runningBundleIDs.contains { $0.hasPrefix(PreferredVoiceIME.wetype.rawValue) }
    }

    func hasEnabledIMEInputSource(_ ime: PreferredVoiceIME) -> Bool {
        enabledInputSourceIDs.contains { $0.hasPrefix(ime.rawValue) }
    }

    var isTypelessRunning: Bool {
        runningBundleIDs.contains { $0.localizedCaseInsensitiveContains("typeless") }
    }

    var isSayAllRunning: Bool {
        runningBundleIDs.contains(Self.sayAllBundleID)
    }

    /// `AppleFnUsageType`: 0=不执行任何操作，1=切换输入法，2=显示表情，3=启动听写。非 0 会抢占短按/长按 Fn。
    var hasSystemFnConflict: Bool {
        appleFnUsageType != 0
    }

    var systemFnUsageDescription: String {
        switch appleFnUsageType {
        case 1: return L10n.tr("切换输入源", "Change Input Source")
        case 2: return L10n.tr("显示表情与符号", "Show Emoji & Symbols")
        case 3: return L10n.tr("启动系统听写", "Start Dictation")
        default: return L10n.tr("其他系统功能", "System Shortcut")
        }
    }

    static func capture() -> VoiceEnvironmentSnapshot {
        let running = Set(
            NSWorkspace.shared.runningApplications.compactMap { app -> String? in
                if let bundleID = app.bundleIdentifier, !bundleID.isEmpty {
                    return bundleID
                }
                if let name = app.localizedName, name.localizedCaseInsensitiveContains("typeless") {
                    return "app.typeless.process"
                }
                return nil
            }
        )
        let fnUsage = UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType") as? Int ?? 0
        return VoiceEnvironmentSnapshot(
            enabledInputSourceIDs: CarbonVoiceInputSourceBackend.enabledInputSourceIDs(),
            runningBundleIDs: running,
            appleFnUsageType: fnUsage
        )
    }

    static func openSystemKeyboardSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}

/// 根据用户设置与当前系统环境，决议实际触发方式（Hold / TapToggle）与自动切换目标输入法。
struct VoiceEffectivePolicy: Equatable {
    let effectiveStyle: VoiceTriggerStyle
    let preferredIME: PreferredVoiceIME?
    let canSwitchKeyboardLayout: Bool

    var summaryText: String {
        switch (effectiveStyle, preferredIME, canSwitchKeyboardLayout) {
        case (.tapToggle, _, _):
            return L10n.tr("自动点按切换 (适配 Typeless / 免按语音)", "Auto Tap-to-Toggle (Typeless)")
        case (.hold, .some(let ime), true):
            return L10n.tr("按住说话 · 自动临时切至\(ime.displayName)", "Hold to Talk · Auto switch to \(ime.displayName)")
        case (.hold, .some(let ime), false):
            return L10n.tr("按住说话 · 联动\(ime.displayName)全局语音", "Hold to Talk · \(ime.displayName) Global Voice")
        case (.hold, .none, _):
            return L10n.tr("按住说话 (Hold)", "Hold to Talk")
        }
    }

    static func resolve(settings: VoiceSettings, environment: VoiceEnvironmentSnapshot) -> VoiceEffectivePolicy {
        let preferredIME: PreferredVoiceIME?
        switch settings.voiceTool {
        case .doubao:
            preferredIME = .doubao
        case .wetype:
            preferredIME = .wetype
        case .typeless, .custom:
            preferredIME = nil
        case .auto:
            if environment.hasDoubaoIME {
                preferredIME = .doubao
            } else if environment.hasWeTypeIME {
                preferredIME = .wetype
            } else {
                preferredIME = nil
            }
        }

        let effectiveStyle: VoiceTriggerStyle
        if settings.triggerStyle == .tapToggle || settings.voiceTool == .typeless {
            effectiveStyle = .tapToggle
        } else if settings.voiceTool == .auto && preferredIME == nil && environment.isTypelessRunning {
            effectiveStyle = .tapToggle
        } else {
            effectiveStyle = settings.triggerStyle
        }

        let canSwitch = preferredIME.map { environment.hasEnabledIMEInputSource($0) } ?? false
        return VoiceEffectivePolicy(
            effectiveStyle: effectiveStyle,
            preferredIME: preferredIME,
            canSwitchKeyboardLayout: canSwitch
        )
    }
}

protocol VoiceInputSourceBackend: AnyObject {
    func currentInputSourceID() -> String?
    func selectInputSource(idPrefix: String) -> Bool
    func selectExactInputSource(id: String) -> Bool
}

final class CarbonVoiceInputSourceBackend: VoiceInputSourceBackend {
    func currentInputSourceID() -> String? {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return Self.sourceID(of: current)
    }

    func selectInputSource(idPrefix: String) -> Bool {
        for source in Self.selectableInputSources() {
            guard let id = Self.sourceID(of: source), id.hasPrefix(idPrefix) else { continue }
            return TISSelectInputSource(source) == noErr
        }
        return false
    }

    func selectExactInputSource(id: String) -> Bool {
        for source in Self.selectableInputSources() {
            guard Self.sourceID(of: source) == id else { continue }
            return TISSelectInputSource(source) == noErr
        }
        return false
    }

    static func enabledInputSourceIDs() -> Set<String> {
        Set(selectableInputSources().compactMap(sourceID(of:)))
    }

    private static func selectableInputSources() -> [TISInputSource] {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceIsEnabled: kCFBooleanTrue as Any,
        ]
        guard let unmanaged = TISCreateInputSourceList(filter as CFDictionary, false) else { return [] }
        let array = unmanaged.takeRetainedValue() as NSArray
        return array.compactMap { item in
            let cf = item as CFTypeRef
            guard CFGetTypeID(cf) == TISInputSourceGetTypeID() else { return nil }
            return (cf as! TISInputSource)
        }
    }

    private static func sourceID(of source: TISInputSource) -> String? {
        guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
    }
}

/// 跟踪一次或多次重叠语音会话期间的临时输入法切换：开始时从英文 ABC 切到豆包/微信输入法，结束时无感切回。
@MainActor
final class VoiceInputSourceSessionTracker {
    private let backend: VoiceInputSourceBackend
    private var activeOwners = Set<String>()
    private var savedInputSourceID: String?
    private var switchedPrefix: String?

    init(backend: VoiceInputSourceBackend) {
        self.backend = backend
    }

    func beginSession(owner: String, preferredIME: PreferredVoiceIME?) {
        let wasEmpty = activeOwners.isEmpty
        activeOwners.insert(owner)
        guard wasEmpty, let preferredIME else { return }

        guard let currentID = backend.currentInputSourceID(),
              !currentID.hasPrefix(preferredIME.rawValue)
        else { return }

        if backend.selectInputSource(idPrefix: preferredIME.rawValue) {
            savedInputSourceID = currentID
            switchedPrefix = preferredIME.rawValue
            AppLogger.shared.write("VOICE_IME switched from=\(currentID) to=\(preferredIME.rawValue)")
        }
    }

    func endSession(owner: String) {
        guard activeOwners.remove(owner) != nil, activeOwners.isEmpty else { return }
        restoreIfNeeded()
    }

    func endAllSessions() {
        activeOwners.removeAll()
        restoreIfNeeded()
    }

    private func restoreIfNeeded() {
        defer {
            savedInputSourceID = nil
            switchedPrefix = nil
        }
        guard let savedID = savedInputSourceID,
              let prefix = switchedPrefix,
              let currentID = backend.currentInputSourceID(),
              currentID.hasPrefix(prefix)
        else { return }

        if backend.selectExactInputSource(id: savedID) {
            AppLogger.shared.write("VOICE_IME restored to=\(savedID)")
        }
    }
}

/// 监听全局/本地硬件 Fn 边沿，让纯硬件映射 `Fn + Hold` 也能像 SayAll 一样在按下瞬间自动切到豆包/微信输入法。
@MainActor
final class VoiceInputSourceManager {
    let tracker: VoiceInputSourceSessionTracker
    var preferredIMEProvider: () -> PreferredVoiceIME? = { nil }
    var isHardwareFnAutoSwitchEnabled: () -> Bool = { false }

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var fnHeld = false

    init(backend: VoiceInputSourceBackend = CarbonVoiceInputSourceBackend()) {
        self.tracker = VoiceInputSourceSessionTracker(backend: backend)
    }

    func startMonitoringFnEdges() {
        guard globalMonitor == nil, localMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            let isDown = event.modifierFlags.contains(.function)
            let keyCode = event.keyCode
            Task { @MainActor [weak self] in
                self?.handleFlagsChanged(keyCode: keyCode, fnDown: isDown)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handleFlagsChanged(keyCode: event.keyCode, fnDown: event.modifierFlags.contains(.function))
            return event
        }
    }

    func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        fnHeld = false
        tracker.endAllSessions()
    }

    private func handleFlagsChanged(keyCode: UInt16, fnDown: Bool) {
        guard isHardwareFnAutoSwitchEnabled() else {
            if fnHeld {
                fnHeld = false
                tracker.endSession(owner: "hardwareFn")
            }
            return
        }
        guard keyCode == StandaloneModifier.function.keyCode || fnDown != fnHeld else { return }
        guard fnDown != fnHeld else { return }
        fnHeld = fnDown
        if fnDown {
            tracker.beginSession(owner: "hardwareFn", preferredIME: preferredIMEProvider())
        } else {
            tracker.endSession(owner: "hardwareFn")
        }
    }
}
