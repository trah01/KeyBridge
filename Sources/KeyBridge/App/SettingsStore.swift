import Darwin
import Foundation

final class SettingsStore {
    let fileURL: URL
    let keybindingsFileURL: URL
    let keybindingsReferenceFileURL: URL

    private var lastSyncedKeybindingsData: Data?
    private var directoryWatcher: DispatchSourceFileSystemObject?
    private var reloadDebounceItem: DispatchWorkItem?

    init(fileURL: URL? = nil) {
        let resolvedConfigURL: URL
        if let fileURL {
            resolvedConfigURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            let dir = base.appendingPathComponent("KeyBridge", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            resolvedConfigURL = dir.appendingPathComponent("config.json")
        }
        self.fileURL = resolvedConfigURL
        let dir = resolvedConfigURL.deletingLastPathComponent()
        self.keybindingsFileURL = dir.appendingPathComponent("keybindings.json")
        self.keybindingsReferenceFileURL = dir.appendingPathComponent("keybindings-reference.md")
    }

    func load() -> AppConfig {
        var config: AppConfig
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            config = decoded
        } else {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                AppLogger.shared.write("CONFIG load_failed fallback=default")
            }
            config = AppConfig.makeDefault()
            save(config, syncKeybindings: !FileManager.default.fileExists(atPath: keybindingsFileURL.path))
        }

        if let kbData = try? Data(contentsOf: keybindingsFileURL) {
            do {
                let doc = try KeybindingsCodec.decodeDocument(from: kbData)
                let applied = try KeybindingsCodec.apply(document: doc, to: config, mode: .replaceAll)
                config = applied.config
                lastSyncedKeybindingsData = kbData
            } catch {
                AppLogger.shared.write("KEYBINDINGS load_failed error=\(error.localizedDescription)")
            }
        } else {
            writeStandaloneKeybindings(from: config)
        }

        ensureReferenceGuideFile()
        sanitize(&config)
        return config
    }

    func save(_ config: AppConfig, syncKeybindings: Bool = true) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if let data = try? encoder.encode(config) {
            try? data.write(to: fileURL, options: [.atomic])
        }
        if syncKeybindings {
            writeStandaloneKeybindings(from: config)
        }
        ensureReferenceGuideFile()
    }

    /// 从独立的 keybindings.json 重新读取并解析按键映射，不改写用户手工排版的 keybindings.json。
    func reloadKeybindings(into current: AppConfig) throws -> (config: AppConfig, selectedProfileID: UUID) {
        let data = try Data(contentsOf: keybindingsFileURL)
        let doc = try KeybindingsCodec.decodeDocument(from: data)
        var applied = try KeybindingsCodec.apply(document: doc, to: current, mode: .replaceAll)
        sanitize(&applied.config)
        lastSyncedKeybindingsData = data
        save(applied.config, syncKeybindings: false)
        return applied
    }

    /// 监听配置目录变化，外部编辑器（VS Code / 文本编辑等）保存 keybindings.json 后自动热加载。
    func startWatchingKeybindings(onExternalChange: @escaping () -> Void) {
        stopWatchingKeybindings()
        let dirPath = keybindingsFileURL.deletingLastPathComponent().path
        try? FileManager.default.createDirectory(atPath: dirPath, withIntermediateDirectories: true)
        let fd = open(dirPath, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.scheduleExternalChangeCheck(onExternalChange: onExternalChange)
        }
        source.setCancelHandler {
            close(fd)
        }
        directoryWatcher = source
        source.resume()
    }

    func stopWatchingKeybindings() {
        reloadDebounceItem?.cancel()
        reloadDebounceItem = nil
        directoryWatcher?.cancel()
        directoryWatcher = nil
    }

    func ensureReferenceGuideFile() {
        let directory = keybindingsReferenceFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let content = KeybindingsReferenceGenerator.generateMarkdown()
        guard let data = content.data(using: .utf8) else { return }
        if (try? Data(contentsOf: keybindingsReferenceFileURL)) != data {
            try? data.write(to: keybindingsReferenceFileURL, options: [.atomic])
        }
    }

    private func writeStandaloneKeybindings(from config: AppConfig) {
        let directory = keybindingsFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? KeybindingsCodec.encodeAll(from: config) else { return }
        lastSyncedKeybindingsData = data
        try? data.write(to: keybindingsFileURL, options: [.atomic])
    }

    private func scheduleExternalChangeCheck(onExternalChange: @escaping () -> Void) {
        reloadDebounceItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self,
                  let diskData = try? Data(contentsOf: self.keybindingsFileURL),
                  !diskData.isEmpty,
                  diskData != self.lastSyncedKeybindingsData
            else { return }
            onExternalChange()
        }
        reloadDebounceItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: item)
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

    deinit {
        stopWatchingKeybindings()
    }
}
