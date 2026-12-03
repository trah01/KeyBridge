import AppKit
import Foundation

/// 按键方案管理、手动/自动切换与独立按键配置文件（keybindings.json）导入导出/热加载逻辑。
extension AppCoordinator {
    var keybindingsFileURL: URL {
        settingsStore.keybindingsFileURL
    }

    var keybindingsReferenceFileURL: URL {
        settingsStore.keybindingsReferenceFileURL
    }

    func selectProfileManually(_ profileID: UUID, showHUD: Bool) {
        guard config.profiles.contains(where: { $0.id == profileID }) else { return }
        activeProfileID = profileID
        activeProfileSource = .manual
        mutateConfig { $0.activeManualProfileID = profileID }

        if showHUD && config.switcher.showHUDOnManualSwitch {
            hudController.show(
                ProfileHUDPresentation(
                    profiles: config.profiles,
                    selectedProfileID: profileID,
                    source: .manual,
                    isCompactToast: false
                ),
                duration: config.switcher.hudDismissSeconds
            )
        }
    }

    func cycleNextProfile() {
        guard let nextID = ProfileResolver.nextProfileID(after: activeProfileID, in: config.profiles) else { return }
        selectProfileManually(nextID, showHUD: true)
    }

    func cyclePreviousProfile() {
        guard let prevID = ProfileResolver.previousProfileID(before: activeProfileID, in: config.profiles) else { return }
        selectProfileManually(prevID, showHUD: true)
    }

    func addProfile(
        name: String,
        iconName: String,
        boundApps: [AppBinding],
        template: ProfileTemplate = .blank
    ) -> MappingProfile {
        let created = template.makeProfile(
            name: name,
            iconName: iconName,
            boundApps: boundApps
        )
        mutateConfig { $0.profiles.append(created) }
        return created
    }

    func toggleMouseMode() {
        actionExecutor.toggleMouseMode()
    }

    func handleMouseModeChanged(_ enabled: Bool) {
        isMouseModeActive = enabled
        hudController.showStatusToast(
            title: enabled
                ? L10n.tr("虚拟鼠标模式 · 已开启", "Virtual Mouse Mode · On")
                : L10n.tr("虚拟鼠标模式 · 已关闭", "Virtual Mouse Mode · Off"),
            subtitle: enabled
                ? L10n.tr("方向键移光标 · 确定键左键 · 返回键右键", "D-Pad move · OK click · Back right-click")
                : L10n.tr("已恢复按键方案", "Profile mappings restored"),
            systemImage: "cursorarrow.motionlines",
            emphasized: enabled,
            duration: 1.8
        )
    }

    func handleLeftDragStateChanged(_ held: Bool) {
        hudController.showStatusToast(
            title: held
                ? L10n.tr("鼠标左键已按住（拖拽中）", "Left Mouse Drag Active")
                : L10n.tr("鼠标左键已松开", "Left Mouse Released"),
            subtitle: nil,
            systemImage: "hand.draw",
            emphasized: held,
            duration: 1.3
        )
    }

    func updateProfile(_ updated: MappingProfile) {
        mutateConfig { cfg in
            guard let idx = cfg.profiles.firstIndex(where: { $0.id == updated.id }) else { return }
            cfg.profiles[idx] = updated
        }
    }

    func deleteProfile(id: UUID) {
        mutateConfig { cfg in
            guard cfg.profiles.count > 1,
                  let idx = cfg.profiles.firstIndex(where: { $0.id == id }),
                  !cfg.profiles[idx].isDefault
            else { return }
            cfg.profiles.remove(at: idx)
            if cfg.activeManualProfileID == id {
                cfg.activeManualProfileID = ProfileResolver.defaultProfile(in: cfg)?.id ?? cfg.profiles[0].id
            }
        }
        if activeProfileID == id {
            activeProfileID = config.activeManualProfileID
            activeProfileSource = .manual
        }
    }

    // MARK: - 独立按键配置文件（keybindings.json）热加载与导入导出

    func startKeybindingsWatcher() {
        settingsStore.startWatchingKeybindings { [weak self] in
            Task { @MainActor [weak self] in
                self?.reloadKeybindingsFromDisk(isAutomatic: true)
            }
        }
    }

    func stopKeybindingsWatcher() {
        settingsStore.stopWatchingKeybindings()
    }

    @discardableResult
    func reloadKeybindingsFromDisk(isAutomatic: Bool = false) -> Bool {
        do {
            let applied = try settingsStore.reloadKeybindings(into: config)
            config = applied.config
            activeProfileID = applied.selectedProfileID
            activeProfileSource = .manual
            let msg = isAutomatic
                ? L10n.tr("检测到配置文件变更，已自动热加载", "Keybindings auto-reloaded from disk")
                : L10n.tr("已从 keybindings.json 重新加载（共 \(config.profiles.count) 个方案）", "Reloaded \(config.profiles.count) profile(s) from keybindings.json")
            keybindingsNotice = (msg, false)
            if isAutomatic {
                hudController.showStatusToast(
                    title: L10n.tr("按键配置已热加载", "Keybindings Reloaded"),
                    subtitle: L10n.tr("已同步 keybindings.json", "Synced from keybindings.json"),
                    systemImage: "doc.text",
                    emphasized: true,
                    duration: 1.6
                )
            }
            return true
        } catch {
            let detail = error.localizedDescription
            keybindingsNotice = (
                L10n.tr("配置文件解析失败：\(detail)", "Failed to parse keybindings.json: \(detail)"),
                true
            )
            AppLogger.shared.write("KEYBINDINGS reload_failed error=\(detail)")
            return false
        }
    }

    func exportAllKeybindings(to url: URL) throws {
        let data = try KeybindingsCodec.encodeAll(from: config)
        try data.write(to: url, options: [.atomic])
        keybindingsNotice = (
            L10n.tr("已导出全部按键配置至 \(url.lastPathComponent)", "Exported all profiles to \(url.lastPathComponent)"),
            false
        )
    }

    func exportProfile(_ profile: MappingProfile, to url: URL) throws {
        let data = try KeybindingsCodec.encodeSingleProfile(profile, allProfiles: config.profiles)
        try data.write(to: url, options: [.atomic])
        keybindingsNotice = (
            L10n.tr("已导出方案「\(profile.name)」至 \(url.lastPathComponent)", "Exported \"\(profile.name)\" to \(url.lastPathComponent)"),
            false
        )
    }

    func previewImportKeybindings(from url: URL) throws -> (document: KeybindingsDocument, preview: KeybindingsImportPreview) {
        let data = try Data(contentsOf: url)
        let document = try KeybindingsCodec.decodeDocument(from: data)
        let preview = KeybindingsCodec.previewImport(document: document, against: config)
        return (document, preview)
    }

    func commitImportKeybindings(_ document: KeybindingsDocument, mode: KeybindingsImportMode) throws -> UUID {
        let applied = try KeybindingsCodec.apply(document: document, to: config, mode: mode)
        config = applied.config
        activeProfileID = applied.selectedProfileID
        activeProfileSource = .manual
        settingsStore.save(config)
        let count = document.profiles.count
        keybindingsNotice = (
            L10n.tr("已成功导入 \(count) 个按键方案并同步至 keybindings.json", "Imported \(count) profile(s) and saved to keybindings.json"),
            false
        )
        return applied.selectedProfileID
    }

    func openKeybindingsFile() {
        if !FileManager.default.fileExists(atPath: keybindingsFileURL.path) {
            settingsStore.save(config)
        }
        NSWorkspace.shared.open(keybindingsFileURL)
    }

    func openKeybindingsReference() {
        settingsStore.ensureReferenceGuideFile()
        NSWorkspace.shared.open(keybindingsReferenceFileURL)
    }

    func revealKeybindingsInFinder() {
        if !FileManager.default.fileExists(atPath: keybindingsFileURL.path) {
            settingsStore.save(config)
        }
        NSWorkspace.shared.activateFileViewerSelecting([keybindingsFileURL])
    }
}
