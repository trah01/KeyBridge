import SwiftUI

struct ProfileEditorSheet: View {
    let existingProfile: MappingProfile?
    let onSave: (String, String, [AppBinding], ProfileTemplate) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var iconName: String
    @State private var boundApps: [AppBinding]
    @State private var selectedTemplate: ProfileTemplate = .blank
    @State private var hasCustomName: Bool
    @State private var showAppPicker = false

    init(
        existingProfile: MappingProfile?,
        onSave: @escaping (String, String, [AppBinding], ProfileTemplate) -> Void
    ) {
        self.existingProfile = existingProfile
        self.onSave = onSave
        _name = State(initialValue: existingProfile?.name ?? "")
        _iconName = State(initialValue: existingProfile?.iconName ?? "square.stack.3d.up")
        _boundApps = State(initialValue: existingProfile?.boundApps ?? [])
        _hasCustomName = State(initialValue: existingProfile != nil)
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
                    let fallback = selectedTemplate.suggestedName.isEmpty
                        ? L10n.tr("新建方案", "New Profile")
                        : selectedTemplate.suggestedName
                    onSave(finalName.isEmpty ? fallback : finalName, iconName, boundApps, selectedTemplate)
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
                    if existingProfile == nil {
                        templateSelectorSection
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.tr("方案名称", "Profile Name"))
                            .font(DesignTokens.fontSectionTitle)
                            .foregroundStyle(DesignTokens.textPrimary)
                        TextField(
                            L10n.tr("例如：SenPlayer、代码开发、浏览器", "e.g. SenPlayer, Coding, Browser"),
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
                        .onChange(of: name) { _, newValue in
                            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty {
                                hasCustomName = false
                            } else if !ProfileTemplate.allCases.map(\.suggestedName).contains(trimmed) {
                                hasCustomName = true
                            }
                        }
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
                                        .frame(height: 34)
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
                        boundAppsSection
                    }
                }
                .padding(DesignTokens.spacingMD)
            }
        }
        .frame(width: 480, height: existingProfile == nil ? 540 : 440)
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

    private var templateSelectorSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.tr("起始模板", "Starter Template"))
                .font(DesignTokens.fontSectionTitle)
                .foregroundStyle(DesignTokens.textPrimary)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(ProfileTemplate.allCases) { template in
                    let selected = selectedTemplate == template
                    Button {
                        selectedTemplate = template
                        iconName = template.suggestedIcon
                        if !hasCustomName {
                            name = template.suggestedName
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: template.suggestedIcon)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                                Text(template.displayName)
                                    .font(DesignTokens.fontBodyMedium)
                                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                                    .lineLimit(1)
                            }
                            Text(template.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(DesignTokens.textTertiary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9)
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

    private var boundAppsSection: some View {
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
