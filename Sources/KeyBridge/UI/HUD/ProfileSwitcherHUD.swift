import AppKit
import SwiftUI

struct ProfileHUDPresentation: Equatable {
    let profiles: [MappingProfile]
    let selectedProfileID: UUID
    let source: ProfileSwitchSource
    let isCompactToast: Bool
}

/// 仿 macOS 原生输入法切换弹窗的纵向方案切换 HUD（零横向滚动、纯色高对比卡片、支持亮/暗模式与双语）。
struct ProfileSwitcherHUDView: View {
    let presentation: ProfileHUDPresentation
    let onSelectProfile: (UUID) -> Void

    var body: some View {
        Group {
            if presentation.isCompactToast {
                compactToastView
            } else {
                switcherListView
            }
        }
        .padding(10)
    }

    private var switcherListView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.accent)
                Text(headerText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.textSecondary)
                Spacer(minLength: 12)
                Text("\(selectedIndex + 1)/\(max(1, presentation.profiles.count))")
                    .font(DesignTokens.fontMono)
                    .foregroundStyle(DesignTokens.textTertiary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(DesignTokens.subtleSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .padding(.horizontal, 4)

            Group {
                if presentation.profiles.count > 7 {
                    ScrollView(.vertical, showsIndicators: true) {
                        profileRowsStack
                    }
                    .frame(maxHeight: 340)
                } else {
                    profileRowsStack
                }
            }
        }
        .padding(12)
        .frame(width: 308)
        .background(DesignTokens.windowBackground)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusLG, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.radiusLG, style: .continuous)
                .strokeBorder(DesignTokens.borderStrong, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 6)
    }

    private var profileRowsStack: some View {
        VStack(spacing: 5) {
            ForEach(Array(presentation.profiles.enumerated()), id: \.element.id) { index, profile in
                let isSelected = profile.id == presentation.selectedProfileID
                Button {
                    onSelectProfile(profile.id)
                } label: {
                    HStack(spacing: 10) {
                        IconBadgeTile(
                            systemImage: profile.iconName,
                            highlighted: isSelected,
                            size: 30
                        )

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(profile.name)
                                .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(DesignTokens.textPrimary)
                                .lineLimit(1)

                            HStack(spacing: 4) {
                                if let firstApp = profile.boundApps.first {
                                    appIcon(for: firstApp)
                                        .resizable()
                                        .frame(width: 12, height: 12)
                                    Text(boundAppsSummary(for: profile))
                                        .font(.system(size: 11))
                                        .foregroundStyle(DesignTokens.textTertiary)
                                        .lineLimit(1)
                                } else {
                                    Text(
                                        profile.isDefault
                                            ? L10n.tr("默认基准方案", "Default Profile")
                                            : L10n.tr("手动切换", "Manual")
                                    )
                                    .font(.system(size: 11))
                                    .foregroundStyle(DesignTokens.textTertiary)
                                    .lineLimit(1)
                                }
                            }
                        }

                        Spacer(minLength: 8)

                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(DesignTokens.accent)
                        } else if index < 9 {
                            Text("\(index + 1)")
                                .font(DesignTokens.fontMono)
                                .foregroundStyle(DesignTokens.textTertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(isSelected ? DesignTokens.accentSurface : DesignTokens.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                            .strokeBorder(
                                isSelected ? DesignTokens.accent : DesignTokens.border,
                                lineWidth: isSelected ? 1.5 : 1
                            )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var compactToastView: some View {
        let active = presentation.profiles.first(where: { $0.id == presentation.selectedProfileID })
        return HStack(spacing: 10) {
            IconBadgeTile(
                systemImage: active?.iconName ?? "square.stack.3d.up",
                highlighted: true,
                size: 24
            )
            Text(active?.name ?? L10n.tr("按键方案", "Profile"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DesignTokens.textPrimary)
            Rectangle()
                .fill(DesignTokens.border)
                .frame(width: 1, height: 14)
            Text(headerText)
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(DesignTokens.windowBackground)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                .strokeBorder(DesignTokens.borderStrong, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 14, x: 0, y: 4)
    }

    private var selectedIndex: Int {
        presentation.profiles.firstIndex(where: { $0.id == presentation.selectedProfileID }) ?? 0
    }

    private var headerText: String {
        switch presentation.source {
        case .manual:
            return L10n.tr("切换按键方案", "Switch Profile")
        case .autoMatchedApp(let appName):
            return L10n.tr("自动匹配 · \(appName)", "Auto · \(appName)")
        case .autoRestoredDefault:
            return L10n.tr("已恢复默认方案", "Restored Default")
        }
    }

    private func boundAppsSummary(for profile: MappingProfile) -> String {
        let sep = L10n.tr("、", ", ")
        let names = profile.boundApps.prefix(2).map(\.displayName).joined(separator: sep)
        if profile.boundApps.count > 2 {
            return L10n.tr("\(names) 等 \(profile.boundApps.count) 个应用", "\(names) +\(profile.boundApps.count - 2)")
        }
        return names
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
}
