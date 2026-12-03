import SwiftUI

/// 预设动作选择器：支持按分类切换与实时搜索，3 列高密度网格展示。
struct PresetActionGridView: View {
    @Binding var action: MappedAction
    @State private var selectedCategory: PresetActionCategory = .mouseAndScroll
    @State private var searchText: String = ""

    private var filteredPresets: [PresetAction] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty {
            return PresetAction.allCases.filter { $0.category == selectedCategory }
        }
        return PresetAction.allCases.filter { preset in
            preset.displayName.lowercased().contains(query) ||
                preset.shortLabel.lowercased().contains(query) ||
                preset.rawValue.lowercased().contains(query)
        }
    }

    var body: some View {
        SectionCard(title: L10n.tr("常用按键与鼠标预设", "Key, Window & Mouse Presets")) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(DesignTokens.textTertiary)
                TextField(
                    L10n.tr("搜索预设动作，例如：滚动、右区、光标、左键、半屏…", "Search presets (scroll, right pane, cursor, click…)"),
                    text: $searchText
                )
                .textFieldStyle(.plain)
                .font(DesignTokens.fontBody)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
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

            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 6) {
                    ForEach(PresetActionCategory.allCases) { category in
                        let selected = selectedCategory == category
                        Button(category.displayName) {
                            selectedCategory = category
                        }
                        .buttonStyle(CleanButtonStyle(variant: selected ? .primary : .secondary))
                    }
                }
            }

            if filteredPresets.isEmpty {
                Text(L10n.tr("未找到匹配的预设动作", "No matching presets"))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                LazyVGrid(
                    columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
                    spacing: 6
                ) {
                    ForEach(filteredPresets) { preset in
                        let selected = action == .preset(preset)
                        Button {
                            action = .preset(preset)
                        } label: {
                            Text(preset.displayName)
                                .font(DesignTokens.fontCaption)
                                .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.horizontal, 8)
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
        .onAppear {
            syncCategoryWithCurrentAction()
        }
        .onChange(of: action) { _, _ in
            syncCategoryWithCurrentAction()
        }
    }

    private func syncCategoryWithCurrentAction() {
        if case .preset(let preset) = action {
            selectedCategory = preset.category
        }
    }
}
