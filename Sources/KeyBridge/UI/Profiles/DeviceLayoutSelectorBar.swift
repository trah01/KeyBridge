import SwiftUI

/// 首页按键方案区的设备表面切换栏与遥控器自动识别/手动布局选择栏。
struct DeviceLayoutSelectorBar: View {
    @ObservedObject var coordinator: AppCoordinator
    @Binding var selectedSurface: ActiveDeviceSurface

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spacingSM) {
            if coordinator.availableDeviceSurfaces.count > 1 {
                surfaceSwitcherBar
            }
            if case .remote(let activeLayout) = selectedSurface {
                remoteLayoutCard(activeLayout: activeLayout)
            }
        }
    }

    private var surfaceSwitcherBar: some View {
        HStack(spacing: 4) {
            ForEach(coordinator.availableDeviceSurfaces) { surface in
                let isSelected = surface == selectedSurface
                Button {
                    selectedSurface = surface
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: surface.systemImage)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(surface.title(gamepadStyle: coordinator.preferredGamepadStyle))
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? DesignTokens.textPrimary : DesignTokens.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isSelected ? DesignTokens.cardBackground : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isSelected ? DesignTokens.border : Color.clear, lineWidth: 1)
                    )
                    .shadow(color: isSelected ? DesignTokens.cardShadow : .clear, radius: 2, x: 0, y: 1)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(DesignTokens.subtleSurface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(DesignTokens.border.opacity(0.85), lineWidth: 1)
        )
    }

    private func remoteLayoutCard(activeLayout: RemoteLayoutPreset) -> some View {
        let resolution = coordinator.remoteLayoutResolution
        let shouldShowLayoutPicker = coordinator.config.remote.selectionMode == .manual ||
            isUnidentifiedOrSearching(resolution.status)

        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconBadgeTile(
                    systemImage: activeLayout.systemImage,
                    highlighted: coordinator.hasAnyConnectedRemote,
                    size: 30
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        StatusDot(state: statusDotState(for: resolution.status))
                        Text(statusTitle(for: resolution.status))
                            .font(DesignTokens.fontBodyMedium)
                            .foregroundStyle(DesignTokens.textPrimary)
                            .lineLimit(1)
                    }
                    Text(activeLayout.displayName + " · " + activeLayout.layoutSummary)
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Picker("", selection: Binding<RemoteLayoutSelectionMode>(
                    get: { coordinator.config.remote.selectionMode },
                    set: { mode in
                        coordinator.mutateConfig { $0.remote.selectionMode = mode }
                    }
                )) {
                    ForEach(RemoteLayoutSelectionMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 176)

                if shouldShowLayoutPicker {
                    Picker("", selection: Binding<RemoteLayoutPreset>(
                        get: { coordinator.config.remote.manualLayout },
                        set: { preset in
                            coordinator.mutateConfig { $0.remote.manualLayout = preset }
                        }
                    )) {
                        ForEach(RemoteLayoutPreset.allCases) { preset in
                            Text(preset.shortName).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 172)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            if activeLayout.brand == .apple {
                HairlineDivider(leadingInset: 12)
                HStack(spacing: 10) {
                    Image(systemName: "hand.draw")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DesignTokens.textSecondary)
                    Text(L10n.tr("Apple 触控面滑动手势", "Apple Touchpad Gestures"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textSecondary)
                    Spacer(minLength: 8)
                    if coordinator.config.remote.appleTouchpadMode == .smoothScroll ||
                        coordinator.config.remote.appleTouchpadMode == .mouseCursor {
                        Slider(
                            value: Binding(
                                get: { coordinator.config.remote.touchpadScrollSensitivity },
                                set: { val in coordinator.mutateConfig { $0.remote.touchpadScrollSensitivity = val } }
                            ),
                            in: 1...10,
                            step: 1
                        )
                        .frame(width: 96)
                        KeyCapBadge(text: "\(Int(coordinator.config.remote.touchpadScrollSensitivity))")
                    }
                    Picker("", selection: Binding<AppleTouchpadMode>(
                        get: { coordinator.config.remote.appleTouchpadMode },
                        set: { mode in coordinator.mutateConfig { $0.remote.appleTouchpadMode = mode } }
                    )) {
                        ForEach(AppleTouchpadMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 316)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .background(DesignTokens.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                .strokeBorder(DesignTokens.border, lineWidth: 1)
        )
        .shadow(color: DesignTokens.cardShadow, radius: 4, x: 0, y: 1)
    }

    private func isUnidentifiedOrSearching(_ status: RemoteRecognitionStatus) -> Bool {
        switch status {
        case .autoRecognized, .manual: return false
        case .autoUnidentified, .autoSearching: return true
        }
    }

    private func statusDotState(for status: RemoteRecognitionStatus) -> StatusDot.State {
        switch status {
        case .autoRecognized, .manual: return .active
        case .autoUnidentified: return .warning
        case .autoSearching: return .idle
        }
    }

    private func statusTitle(for status: RemoteRecognitionStatus) -> String {
        switch status {
        case .autoRecognized(let remotes):
            let names = remotes.map(\.name).joined(separator: L10n.tr("、", ", "))
            return L10n.tr("自动识别中 · 已匹配 \(names)", "Auto Detect · Matched \(names)")
        case .autoUnidentified(let names, _):
            let list = names.joined(separator: L10n.tr("、", ", "))
            return L10n.tr(
                "未能识别具体布局（\(list)）· 请选择布局方案",
                "Unrecognized layout (\(list)) · Choose a layout"
            )
        case .autoSearching:
            return L10n.tr(
                "自动识别中 · 暂未连接遥控器，按下方所选布局展示",
                "Auto Detect · No remote connected, using fallback layout"
            )
        case .manual(let preset):
            return L10n.tr("手动指定布局 · \(preset.shortName)", "Manual Layout · \(preset.shortName)")
        }
    }
}

/// 方案切换与自动识别设置卡（遥控器全局切方案键按当前布局独立记忆，手柄行仅在连接手柄时出现）。
struct ProfileSwitcherSettingsCard: View {
    @ObservedObject var coordinator: AppCoordinator
    let activeRemoteLayout: RemoteLayoutPreset
    @AppStorage("profiles.switcherSettingsExpanded") private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    Text(L10n.tr("方案切换与自动识别", "Profile Switching & App Detection"))
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .accessibilityHidden(true)
                }
                .font(DesignTokens.fontSectionTitle)
                .foregroundStyle(DesignTokens.textSecondary)
                .padding(.horizontal, 2)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(expanded ? L10n.tr("已展开", "Expanded") : L10n.tr("已收起", "Collapsed")))

            if expanded {
                settingsContent
            }
        }
    }

    private var settingsContent: some View {
        InsetGroupCard {
            SettingRow(
                icon: "macwindow.on.rectangle",
                title: L10n.tr("前台应用自动切换方案", "Auto-Switch by Frontmost App"),
                subtitle: L10n.tr(
                    "切换到已绑定的软件时自动激活对应方案，切出后恢复默认",
                    "Automatically activates bound app profile and restores default when leaving"
                )
            ) {
                Toggle("", isOn: Binding(
                    get: { coordinator.config.switcher.autoSwitchByFrontmostApp },
                    set: { value in coordinator.mutateConfig { $0.switcher.autoSwitchByFrontmostApp = value } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            HairlineDivider()

            SettingRow(
                icon: "rectangle.stack",
                title: L10n.tr("切换方案时显示悬浮可视窗口", "Show Floating Switcher HUD"),
                subtitle: L10n.tr(
                    "屏幕中央弹出输入法风格的方案列表，连按继续循环切换",
                    "Displays an input-source style centered HUD when cycling profiles"
                )
            ) {
                Toggle("", isOn: Binding(
                    get: { coordinator.config.switcher.showHUDOnManualSwitch },
                    set: { value in coordinator.mutateConfig { $0.switcher.showHUDOnManualSwitch = value } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            HairlineDivider()

            SettingRow(
                icon: activeRemoteLayout.systemImage,
                title: L10n.tr(
                    "全局切方案键（\(activeRemoteLayout.shortName)）",
                    "Global Switch Key (\(activeRemoteLayout.shortName))"
                ),
                subtitle: L10n.tr(
                    "每个遥控器布局独立记忆各自的切方案按键，切回其它遥控器互不干扰",
                    "Saved independently per remote layout without overwriting other remotes"
                )
            ) {
                Picker("", selection: Binding<RemoteButton?>(
                    get: { coordinator.config.switcher.globalSwitchButton(for: activeRemoteLayout) },
                    set: { value in
                        coordinator.mutateConfig {
                            $0.switcher.setGlobalSwitchButton(value, for: activeRemoteLayout)
                        }
                    }
                )) {
                    Text(L10n.tr("按方案各自配置", "Per-Profile")).tag(RemoteButton?.none)
                    ForEach(activeRemoteLayout.physicalButtons) { btn in
                        Text(btn.displayName(in: activeRemoteLayout)).tag(Optional(btn))
                    }
                }
                .labelsHidden()
                .frame(width: 172)
            }

            if coordinator.shouldShowGamepadInUI {
                HairlineDivider()

                SettingRow(
                    icon: "gamecontroller",
                    title: L10n.tr("手柄全局切方案键", "Global Gamepad Switch Button"),
                    subtitle: L10n.tr("在已连接手柄上固定用于循环切换方案", "Reserved on connected controllers to cycle profiles")
                ) {
                    Picker("", selection: Binding<GamepadControl?>(
                        get: { coordinator.config.switcher.globalGamepadSwitchControl },
                        set: { value in coordinator.mutateConfig { $0.switcher.globalGamepadSwitchControl = value } }
                    )) {
                        Text(L10n.tr("按方案各自配置", "Per-Profile")).tag(GamepadControl?.none)
                        ForEach(GamepadControl.allCases.filter { !$0.isAnalogDirection }) { ctl in
                            Text(ctl.displayName(style: coordinator.preferredGamepadStyle)).tag(Optional(ctl))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 172)
                }
            }
        }
    }
}
