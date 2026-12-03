import SwiftUI

struct ActionPickerSheet: View {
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
    @State private var selectedPresetCategory: PresetActionCategory = .navigation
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
    }

    private var currentAction: MappedAction {
        draft[selectedTrigger]
    }

    var body: some View {
        VStack(spacing: 0) {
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

            HStack(spacing: 8) {
                ForEach(ButtonTrigger.allCases) { trigger in
                    let isSelected = selectedTrigger == trigger
                    Button {
                        selectedTrigger = trigger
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
            .padding(DesignTokens.spacingMD)

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spacingMD) {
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

                    SectionCard(title: L10n.tr("功能动作", "Special Actions")) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            actionTile(
                                title: L10n.tr("切换按键方案（弹出 HUD）", "Cycle Profile (HUD)"),
                                icon: "square.stack.3d.up",
                                selected: currentAction == .switchProfile
                            ) {
                                draft[selectedTrigger] = .switchProfile
                            }

                            actionTile(
                                title: L10n.tr("触发语音输入", "Trigger Voice Input"),
                                icon: "mic",
                                selected: currentAction == .triggerVoice
                            ) {
                                draft[selectedTrigger] = .triggerVoice
                            }

                            actionTile(
                                title: openAppTitle,
                                icon: "app.badge",
                                selected: isOpenAppSelected
                            ) {
                                showAppPicker = true
                            }

                            actionTile(
                                title: L10n.tr("禁用此手势", "Disable Gesture"),
                                icon: "nosign",
                                selected: currentAction == .none
                            ) {
                                draft[selectedTrigger] = .none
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
                                        let selected = currentAction == .activateProfile(profile.id)
                                        Button {
                                            draft[selectedTrigger] = .activateProfile(profile.id)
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

                    SectionCard(title: L10n.tr("常用按键预设", "System & Key Presets")) {
                        HStack(spacing: 6) {
                            ForEach(PresetActionCategory.allCases) { cat in
                                let selected = selectedPresetCategory == cat
                                Button(cat.displayName) {
                                    selectedPresetCategory = cat
                                }
                                .buttonStyle(CleanButtonStyle(variant: selected ? .primary : .secondary))
                            }
                        }

                        let items = PresetAction.allCases.filter { $0.category == selectedPresetCategory }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            ForEach(items) { preset in
                                let selected = currentAction == .preset(preset)
                                Button {
                                    draft[selectedTrigger] = .preset(preset)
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
                .padding(.horizontal, DesignTokens.spacingMD)
                .padding(.bottom, DesignTokens.spacingMD)
            }
        }
        .frame(width: 560, height: 560)
        .background(DesignTokens.windowBackground)
        .sheet(isPresented: $showAppPicker) {
            AppPickerSheet(title: L10n.tr("选择要打开的应用", "Select App to Launch"), excludedBundleIDs: []) { app in
                draft[selectedTrigger] = .openApp(app)
            }
        }
    }

    private var recordedShortcutText: String? {
        if case .shortcut(let s) = currentAction { return s.displayText }
        return nil
    }

    private var isOpenAppSelected: Bool {
        if case .openApp = currentAction { return true }
        return false
    }

    private var openAppTitle: String {
        if case .openApp(let app) = currentAction {
            return L10n.tr("打开 \(app.displayName)", "Open \(app.displayName)")
        }
        return L10n.tr("打开指定应用…", "Launch App…")
    }

    private func actionTile(
        title: String,
        icon: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                Text(title)
                    .font(DesignTokens.fontBodyMedium)
                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                    .lineLimit(1)
                Spacer()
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
