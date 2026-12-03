import SwiftUI

/// 特殊系统功能动作选择器（虚拟鼠标模式开关、方案切换、直达指定方案、语音输入、启动应用与禁用手势）。
struct SpecialActionEditorView: View {
    @Binding var action: MappedAction
    let profiles: [MappingProfile]
    let onPickApp: () -> Void

    var body: some View {
        SectionCard(title: L10n.tr("功能动作", "Special Actions")) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                actionTile(
                    title: L10n.tr("切换虚拟鼠标模式", "Toggle Virtual Mouse Mode"),
                    subtitle: L10n.tr("方向键移光标 · 确定左键 · 返回右键", "D-Pad cursor · OK click · Back right-click"),
                    icon: "cursorarrow.motionlines",
                    selected: action == .toggleMouseMode
                ) {
                    action = .toggleMouseMode
                }

                actionTile(
                    title: L10n.tr("切换按键方案（弹出 HUD）", "Cycle Profile (HUD)"),
                    subtitle: nil,
                    icon: "square.stack.3d.up",
                    selected: action == .switchProfile
                ) {
                    action = .switchProfile
                }

                actionTile(
                    title: L10n.tr("触发语音输入", "Trigger Voice Input"),
                    subtitle: nil,
                    icon: "mic",
                    selected: action == .triggerVoice
                ) {
                    action = .triggerVoice
                }

                actionTile(
                    title: openAppTitle,
                    subtitle: nil,
                    icon: "app.badge",
                    selected: isOpenAppSelected
                ) {
                    onPickApp()
                }

                actionTile(
                    title: L10n.tr("禁用此手势", "Disable Gesture"),
                    subtitle: nil,
                    icon: "nosign",
                    selected: action == .none
                ) {
                    action = .none
                }
            }

            if profiles.count > 1 {
                Divider().padding(.vertical, 2)
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.tr("直达指定方案", "Jump to Profile"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textSecondary)
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(profiles) { profile in
                            let selected = action == .activateProfile(profile.id)
                            Button {
                                action = .activateProfile(profile.id)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: profile.iconName)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                                    Text(profile.name)
                                        .font(DesignTokens.fontBodyMedium)
                                        .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(selected ? DesignTokens.accentSurface : DesignTokens.subtleSurface)
                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                                        .strokeBorder(selected ? DesignTokens.accent : DesignTokens.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var isOpenAppSelected: Bool {
        if case .openApp = action { return true }
        return false
    }

    private var openAppTitle: String {
        if case .openApp(let app) = action {
            return L10n.tr("打开 \(app.displayName)", "Open \(app.displayName)")
        }
        return L10n.tr("打开指定应用…", "Launch App…")
    }

    private func actionTile(
        title: String,
        subtitle: String?,
        icon: String,
        selected: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(DesignTokens.fontBodyMedium)
                        .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(DesignTokens.textTertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selected ? DesignTokens.accentSurface : DesignTokens.subtleSurface)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                    .strokeBorder(selected ? DesignTokens.accent : DesignTokens.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
