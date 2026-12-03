import AppKit
import SwiftUI

struct SettingsWorkspaceView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        VStack(spacing: 0) {
            CompactToolbarHeader(title: L10n.tr("通用设置", "General Settings")) {
                HStack(spacing: 8) {
                    Button {
                        coordinator.updater.openRepository()
                    } label: {
                        Label("GitHub", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button {
                        coordinator.updater.checkForUpdates(manual: true)
                    } label: {
                        Label(L10n.tr("检查更新", "Check for Updates"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .primary))
                    .disabled(isBusyUpdating)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spacingLG) {
                    appearanceAndLanguageCard
                    softwareUpdateCard
                    aboutCard
                }
                .padding(DesignTokens.spacingLG)
            }
        }
        .background(DesignTokens.windowBackground)
    }

    private var isBusyUpdating: Bool {
        switch coordinator.updater.state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    // MARK: - 外观与多语言

    private var appearanceAndLanguageCard: some View {
        InsetGroupCard(title: L10n.tr("外观与多语言", "Appearance & Language")) {
            SettingRow(
                icon: coordinator.config.appearanceMode.systemImage,
                title: L10n.tr("外观主题", "Appearance"),
                subtitle: L10n.tr("切换纯白亮色、深邃近黑暗色或跟随 macOS 系统外观", "Switch between pure light, near-black dark, or system theme")
            ) {
                Picker("", selection: Binding<AppearanceMode>(
                    get: { coordinator.config.appearanceMode },
                    set: { mode in coordinator.mutateConfig { $0.appearanceMode = mode } }
                )) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            HairlineDivider()

            SettingRow(
                icon: "globe",
                title: L10n.tr("界面语言", "Interface Language"),
                subtitle: L10n.tr("支持简体中文与英文实时热切换，无需重启应用", "Instant live switching between Chinese and English")
            ) {
                Picker("", selection: Binding<AppLanguage>(
                    get: { coordinator.config.language },
                    set: { lang in coordinator.mutateConfig { $0.language = lang } }
                )) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            HairlineDivider()

            SettingRow(
                icon: "dock.rectangle",
                title: L10n.tr("关闭主窗口后保留程序坞图标", "Keep Icon in Dock When Window Closed"),
                subtitle: L10n.tr("关闭时仅常驻顶部菜单栏，不占用程序坞空间", "When off, KeyBridge runs quietly in the menu bar")
            ) {
                Toggle("", isOn: Binding(
                    get: { coordinator.config.showDockIcon },
                    set: { val in coordinator.mutateConfig { $0.showDockIcon = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }

    // MARK: - GitHub Releases 更新检测与应用内安装

    private var softwareUpdateCard: some View {
        InsetGroupCard(title: L10n.tr("软件更新 (GitHub Releases)", "Software Update (GitHub Releases)")) {
            SettingRow(
                icon: "clock.arrow.2.circlepath",
                title: L10n.tr("启动时自动检查新版本", "Check for Updates Automatically"),
                subtitle: L10n.tr("从 github.com/trah01/KeyBridge/releases 检测正式版更新", "Checks github.com/trah01/KeyBridge/releases on launch")
            ) {
                Toggle("", isOn: Binding(
                    get: { coordinator.config.update.autoCheckOnLaunch },
                    set: { val in coordinator.mutateConfig { $0.update.autoCheckOnLaunch = val } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            HairlineDivider()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    IconBadgeTile(
                        systemImage: coordinator.updater.hasAvailableUpdate ? "arrow.down.circle" : "checkmark.seal",
                        highlighted: coordinator.updater.hasAvailableUpdate,
                        size: 28
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.tr(
                            "当前版本 v\(coordinator.updater.currentVersionString)",
                            "Current Version v\(coordinator.updater.currentVersionString)"
                        ))
                        .font(DesignTokens.fontBodyMedium)
                        .foregroundStyle(DesignTokens.textPrimary)

                        Text(updateStatusSubtitle)
                            .font(DesignTokens.fontCaption)
                            .foregroundStyle(updateStatusColor)
                    }
                    Spacer(minLength: 12)
                    updateActionControls
                }

                if case .available(let info) = coordinator.updater.state, !info.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.tr("更新说明 (\(info.tagName))", "Release Notes (\(info.tagName))"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.textSecondary)
                        Text(info.notes)
                            .font(DesignTokens.fontCaption)
                            .foregroundStyle(DesignTokens.textSecondary)
                            .lineLimit(6)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DesignTokens.subtleSurface)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                }

                if case .downloading(let progress, _) = coordinator.updater.state {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(DesignTokens.subtleSurface)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(DesignTokens.accent)
                                .frame(width: max(6, proxy.size.width * CGFloat(min(1, max(0, progress)))))
                        }
                    }
                    .frame(height: 6)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    @ViewBuilder
    private var updateActionControls: some View {
        switch coordinator.updater.state {
        case .idle, .upToDate:
            Button(L10n.tr("检查更新", "Check Now")) {
                coordinator.updater.checkForUpdates(manual: true)
            }
            .buttonStyle(CleanButtonStyle(variant: .secondary))

        case .checking, .installing:
            ProgressView()
                .controlSize(.small)

        case .available(let info):
            HStack(spacing: 8) {
                Button(L10n.tr("查看详情", "Release Page")) {
                    NSWorkspace.shared.open(info.htmlURL)
                }
                .buttonStyle(CleanButtonStyle(variant: .secondary))

                Button(
                    info.asset != nil
                        ? L10n.tr("下载并重启更新", "Download & Restart")
                        : L10n.tr("前往下载", "Open Download")
                ) {
                    coordinator.updater.downloadAndInstall(info)
                }
                .buttonStyle(CleanButtonStyle(variant: .primary))
            }

        case .downloading(let progress, _):
            KeyCapBadge(text: "\(Int(progress * 100))%", emphasized: true)

        case .downloadedManualInstall(let fileURL, _):
            Button(L10n.tr("在访达中显示", "Show in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            }
            .buttonStyle(CleanButtonStyle(variant: .primary))

        case .failed:
            HStack(spacing: 8) {
                Button(L10n.tr("打开 Releases", "Open Releases")) {
                    coordinator.updater.openReleasesPage()
                }
                .buttonStyle(CleanButtonStyle(variant: .secondary))

                Button(L10n.tr("重试", "Retry")) {
                    coordinator.updater.checkForUpdates(manual: true)
                }
                .buttonStyle(CleanButtonStyle(variant: .primary))
            }
        }
    }

    private var updateStatusSubtitle: String {
        switch coordinator.updater.state {
        case .idle:
            return L10n.tr("点击「检查更新」获取最新 GitHub Release 版本", "Click Check Now to query GitHub Releases")
        case .checking:
            return L10n.tr("正在连接 GitHub Releases 检查新版本…", "Querying GitHub Releases…")
        case .upToDate(let detail):
            return detail ?? L10n.tr("当前已是最新版本", "KeyBridge is up to date")
        case .available(let info):
            return L10n.tr("发现新版本 \(info.tagName)，支持应用内一键覆盖更新", "New version \(info.tagName) available for in-app update")
        case .downloading(_, let info):
            return L10n.tr("正在下载更新包 \(info.tagName)…", "Downloading \(info.tagName)…")
        case .installing(let ver):
            return L10n.tr("正在校验签名并准备重启至 \(ver)…", "Verifying signature and restarting into \(ver)…")
        case .downloadedManualInstall(_, let info):
            return L10n.tr("\(info.tagName) 已校验通过，请拖入应用程序目录替换", "\(info.tagName) verified; move into Applications folder")
        case .failed(let message):
            return message
        }
    }

    private var updateStatusColor: Color {
        switch coordinator.updater.state {
        case .available: return DesignTokens.accent
        case .failed: return DesignTokens.statusError
        default: return DesignTokens.textTertiary
        }
    }

    // MARK: - 关于项目

    private var aboutCard: some View {
        InsetGroupCard(title: L10n.tr("关于项目", "About KeyBridge")) {
            SettingRow(
                icon: "square.grid.2x2",
                title: "KeyBridge",
                subtitle: L10n.tr(
                    "macOS 遥控器与手柄多方案映射、全修饰键语音输入桥接工具 (Build \(coordinator.updater.currentBuildString))",
                    "macOS Remote & Gamepad Multi-Profile Mapper and Voice Bridge (Build \(coordinator.updater.currentBuildString))"
                )
            ) {
                HStack(spacing: 6) {
                    KeyCapBadge(text: "GPL-3.0-only")
                    KeyCapBadge(text: "v\(coordinator.updater.currentVersionString)")
                }
            }

            HairlineDivider()

            SettingRow(
                icon: "link",
                title: L10n.tr("开源仓库地址", "GitHub Repository"),
                subtitle: "https://github.com/trah01/KeyBridge"
            ) {
                HStack(spacing: 8) {
                    Button(L10n.tr("问题反馈", "Issues")) {
                        coordinator.updater.openIssuesPage()
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button(L10n.tr("访问仓库", "Open Repo")) {
                        coordinator.updater.openRepository()
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                }
            }
        }
    }
}
