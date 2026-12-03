import AppKit
import Foundation
import IOKit.hidsystem

/// 人类可读快捷键字符串解析器（支持在 keybindings.json 中手写 "cmd+["、"ctrl+shift+tab"、"space" 等格式）。
enum ShortcutStringParser {
    private static let keyCodeByName: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "plus": 24,
        "9": 25, "7": 26, "-": 27, "minus": 27, "8": 28, "0": 29,
        "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
        ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
        "delete": 51, "backspace": 51, "esc": 53, "escape": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
        "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        "home": 115, "pageup": 116, "forwarddelete": 117, "end": 119, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    static func parse(_ expression: String) -> RecordedShortcut? {
        let parts = expression
            .split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !parts.isEmpty else { return nil }

        // 处理诸如 "cmd++"（最后一个字符本身是 "+"）的场景
        let keyPart: String
        let modParts: [String]
        if parts.count >= 2 && parts.last == "" {
            keyPart = "plus"
            modParts = Array(parts.dropLast(2))
        } else {
            keyPart = parts.last ?? ""
            modParts = Array(parts.dropLast())
        }

        let loweredKey = keyPart.lowercased()
        guard let code = keyCodeByName[loweredKey] else { return nil }
        for token in modParts where modifierRawBits(for: token) == nil {
            return nil
        }
        let rawMods = parseModifierFlags(modParts)
        let label = RecordedShortcut.keyLabel(for: code, characters: loweredKey == "plus" ? "+" : keyPart)
        return RecordedShortcut(keyCode: code, modifierFlagsRawValue: rawMods, keyLabel: label)
    }

    static func parseModifierFlags(_ tokens: [String]) -> UInt {
        var raw: UInt = 0
        for token in tokens {
            if let bits = modifierRawBits(for: token) {
                raw |= bits
            }
        }
        return raw
    }

    static func modifierTokens(for shortcut: RecordedShortcut) -> [String] {
        var result: [String] = []
        let raw = shortcut.modifierFlagsRawValue
        let flags = shortcut.modifierFlags
        if flags.contains(.control) {
            if raw & UInt(NX_DEVICERCTLKEYMASK) != 0 { result.append("rctrl") }
            else if raw & UInt(NX_DEVICELCTLKEYMASK) != 0 { result.append("lctrl") }
            else { result.append("ctrl") }
        }
        if flags.contains(.option) {
            if raw & UInt(NX_DEVICERALTKEYMASK) != 0 { result.append("ropt") }
            else if raw & UInt(NX_DEVICELALTKEYMASK) != 0 { result.append("lopt") }
            else { result.append("opt") }
        }
        if flags.contains(.shift) {
            if raw & UInt(NX_DEVICERSHIFTKEYMASK) != 0 { result.append("rshift") }
            else if raw & UInt(NX_DEVICELSHIFTKEYMASK) != 0 { result.append("lshift") }
            else { result.append("shift") }
        }
        if flags.contains(.command) {
            if raw & UInt(NX_DEVICERCMDKEYMASK) != 0 { result.append("rcmd") }
            else if raw & UInt(NX_DEVICELCMDKEYMASK) != 0 { result.append("lcmd") }
            else { result.append("cmd") }
        }
        if flags.contains(.function) {
            result.append("fn")
        }
        return result
    }

    static func canonicalString(for shortcut: RecordedShortcut) -> String {
        let mods = modifierTokens(for: shortcut)
        let keyName = canonicalName(for: shortcut.keyCode) ?? shortcut.keyLabel.lowercased()
        return (mods + [keyName]).joined(separator: "+")
    }

    private static func canonicalName(for keyCode: UInt16) -> String? {
        switch keyCode {
        case 24: return "="
        case 27: return "-"
        case 36: return "return"
        case 51: return "delete"
        case 53: return "esc"
        default:
            return keyCodeByName
                .filter { $0.value == keyCode }
                .map(\.key)
                .sorted()
                .first
        }
    }

    private static func modifierRawBits(for token: String) -> UInt? {
        switch token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "cmd", "command", "⌘": return NSEvent.ModifierFlags.command.rawValue
        case "lcmd": return NSEvent.ModifierFlags.command.rawValue | UInt(NX_DEVICELCMDKEYMASK)
        case "rcmd": return NSEvent.ModifierFlags.command.rawValue | UInt(NX_DEVICERCMDKEYMASK)
        case "ctrl", "control", "⌃": return NSEvent.ModifierFlags.control.rawValue
        case "lctrl": return NSEvent.ModifierFlags.control.rawValue | UInt(NX_DEVICELCTLKEYMASK)
        case "rctrl": return NSEvent.ModifierFlags.control.rawValue | UInt(NX_DEVICERCTLKEYMASK)
        case "opt", "option", "alt", "⌥": return NSEvent.ModifierFlags.option.rawValue
        case "lopt", "lalt": return NSEvent.ModifierFlags.option.rawValue | UInt(NX_DEVICELALTKEYMASK)
        case "ropt", "ralt": return NSEvent.ModifierFlags.option.rawValue | UInt(NX_DEVICERALTKEYMASK)
        case "shift", "⇧": return NSEvent.ModifierFlags.shift.rawValue
        case "lshift": return NSEvent.ModifierFlags.shift.rawValue | UInt(NX_DEVICELSHIFTKEYMASK)
        case "rshift": return NSEvent.ModifierFlags.shift.rawValue | UInt(NX_DEVICERSHIFTKEYMASK)
        case "fn": return NSEvent.ModifierFlags.function.rawValue
        default: return nil
        }
    }
}

/// 自动生成伴随 keybindings.json 的速查参考手册（keybindings-reference.md），便于直接手写修改配置。
enum KeybindingsReferenceGenerator {
    static func generateMarkdown() -> String {
        let remoteKeys = RemoteButton.allCases.map { "`\($0.rawValue)` (\($0.displayName))" }.joined(separator: "、")
        let gamepadKeys = GamepadControl.allCases.map { "`\($0.rawValue)`" }.joined(separator: ", ")
        let regions = WindowCursorRegion.allCases.map { "`\($0.rawValue)` (\($0.displayName))" }.joined(separator: "、")
        let clickKinds = MouseClickKind.allCases.map { "`\($0.rawValue)` (\($0.displayName))" }.joined(separator: "、")

        var presetSections: [String] = []
        for cat in PresetActionCategory.allCases {
            let items = PresetAction.allCases
                .filter { $0.category == cat }
                .map { "- `\($0.rawValue)` — \($0.displayName)" }
                .joined(separator: "\n")
            presetSections.append("### \(cat.displayName)\n\(items)")
        }

        return """
        # KeyBridge 独立按键配置文件速查（keybindings.json）

        本目录中的 `keybindings.json` 保存所有按键方案映射，支持直接用编辑器修改（保存后自动热加载），也支持在应用内导入与导出。

        ## 手势结构

        每个按键可写为 `{ "single": 动作, "double": 动作, "long": 动作 }`，也可直接简写为单个动作字符串（等同 `single`）：

        ```json
        "remote": {
          "up": "scrollUp",
          "down": { "single": "scrollDown" },
          "ok": { "single": "mouseLeftClick", "double": "playPause", "long": "toggleMouseMode" },
          "menu": { "type": "mouseClick", "kind": "left_click", "target": "right_pane" },
          "back": "cmd+["
        }
        ```

        ## 特殊动作字符串

        - `"none"` — 禁用此手势
        - `"toggleMouseMode"` — 切换虚拟鼠标模式（方向键 60Hz 移光标、OK 左键、返回右键）
        - `"switchProfile"` — 循环切换按键方案（弹出 HUD）
        - `"triggerVoice"` — 触发语音输入
        - `"cmd+["` / `"ctrl+shift+tab"` / `"cmd+r"` — 直接手写快捷键组合

        ## 复合动作对象

        - **模拟鼠标点击 / 定位**：`{ "type": "mouseClick", "kind": "left_click", "target": "right_pane", "restoreCursor": false }`
          - 可选 `windowPercent`: `[0.68, 0.50]`（相对当前窗口百分比坐标）或 `screenPoint`: `[960, 540]`
          - `kind` 可选值：\(clickKinds)
          - `target` 可选值：`cursor`、\(regions)
        - **模拟鼠标滚动**：`{ "type": "mouseScroll", "direction": "down", "mode": "smooth_pixel", "amount": 5, "target": "right_pane" }`
          - `direction`：`up` / `down` / `left` / `right`；`mode`：`smooth_pixel` / `line_wheel`；`amount`：`1`–`10`
        - **多步组合动作**：`{ "type": "sequence", "name": "移至右区并点击", "steps": ["cursorToWindowRight", { "type": "delay", "ms": 60 }, "mouseLeftClick"] }`
        - **打开应用**：`{ "type": "openApp", "bundleId": "com.apple.Safari", "name": "Safari" }`
        - **直达方案**：`{ "type": "activateProfile", "profileName": "SenPlayer" }`

        ## 遥控器按键名（remote）

        \(remoteKeys)

        ## 手柄控件名（gamepad）

        \(gamepadKeys)

        ## 全部内置预设动作名（可直接作字符串使用）

        \(presetSections.joined(separator: "\n\n"))
        """
    }
}
