import Foundation
import Testing
@testable import KeyBridge

@Suite("Config Persistence Tests")
struct ConfigPersistenceTests {
    @Test("Round-trips AppConfig including Ctrl+Shift voice trigger and profile bindings")
    func configRoundTrip() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyBridgeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(fileURL: dir.appendingPathComponent("config.json"))
        var cfg = AppConfig.makeDefault()
        cfg.voice.triggerKey = .modifierChord([.leftControl, .leftShift])
        cfg.voice.triggerStyle = .tapToggle
        cfg.gamepad.leftStickMouseEnabled = true
        cfg.profiles[1].boundApps = [AppBinding(bundleIdentifier: "com.apple.Safari", displayName: "Safari")]
        store.save(cfg)

        let reloaded = store.load()
        #expect(reloaded.voice.triggerKey == .modifierChord([.leftControl, .leftShift]))
        #expect(reloaded.voice.triggerStyle == .tapToggle)
        #expect(reloaded.gamepad.leftStickMouseEnabled == true)
        #expect(reloaded.profiles[1].boundApps.first?.bundleIdentifier == "com.apple.Safari")
    }

    @Test("Sanitizes dangling activeManualProfileID on load")
    func sanitizeDanglingActiveProfile() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyBridgeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(fileURL: dir.appendingPathComponent("config.json"))
        var cfg = AppConfig.makeDefault()
        cfg.activeManualProfileID = UUID()
        store.save(cfg)

        let reloaded = store.load()
        #expect(reloaded.profiles.contains { $0.id == reloaded.activeManualProfileID })
    }

    @Test("Round-trips remote layout selection settings and extended remote button bindings")
    func remoteLayoutPersistenceAndLegacyMigration() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyBridgeTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(fileURL: dir.appendingPathComponent("config.json"))
        var cfg = AppConfig.makeDefault()
        cfg.remote = RemoteDeviceSettings(
            selectionMode: .manual,
            manualLayout: .appleTouchSurface,
            appleTouchpadMode: .smoothScroll,
            touchpadScrollSensitivity: 8
        )
        cfg.switcher.setGlobalSwitchButton(.playPause, for: .appleTouchSurface)
        cfg.profiles[0].remoteBindings[.youtube] = ButtonGestureBinding(singleClick: .preset(.newTab))
        store.save(cfg)

        let reloaded = store.load()
        #expect(reloaded.remote.selectionMode == .manual)
        #expect(reloaded.remote.manualLayout == .appleTouchSurface)
        #expect(reloaded.remote.appleTouchpadMode == .smoothScroll)
        #expect(reloaded.remote.touchpadScrollSensitivity == 8)
        #expect(reloaded.switcher.globalSwitchButton(for: .appleTouchSurface) == .playPause)
        #expect(reloaded.switcher.globalSwitchButton(for: .xiaomiStandard) == .tv)
        #expect(reloaded.profiles[0].remoteBindings[.youtube]?.singleClick == .preset(.newTab))

        // 验证 v2 旧配置文件加载时自动补齐新按钮默认映射且不丢失旧设置
        let rawData = try JSONEncoder().encode(AppConfig.makeDefault())
        var json = try #require(try JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        json["schemaVersion"] = 2
        json.removeValue(forKey: "remote")
        var profiles = try #require(json["profiles"] as? [[String: Any]])
        var defaultRemoteBindings = try #require(profiles[0]["remoteBindings"] as? [String: Any])
        defaultRemoteBindings.removeValue(forKey: RemoteButton.playPause.rawValue)
        defaultRemoteBindings.removeValue(forKey: RemoteButton.siriOrVoice.rawValue)
        defaultRemoteBindings.removeValue(forKey: RemoteButton.swipeUp.rawValue)
        profiles[0]["remoteBindings"] = defaultRemoteBindings
        json["profiles"] = profiles

        let legacyData = try JSONSerialization.data(withJSONObject: json)
        let migrated = try JSONDecoder().decode(AppConfig.self, from: legacyData)
        #expect(migrated.schemaVersion == 4)
        #expect(migrated.remote.selectionMode == .auto)
        #expect(migrated.remote.appleTouchpadMode == .directionalSwipe)
        #expect(migrated.profiles[0].remoteBindings[.playPause]?.singleClick == .preset(.playPause))
        #expect(migrated.profiles[0].remoteBindings[.siriOrVoice]?.singleClick == .triggerVoice)
        #expect(migrated.profiles[0].remoteBindings[.swipeUp]?.singleClick == .preset(.arrowUp))
    }
}
