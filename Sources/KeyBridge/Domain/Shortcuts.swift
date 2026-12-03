import AppKit
import CoreGraphics
import Foundation
import IOKit.hidsystem

/// 全部 9 颗物理独立修饰键（完整支持 Fn、左/右 Command、左/右 Option、左/右 Control、左/右 Shift）。
enum StandaloneModifier: String, CaseIterable, Codable, Identifiable, Hashable {
    case function = "fn"
    case leftCommand = "left_command"
    case rightCommand = "right_command"
    case leftOption = "left_option"
    case rightOption = "right_option"
    case leftControl = "left_control"
    case rightControl = "right_control"
    case leftShift = "left_shift"
    case rightShift = "right_shift"

    var id: String { rawValue }

    var keyCode: UInt16 {
        switch self {
        case .function: return 63
        case .leftCommand: return 55
        case .rightCommand: return 54
        case .leftOption: return 58
        case .rightOption: return 61
        case .leftControl: return 59
        case .rightControl: return 62
        case .leftShift: return 56
        case .rightShift: return 60
        }
    }

    var primaryFlag: CGEventFlags {
        switch self {
        case .function: return .maskSecondaryFn
        case .leftCommand, .rightCommand: return .maskCommand
        case .leftOption, .rightOption: return .maskAlternate
        case .leftControl, .rightControl: return .maskControl
        case .leftShift, .rightShift: return .maskShift
        }
    }

    var deviceSideFlag: CGEventFlags {
        switch self {
        case .function: return []
        case .leftCommand: return CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))
        case .rightCommand: return CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))
        case .leftOption: return CGEventFlags(rawValue: UInt64(NX_DEVICELALTKEYMASK))
        case .rightOption: return CGEventFlags(rawValue: UInt64(NX_DEVICERALTKEYMASK))
        case .leftControl: return CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK))
        case .rightControl: return CGEventFlags(rawValue: UInt64(NX_DEVICERCTLKEYMASK))
        case .leftShift: return CGEventFlags(rawValue: UInt64(NX_DEVICELSHIFTKEYMASK))
        case .rightShift: return CGEventFlags(rawValue: UInt64(NX_DEVICERSHIFTKEYMASK))
        }
    }

    var eventFlags: CGEventFlags {
        primaryFlag.union(deviceSideFlag)
    }

    var nsModifierFlag: NSEvent.ModifierFlags {
        switch self {
        case .function: return .function
        case .leftCommand, .rightCommand: return .command
        case .leftOption, .rightOption: return .option
        case .leftControl, .rightControl: return .control
        case .leftShift, .rightShift: return .shift
        }
    }

    var displayName: String {
        switch self {
        case .function: return "Fn"
        case .leftCommand: return L10n.tr("左 Command (⌘)", "Left Command (⌘)")
        case .rightCommand: return L10n.tr("右 Command (⌘)", "Right Command (⌘)")
        case .leftOption: return L10n.tr("左 Option (⌥)", "Left Option (⌥)")
        case .rightOption: return L10n.tr("右 Option (⌥)", "Right Option (⌥)")
        case .leftControl: return L10n.tr("左 Control (⌃)", "Left Control (⌃)")
        case .rightControl: return L10n.tr("右 Control (⌃)", "Right Control (⌃)")
        case .leftShift: return L10n.tr("左 Shift (⇧)", "Left Shift (⇧)")
        case .rightShift: return L10n.tr("右 Shift (⇧)", "Right Shift (⇧)")
        }
    }

    var shortLabel: String {
        switch self {
        case .function: return "Fn"
        case .leftCommand: return L10n.tr("左⌘", "L⌘")
        case .rightCommand: return L10n.tr("右⌘", "R⌘")
        case .leftOption: return L10n.tr("左⌥", "L⌥")
        case .rightOption: return L10n.tr("右⌥", "R⌥")
        case .leftControl: return L10n.tr("左⌃", "L⌃")
        case .rightControl: return L10n.tr("右⌃", "R⌃")
        case .leftShift: return L10n.tr("左⇧", "L⇧")
        case .rightShift: return L10n.tr("右⇧", "R⇧")
        }
    }

    var sortOrder: Int {
        switch self {
        case .leftControl: return 0
        case .rightControl: return 1
        case .leftOption: return 2
        case .rightOption: return 3
        case .leftShift: return 4
        case .rightShift: return 5
        case .leftCommand: return 6
        case .rightCommand: return 7
        case .function: return 8
        }
    }

    var asShortcut: RecordedShortcut {
        RecordedShortcut(
            keyCode: keyCode,
            modifierFlagsRawValue: nsModifierFlag.rawValue | UInt(deviceSideFlag.rawValue),
            keyLabel: shortLabel
        )
    }

    static func from(keyCode: UInt16) -> StandaloneModifier? {
        allCases.first { $0.keyCode == keyCode }
    }

    func isPressed(in flags: CGEventFlags) -> Bool {
        if self == .function {
            return flags.contains(.maskSecondaryFn)
        }
        return flags.contains(primaryFlag) && flags.contains(deviceSideFlag)
    }
}

/// 录制下来的常规键盘快捷键（或独立单修饰键）。
struct RecordedShortcut: Codable, Equatable, Hashable {
    static let supportedModifiers: NSEvent.ModifierFlags = [
        .control, .option, .shift, .command, .function,
    ]
    static let deviceModifierMask: UInt = UInt(
        NX_DEVICELCTLKEYMASK | NX_DEVICERCTLKEYMASK |
        NX_DEVICELALTKEYMASK | NX_DEVICERALTKEYMASK |
        NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK |
        NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK
    )

    let keyCode: UInt16
    let modifierFlagsRawValue: UInt
    let keyLabel: String

    init(keyCode: UInt16, modifierFlagsRawValue: UInt, keyLabel: String) {
        self.keyCode = keyCode
        self.modifierFlagsRawValue = Self.normalizeRawModifiers(
            keyCode: keyCode,
            rawValue: modifierFlagsRawValue
        )
        self.keyLabel = keyLabel
    }

    init(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags, keyLabel: String) {
        self.init(
            keyCode: keyCode,
            modifierFlagsRawValue: modifierFlags.rawValue,
            keyLabel: keyLabel
        )
    }

    init(event: NSEvent) {
        self.init(
            keyCode: event.keyCode,
            modifierFlagsRawValue: event.modifierFlags.rawValue,
            keyLabel: Self.keyLabel(for: event.keyCode, characters: event.charactersIgnoringModifiers)
        )
    }

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierFlagsRawValue)
    }

    var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if modifierFlags.contains(.control) { flags.insert(.maskControl) }
        if modifierFlags.contains(.option) { flags.insert(.maskAlternate) }
        if modifierFlags.contains(.shift) { flags.insert(.maskShift) }
        if modifierFlags.contains(.command) { flags.insert(.maskCommand) }
        if modifierFlags.contains(.function) { flags.insert(.maskSecondaryFn) }
        let deviceBits = UInt64(modifierFlagsRawValue & Self.deviceModifierMask)
        flags.formUnion(CGEventFlags(rawValue: deviceBits))
        return flags
    }

    var standaloneModifier: StandaloneModifier? {
        guard let candidate = StandaloneModifier.from(keyCode: keyCode) else { return nil }
        let logical = modifierFlags.intersection(Self.supportedModifiers)
        guard logical == candidate.nsModifierFlag else { return nil }
        return candidate
    }

    var isRepeatableNavigationKey: Bool {
        modifierFlags.intersection(Self.supportedModifiers).isEmpty &&
            ([51, 123, 124, 125, 126] as [UInt16]).contains(keyCode)
    }

    var displayText: String {
        if let standalone = standaloneModifier {
            return standalone.shortLabel
        }
        var parts: [String] = []
        if modifierFlags.contains(.control) { parts.append(modifierToken("⌃", left: NX_DEVICELCTLKEYMASK, right: NX_DEVICERCTLKEYMASK)) }
        if modifierFlags.contains(.option) { parts.append(modifierToken("⌥", left: NX_DEVICELALTKEYMASK, right: NX_DEVICERALTKEYMASK)) }
        if modifierFlags.contains(.shift) { parts.append(modifierToken("⇧", left: NX_DEVICELSHIFTKEYMASK, right: NX_DEVICERSHIFTKEYMASK)) }
        if modifierFlags.contains(.command) { parts.append(modifierToken("⌘", left: NX_DEVICELCMDKEYMASK, right: NX_DEVICERCMDKEYMASK)) }
        if modifierFlags.contains(.function) { parts.append("Fn") }
        let trimmed = keyLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        parts.append(trimmed.isEmpty ? "Key\(keyCode)" : trimmed)
        return parts.joined(separator: " + ")
    }

    private func modifierToken(_ symbol: String, left: Int32, right: Int32) -> String {
        if modifierFlagsRawValue & UInt(right) != 0 { return L10n.tr("右\(symbol)", "R\(symbol)") }
        if modifierFlagsRawValue & UInt(left) != 0 { return L10n.tr("左\(symbol)", "L\(symbol)") }
        return symbol
    }

    private static func normalizeRawModifiers(keyCode: UInt16, rawValue: UInt) -> UInt {
        var logical = NSEvent.ModifierFlags(rawValue: rawValue).intersection(supportedModifiers)
        if (123...126).contains(keyCode) {
            logical.remove(.function)
        }
        var result = logical.rawValue
        if logical.contains(.control) { result |= rawValue & UInt(NX_DEVICELCTLKEYMASK | NX_DEVICERCTLKEYMASK) }
        if logical.contains(.option) { result |= rawValue & UInt(NX_DEVICELALTKEYMASK | NX_DEVICERALTKEYMASK) }
        if logical.contains(.shift) { result |= rawValue & UInt(NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK) }
        if logical.contains(.command) { result |= rawValue & UInt(NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK) }
        return result
    }

    static func keyLabel(for keyCode: UInt16, characters: String?) -> String {
        switch keyCode {
        case 36: return "Return"
        case 48: return "Tab"
        case 49: return "Space"
        case 51: return "⌫"
        case 53: return "Esc"
        case 76: return "Enter"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 105: return "F13"
        case 106: return "F16"
        case 107: return "F14"
        case 109: return "F10"
        case 111: return "F12"
        case 113: return "F15"
        case 115: return "Home"
        case 116: return "PageUp"
        case 117: return "⌦"
        case 118: return "F4"
        case 119: return "End"
        case 120: return "F2"
        case 121: return "PageDown"
        case 122: return "F1"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:
            let cleaned = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? "Key \(keyCode)" : cleaned.uppercased()
        }
    }
}

/// 语音输入触发键：完整支持单修饰键（含 Fn/Cmd/Opt/Ctrl/Shift）、多修饰键组合（如 Ctrl+Shift）及任意快捷键。
enum VoiceTriggerKey: Codable, Equatable, Hashable {
    case singleModifier(StandaloneModifier)
    case modifierChord([StandaloneModifier])
    case shortcut(RecordedShortcut)

    static let defaultKey: VoiceTriggerKey = .singleModifier(.function)

    var usesHardwareFnMapping: Bool {
        self == .singleModifier(.function)
    }

    var requiresAccessibilityForInjection: Bool {
        !usesHardwareFnMapping
    }

    var normalizedModifiers: [StandaloneModifier] {
        switch self {
        case .singleModifier(let modifier):
            return [modifier]
        case .modifierChord(let modifiers):
            return Array(Set(modifiers)).sorted { $0.sortOrder < $1.sortOrder }
        case .shortcut:
            return []
        }
    }

    var displayText: String {
        switch self {
        case .singleModifier(let modifier):
            return modifier.displayName
        case .modifierChord(let modifiers):
            let ordered = Array(Set(modifiers)).sorted { $0.sortOrder < $1.sortOrder }
            return ordered.map(\.shortLabel).joined(separator: " + ")
        case .shortcut(let shortcut):
            return shortcut.displayText
        }
    }

    var shortLabel: String {
        switch self {
        case .singleModifier(let modifier):
            return modifier.shortLabel
        case .modifierChord(let modifiers):
            let ordered = Array(Set(modifiers)).sorted { $0.sortOrder < $1.sortOrder }
            return ordered.map(\.shortLabel).joined(separator: " + ")
        case .shortcut(let shortcut):
            return shortcut.displayText
        }
    }
}

enum VoiceTriggerStyle: String, CaseIterable, Codable, Identifiable {
    case hold
    case tapToggle = "tap_toggle"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hold: return L10n.tr("按住说话 (Hold)", "Hold to Talk")
        case .tapToggle: return L10n.tr("点按切换 (Typeless / 免按)", "Tap to Toggle (Typeless)")
        }
    }
}

enum VoiceToolMode: String, CaseIterable, Codable, Identifiable, Hashable {
    case auto
    case doubao
    case wetype
    case typeless
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return L10n.tr("自动识别适配 (推荐)", "Auto Adapt (Recommended)")
        case .doubao: return L10n.tr("豆包输入法", "Doubao IME")
        case .wetype: return L10n.tr("微信输入法", "WeType IME")
        case .typeless: return L10n.tr("Typeless (自动转点按)", "Typeless (Auto Tap)")
        case .custom: return L10n.tr("其他工具 (仅按触发键)", "Other Tool (Manual)")
        }
    }
}
