import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// 负责所有系统级键鼠、媒体键、语音触发键与应用启动注入。
enum KeyInjector {
    static let syntheticEventMarker: Int64 = 0x4B42_5247

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func postKey(code: CGKeyCode, flags: CGEventFlags = []) -> Bool {
        guard isAccessibilityTrusted,
              let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)
        else { return false }

        down.flags = adjustedFlags(for: code, requested: flags)
        up.flags = adjustedFlags(for: code, requested: flags)
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    @discardableResult
    static func postModifierEdge(
        _ modifier: StandaloneModifier,
        isPressed: Bool,
        accumulatedFlags: CGEventFlags
    ) -> Bool {
        guard isAccessibilityTrusted,
              let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: modifier.keyCode,
                keyDown: isPressed
              )
        else { return false }
        event.type = .flagsChanged
        event.flags = accumulatedFlags
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        event.post(tap: .cghidEventTap)
        return true
    }

    /// 精确发送录制下来的快捷键（按序按下修饰键 -> 主键按下/抬起 -> 逆序抬起修饰键，过滤伪 Fn 污染）。
    @discardableResult
    static func postShortcut(_ shortcut: RecordedShortcut) -> Bool {
        guard isAccessibilityTrusted else { return false }
        if let standalone = shortcut.standaloneModifier {
            let down = postModifierEdge(standalone, isPressed: true, accumulatedFlags: standalone.eventFlags)
            let up = postModifierEdge(standalone, isPressed: false, accumulatedFlags: [])
            return down && up
        }
        guard let source = CGEventSource(stateID: .hidSystemState) else { return false }
        let modifiers = extractOrderedModifiers(from: shortcut)
        var heldFlags: CGEventFlags = []

        for modifier in modifiers {
            heldFlags.formUnion(modifier.eventFlags)
            _ = postModifierEdge(modifier, isPressed: true, accumulatedFlags: heldFlags)
        }

        let keyFlags = adjustedFlags(for: shortcut.keyCode, requested: heldFlags)
        let keyPosted: Bool
        if let down = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: true),
           let up = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: false) {
            down.flags = keyFlags
            up.flags = keyFlags
            down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            keyPosted = true
        } else {
            keyPosted = false
        }

        for modifier in modifiers.reversed() {
            heldFlags.subtract(modifier.eventFlags)
            _ = postModifierEdge(modifier, isPressed: false, accumulatedFlags: heldFlags)
        }
        return keyPosted
    }

    /// 设置语音触发键的按下/抬起状态：完整支持 Fn / Cmd / Opt / Ctrl / Shift、多修饰键组合及普通快捷键。
    @discardableResult
    static func setVoiceTrigger(_ trigger: VoiceTriggerKey, isPressed: Bool) -> Bool {
        guard isAccessibilityTrusted else { return false }
        switch trigger {
        case .singleModifier(let modifier):
            return postModifierEdge(
                modifier,
                isPressed: isPressed,
                accumulatedFlags: isPressed ? modifier.eventFlags : []
            )

        case .modifierChord(let modifiers):
            let ordered = Array(Set(modifiers)).sorted { $0.sortOrder < $1.sortOrder }
            guard !ordered.isEmpty else { return false }
            if isPressed {
                var flags: CGEventFlags = []
                var ok = true
                for modifier in ordered {
                    flags.formUnion(modifier.eventFlags)
                    ok = postModifierEdge(modifier, isPressed: true, accumulatedFlags: flags) && ok
                }
                return ok
            } else {
                var flags = ordered.reduce(CGEventFlags()) { $0.union($1.eventFlags) }
                var ok = true
                for modifier in ordered.reversed() {
                    flags.subtract(modifier.eventFlags)
                    ok = postModifierEdge(modifier, isPressed: false, accumulatedFlags: flags) && ok
                }
                return ok
            }

        case .shortcut(let shortcut):
            guard let source = CGEventSource(stateID: .hidSystemState) else { return false }
            let modifiers = extractOrderedModifiers(from: shortcut)
            if isPressed {
                var flags: CGEventFlags = []
                for modifier in modifiers {
                    flags.formUnion(modifier.eventFlags)
                    _ = postModifierEdge(modifier, isPressed: true, accumulatedFlags: flags)
                }
                guard let down = CGEvent(
                    keyboardEventSource: source,
                    virtualKey: shortcut.keyCode,
                    keyDown: true
                ) else { return false }
                down.flags = adjustedFlags(for: shortcut.keyCode, requested: flags)
                down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
                down.post(tap: .cghidEventTap)
                return true
            } else {
                var flags = modifiers.reduce(CGEventFlags()) { $0.union($1.eventFlags) }
                if let up = CGEvent(
                    keyboardEventSource: source,
                    virtualKey: shortcut.keyCode,
                    keyDown: false
                ) {
                    up.flags = adjustedFlags(for: shortcut.keyCode, requested: flags)
                    up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
                    up.post(tap: .cghidEventTap)
                }
                for modifier in modifiers.reversed() {
                    flags.subtract(modifier.eventFlags)
                    _ = postModifierEdge(modifier, isPressed: false, accumulatedFlags: flags)
                }
                return true
            }
        }
    }

    @discardableResult
    static func postSystemMediaKey(_ keyType: Int32) -> Bool {
        guard isAccessibilityTrusted else { return false }
        let sendState = { (state: Int32) -> Bool in
            let data1 = Int((keyType << 16) | (state << 8))
            guard let nsEvent = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ), let cgEvent = nsEvent.cgEvent else { return false }
            cgEvent.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            cgEvent.post(tap: .cghidEventTap)
            return true
        }
        return sendState(0xA) && sendState(0xB)
    }

    static func postScroll(lines: Int32) {
        guard isAccessibilityTrusted,
              let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .line,
                wheelCount: 1,
                wheel1: lines,
                wheel2: 0,
                wheel3: 0
              )
        else { return }
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }

    static func postSmoothScroll(deltaY: Int32, deltaX: Int32 = 0) {
        guard isAccessibilityTrusted,
              let event = CGEvent(
                scrollWheelEvent2Source: nil,
                units: .pixel,
                wheelCount: 2,
                wheel1: deltaY,
                wheel2: deltaX,
                wheel3: 0
              )
        else { return }
        event.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }

    static func postMouseMove(deltaX: CGFloat, deltaY: CGFloat) {
        guard isAccessibilityTrusted,
              let current = CGEvent(source: nil)?.location
        else { return }
        let next = clampCursorPoint(CGPoint(x: current.x + deltaX, y: current.y + deltaY))
        if let move = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: next,
            mouseButton: .left
        ) {
            move.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
            move.post(tap: .cghidEventTap)
        }
    }

    static func postMouseClick(button: CGMouseButton) {
        guard isAccessibilityTrusted,
              let location = CGEvent(source: nil)?.location
        else { return }
        let downType: CGEventType = button == .left ? .leftMouseDown : .rightMouseDown
        let upType: CGEventType = button == .left ? .leftMouseUp : .rightMouseUp
        guard let down = CGEvent(mouseEventSource: nil, mouseType: downType, mouseCursorPosition: location, mouseButton: button),
              let up = CGEvent(mouseEventSource: nil, mouseType: upType, mouseCursorPosition: location, mouseButton: button)
        else { return }
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    static func openApplication(_ app: AppBinding) {
        let workspace = NSWorkspace.shared
        let url = workspace.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
            ?? app.applicationPath.map { URL(fileURLWithPath: $0) }
        guard let url else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        workspace.openApplication(at: url, configuration: configuration)
    }

    @discardableResult
    static func performPreset(_ preset: PresetAction) -> Bool {
        switch preset {
        case .arrowUp: return postKey(code: 126)
        case .arrowDown: return postKey(code: 125)
        case .arrowLeft: return postKey(code: 123)
        case .arrowRight: return postKey(code: 124)
        case .returnKey: return postKey(code: 36)
        case .escape: return postKey(code: 53)
        case .deleteBackward: return postKey(code: 51)
        case .space: return postKey(code: 49)
        case .tab: return postKey(code: 48)
        case .copy: return postShortcut(RecordedShortcut(keyCode: 8, modifierFlags: .command, keyLabel: "C"))
        case .paste: return postShortcut(RecordedShortcut(keyCode: 9, modifierFlags: .command, keyLabel: "V"))
        case .cut: return postShortcut(RecordedShortcut(keyCode: 7, modifierFlags: .command, keyLabel: "X"))
        case .undo: return postShortcut(RecordedShortcut(keyCode: 6, modifierFlags: .command, keyLabel: "Z"))
        case .redo: return postShortcut(RecordedShortcut(keyCode: 6, modifierFlags: [.command, .shift], keyLabel: "Z"))
        case .selectAll: return postShortcut(RecordedShortcut(keyCode: 0, modifierFlags: .command, keyLabel: "A"))
        case .save: return postShortcut(RecordedShortcut(keyCode: 1, modifierFlags: .command, keyLabel: "S"))
        case .find: return postShortcut(RecordedShortcut(keyCode: 3, modifierFlags: .command, keyLabel: "F"))
        case .appSwitcher: return postShortcut(RecordedShortcut(keyCode: 48, modifierFlags: .command, keyLabel: "Tab"))
        case .showDesktop: return postKey(code: 103, flags: .maskSecondaryFn)
        case .missionControl: return postShortcut(RecordedShortcut(keyCode: 126, modifierFlags: .control, keyLabel: "↑"))
        case .spaceLeft: return postShortcut(RecordedShortcut(keyCode: 123, modifierFlags: .control, keyLabel: "←"))
        case .spaceRight: return postShortcut(RecordedShortcut(keyCode: 124, modifierFlags: .control, keyLabel: "→"))
        case .closeWindow: return postShortcut(RecordedShortcut(keyCode: 13, modifierFlags: .command, keyLabel: "W"))
        case .newTab: return postShortcut(RecordedShortcut(keyCode: 17, modifierFlags: .command, keyLabel: "T"))
        case .previousTab: return postShortcut(RecordedShortcut(keyCode: 33, modifierFlags: [.shift, .command], keyLabel: "["))
        case .nextTab: return postShortcut(RecordedShortcut(keyCode: 30, modifierFlags: [.shift, .command], keyLabel: "]"))
        case .toggleFullScreen: return postShortcut(RecordedShortcut(keyCode: 3, modifierFlags: [.control, .command], keyLabel: "F"))
        case .screenshot: return postShortcut(RecordedShortcut(keyCode: 21, modifierFlags: [.shift, .command], keyLabel: "4"))
        case .volumeUp: return postSystemMediaKey(0)
        case .volumeDown: return postSystemMediaKey(1)
        case .volumeMute: return postSystemMediaKey(7)
        case .playPause: return postSystemMediaKey(16)
        case .nextTrack: return postSystemMediaKey(17)
        case .previousTrack: return postSystemMediaKey(18)
        case .scrollUp: postScroll(lines: 4); return true
        case .scrollDown: postScroll(lines: -4); return true
        case .pageUp: return postKey(code: 116)
        case .pageDown: return postKey(code: 121)
        case .mouseLeftClick: postMouseClick(button: .left); return true
        case .mouseRightClick: postMouseClick(button: .right); return true
        }
    }

    private static func adjustedFlags(for keyCode: CGKeyCode, requested: CGEventFlags) -> CGEventFlags {
        var flags = requested
        if (123...126).contains(keyCode) {
            flags.formUnion([.maskSecondaryFn, .maskNumericPad])
        }
        return flags
    }

    private static func extractOrderedModifiers(from shortcut: RecordedShortcut) -> [StandaloneModifier] {
        var list: [StandaloneModifier] = []
        let raw = shortcut.modifierFlagsRawValue
        let flags = shortcut.modifierFlags
        if flags.contains(.control) {
            list.append((raw & UInt(NX_DEVICERCTLKEYMASK)) != 0 ? .rightControl : .leftControl)
        }
        if flags.contains(.option) {
            list.append((raw & UInt(NX_DEVICERALTKEYMASK)) != 0 ? .rightOption : .leftOption)
        }
        if flags.contains(.shift) {
            list.append((raw & UInt(NX_DEVICERSHIFTKEYMASK)) != 0 ? .rightShift : .leftShift)
        }
        if flags.contains(.command) {
            list.append((raw & UInt(NX_DEVICERCMDKEYMASK)) != 0 ? .rightCommand : .leftCommand)
        }
        if flags.contains(.function) {
            list.append(.function)
        }
        return list
    }

    private static func clampCursorPoint(_ point: CGPoint) -> CGPoint {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return point
        }
        var displays = Array(repeating: CGDirectDisplayID(0), count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displays, &displayCount) == .success else {
            return point
        }
        let bounds = displays.prefix(Int(displayCount)).map(CGDisplayBounds)
        if bounds.contains(where: { $0.contains(point) }) {
            return point
        }
        let union = bounds.reduce(CGRect.null) { $0.union($1) }
        guard !union.isNull else { return point }
        return CGPoint(
            x: min(max(point.x, union.minX), union.maxX - 1),
            y: min(max(point.y, union.minY), union.maxY - 1)
        )
    }
}
