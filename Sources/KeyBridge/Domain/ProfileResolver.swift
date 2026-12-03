import Foundation

enum ProfileSwitchSource: Equatable {
    case manual
    case autoMatchedApp(appName: String)
    case autoRestoredDefault
}

struct ResolvedBinding: Equatable {
    let binding: ButtonGestureBinding
    let isInherited: Bool
}

/// 纯逻辑：方案激活解析、循环切换、前台 App 自动匹配与默认方案继承解析。
enum ProfileResolver {
    static func defaultProfile(in config: AppConfig) -> MappingProfile? {
        config.profiles.first(where: \.isDefault) ?? config.profiles.first
    }

    static func profile(id: UUID?, in config: AppConfig) -> MappingProfile? {
        guard let id else { return nil }
        return config.profiles.first(where: { $0.id == id })
    }

    static func matchingProfile(
        forBundleIdentifier bundleIdentifier: String?,
        in config: AppConfig
    ) -> MappingProfile? {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return nil }
        return config.profiles.first { profile in
            profile.boundApps.contains {
                $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame
            }
        }
    }

    /// 计算下一个方案 ID（循环切换）。
    static func nextProfileID(after currentID: UUID, in profiles: [MappingProfile]) -> UUID? {
        guard !profiles.isEmpty else { return nil }
        guard let index = profiles.firstIndex(where: { $0.id == currentID }) else {
            return profiles.first?.id
        }
        return profiles[(index + 1) % profiles.count].id
    }

    static func previousProfileID(before currentID: UUID, in profiles: [MappingProfile]) -> UUID? {
        guard !profiles.isEmpty else { return nil }
        guard let index = profiles.firstIndex(where: { $0.id == currentID }) else {
            return profiles.first?.id
        }
        return profiles[(index - 1 + profiles.count) % profiles.count].id
    }

    /// 前台应用切换时的目标方案决策。
    static func resolveForFrontmostApp(
        bundleIdentifier: String?,
        appName: String?,
        config: AppConfig,
        currentActiveProfileID: UUID
    ) -> (profileID: UUID, source: ProfileSwitchSource)? {
        guard config.switcher.autoSwitchByFrontmostApp else { return nil }
        if let matched = matchingProfile(forBundleIdentifier: bundleIdentifier, in: config) {
            guard matched.id != currentActiveProfileID else { return nil }
            let matchedAppName = matched.boundApps.first(where: {
                $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier ?? "") == .orderedSame
            })?.displayName ?? appName ?? bundleIdentifier ?? ""
            return (matched.id, .autoMatchedApp(appName: matchedAppName))
        }
        let fallbackID = profile(id: config.activeManualProfileID, in: config)?.id
            ?? defaultProfile(in: config)?.id
        guard let fallbackID, fallbackID != currentActiveProfileID else { return nil }
        return (fallbackID, .autoRestoredDefault)
    }

    /// 解析遥控器某键在指定布局与方案下的生效绑定（含全局切方案键与默认方案继承）。
    static func resolveRemoteBinding(
        button: RemoteButton,
        layout: RemoteLayoutPreset = .xiaomiStandard,
        activeProfileID: UUID,
        in config: AppConfig
    ) -> ResolvedBinding {
        if config.switcher.globalSwitchButton(for: layout) == button {
            return ResolvedBinding(
                binding: ButtonGestureBinding(singleClick: .switchProfile),
                isInherited: false
            )
        }
        let active = profile(id: activeProfileID, in: config) ?? defaultProfile(in: config)
        if let explicit = active?.remoteBindings[button] {
            return ResolvedBinding(binding: explicit, isInherited: false)
        }
        if active?.isDefault == false,
           let fallback = defaultProfile(in: config)?.remoteBindings[button] {
            return ResolvedBinding(binding: fallback, isInherited: true)
        }
        return ResolvedBinding(binding: ButtonGestureBinding(), isInherited: false)
    }

    /// 解析手柄某控件在指定方案下的生效绑定（含全局切方案键与默认方案继承）。
    static func resolveGamepadBinding(
        control: GamepadControl,
        activeProfileID: UUID,
        in config: AppConfig
    ) -> ResolvedBinding {
        if config.switcher.globalGamepadSwitchControl == control {
            return ResolvedBinding(
                binding: ButtonGestureBinding(singleClick: .switchProfile),
                isInherited: false
            )
        }
        let active = profile(id: activeProfileID, in: config) ?? defaultProfile(in: config)
        if let explicit = active?.gamepadBindings[control] {
            return ResolvedBinding(binding: explicit, isInherited: false)
        }
        if active?.isDefault == false,
           let fallback = defaultProfile(in: config)?.gamepadBindings[control] {
            return ResolvedBinding(binding: fallback, isInherited: true)
        }
        return ResolvedBinding(binding: ButtonGestureBinding(), isInherited: false)
    }
}
