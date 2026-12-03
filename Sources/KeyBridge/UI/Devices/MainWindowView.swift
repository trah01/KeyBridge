import SwiftUI

enum WorkspaceTab: String, CaseIterable, Identifiable {
    case profiles
    case voice
    case devices
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .profiles: return L10n.tr("按键方案", "Profiles")
        case .voice: return L10n.tr("语音输入", "Voice Input")
        case .devices: return L10n.tr("设备连接", "Devices")
        case .settings: return L10n.tr("通用设置", "Settings")
        }
    }

    var systemImage: String {
        switch self {
        case .profiles: return "square.stack.3d.up"
        case .voice: return "waveform"
        case .devices: return "av.remote"
        case .settings: return "gearshape"
        }
    }
}

/// 侧边栏顶部的方案 D 微型品牌标志。
private struct BrandMatrixGlyph: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.11))
            VStack(spacing: 2.5) {
                HStack(spacing: 2.5) {
                    RoundedRectangle(cornerRadius: 1.8)
                        .fill(Color.white.opacity(0.85))
                        .frame(width: 6.5, height: 6.5)
                    RoundedRectangle(cornerRadius: 1.8)
                        .fill(DesignTokens.accent)
                        .frame(width: 6.5, height: 6.5)
                }
                HStack(spacing: 2.5) {
                    RoundedRectangle(cornerRadius: 1.8)
                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 1.3)
                        .frame(width: 6.5, height: 6.5)
                    RoundedRectangle(cornerRadius: 1.8)
                        .fill(Color.white)
                        .frame(width: 6.5, height: 6.5)
                }
            }
        }
        .frame(width: 22, height: 22)
    }
}

struct MainWindowView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var selectedTab: WorkspaceTab = .profiles
    @State private var hoveredTab: WorkspaceTab?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(DesignTokens.border)
                .frame(width: 1)
            detailView
                .ignoresSafeArea(.container, edges: .top)
        }
        .frame(minWidth: 880, minHeight: 600)
        .background(DesignTokens.windowBackground)
        .preferredColorScheme(coordinator.config.appearanceMode.colorScheme)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer().frame(height: 38)

            HStack(spacing: 8) {
                BrandMatrixGlyph()
                Text("KeyBridge")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(WorkspaceTab.allCases) { tab in
                    let selected = selectedTab == tab
                    let hovered = hoveredTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.systemImage)
                                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                                .frame(width: 20)
                            Text(tab.title)
                                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? DesignTokens.textPrimary : DesignTokens.textSecondary)
                            Spacer()
                            if tab == .settings && coordinator.updater.hasAvailableUpdate {
                                StatusDot(state: .active)
                            } else if let badge = tabBadge(for: tab) {
                                Text(badge)
                                    .font(DesignTokens.fontMono)
                                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textTertiary)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            selected
                                ? DesignTokens.cardBackground
                                : (hovered ? DesignTokens.hoverSurface : Color.clear)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(selected ? DesignTokens.border : Color.clear, lineWidth: 1)
                        )
                        .shadow(color: selected ? DesignTokens.cardShadow : .clear, radius: 4, x: 0, y: 1)
                    }
                    .buttonStyle(.plain)
                    .onHover { isHovering in
                        hoveredTab = isHovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
                    }
                }
            }
            .padding(.horizontal, 12)

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                sidebarStatusRow(
                    dot: .active,
                    label: L10n.tr("当前方案", "Profile"),
                    value: coordinator.activeProfile.name
                )
                sidebarStatusRow(
                    dot: coordinator.hasAnyConnectedRemote ? .active : .idle,
                    label: L10n.tr("遥控器", "Remote"),
                    value: coordinator.hasAnyConnectedRemote
                        ? (coordinator.connectedRemotes.first?.brand.displayName ?? L10n.tr("已连接", "Online"))
                        : L10n.tr("未连接", "Offline")
                )
                if coordinator.isMouseModeActive {
                    sidebarStatusRow(
                        dot: .active,
                        label: L10n.tr("鼠标模式", "Mouse Mode"),
                        value: L10n.tr("已开启", "Active")
                    )
                }
                if coordinator.shouldShowGamepadInUI {
                    sidebarStatusRow(
                        dot: .active,
                        label: L10n.tr("手柄", "Gamepad"),
                        value: L10n.tr("\(coordinator.connectedGamepads.count) 台在线", "\(coordinator.connectedGamepads.count) Online")
                    )
                }
            }
            .padding(12)
            .background(DesignTokens.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                    .strokeBorder(DesignTokens.border, lineWidth: 1)
            )
            .padding(12)
        }
        .frame(width: 206)
        .ignoresSafeArea(.container, edges: .top)
        .background(DesignTokens.sidebarBackground)
    }

    private func tabBadge(for tab: WorkspaceTab) -> String? {
        switch tab {
        case .profiles:
            return "\(coordinator.config.profiles.count)"
        case .voice:
            return coordinator.config.voice.triggerKey.shortLabel
        case .devices:
            let remoteCount = coordinator.connectedRemotes.isEmpty
                ? (coordinator.hasAnyConnectedRemote ? 1 : 0)
                : coordinator.connectedRemotes.count
            let online = remoteCount + (coordinator.shouldShowGamepadInUI ? coordinator.connectedGamepads.count : 0)
            return online > 0 ? "\(online)" : nil
        case .settings:
            return nil
        }
    }

    private func sidebarStatusRow(dot: StatusDot.State, label: String, value: String) -> some View {
        HStack(spacing: 6) {
            StatusDot(state: dot)
            Text(label)
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textTertiary)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(DesignTokens.textPrimary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selectedTab {
        case .profiles:
            ProfilesWorkspaceView(coordinator: coordinator)
        case .voice:
            VoiceWorkspaceView(coordinator: coordinator)
        case .devices:
            DevicesWorkspaceView(coordinator: coordinator)
        case .settings:
            SettingsWorkspaceView(coordinator: coordinator)
        }
    }
}
