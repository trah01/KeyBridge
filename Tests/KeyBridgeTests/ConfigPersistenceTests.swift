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
}
