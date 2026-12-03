import Foundation

/// 负责 AppConfig / MappingProfile 与人类可读独立配置文件 keybindings.json 之间的无损转换、合并与导入导出。
enum KeybindingsCodec {
    static func encodeAll(from config: AppConfig) throws -> Data {
        try encodeDocument(makeDocument(from: config))
    }

    static func encodeSingleProfile(_ profile: MappingProfile, allProfiles: [MappingProfile]) throws -> Data {
        let dto = makeProfileDTO(profile, allProfiles: allProfiles)
        let doc = KeybindingsDocument(
            scope: .singleProfile,
            activeProfile: profile.name,
            globalSwitchKeys: nil,
            profiles: [dto]
        )
        return try encodeDocument(doc)
    }

    static func encodeDocument(_ document: KeybindingsDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(document)
    }

    /// 解码独立配置文件（支持完整 keybindings.json、单方案导出文件、裸单方案对象以及旧版 config.json 备份）。
    static func decodeDocument(from data: Data) throws -> KeybindingsDocument {
        let decoder = JSONDecoder()
        if let doc = try? decoder.decode(KeybindingsDocument.self, from: data) {
            guard !doc.profiles.isEmpty else { throw KeybindingsCodecError.emptyProfiles }
            return doc
        }
        if let bareProfile = try? decoder.decode(KeybindingProfileDTO.self, from: data),
           !bareProfile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return KeybindingsDocument(scope: .singleProfile, activeProfile: bareProfile.name, profiles: [bareProfile])
        }
        if let legacyConfig = try? decoder.decode(AppConfig.self, from: data), !legacyConfig.profiles.isEmpty {
            return makeDocument(from: legacyConfig)
        }
        let doc = try decoder.decode(KeybindingsDocument.self, from: data)
        guard !doc.profiles.isEmpty else { throw KeybindingsCodecError.emptyProfiles }
        return doc
    }

    static func previewImport(document: KeybindingsDocument, against config: AppConfig) -> KeybindingsImportPreview {
        let names = document.profiles.map(\.name)
        let existingNames = Set(config.profiles.map { $0.name.lowercased() })
        let conflicts = names.filter { existingNames.contains($0.lowercased()) }
        return KeybindingsImportPreview(
            scope: document.scope,
            profileNames: names,
            conflictingNames: conflicts
        )
    }

    /// 将解码后的 KeybindingsDocument 应用到当前 AppConfig（支持合并或整份替换）。
    static func apply(
        document: KeybindingsDocument,
        to current: AppConfig,
        mode: KeybindingsImportMode
    ) throws -> (config: AppConfig, selectedProfileID: UUID) {
        let parsedProfiles = try parseProfiles(document.profiles, existingProfiles: current.profiles)
        guard !parsedProfiles.isEmpty else { throw KeybindingsCodecError.emptyProfiles }

        var next = current
        switch mode {
        case .replaceAll:
            var list = parsedProfiles
            if !list.contains(where: \.isDefault) {
                list[0].isDefault = true
            }
            next.profiles = list
            if let switchDTO = document.globalSwitchKeys {
                applyGlobalSwitchKeys(switchDTO, to: &next.switcher)
            }
            let preferredID = resolveProfileID(name: document.activeProfile, in: list)
                ?? list.first(where: { $0.id == current.activeManualProfileID })?.id
                ?? ProfileResolver.defaultProfile(in: next)?.id
                ?? list[0].id
            next.activeManualProfileID = preferredID
            return (next, preferredID)

        case .merge(let overwriteSameName):
            var lastAffectedID = current.activeManualProfileID
            for incoming in parsedProfiles {
                if let matchIdx = next.profiles.firstIndex(where: {
                    $0.id == incoming.id || $0.name.caseInsensitiveCompare(incoming.name) == .orderedSame
                }), overwriteSameName {
                    let keepDefault = next.profiles[matchIdx].isDefault
                    next.profiles[matchIdx] = MappingProfile(
                        id: next.profiles[matchIdx].id,
                        name: incoming.name,
                        iconName: incoming.iconName,
                        isDefault: keepDefault,
                        boundApps: incoming.boundApps,
                        remoteBindings: incoming.remoteBindings,
                        gamepadBindings: incoming.gamepadBindings
                    )
                    lastAffectedID = next.profiles[matchIdx].id
                } else {
                    let uniqueName = uniqueProfileName(base: incoming.name, existing: next.profiles)
                    let added = MappingProfile(
                        id: UUID(),
                        name: uniqueName,
                        iconName: incoming.iconName,
                        isDefault: false,
                        boundApps: incoming.boundApps,
                        remoteBindings: incoming.remoteBindings,
                        gamepadBindings: incoming.gamepadBindings
                    )
                    next.profiles.append(added)
                    lastAffectedID = added.id
                }
            }
            return (next, lastAffectedID)
        }
    }

    // MARK: - Domain -> DTO

    static func makeDocument(from config: AppConfig) -> KeybindingsDocument {
        let remoteSwitches = Dictionary(
            uniqueKeysWithValues: config.switcher.globalRemoteSwitchButtonsByLayout.map { ($0.key.rawValue, $0.value.rawValue) }
        )
        let activeName = ProfileResolver.profile(id: config.activeManualProfileID, in: config)?.name
            ?? config.profiles.first?.name
        return KeybindingsDocument(
            scope: .allProfiles,
            activeProfile: activeName,
            globalSwitchKeys: GlobalSwitchKeysDTO(
                remote: remoteSwitches.isEmpty ? nil : remoteSwitches,
                gamepad: config.switcher.globalGamepadSwitchControl?.rawValue
            ),
            profiles: config.profiles.map { makeProfileDTO($0, allProfiles: config.profiles) }
        )
    }

    private static func makeProfileDTO(_ profile: MappingProfile, allProfiles: [MappingProfile]) -> KeybindingProfileDTO {
        var remoteMap: [String: KeybindingGestureDTO] = [:]
        for (button, binding) in profile.remoteBindings {
            remoteMap[button.rawValue] = makeGestureDTO(binding, allProfiles: allProfiles)
        }
        var gamepadMap: [String: KeybindingGestureDTO] = [:]
        for (control, binding) in profile.gamepadBindings {
            gamepadMap[control.rawValue] = makeGestureDTO(binding, allProfiles: allProfiles)
        }
        let apps = profile.boundApps.map {
            BoundAppDTO(bundleId: $0.bundleIdentifier, name: $0.displayName, path: $0.applicationPath)
        }
        return KeybindingProfileDTO(
            id: profile.id,
            name: profile.name,
            icon: profile.iconName,
            isDefault: profile.isDefault ? true : nil,
            boundApps: apps.isEmpty ? nil : apps,
            remote: remoteMap.isEmpty ? nil : remoteMap,
            gamepad: gamepadMap.isEmpty ? nil : gamepadMap
        )
    }

    private static func makeGestureDTO(_ binding: ButtonGestureBinding, allProfiles: [MappingProfile]) -> KeybindingGestureDTO {
        if binding.isEmpty {
            return KeybindingGestureDTO(single: .string("none"))
        }
        return KeybindingGestureDTO(
            single: binding.singleClick.isConfigured ? makeActionDTO(binding.singleClick, allProfiles: allProfiles) : nil,
            double: binding.doubleClick.isConfigured ? makeActionDTO(binding.doubleClick, allProfiles: allProfiles) : nil,
            long: binding.longPress.isConfigured ? makeActionDTO(binding.longPress, allProfiles: allProfiles) : nil
        )
    }

    private static func makeActionDTO(_ action: MappedAction, allProfiles: [MappingProfile]) -> KeybindingActionDTO {
        switch action {
        case .none:
            return .string("none")
        case .preset(let preset):
            return .string(preset.rawValue)
        case .switchProfile:
            return .string("switchProfile")
        case .triggerVoice:
            return .string("triggerVoice")
        case .toggleMouseMode:
            return .string("toggleMouseMode")
        case .shortcut(let shortcut):
            return .object(makeShortcutObject(shortcut))
        case .openApp(let app):
            return .object(ActionObjectDTO(type: "openApp", name: app.displayName, bundleId: app.bundleIdentifier, path: app.applicationPath))
        case .activateProfile(let id):
            let name = allProfiles.first(where: { $0.id == id })?.name
            return .object(ActionObjectDTO(type: "activateProfile", profileId: id, profileName: name))
        case .mouseClick(let click):
            return .object(makeMouseClickObject(click))
        case .mouseScroll(let scroll):
            return .object(makeMouseScrollObject(scroll))
        case .actionSequence(let seq):
            let steps: [KeybindingActionDTO] = seq.steps.map { step in
                switch step.payload {
                case .preset(let p): return .string(p.rawValue)
                case .shortcut(let s): return .object(makeShortcutObject(s))
                case .mouseClick(let c): return .object(makeMouseClickObject(c))
                case .mouseScroll(let s): return .object(makeMouseScrollObject(s))
                case .delayMs(let ms): return .object(ActionObjectDTO(type: "delay", ms: ms))
                }
            }
            return .object(ActionObjectDTO(type: "sequence", name: seq.name.isEmpty ? nil : seq.name, steps: steps))
        }
    }

    private static func makeShortcutObject(_ shortcut: RecordedShortcut) -> ActionObjectDTO {
        ActionObjectDTO(
            type: "shortcut",
            keys: ShortcutStringParser.canonicalString(for: shortcut),
            keyCode: shortcut.keyCode,
            modifiers: ShortcutStringParser.modifierTokens(for: shortcut),
            label: shortcut.keyLabel
        )
    }

    private static func makeMouseClickObject(_ click: MouseClickAction) -> ActionObjectDTO {
        var dto = ActionObjectDTO(
            type: "mouseClick",
            kind: click.kind.rawValue,
            restoreCursor: click.restoreCursor ? true : nil
        )
        applyTarget(click.target, to: &dto)
        return dto
    }

    private static func makeMouseScrollObject(_ scroll: MouseScrollAction) -> ActionObjectDTO {
        var dto = ActionObjectDTO(
            type: "mouseScroll",
            direction: scroll.direction.rawValue,
            mode: scroll.mode.rawValue,
            amount: scroll.clampedAmount
        )
        if scroll.target != .currentCursor {
            applyTarget(scroll.target, to: &dto)
        }
        return dto
    }

    private static func applyTarget(_ target: MouseTargetLocation, to dto: inout ActionObjectDTO) {
        switch target {
        case .currentCursor:
            dto.target = "cursor"
        case .windowRegion(let region):
            dto.target = region.rawValue
        case .windowRelative(let x, let y):
            dto.windowPercent = [(x * 1000).rounded() / 1000, (y * 1000).rounded() / 1000]
        case .screenPoint(let x, let y):
            dto.screenPoint = [x.rounded(), y.rounded()]
        }
    }
}
