import Foundation

/// KeybindingsCodec 的 DTO -> 领域模型解析扩展（支持手写简写、快捷键表达式与按钮别名）。
extension KeybindingsCodec {
    static func parseProfiles(
        _ dtos: [KeybindingProfileDTO],
        existingProfiles: [MappingProfile]
    ) throws -> [MappingProfile] {
        let assignedIDs: [(id: UUID, name: String)] = dtos.map { ($0.id ?? UUID(), $0.name) }
        var knownNameToID: [String: UUID] = [:]
        for p in existingProfiles { knownNameToID[p.name.lowercased()] = p.id }
        for item in assignedIDs { knownNameToID[item.name.lowercased()] = item.id }

        var result: [MappingProfile] = []
        for (index, dto) in dtos.enumerated() {
            var remoteBindings: [RemoteButton: ButtonGestureBinding] = [:]
            if let remoteDict = dto.remote {
                for (rawKey, gestureDTO) in remoteDict {
                    guard let button = parseRemoteButton(rawKey) else {
                        throw KeybindingsCodecError.unknownButton(rawKey)
                    }
                    remoteBindings[button] = try parseGesture(gestureDTO, knownNameToID: knownNameToID)
                }
            }

            var gamepadBindings: [GamepadControl: ButtonGestureBinding] = [:]
            if let padDict = dto.gamepad {
                for (rawKey, gestureDTO) in padDict {
                    guard let control = parseGamepadControl(rawKey) else {
                        throw KeybindingsCodecError.unknownButton(rawKey)
                    }
                    gamepadBindings[control] = try parseGesture(gestureDTO, knownNameToID: knownNameToID)
                }
            }

            let apps = (dto.boundApps ?? []).map {
                AppBinding(bundleIdentifier: $0.bundleId, displayName: $0.name, applicationPath: $0.path)
            }
            let trimmedName = dto.name.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(MappingProfile(
                id: assignedIDs[index].id,
                name: trimmedName.isEmpty ? L10n.tr("未命名方案", "Untitled") : trimmedName,
                iconName: dto.icon ?? "square.stack.3d.up",
                isDefault: dto.isDefault ?? false,
                boundApps: apps,
                remoteBindings: remoteBindings,
                gamepadBindings: gamepadBindings
            ))
        }
        return result
    }

    static func applyGlobalSwitchKeys(_ dto: GlobalSwitchKeysDTO, to switcher: inout SwitcherSettings) {
        if let remote = dto.remote {
            var map: [RemoteLayoutPreset: RemoteButton] = [:]
            for (layoutRaw, buttonRaw) in remote {
                if let layout = RemoteLayoutPreset(rawValue: layoutRaw), let button = parseRemoteButton(buttonRaw) {
                    map[layout] = button
                }
            }
            switcher.globalRemoteSwitchButtonsByLayout = map
        }
        if let padRaw = dto.gamepad {
            switcher.globalGamepadSwitchControl = parseGamepadControl(padRaw)
        }
    }

    static func resolveProfileID(name: String?, in profiles: [MappingProfile]) -> UUID? {
        guard let name else { return nil }
        return profiles.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.id
    }

    static func uniqueProfileName(base: String, existing: [MappingProfile]) -> String {
        let lowerSet = Set(existing.map { $0.name.lowercased() })
        if !lowerSet.contains(base.lowercased()) { return base }
        var index = 2
        while lowerSet.contains("\(base) \(index)".lowercased()) {
            index += 1
        }
        return "\(base) \(index)"
    }

    // MARK: - 单项解析

    private static func parseGesture(
        _ dto: KeybindingGestureDTO,
        knownNameToID: [String: UUID]
    ) throws -> ButtonGestureBinding {
        ButtonGestureBinding(
            singleClick: try dto.single.map { try parseAction($0, knownNameToID: knownNameToID) } ?? .none,
            doubleClick: try dto.double.map { try parseAction($0, knownNameToID: knownNameToID) } ?? .none,
            longPress: try dto.long.map { try parseAction($0, knownNameToID: knownNameToID) } ?? .none
        )
    }

    private static func parseAction(
        _ dto: KeybindingActionDTO,
        knownNameToID: [String: UUID]
    ) throws -> MappedAction {
        switch dto {
        case .string(let raw):
            return try parseActionString(raw)
        case .object(let obj):
            let kind = (obj.type ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch kind {
            case "none":
                return .none
            case "preset":
                guard let name = obj.preset else { throw KeybindingsCodecError.invalidActionObject("preset 缺少字段") }
                return try parseActionString(name)
            case "shortcut":
                return .shortcut(try parseShortcutObject(obj))
            case "mouseclick", "mouse_click":
                return .mouseClick(try parseMouseClickObject(obj))
            case "mousescroll", "mouse_scroll":
                return .mouseScroll(try parseMouseScrollObject(obj))
            case "sequence", "macro":
                return .actionSequence(try parseSequenceObject(obj))
            case "openapp", "open_app":
                guard let bundleId = obj.bundleId, !bundleId.isEmpty else {
                    throw KeybindingsCodecError.invalidActionObject("openApp 缺少 bundleId")
                }
                return .openApp(AppBinding(bundleIdentifier: bundleId, displayName: obj.name ?? bundleId, applicationPath: obj.path))
            case "switchprofile", "switch_profile":
                return .switchProfile
            case "triggervoice", "trigger_voice":
                return .triggerVoice
            case "togglemousemode", "toggle_mouse_mode":
                return .toggleMouseMode
            case "activateprofile", "activate_profile":
                if let name = obj.profileName?.lowercased(), let resolved = knownNameToID[name] {
                    return .activateProfile(resolved)
                }
                if let id = obj.profileId {
                    return .activateProfile(id)
                }
                throw KeybindingsCodecError.invalidActionObject("activateProfile 缺少 profileName 或 profileId")
            default:
                throw KeybindingsCodecError.invalidActionObject(kind.isEmpty ? "缺少 type" : kind)
            }
        }
    }

    private static func parseActionString(_ raw: String) throws -> MappedAction {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "", "none", "disabled": return .none
        case "switchprofile", "switch_profile": return .switchProfile
        case "triggervoice", "trigger_voice": return .triggerVoice
        case "togglemousemode", "toggle_mouse_mode": return .toggleMouseMode
        default: break
        }
        if let preset = PresetAction.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return .preset(preset)
        }
        if let shortcut = ShortcutStringParser.parse(trimmed) {
            return .shortcut(shortcut)
        }
        throw KeybindingsCodecError.unknownAction(trimmed)
    }

    private static func parseShortcutObject(_ obj: ActionObjectDTO) throws -> RecordedShortcut {
        if let code = obj.keyCode {
            let flags = ShortcutStringParser.parseModifierFlags(obj.modifiers ?? [])
            let label = obj.label ?? RecordedShortcut.keyLabel(for: code, characters: nil)
            return RecordedShortcut(keyCode: code, modifierFlagsRawValue: flags, keyLabel: label)
        }
        if let keys = obj.keys, let parsed = ShortcutStringParser.parse(keys) {
            return parsed
        }
        throw KeybindingsCodecError.invalidActionObject("shortcut 需要 keys（如 \"cmd+[\"）或 keyCode")
    }

    private static func parseMouseClickObject(_ obj: ActionObjectDTO) throws -> MouseClickAction {
        let kindRaw = obj.kind ?? MouseClickKind.leftClick.rawValue
        guard let kind = MouseClickKind.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(kindRaw) == .orderedSame }) else {
            throw KeybindingsCodecError.invalidActionObject("未知 mouseClick.kind: \(kindRaw)")
        }
        let target = try parseTarget(obj)
        return MouseClickAction(kind: kind, target: target, restoreCursor: obj.restoreCursor ?? false)
    }

    private static func parseMouseScrollObject(_ obj: ActionObjectDTO) throws -> MouseScrollAction {
        let dirRaw = obj.direction ?? ScrollDirection.down.rawValue
        guard let dir = ScrollDirection.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(dirRaw) == .orderedSame }) else {
            throw KeybindingsCodecError.invalidActionObject("未知 mouseScroll.direction: \(dirRaw)")
        }
        let modeRaw = obj.mode ?? ScrollMode.smoothPixel.rawValue
        let mode = ScrollMode.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(modeRaw) == .orderedSame }) ?? .smoothPixel
        let target = try parseTarget(obj)
        return MouseScrollAction(direction: dir, mode: mode, amount: obj.amount ?? 4, target: target)
    }

    private static func parseSequenceObject(_ obj: ActionObjectDTO) throws -> ActionSequence {
        var steps: [ActionSequenceStep] = []
        for rawStep in (obj.steps ?? []).prefix(8) {
            switch rawStep {
            case .string(let text):
                let mapped = try parseActionString(text)
                switch mapped {
                case .preset(let p): steps.append(ActionSequenceStep(payload: .preset(p)))
                case .shortcut(let s): steps.append(ActionSequenceStep(payload: .shortcut(s)))
                default: throw KeybindingsCodecError.invalidActionObject("序列步骤不支持 \(text)")
                }
            case .object(let stepObj):
                let stepType = (stepObj.type ?? "").lowercased()
                switch stepType {
                case "delay", "wait":
                    steps.append(ActionSequenceStep(payload: .delayMs(min(max(stepObj.ms ?? 60, 20), 3000))))
                case "preset":
                    guard let name = stepObj.preset,
                          let p = PresetAction.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame })
                    else { throw KeybindingsCodecError.invalidActionObject("序列 preset 无效") }
                    steps.append(ActionSequenceStep(payload: .preset(p)))
                case "shortcut":
                    steps.append(ActionSequenceStep(payload: .shortcut(try parseShortcutObject(stepObj))))
                case "mouseclick", "mouse_click":
                    steps.append(ActionSequenceStep(payload: .mouseClick(try parseMouseClickObject(stepObj))))
                case "mousescroll", "mouse_scroll":
                    steps.append(ActionSequenceStep(payload: .mouseScroll(try parseMouseScrollObject(stepObj))))
                default:
                    throw KeybindingsCodecError.invalidActionObject("不支持的序列步骤类型: \(stepType)")
                }
            }
        }
        return ActionSequence(name: obj.name ?? "", steps: steps)
    }

    private static func parseTarget(_ obj: ActionObjectDTO) throws -> MouseTargetLocation {
        if let pct = obj.windowPercent, pct.count == 2 {
            return .windowRelative(x: MouseTargetLocation.clampUnit(pct[0]), y: MouseTargetLocation.clampUnit(pct[1]))
        }
        if let pt = obj.screenPoint, pt.count == 2 {
            return .screenPoint(x: pt[0], y: pt[1])
        }
        guard let rawTarget = obj.target?.trimmingCharacters(in: .whitespacesAndNewlines), !rawTarget.isEmpty else {
            return .currentCursor
        }
        if rawTarget.caseInsensitiveCompare("cursor") == .orderedSame ||
            rawTarget.caseInsensitiveCompare("currentCursor") == .orderedSame {
            return .currentCursor
        }
        if let region = WindowCursorRegion.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(rawTarget) == .orderedSame }) {
            return .windowRegion(region)
        }
        throw KeybindingsCodecError.invalidActionObject("未知目标位置 target: \(rawTarget)")
    }

    private static func parseRemoteButton(_ raw: String) -> RemoteButton? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = RemoteButton.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(normalized) == .orderedSame }) {
            return exact
        }
        switch normalized.lowercased() {
        case "select", "enter", "center": return .ok
        case "volumeup", "vol_up": return .volumeUp
        case "volumedown", "vol_down": return .volumeDown
        case "playpause", "play": return .playPause
        case "voice", "siri": return .siriOrVoice
        case "input", "inputsource": return .inputSource
        case "swipeup": return .swipeUp
        case "swipedown": return .swipeDown
        case "swipeleft": return .swipeLeft
        case "swiperight": return .swipeRight
        default: return nil
        }
    }

    private static func parseGamepadControl(_ raw: String) -> GamepadControl? {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return GamepadControl.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(normalized) == .orderedSame })
    }
}
