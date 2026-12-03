import Foundation

final class SettingsStore {
    let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let dir = base.appendingPathComponent("KeyBridge", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("config.json")
        }
    }

    func load() -> AppConfig {
        guard let data = try? Data(contentsOf: fileURL) else {
            let initial = AppConfig.makeDefault()
            save(initial)
            return initial
        }
        let decoder = JSONDecoder()
        guard var config = try? decoder.decode(AppConfig.self, from: data) else {
            AppLogger.shared.write("CONFIG load_failed fallback=default")
            return AppConfig.makeDefault()
        }
        sanitize(&config)
        return config
    }

    func save(_ config: AppConfig) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config) else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
    }

    private func sanitize(_ config: inout AppConfig) {
        if config.profiles.isEmpty {
            config = AppConfig.makeDefault()
            return
        }
        if !config.profiles.contains(where: \.isDefault) {
            config.profiles[0].isDefault = true
        }
        if !config.profiles.contains(where: { $0.id == config.activeManualProfileID }) {
            config.activeManualProfileID = ProfileResolver.defaultProfile(in: config)?.id
                ?? config.profiles[0].id
        }
    }
}
