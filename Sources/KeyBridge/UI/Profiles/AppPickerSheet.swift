import AppKit
import SwiftUI

struct AppPickerSheet: View {
    let title: String
    let excludedBundleIDs: Set<String>
    let onSelect: (AppBinding) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var apps: [AppBinding] = []
    @State private var query: String = ""
    @State private var isLoading = true

    private var filteredApps: [AppBinding] {
        let base = apps.filter { !excludedBundleIDs.contains($0.bundleIdentifier) }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter {
            $0.displayName.localizedCaseInsensitiveContains(trimmed) ||
                $0.bundleIdentifier.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignTokens.spacingSM) {
                Text(title)
                    .font(DesignTokens.fontPageTitle)
                    .foregroundStyle(DesignTokens.textPrimary)
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
            }
            .padding(DesignTokens.spacingMD)
            .overlay(alignment: .bottom) {
                Rectangle().fill(DesignTokens.border).frame(height: 1)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(DesignTokens.textTertiary)
                    .font(.system(size: 12))
                TextField(L10n.tr("搜索应用名称或 Bundle ID", "Search app name or Bundle ID"), text: $query)
                    .textFieldStyle(.plain)
                    .font(DesignTokens.fontBody)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DesignTokens.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(DesignTokens.subtleSurface)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                    .strokeBorder(DesignTokens.border, lineWidth: 1)
            )
            .padding(DesignTokens.spacingMD)

            if isLoading {
                Spacer()
                ProgressView()
                    .controlSize(.small)
                Spacer()
            } else if filteredApps.isEmpty {
                Spacer()
                Text(L10n.tr("未找到匹配应用", "No matching applications"))
                    .font(DesignTokens.fontBody)
                    .foregroundStyle(DesignTokens.textSecondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filteredApps) { app in
                            Button {
                                onSelect(app)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    appIcon(for: app)
                                        .resizable()
                                        .frame(width: 22, height: 22)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(app.displayName)
                                            .font(DesignTokens.fontBodyMedium)
                                            .foregroundStyle(DesignTokens.textPrimary)
                                        Text(app.bundleIdentifier)
                                            .font(DesignTokens.fontCaption)
                                            .foregroundStyle(DesignTokens.textTertiary)
                                    }
                                    Spacer()
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(DesignTokens.textTertiary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(DesignTokens.cardBackground)
                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                                        .strokeBorder(DesignTokens.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, DesignTokens.spacingMD)
                    .padding(.bottom, DesignTokens.spacingMD)
                }
            }
        }
        .frame(width: 420, height: 460)
        .background(DesignTokens.windowBackground)
        .onAppear {
            DispatchQueue.global(qos: .userInitiated).async {
                let scanned = InstalledAppScanner.scanInstalledApps()
                DispatchQueue.main.async {
                    apps = scanned
                    isLoading = false
                }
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
}
