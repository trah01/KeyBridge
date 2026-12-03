import AppKit
import SwiftUI

struct ProfilesWorkspaceView: View {
    @ObservedObject var coordinator: AppCoordinator

    @AppStorage("profiles.switcherSettingsExpanded") private var switcherSettingsExpanded = true
    @State private var editingProfileID: UUID
    @State private var controllerKind: ControllerKind = .remote
    @State private var showCreateSheet = false
    @State private var showEditSheet = false
    @State private var editingControl: EditingControlTarget?
    @State private var hoveredProfileID: UUID?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        _editingProfileID = State(initialValue: coordinator.activeProfileID)
    }

    private var selectedProfile: MappingProfile {
        ProfileResolver.profile(id: editingProfileID, in: coordinator.config)
            ?? coordinator.activeProfile
    }

    var body: some View {
        VStack(spacing: 0) {
            CompactToolbarHeader(title: L10n.tr("按键方案", "Profiles")) {
                HStack(spacing: 8) {
                    Button {
                        coordinator.cycleNextProfile()
                    } label: {
                        Label(L10n.tr("测试切换 HUD", "Preview HUD"), systemImage: "rectangle.stack")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button {
                        showCreateSheet = true
                    } label: {
                        Label(L10n.tr("新建方案", "New Profile"), systemImage: "plus")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .primary))
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spacingLG) {
                    profileGridSection
                    switcherControlCard
                    ProfileMappingGroupsView(
                        coordinator: coordinator,
                        selectedProfile: selectedProfile,
                        controllerKind: $controllerKind
                    ) { target in
                        editingControl = target
                    }
                }
                .padding(DesignTokens.spacingLG)
            }
        }
        .background(DesignTokens.windowBackground)
        .onChange(of: coordinator.activeProfileID) { _, newID in
            if !coordinator.config.profiles.contains(where: { $0.id == editingProfileID }) {
                editingProfileID = newID
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            ProfileEditorSheet(existingProfile: nil) { name, icon, apps in
                let created = coordinator.addProfile(name: name, iconName: icon, boundApps: apps)
                editingProfileID = created.id
            }
            .preferredColorScheme(coordinator.config.appearanceMode.colorScheme)
        }
        .sheet(isPresented: $showEditSheet) {
            ProfileEditorSheet(existingProfile: selectedProfile) { name, icon, apps in
                var copy = selectedProfile
                copy.name = name
                copy.iconName = icon
                copy.boundApps = apps
                coordinator.updateProfile(copy)
            }
            .preferredColorScheme(coordinator.config.appearanceMode.colorScheme)
        }
        .sheet(item: $editingControl) { target in
            ActionPickerSheet(
                controlTitle: target.title,
                isDefaultProfile: selectedProfile.isDefault,
                isInherited: target.resolved.isInherited,
                profiles: coordinator.config.profiles,
                initialBinding: target.resolved.binding,
                onSave: { binding in
                    saveBinding(binding, for: target.control)
                },
                onRestoreInheritance: selectedProfile.isDefault ? nil : {
                    removeOverride(for: target.control)
                }
            )
            .preferredColorScheme(coordinator.config.appearanceMode.colorScheme)
        }
    }

    // MARK: - 自适应多行方案网格（无横向滚动）

    private var profileGridSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(L10n.tr("方案列表（点击查看与配置映射）", "Profiles (click to view & edit mappings)"))
                    .font(DesignTokens.fontSectionTitle)
                    .foregroundStyle(DesignTokens.textSecondary)

                Spacer(minLength: 8)

                if selectedProfile.id != coordinator.activeProfileID {
                    Button {
                        coordinator.selectProfileManually(selectedProfile.id, showHUD: true)
                    } label: {
                        Label(L10n.tr("设为当前生效", "Activate"), systemImage: "checkmark.circle")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                }

                Button {
                    showEditSheet = true
                } label: {
                    Label(L10n.tr("编辑与绑定应用", "Edit & Bind Apps"), systemImage: "slider.horizontal.3")
                }
                .buttonStyle(CleanButtonStyle(variant: .secondary))

                if !selectedProfile.isDefault {
                    Button {
                        let deletingID = selectedProfile.id
                        coordinator.deleteProfile(id: deletingID)
                        editingProfileID = coordinator.activeProfileID
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .destructive))
                    .help(L10n.tr("删除当前选中的方案", "Delete selected profile"))
                }
            }
            .padding(.horizontal, 2)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 196), spacing: 10)],
                spacing: 10
            ) {
                ForEach(coordinator.config.profiles) { profile in
                    profileCardTile(profile)
                }
            }
        }
    }

    private func profileCardTile(_ profile: MappingProfile) -> some View {
        let isViewing = profile.id == selectedProfile.id
        let isActive = profile.id == coordinator.activeProfileID
        let isHovered = hoveredProfileID == profile.id

        return Button {
            editingProfileID = profile.id
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    IconBadgeTile(
                        systemImage: profile.iconName,
                        highlighted: isViewing,
                        size: 30
                    )
                    Spacer(minLength: 4)
                    if isActive {
                        HStack(spacing: 5) {
                            StatusDot(state: .active)
                            Text(L10n.tr("生效中", "Active"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DesignTokens.accent)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(DesignTokens.accentSurface)
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(DesignTokens.accentBorder, lineWidth: 1))
                    } else if profile.isDefault {
                        Text(L10n.tr("默认", "Default"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(DesignTokens.textTertiary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(DesignTokens.subtleSurface)
                            .clipShape(Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(DesignTokens.textPrimary)
                        .lineLimit(1)

                    if profile.boundApps.isEmpty {
                        Text(
                            profile.isDefault
                                ? L10n.tr("全局基础按键映射", "Global base mappings")
                                : L10n.tr("按切换键或菜单手动启用", "Manual or hotkey switch")
                        )
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)
                        .lineLimit(1)
                    } else {
                        HStack(spacing: 5) {
                            ForEach(profile.boundApps.prefix(3)) { app in
                                appIcon(for: app)
                                    .resizable()
                                    .frame(width: 14, height: 14)
                            }
                            Text(profile.boundApps.map(\.displayName).joined(separator: L10n.tr("、", ", ")))
                                .font(DesignTokens.fontCaption)
                                .foregroundStyle(DesignTokens.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isViewing
                    ? DesignTokens.accentSurface
                    : (isHovered ? DesignTokens.hoverSurface : DesignTokens.cardBackground)
            )
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                    .strokeBorder(
                        isViewing ? DesignTokens.accent : (isHovered ? DesignTokens.borderStrong : DesignTokens.border),
                        lineWidth: isViewing ? 1.5 : 1
                    )
            )
            .shadow(color: DesignTokens.cardShadow, radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredProfileID = hovering ? profile.id : (hoveredProfileID == profile.id ? nil : hoveredProfileID)
        }
    }

    // MARK: - 方案切换与自动识别

    private var switcherControlCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                switcherSettingsExpanded.toggle()
            } label: {
                HStack {
                    Text(L10n.tr("方案切换与自动识别", "Profile Switching & App Detection"))
                    Spacer()
                    Image(systemName: switcherSettingsExpanded ? "chevron.down" : "chevron.right")
                        .accessibilityHidden(true)
                }
                .font(DesignTokens.fontSectionTitle)
                .foregroundStyle(DesignTokens.textSecondary)
                .padding(.horizontal, 2)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(switcherSettingsExpanded
                ? L10n.tr("已展开", "Expanded")
                : L10n.tr("已收起", "Collapsed")))

            if switcherSettingsExpanded {
                switcherSettings
            }
        }
    }

    private var switcherSettings: some View {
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
                icon: "av.remote",
                title: L10n.tr("遥控器全局切方案键", "Global Remote Switch Button"),
                subtitle: L10n.tr("跨所有方案固定保留此按钮用于循环切换方案", "Reserved across all profiles to cycle profiles")
            ) {
                Picker("", selection: Binding<RemoteButton?>(
                    get: { coordinator.config.switcher.globalRemoteSwitchButton },
                    set: { value in coordinator.mutateConfig { $0.switcher.globalRemoteSwitchButton = value } }
                )) {
                    Text(L10n.tr("按方案各自配置", "Per-Profile")).tag(RemoteButton?.none)
                    ForEach(RemoteButton.allCases) { btn in
                        Text(btn.displayName).tag(Optional(btn))
                    }
                }
                .labelsHidden()
                .frame(width: 156)
            }

            HairlineDivider()

            SettingRow(
                icon: "gamecontroller",
                title: L10n.tr("手柄全局切方案键", "Global Gamepad Switch Button"),
                subtitle: L10n.tr("在 Xbox / PS5 手柄上固定用于循环切换方案", "Reserved on Xbox / PS5 controllers to cycle profiles")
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
                .frame(width: 156)
            }
        }
    }

    private func appIcon(for app: AppBinding) -> Image {
        if let path = app.applicationPath {
            return Image(nsImage: NSWorkspace.shared.icon(forFile: path))
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier) {
            return Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
        }
        return Image(systemName: "app")
    }

    private func saveBinding(_ binding: ButtonGestureBinding, for control: InputControl) {
        var profile = selectedProfile
        switch control {
        case .remote(let btn): profile.remoteBindings[btn] = binding
        case .gamepad(let pad): profile.gamepadBindings[pad] = binding
        }
        coordinator.updateProfile(profile)
    }

    private func removeOverride(for control: InputControl) {
        var profile = selectedProfile
        switch control {
        case .remote(let btn): profile.remoteBindings.removeValue(forKey: btn)
        case .gamepad(let pad): profile.gamepadBindings.removeValue(forKey: pad)
        }
        coordinator.updateProfile(profile)
    }
}
