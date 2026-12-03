import SwiftUI

struct EditingControlTarget: Identifiable {
    let id = UUID()
    let control: InputControl
    let title: String
    let resolved: ResolvedBinding
}

/// 遥控器与手柄的分组按键映射列表（根据已连接/所选设备布局动态渲染按键分组）。
struct ProfileMappingGroupsView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var keyListen: KeyListenController
    let selectedProfile: MappingProfile
    @Binding var selectedSurface: ActiveDeviceSurface
    let onSelectControl: (EditingControlTarget) -> Void

    @State private var hoveredRowKey: String?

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
            }
            .padding(.horizontal, 2)

            DeviceLayoutSelectorBar(
                coordinator: coordinator,
                selectedSurface: $selectedSurface
            )

            switch selectedSurface {
            case .remote(let layout):
                ForEach(layout.groups(appleTouchpadMode: coordinator.config.remote.appleTouchpadMode)) { group in
                    remoteMappingGroup(
                        title: group.title,
                        buttons: group.buttons,
                        layout: layout
                    )
                }
            case .gamepad:
                ForEach(GamepadControlGroup.allCases) { group in
                    let controls = GamepadControl.allCases.filter { $0.group == group }
                    gamepadMappingGroup(title: group.displayName, controls: controls)
                }
            }
        }
    }

    private func remoteMappingGroup(
        title: String,
        buttons: [RemoteButton],
        layout: RemoteLayoutPreset
    ) -> some View {
        InsetGroupCard(title: title) {
            ForEach(Array(buttons.enumerated()), id: \.element.id) { idx, button in
                let input = InputControl.remote(button)
                let resolved = ProfileResolver.resolveRemoteBinding(
                    button: button,
                    layout: layout,
                    activeProfileID: selectedProfile.id,
                    in: coordinator.config
                )
                let buttonTitle = button.displayName(in: layout)
                mappingRow(
                    rowKey: input.rowID,
                    icon: button.systemImage,
                    title: buttonTitle,
                    resolved: resolved,
                    isGlobalSwitch: coordinator.config.switcher.globalSwitchButton(for: layout) == button,
                    isPressed: coordinator.activeRemoteButtons.contains(button),
                    highlight: keyListen.highlightIntensity(for: input)
                ) {
                    onSelectControl(
                        EditingControlTarget(
                            control: input,
                            title: L10n.tr("遥控器 · \(buttonTitle)", "Remote · \(buttonTitle)"),
                            resolved: resolved
                        )
                    )
                }
                .id(input.rowID)
                if idx < buttons.count - 1 {
                    HairlineDivider(leadingInset: 54)
                }
            }
        }
    }

    private func gamepadMappingGroup(title: String, controls: [GamepadControl]) -> some View {
        InsetGroupCard(title: title) {
            ForEach(Array(controls.enumerated()), id: \.element.id) { idx, control in
                let input = InputControl.gamepad(control)
                let resolved = ProfileResolver.resolveGamepadBinding(
                    control: control,
                    activeProfileID: selectedProfile.id,
                    in: coordinator.config
                )
                let name = control.displayName(style: coordinator.preferredGamepadStyle)
                mappingRow(
                    rowKey: input.rowID,
                    icon: control.isAnalogDirection ? "circle.grid.cross" : "gamecontroller",
                    title: name,
                    resolved: resolved,
                    isGlobalSwitch: coordinator.config.switcher.globalGamepadSwitchControl == control,
                    isPressed: coordinator.activeGamepadControls.contains(control),
                    highlight: keyListen.highlightIntensity(for: input)
                ) {
                    onSelectControl(
                        EditingControlTarget(
                            control: input,
                            title: L10n.tr("手柄 · \(name)", "Gamepad · \(name)"),
                            resolved: resolved
                        )
                    )
                }
                .id(input.rowID)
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
        highlight: KeyHighlightIntensity,
        onEdit: @escaping () -> Void
    ) -> some View {
        let isHovered = hoveredRowKey == rowKey && !isGlobalSwitch
        let isHighlighted = highlight != .none
        let isFlashPeak = highlight == .flashOn
        let dimmedOpacity: Double = (isGlobalSwitch && !isHighlighted) ? 0.55 : 1.0

        return Button {
            if !isGlobalSwitch { onEdit() }
        } label: {
            HStack(spacing: 12) {
                IconBadgeTile(
                    systemImage: icon,
                    highlighted: isFlashPeak || highlight == .settled || isPressed,
                    size: 28
                )
                .opacity(dimmedOpacity)

                Text(title)
                    .font(.system(size: 13, weight: (isFlashPeak || highlight == .settled) ? .semibold : .medium))
                    .foregroundStyle(isFlashPeak ? DesignTokens.accent : DesignTokens.textPrimary)
                    .frame(width: 148, alignment: .leading)
                    .opacity(dimmedOpacity)

                if isGlobalSwitch {
                    KeyCapBadge(text: L10n.tr("全局方案切换键", "Global Switch Key"), emphasized: true)
                        .opacity(dimmedOpacity)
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

                if isHighlighted {
                    HStack(spacing: 5) {
                        StatusDot(state: .active)
                        Text(L10n.tr("当前按键", "Matched"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DesignTokens.accent)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(isFlashPeak ? DesignTokens.cardBackground : DesignTokens.accentSurface)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(DesignTokens.accentBorder, lineWidth: 1))
                }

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
            .background(rowBackground(highlight: highlight, isPressed: isPressed, isHovered: isHovered))
            .overlay(alignment: .leading) {
                if isHighlighted {
                    Rectangle()
                        .fill(DesignTokens.accent.opacity(isFlashPeak ? 1.0 : (highlight == .settled ? 0.75 : 0.35)))
                        .frame(width: 3.5)
                }
            }
            .overlay {
                if isHighlighted {
                    Rectangle()
                        .strokeBorder(
                            isFlashPeak ? DesignTokens.accent : DesignTokens.accentBorder.opacity(highlight == .settled ? 1.0 : 0.4),
                            lineWidth: isFlashPeak ? 1.5 : 1
                        )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isGlobalSwitch)
        .animation(.easeInOut(duration: 0.10), value: highlight)
        .onHover { hovering in
            guard !isGlobalSwitch else { return }
            hoveredRowKey = hovering ? rowKey : (hoveredRowKey == rowKey ? nil : hoveredRowKey)
        }
    }

    private func rowBackground(highlight: KeyHighlightIntensity, isPressed: Bool, isHovered: Bool) -> Color {
        switch highlight {
        case .flashOn: return DesignTokens.accentFlashSurface
        case .flashOff: return DesignTokens.accentSurface.opacity(0.45)
        case .settled: return DesignTokens.accentSurface
        case .none:
            if isPressed { return DesignTokens.accentSurface }
            if isHovered { return DesignTokens.hoverSurface }
            return .clear
        }
    }
}
