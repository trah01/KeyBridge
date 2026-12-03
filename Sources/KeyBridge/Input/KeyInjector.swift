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
        MouseInjector.postLineScroll(deltaY: lines, deltaX: 0)
    }

    static func postSmoothScroll(deltaY: Int32, deltaX: Int32 = 0) {
        MouseInjector.postPixelScroll(deltaY: deltaY, deltaX: deltaX)
    }

    static func postMouseMove(deltaX: CGFloat, deltaY: CGFloat) {
        MouseInjector.moveCursor(byDeltaX: deltaX, deltaY: deltaY)
    }

    static func postMouseClick(button: CGMouseButton) {
        let kind: MouseClickKind = button == .left ? .leftClick : (button == .right ? .rightClick : .middleClick)
        _ = MouseInjector.performClick(MouseClickAction(kind: kind, target: .currentCursor))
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
        // 导航与编辑
        case .arrowUp: return postKey(code: 126)
        case .arrowDown: return postKey(code: 125)
        case .arrowLeft: return postKey(code: 123)
        case .arrowRight: return postKey(code: 124)
        case .returnKey: return postKey(code: 36)
        case .escape: return postKey(code: 53)
        case .deleteBackward: return postKey(code: 51)
        case .space: return postKey(code: 49)
        case .tab: return postKey(code: 48)
        case .shiftTab: return postShortcut(RecordedShortcut(keyCode: 48, modifierFlags: .shift, keyLabel: "Tab"))
        case .nextPane: return postShortcut(RecordedShortcut(keyCode: 48, modifierFlags: .control, keyLabel: "Tab"))
        case .previousPane: return postShortcut(RecordedShortcut(keyCode: 48, modifierFlags: [.control, .shift], keyLabel: "Tab"))
        case .browserBack: return postShortcut(RecordedShortcut(keyCode: 33, modifierFlags: .command, keyLabel: "["))
        case .browserForward: return postShortcut(RecordedShortcut(keyCode: 30, modifierFlags: .command, keyLabel: "]"))
        case .reload: return postShortcut(RecordedShortcut(keyCode: 15, modifierFlags: .command, keyLabel: "R"))
        case .homeKey: return postKey(code: 115)
        case .endKey: return postKey(code: 119)
        case .zoomIn: return postShortcut(RecordedShortcut(keyCode: 24, modifierFlags: .command, keyLabel: "="))
        case .zoomOut: return postShortcut(RecordedShortcut(keyCode: 27, modifierFlags: .command, keyLabel: "-"))
        case .zoomReset: return postShortcut(RecordedShortcut(keyCode: 29, modifierFlags: .command, keyLabel: "0"))
        case .copy: return postShortcut(RecordedShortcut(keyCode: 8, modifierFlags: .command, keyLabel: "C"))
        case .paste: return postShortcut(RecordedShortcut(keyCode: 9, modifierFlags: .command, keyLabel: "V"))
        case .cut: return postShortcut(RecordedShortcut(keyCode: 7, modifierFlags: .command, keyLabel: "X"))
        case .undo: return postShortcut(RecordedShortcut(keyCode: 6, modifierFlags: .command, keyLabel: "Z"))
        case .redo: return postShortcut(RecordedShortcut(keyCode: 6, modifierFlags: [.command, .shift], keyLabel: "Z"))
        case .selectAll: return postShortcut(RecordedShortcut(keyCode: 0, modifierFlags: .command, keyLabel: "A"))
        case .save: return postShortcut(RecordedShortcut(keyCode: 1, modifierFlags: .command, keyLabel: "S"))
        case .find: return postShortcut(RecordedShortcut(keyCode: 3, modifierFlags: .command, keyLabel: "F"))

        // 窗口与系统
        case .appSwitcher: return postShortcut(RecordedShortcut(keyCode: 48, modifierFlags: .command, keyLabel: "Tab"))
        case .switchAppWindow: return postShortcut(RecordedShortcut(keyCode: 50, modifierFlags: .command, keyLabel: "`"))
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
        case .hideApp: return postShortcut(RecordedShortcut(keyCode: 4, modifierFlags: .command, keyLabel: "H"))
        case .minimizeWindow: return postShortcut(RecordedShortcut(keyCode: 46, modifierFlags: .command, keyLabel: "M"))
        case .spotlight: return postShortcut(RecordedShortcut(keyCode: 49, modifierFlags: .command, keyLabel: "Space"))
        case .lockScreen: return postShortcut(RecordedShortcut(keyCode: 12, modifierFlags: [.control, .command], keyLabel: "Q"))
        case .windowLeftHalf: return WindowGeometryService.applyWindowTile(.leftHalf)
        case .windowRightHalf: return WindowGeometryService.applyWindowTile(.rightHalf)
        case .windowMaximize: return WindowGeometryService.applyWindowTile(.maximize)
        case .windowCenter: return WindowGeometryService.applyWindowTile(.center)

        // 媒体与音量
        case .volumeUp: return postSystemMediaKey(0)
        case .volumeDown: return postSystemMediaKey(1)
        case .volumeMute: return postSystemMediaKey(7)
        case .playPause: return postSystemMediaKey(16)
        case .nextTrack: return postSystemMediaKey(17)
        case .previousTrack: return postSystemMediaKey(18)
        case .fastForward: return postSystemMediaKey(19)
        case .rewind: return postSystemMediaKey(20)
        case .brightnessUp: return postSystemMediaKey(2)
        case .brightnessDown: return postSystemMediaKey(3)

        // 鼠标与滚动
        case .scrollUp:
            return MouseInjector.performScroll(MouseScrollAction(direction: .up, mode: .smoothPixel, amount: 4))
        case .scrollDown:
            return MouseInjector.performScroll(MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 4))
        case .scrollLeft:
            return MouseInjector.performScroll(MouseScrollAction(direction: .left, mode: .smoothPixel, amount: 4))
        case .scrollRight:
            return MouseInjector.performScroll(MouseScrollAction(direction: .right, mode: .smoothPixel, amount: 4))
        case .fastScrollUp:
            return MouseInjector.performScroll(MouseScrollAction(direction: .up, mode: .smoothPixel, amount: 8))
        case .fastScrollDown:
            return MouseInjector.performScroll(MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 8))
        case .pageUp: return postKey(code: 116)
        case .pageDown: return postKey(code: 121)
        case .mouseLeftClick:
            return MouseInjector.performClick(MouseClickAction(kind: .leftClick))
        case .mouseDoubleClick:
            return MouseInjector.performClick(MouseClickAction(kind: .doubleClick))
        case .mouseRightClick:
            return MouseInjector.performClick(MouseClickAction(kind: .rightClick))
        case .mouseMiddleClick:
            return MouseInjector.performClick(MouseClickAction(kind: .middleClick))
        case .mouseLeftHoldToggle:
            _ = MouseInjector.toggleLeftButtonHold()
            return true
        case .mouseMoveUp:
            MouseInjector.moveCursor(byDeltaX: 0, deltaY: -ButtonMotionEngine.cursorInitialNudgePoints)
            return true
        case .mouseMoveDown:
            MouseInjector.moveCursor(byDeltaX: 0, deltaY: ButtonMotionEngine.cursorInitialNudgePoints)
            return true
        case .mouseMoveLeft:
            MouseInjector.moveCursor(byDeltaX: -ButtonMotionEngine.cursorInitialNudgePoints, deltaY: 0)
            return true
        case .mouseMoveRight:
            MouseInjector.moveCursor(byDeltaX: ButtonMotionEngine.cursorInitialNudgePoints, deltaY: 0)
            return true
        case .cursorToWindowLeft:
            return MouseInjector.moveCursor(to: .windowRegion(.leftSidebar)) != nil
        case .cursorToWindowRight:
            return MouseInjector.moveCursor(to: .windowRegion(.rightPane)) != nil
        case .cursorToWindowCenter:
            return MouseInjector.moveCursor(to: .windowRegion(.center)) != nil
        case .cursorToggleLeftRight:
            return MouseInjector.moveCursor(to: .windowRegion(.toggleLeftRight)) != nil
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
}
