import SwiftUI

struct ActionPickerSheet: View {
    enum EditorTab: String, CaseIterable, Identifiable {
        case presets
        case mouse
        case shortcut
        case sequence
        case special

        var id: String { rawValue }

        var title: String {
            switch self {
            case .presets: return L10n.tr("预设动作", "Presets")
            case .mouse: return L10n.tr("鼠标与滚动", "Mouse & Scroll")
            case .shortcut: return L10n.tr("快捷键", "Shortcut")
            case .sequence: return L10n.tr("组合动作", "Sequence")
            case .special: return L10n.tr("系统功能", "Special")
            }
        }

        var systemImage: String {
            switch self {
            case .presets: return "square.grid.2x2"
            case .mouse: return "computermouse"
            case .shortcut: return "keyboard"
            case .sequence: return "list.number"
            case .special: return "sparkles"
            }
        }

        static func preferred(for action: MappedAction) -> EditorTab {
            switch action {
            case .preset: return .presets
            case .mouseClick, .mouseScroll: return .mouse
            case .shortcut: return .shortcut
            case .actionSequence: return .sequence
            case .switchProfile, .activateProfile, .triggerVoice, .openApp, .toggleMouseMode:
                return .special
            case .none:
                return .presets
            }
        }
    }

    let controlTitle: String
    let isDefaultProfile: Bool
    let isInherited: Bool
    let profiles: [MappingProfile]
    let initialBinding: ButtonGestureBinding
    let onSave: (ButtonGestureBinding) -> Void
    let onRestoreInheritance: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ButtonGestureBinding
    @State private var selectedTrigger: ButtonTrigger = .singleClick
    @State private var selectedTab: EditorTab
    @State private var showAppPicker = false

    init(
        controlTitle: String,
        isDefaultProfile: Bool,
        isInherited: Bool,
        profiles: [MappingProfile],
        initialBinding: ButtonGestureBinding,
        onSave: @escaping (ButtonGestureBinding) -> Void,
        onRestoreInheritance: (() -> Void)?
    ) {
        self.controlTitle = controlTitle
        self.isDefaultProfile = isDefaultProfile
        self.isInherited = isInherited
        self.profiles = profiles
        self.initialBinding = initialBinding
        self.onSave = onSave
        self.onRestoreInheritance = onRestoreInheritance
        _draft = State(initialValue: initialBinding)
        _selectedTab = State(initialValue: EditorTab.preferred(for: initialBinding.singleClick))
    }

    private var currentActionBinding: Binding<MappedAction> {
        Binding(
            get: { draft[selectedTrigger] },
            set: { draft[selectedTrigger] = $0 }
        )
    }

    private var currentAction: MappedAction {
        draft[selectedTrigger]
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            triggerSelectorBar
            editorTabBar

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spacingMD) {
                    switch selectedTab {
                    case .presets:
                        PresetActionGridView(action: currentActionBinding)
                    case .mouse:
                        MouseActionEditorView(action: currentActionBinding)
                    case .shortcut:
                        SectionCard(title: L10n.tr("自定义快捷键", "Custom Shortcut")) {
                            ShortcutRecorderView(
                                currentDisplayText: recordedShortcutText,
                                allowModifierChord: false
                            ) { result in
                                if let shortcut = result.asRecordedShortcut {
                                    draft[selectedTrigger] = .shortcut(shortcut)
                                }
                            }
                        }
                    case .sequence:
                        ActionSequenceEditorView(action: currentActionBinding)
                    case .special:
                        SpecialActionEditorView(
                            action: currentActionBinding,
                            profiles: profiles
                        ) {
                            showAppPicker = true
                        }
                    }
                }
                .id(selectedTrigger)
                .padding(.horizontal, DesignTokens.spacingMD)
                .padding(.bottom, DesignTokens.spacingMD)
            }
        }
        .frame(width: 600, height: 610)
        .background(DesignTokens.windowBackground)
        .sheet(isPresented: $showAppPicker) {
            AppPickerSheet(title: L10n.tr("选择要打开的应用", "Select App to Launch"), excludedBundleIDs: []) { app in
                draft[selectedTrigger] = .openApp(app)
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: DesignTokens.spacingSM) {
            Text(controlTitle)
                .font(DesignTokens.fontPageTitle)
                .foregroundStyle(DesignTokens.textPrimary)
            Spacer()
            if !isDefaultProfile && !isInherited, let onRestoreInheritance {
                Button(L10n.tr("恢复继承", "Reset to Default")) {
                    onRestoreInheritance()
                    dismiss()
                }
                .buttonStyle(CleanButtonStyle(variant: .secondary))
            }
            Button(L10n.tr("取消", "Cancel")) { dismiss() }
                .buttonStyle(CleanButtonStyle(variant: .secondary))
            Button(L10n.tr("保存", "Save")) {
                onSave(draft)
                dismiss()
            }
            .buttonStyle(CleanButtonStyle(variant: .primary))
        }
        .padding(DesignTokens.spacingMD)
        .overlay(alignment: .bottom) {
            Rectangle().fill(DesignTokens.border).frame(height: 1)
        }
    }

    private var triggerSelectorBar: some View {
        HStack(spacing: 8) {
            ForEach(ButtonTrigger.allCases) { trigger in
                let isSelected = selectedTrigger == trigger
                Button {
                    selectedTrigger = trigger
                    selectedTab = EditorTab.preferred(for: draft[trigger])
                } label: {
                    VStack(spacing: 2) {
                        Text(trigger.displayName)
                            .font(DesignTokens.fontBodyMedium)
                            .foregroundStyle(isSelected ? DesignTokens.accent : DesignTokens.textPrimary)
                        Text(draft[trigger].summary(profiles: profiles))
                            .font(DesignTokens.fontCaption)
                            .foregroundStyle(DesignTokens.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 8)
                    .background(isSelected ? DesignTokens.accentSurface : DesignTokens.subtleSurface)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                            .strokeBorder(isSelected ? DesignTokens.accent : DesignTokens.border, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, DesignTokens.spacingMD)
        .padding(.top, DesignTokens.spacingMD)
        .padding(.bottom, DesignTokens.spacingSM)
    }

    private var editorTabBar: some View {
        HStack(spacing: 4) {
            ForEach(EditorTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    selectedTab = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(isSelected ? DesignTokens.accent : DesignTokens.textSecondary)
                    .padding(.vertical, 6)
                    .background(isSelected ? DesignTokens.cardBackground : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isSelected ? DesignTokens.border : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(DesignTokens.subtleSurface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(DesignTokens.border.opacity(0.85), lineWidth: 1)
        )
        .padding(.horizontal, DesignTokens.spacingMD)
        .padding(.bottom, DesignTokens.spacingMD)
    }

    private var recordedShortcutText: String? {
        if case .shortcut(let s) = currentAction { return s.displayText }
        return nil
    }
}
