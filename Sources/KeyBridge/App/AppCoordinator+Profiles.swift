import Foundation

/// 按键方案管理与手动/自动切换逻辑。
extension AppCoordinator {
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

    func addProfile(name: String, iconName: String, boundApps: [AppBinding]) -> MappingProfile {
        let fallbackName = L10n.tr("新建方案", "New Profile")
        let created = MappingProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackName : name,
            iconName: iconName,
            isDefault: false,
            boundApps: boundApps
        )
        mutateConfig { $0.profiles.append(created) }
        return created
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
}
