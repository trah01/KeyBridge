import SwiftUI

struct ProfileEditorSheet: View {
    let existingProfile: MappingProfile?
    let onSave: (String, String, [AppBinding]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var iconName: String
    @State private var boundApps: [AppBinding]
    @State private var showAppPicker = false

    init(
        existingProfile: MappingProfile?,
        onSave: @escaping (String, String, [AppBinding]) -> Void
    ) {
        self.existingProfile = existingProfile
        self.onSave = onSave
        _name = State(initialValue: existingProfile?.name ?? "")
        _iconName = State(initialValue: existingProfile?.iconName ?? "square.stack.3d.up")
        _boundApps = State(initialValue: existingProfile?.boundApps ?? [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(
                    existingProfile == nil
                        ? L10n.tr("新建按键方案", "New Profile")
                        : L10n.tr("编辑方案", "Edit Profile")
                )
                .font(DesignTokens.fontPageTitle)
                .foregroundStyle(DesignTokens.textPrimary)

                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                Button(L10n.tr("保存", "Save")) {
                    let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let fallback = L10n.tr("新建方案", "New Profile")
                    onSave(finalName.isEmpty ? fallback : finalName, iconName, boundApps)
                    dismiss()
                }
                .buttonStyle(CleanButtonStyle(variant: .primary))
            }
            .padding(DesignTokens.spacingMD)
            .overlay(alignment: .bottom) {
                Rectangle().fill(DesignTokens.border).frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spacingMD) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.tr("方案名称", "Profile Name"))
                            .font(DesignTokens.fontSectionTitle)
                            .foregroundStyle(DesignTokens.textPrimary)
                        TextField(
                            L10n.tr("例如：代码开发、视频剪辑、浏览器", "e.g. Coding, Video Editing, Browser"),
                            text: $name
                        )
                        .textFieldStyle(.plain)
                        .font(DesignTokens.fontBody)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(DesignTokens.subtleSurface)
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                                .strokeBorder(DesignTokens.border, lineWidth: 1)
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.tr("图标", "Icon"))
                            .font(DesignTokens.fontSectionTitle)
                            .foregroundStyle(DesignTokens.textPrimary)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                            ForEach(MappingProfile.availableIcons, id: \.self) { symbol in
                                let selected = iconName == symbol
                                Button {
                                    iconName = symbol
                                } label: {
                                    Image(systemName: symbol)
                                        .font(.system(size: 15, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 36)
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

                    if existingProfile?.isDefault != true {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(L10n.tr("自动切换绑定应用", "Auto-Switch Bound Apps"))
                                    .font(DesignTokens.fontSectionTitle)
                                    .foregroundStyle(DesignTokens.textPrimary)
                                Spacer()
                                Button {
                                    showAppPicker = true
                                } label: {
                                    Label(L10n.tr("添加应用", "Add App"), systemImage: "plus")
                                }
                                .buttonStyle(CleanButtonStyle(variant: .secondary))
                            }

                            if boundApps.isEmpty {
                                Text(L10n.tr(
                                    "未绑定应用，仅通过快捷键或菜单手动切换",
                                    "No bound apps; switched manually via button or menu"
                                ))
                                .font(DesignTokens.fontCaption)
                                .foregroundStyle(DesignTokens.textTertiary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(DesignTokens.subtleSurface)
                                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                            } else {
                                VStack(spacing: 6) {
                                    ForEach(boundApps) { app in
                                        HStack {
                                            Text(app.displayName)
                                                .font(DesignTokens.fontBodyMedium)
                                                .foregroundStyle(DesignTokens.textPrimary)
                                            Text(app.bundleIdentifier)
                                                .font(DesignTokens.fontCaption)
                                                .foregroundStyle(DesignTokens.textTertiary)
                                                .lineLimit(1)
                                            Spacer()
                                            Button {
                                                boundApps.removeAll { $0.bundleIdentifier == app.bundleIdentifier }
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundStyle(DesignTokens.textSecondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(DesignTokens.subtleSurface)
                                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(DesignTokens.spacingMD)
            }
        }
        .frame(width: 440, height: 420)
        .background(DesignTokens.windowBackground)
        .sheet(isPresented: $showAppPicker) {
            AppPickerSheet(
                title: L10n.tr("选择自动绑定的应用", "Select App to Bind"),
                excludedBundleIDs: Set(boundApps.map(\.bundleIdentifier))
            ) { app in
                boundApps.append(app)
            }
        }
    }
}
