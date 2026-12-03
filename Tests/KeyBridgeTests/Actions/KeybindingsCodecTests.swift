import AppKit
import Foundation
import Testing
@testable import KeyBridge

@Suite("Standalone Keybindings Config, Import & Export Tests")
struct KeybindingsCodecTests {
    @Test("Round-trips all action types through human-readable keybindings.json without loss")
    func fullDocumentRoundTrip() throws {
        var config = AppConfig.makeDefault()
        let senID = UUID()
        let rightCmdShortcut = RecordedShortcut(
            keyCode: 33,
            modifierFlagsRawValue: NSEvent.ModifierFlags.command.rawValue | UInt(NX_DEVICERCMDKEYMASK),
            keyLabel: "["
        )
        let customClick = MouseClickAction(kind: .doubleClick, target: .windowRelative(x: 0.72, y: 0.45), restoreCursor: true)
        let customScroll = MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 6, target: .windowRegion(.rightPane))
        let sequence = ActionSequence.moveToRightPaneAndClick

        let senProfile = MappingProfile(
            id: senID,
            name: "SenPlayer",
            iconName: "play.rectangle",
            isDefault: false,
            boundApps: [AppBinding(bundleIdentifier: "com.senplayer.mac", displayName: "SenPlayer")],
            remoteBindings: [
                .up: ButtonGestureBinding(singleClick: .preset(.scrollUp)),
                .ok: ButtonGestureBinding(
                    singleClick: .mouseClick(customClick),
                    doubleClick: .mouseScroll(customScroll),
                    longPress: .toggleMouseMode
                ),
                .menu: ButtonGestureBinding(
                    singleClick: .actionSequence(sequence),
                    doubleClick: .shortcut(rightCmdShortcut),
                    longPress: .activateProfile(config.profiles[0].id)
                ),
                .home: ButtonGestureBinding(
                    singleClick: .openApp(AppBinding(bundleIdentifier: "com.apple.Safari", displayName: "Safari")),
                    doubleClick: .switchProfile,
                    longPress: .triggerVoice
                ),
            ],
            gamepadBindings: [
                .buttonA: ButtonGestureBinding(singleClick: .preset(.mouseLeftClick)),
            ]
        )
        config.profiles.append(senProfile)
        config.activeManualProfileID = senID

        let data = try KeybindingsCodec.encodeAll(from: config)
        let jsonString = try #require(String(data: data, encoding: .utf8))
        #expect(jsonString.contains("\"scrollUp\""))
        #expect(jsonString.contains("\"toggleMouseMode\""))
        #expect(jsonString.contains("\"windowPercent\""))
        #expect(!jsonString.contains("\"_0\""))

        let decodedDoc = try KeybindingsCodec.decodeDocument(from: data)
        let applied = try KeybindingsCodec.apply(document: decodedDoc, to: AppConfig.makeDefault(), mode: .replaceAll)

        #expect(applied.selectedProfileID == senID)
        let restored = try #require(applied.config.profiles.first { $0.name == "SenPlayer" })
        #expect(restored.remoteBindings[.up]?.singleClick == .preset(.scrollUp))
        #expect(restored.remoteBindings[.ok]?.singleClick == .mouseClick(customClick))
        #expect(restored.remoteBindings[.ok]?.doubleClick == .mouseScroll(customScroll))
        #expect(restored.remoteBindings[.ok]?.longPress == .toggleMouseMode)
        #expect(restored.remoteBindings[.menu]?.doubleClick == .shortcut(rightCmdShortcut))
        #expect(restored.remoteBindings[.menu]?.longPress == .activateProfile(config.profiles[0].id))
        #expect(restored.remoteBindings[.home]?.singleClick == .openApp(AppBinding(bundleIdentifier: "com.apple.Safari", displayName: "Safari")))
        #expect(restored.remoteBindings[.home]?.doubleClick == .switchProfile)
        #expect(restored.remoteBindings[.home]?.longPress == .triggerVoice)
        #expect(restored.gamepadBindings[.buttonA]?.singleClick == .preset(.mouseLeftClick))
        if case .actionSequence(let restoredSeq) = restored.remoteBindings[.menu]?.singleClick {
            #expect(restoredSeq.name == sequence.name)
            #expect(restoredSeq.steps.map(\.payload) == sequence.steps.map(\.payload))
        } else {
            Issue.record("Expected actionSequence on .menu singleClick")
        }
    }

    @Test("Parses hand-edited shorthand JSON, shortcut strings, and rejects invalid buttons/actions clearly")
    func handEditedShorthandAndErrors() throws {
        let handWritten = """
        {
          "name": "SenPlayer 手写配置",
          "boundApps": [{ "bundleId": "com.senplayer.mac", "name": "SenPlayer" }],
          "remote": {
            "up": "scrollUp",
            "down": { "type": "mouseScroll", "direction": "down", "target": "right_pane", "amount": 5 },
            "left": "cursorToWindowLeft",
            "right": { "type": "mouseClick", "kind": "left_click", "target": "right_pane" },
            "ok": { "single": "mouseLeftClick", "double": "playPause", "long": "toggleMouseMode" },
            "back": "cmd+[",
            "menu": { "single": "ctrl+shift+tab" }
          }
        }
        """.data(using: .utf8)!

        let doc = try KeybindingsCodec.decodeDocument(from: handWritten)
        #expect(doc.scope == .singleProfile)
        let applied = try KeybindingsCodec.apply(document: doc, to: AppConfig.makeDefault(), mode: .merge(overwriteSameName: true))
        let profile = try #require(applied.config.profiles.first { $0.name == "SenPlayer 手写配置" })

        #expect(profile.remoteBindings[.up]?.singleClick == .preset(.scrollUp))
        #expect(profile.remoteBindings[.down]?.singleClick == .mouseScroll(
            MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 5, target: .windowRegion(.rightPane))
        ))
        #expect(profile.remoteBindings[.left]?.singleClick == .preset(.cursorToWindowLeft))
        #expect(profile.remoteBindings[.right]?.singleClick == .mouseClick(
            MouseClickAction(kind: .leftClick, target: .windowRegion(.rightPane))
        ))
        #expect(profile.remoteBindings[.ok]?.longPress == .toggleMouseMode)
        if case .shortcut(let backShortcut) = profile.remoteBindings[.back]?.singleClick {
            #expect(backShortcut.keyCode == 33)
            #expect(backShortcut.modifierFlags.contains(.command))
        } else {
            Issue.record("Expected cmd+[ parsed into shortcut")
        }

        // 错误按键名与错误动作名必须明确报错
        let badButtonJSON = """
        { "name": "Bad", "remote": { "nonexistent_btn": "scrollUp" } }
        """.data(using: .utf8)!
        let badBtnDoc = try KeybindingsCodec.decodeDocument(from: badButtonJSON)
        #expect(throws: KeybindingsCodecError.unknownButton("nonexistent_btn")) {
            _ = try KeybindingsCodec.apply(document: badBtnDoc, to: AppConfig.makeDefault(), mode: .merge(overwriteSameName: false))
        }

        let badActionJSON = """
        { "name": "Bad", "remote": { "up": "not_a_real_action" } }
        """.data(using: .utf8)!
        let badActDoc = try KeybindingsCodec.decodeDocument(from: badActionJSON)
        #expect(throws: KeybindingsCodecError.unknownAction("not_a_real_action")) {
            _ = try KeybindingsCodec.apply(document: badActDoc, to: AppConfig.makeDefault(), mode: .merge(overwriteSameName: false))
        }
    }

    @Test("Exports single profile and merges cleanly with conflict overwrite or copy naming")
    func singleProfileExportAndMergeConflict() throws {
        var config = AppConfig.makeDefault()
        let sen = ProfileTemplate.senPlayerMedia.makeProfile(name: "SenPlayer", iconName: "play.rectangle", boundApps: [])
        config.profiles.append(sen)

        let exported = try KeybindingsCodec.encodeSingleProfile(sen, allProfiles: config.profiles)
        let doc = try KeybindingsCodec.decodeDocument(from: exported)
        #expect(doc.scope == .singleProfile)

        let preview = KeybindingsCodec.previewImport(document: doc, against: config)
        #expect(preview.conflictingNames == ["SenPlayer"])

        // 作为新方案导入时自动去重命名
        let added = try KeybindingsCodec.apply(document: doc, to: config, mode: .merge(overwriteSameName: false))
        #expect(added.config.profiles.contains { $0.name == "SenPlayer 2" })

        // 覆盖同名方案时保留数量不变
        let overwritten = try KeybindingsCodec.apply(document: doc, to: config, mode: .merge(overwriteSameName: true))
        #expect(overwritten.config.profiles.count == config.profiles.count)
    }

    @Test("SettingsStore persists standalone keybindings.json, reloads external edits, and tolerates invalid JSON")
    func standaloneFileSyncAndReload() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyBridgeStandaloneKB-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(fileURL: dir.appendingPathComponent("config.json"))
        let initial = store.load()
        #expect(FileManager.default.fileExists(atPath: store.keybindingsFileURL.path))
        #expect(FileManager.default.fileExists(atPath: store.keybindingsReferenceFileURL.path))

        // 模拟外部编辑器手改 keybindings.json
        let editedJSON = """
        {
          "formatVersion": 1,
          "activeProfile": "SenPlayer",
          "profiles": [
            {
              "name": "通用默认",
              "isDefault": true,
              "remote": { "up": "arrowUp" }
            },
            {
              "name": "SenPlayer",
              "icon": "play.rectangle",
              "remote": {
                "up": "scrollUp",
                "down": "scrollDown",
                "menu": "cursorToggleLeftRight"
              }
            }
          ]
        }
        """.data(using: .utf8)!
        try editedJSON.write(to: store.keybindingsFileURL)

        let reloaded = try store.reloadKeybindings(into: initial)
        #expect(reloaded.config.profiles.count == 2)
        let sen = try #require(reloaded.config.profiles.first { $0.name == "SenPlayer" })
        #expect(reloaded.selectedProfileID == sen.id)
        #expect(sen.remoteBindings[.menu]?.singleClick == .preset(.cursorToggleLeftRight))

        // 损坏的 JSON 不会覆盖原文件，reload 抛出明确错误，load 安全回退到 config.json
        let broken = Data("{ invalid json".utf8)
        try broken.write(to: store.keybindingsFileURL)
        #expect(throws: (any Error).self) {
            _ = try store.reloadKeybindings(into: reloaded.config)
        }
        #expect((try? Data(contentsOf: store.keybindingsFileURL)) == broken)
        let safeLoaded = store.load()
        #expect(safeLoaded.profiles.contains { $0.name == "SenPlayer" })

        let guide = KeybindingsReferenceGenerator.generateMarkdown()
        #expect(guide.contains("cursorToWindowRight"))
        #expect(guide.contains("mouseScroll"))
    }
}
