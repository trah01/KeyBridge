import SwiftUI

struct EditingControlTarget: Identifiable {
    let id = UUID()
    let control: InputControl
    let title: String
    let resolved: ResolvedBinding
}

/// 遥控器与手柄的分组按键映射列表（支持中英双语切换、内嵌细分割线分组行 + 微立体键帽标签）。
struct ProfileMappingGroupsView: View {
    @ObservedObject var coordinator: AppCoordinator
    let selectedProfile: MappingProfile
    @Binding var controllerKind: ControllerKind
    let onSelectControl: (EditingControlTarget) -> Void

    @State private var hoveredRowKey: String?

    private static let remoteNavigationGroup: [RemoteButton] = [.up, .down, .left, .right, .ok, .back]
    private static let remoteSystemGroup: [RemoteButton] = [.home, .menu, .tv, .power, .volumeUp, .volumeDown]

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spacingMD) {
            HStack(alignment: .center, spacing: 10) {
                Text(L10n.tr("正在编辑：\(selectedProfile.name)", "Editing: \(selectedProfile.name)"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.textPrimary)

                if !selectedProfile.isDefault {
                    Text(L10n.tr("未单独修改的按键自动继承默认方案", "Unmodified buttons inherit from Default profile"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)
                }

                Spacer(minLength: 8)

                Picker("", selection: $controllerKind) {
                    ForEach(ControllerKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 184)
            }
            .padding(.horizontal, 2)

            if controllerKind == .remote {
                remoteMappingGroup(
                    title: L10n.tr("方向与核心操作", "Navigation & Primary"),
                    buttons: Self.remoteNavigationGroup
                )
                remoteMappingGroup(
                    title: L10n.tr("主页、系统与音量", "Home, System & Volume"),
                    buttons: Self.remoteSystemGroup
                )
            } else {
                ForEach(GamepadControlGroup.allCases) { group in
                    let controls = GamepadControl.allCases.filter { $0.group == group }
                    gamepadMappingGroup(title: group.displayName, controls: controls)
                }
            }
        }
    }

    private func remoteMappingGroup(title: String, buttons: [RemoteButton]) -> some View {
        InsetGroupCard(title: title) {
            ForEach(Array(buttons.enumerated()), id: \.element.id) { idx, button in
                let resolved = ProfileResolver.resolveRemoteBinding(
                    button: button,
                    activeProfileID: selectedProfile.id,
                    in: coordinator.config
                )
                mappingRow(
                    rowKey: "r_\(button.id)",
                    icon: button.systemImage,
                    title: button.displayName,
                    resolved: resolved,
                    isGlobalSwitch: coordinator.config.switcher.globalRemoteSwitchButton == button,
                    isPressed: coordinator.activeRemoteButtons.contains(button)
                ) {
                    onSelectControl(
                        EditingControlTarget(
                            control: .remote(button),
                            title: L10n.tr("遥控器 · \(button.displayName)", "Remote · \(button.displayName)"),
                            resolved: resolved
                        )
                    )
                }
                if idx < buttons.count - 1 {
                    HairlineDivider(leadingInset: 54)
                }
            }
        }
    }

    private func gamepadMappingGroup(title: String, controls: [GamepadControl]) -> some View {
        InsetGroupCard(title: title) {
            ForEach(Array(controls.enumerated()), id: \.element.id) { idx, control in
                let resolved = ProfileResolver.resolveGamepadBinding(
                    control: control,
                    activeProfileID: selectedProfile.id,
                    in: coordinator.config
                )
                let name = control.displayName(style: coordinator.preferredGamepadStyle)
                mappingRow(
                    rowKey: "g_\(control.id)",
                    icon: control.isAnalogDirection ? "circle.grid.cross" : "gamecontroller",
                    title: name,
                    resolved: resolved,
                    isGlobalSwitch: coordinator.config.switcher.globalGamepadSwitchControl == control,
                    isPressed: coordinator.activeGamepadControls.contains(control)
                ) {
                    onSelectControl(
                        EditingControlTarget(
                            control: .gamepad(control),
                            title: L10n.tr("手柄 · \(name)", "Gamepad · \(name)"),
                            resolved: resolved
                        )
                    )
                }
                if idx < controls.count - 1 {
                    HairlineDivider(leadingInset: 54)
                }
            }
        }
    }

    private func mappingRow(
        rowKey: String,
        icon: String,
        title: String,
        resolved: ResolvedBinding,
        isGlobalSwitch: Bool,
        isPressed: Bool,
        onEdit: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredRowKey == rowKey && !isGlobalSwitch
        return Button {
            if !isGlobalSwitch { onEdit() }
        } label: {
            HStack(spacing: 12) {
                IconBadgeTile(systemImage: icon, highlighted: isPressed, size: 28)

                Text(title)
                    .font(DesignTokens.fontBodyMedium)
                    .foregroundStyle(DesignTokens.textPrimary)
                    .frame(width: 148, alignment: .leading)

                if isGlobalSwitch {
                    KeyCapBadge(text: L10n.tr("全局方案切换键", "Global Switch Key"), emphasized: true)
                } else {
                    HStack(spacing: 6) {
                        KeyCapBadge(
                            text: resolved.binding.singleClick.summary(profiles: coordinator.config.profiles),
                            emphasized: resolved.binding.singleClick == .switchProfile || resolved.binding.singleClick == .triggerVoice,
                            muted: !resolved.binding.singleClick.isConfigured
                        )
                        if resolved.binding.doubleClick.isConfigured {
                            let dblPrefix = L10n.tr("双击", "2×")
                            KeyCapBadge(text: "\(dblPrefix) · \(resolved.binding.doubleClick.summary(profiles: coordinator.config.profiles))")
                        }
                        if resolved.binding.longPress.isConfigured {
                            let holdPrefix = L10n.tr("长按", "Hold")
                            KeyCapBadge(text: "\(holdPrefix) · \(resolved.binding.longPress.summary(profiles: coordinator.config.profiles))")
                        }
                    }
                }

                Spacer(minLength: 8)

                if resolved.isInherited && !isGlobalSwitch {
                    Text(L10n.tr("继承默认", "Inherited"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)
                }

                if !isGlobalSwitch {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isHovered ? DesignTokens.textSecondary : DesignTokens.textTertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9.5)
            .background(
                isPressed
                    ? DesignTokens.accentSurface
                    : (isHovered ? DesignTokens.hoverSurface : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isGlobalSwitch)
        .onHover { hovering in
            hoveredRowKey = hovering ? rowKey : (hoveredRowKey == rowKey ? nil : hoveredRowKey)
        }
    }
}
