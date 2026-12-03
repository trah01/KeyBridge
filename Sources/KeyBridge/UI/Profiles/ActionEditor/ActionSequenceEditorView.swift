import SwiftUI

/// 多步组合动作（宏序列）编辑器：支持一键套用 SenPlayer 分栏操作模板与自由编排最多 8 步动作。
struct ActionSequenceEditorView: View {
    enum StepBuilderKind: String, CaseIterable, Identifiable {
        case preset
        case mouseClick
        case mouseScroll
        case delay

        var id: String { rawValue }

        var title: String {
            switch self {
            case .preset: return L10n.tr("预设按键", "Preset")
            case .mouseClick: return L10n.tr("鼠标点击/移动", "Mouse Click")
            case .mouseScroll: return L10n.tr("鼠标滚动", "Mouse Scroll")
            case .delay: return L10n.tr("延时等待", "Delay")
            }
        }
    }

    @Binding var action: MappedAction

    @State private var draft = ActionSequence()
    @State private var builderKind: StepBuilderKind = .preset
    @State private var selectedPreset: PresetAction = .cursorToWindowRight
    @State private var clickKind: MouseClickKind = .leftClick
    @State private var clickRegion: WindowCursorRegion = .rightPane
    @State private var scrollDir: ScrollDirection = .down
    @State private var scrollAmount: Int = 5
    @State private var delayMs: Int = 80

    private let maxSteps = 8

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spacingMD) {
            SectionCard(title: L10n.tr("组合动作序列", "Action Sequence")) {
                HStack(spacing: 8) {
                    TextField(
                        L10n.tr("动作名称（可选，如：移至右区并点击）", "Sequence name (optional)"),
                        text: Binding(
                            get: { draft.name },
                            set: { newVal in
                                draft.name = newVal
                                commit()
                            }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(DesignTokens.fontBody)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(DesignTokens.subtleSurface)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                            .strokeBorder(DesignTokens.border, lineWidth: 1)
                    )
                }

                HStack(spacing: 6) {
                    Text(L10n.tr("快捷模板", "Recipes"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)
                    Button(L10n.tr("移至右区并点击", "Right Pane & Click")) {
                        draft = .moveToRightPaneAndClick
                        commit()
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button(L10n.tr("移至左栏并点击", "Left Sidebar & Click")) {
                        draft = .moveToLeftSidebarAndClick
                        commit()
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button(L10n.tr("右区下滚", "Scroll Right ↓")) {
                        draft = .focusRightAndScrollDown
                        commit()
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                }

                if draft.steps.isEmpty {
                    Text(L10n.tr("暂无步骤，请从上方套用模板或在下方添加步骤", "No steps yet. Pick a recipe above or add steps below."))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                        .background(DesignTokens.subtleSurface)
                        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                } else {
                    VStack(spacing: 5) {
                        ForEach(Array(draft.steps.enumerated()), id: \.element.id) { index, step in
                            HStack(spacing: 8) {
                                Text("\(index + 1)")
                                    .font(DesignTokens.fontMono)
                                    .foregroundStyle(DesignTokens.accent)
                                    .frame(width: 20, height: 20)
                                    .background(DesignTokens.accentSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                                Text(step.payload.summary)
                                    .font(DesignTokens.fontBodyMedium)
                                    .foregroundStyle(DesignTokens.textPrimary)
                                    .lineLimit(1)

                                Spacer()

                                Button {
                                    moveStep(at: index, offset: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                                .buttonStyle(CleanButtonStyle(variant: .ghost))
                                .disabled(index == 0)

                                Button {
                                    moveStep(at: index, offset: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                                .buttonStyle(CleanButtonStyle(variant: .ghost))
                                .disabled(index >= draft.steps.count - 1)

                                Button {
                                    draft.steps.remove(at: index)
                                    commit()
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(DesignTokens.statusError)
                                }
                                .buttonStyle(CleanButtonStyle(variant: .ghost))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(DesignTokens.subtleSurface)
                            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                        }
                    }
                }
            }

            SectionCard(title: L10n.tr("添加步骤（最多 \(maxSteps) 步）", "Add Step (up to \(maxSteps))")) {
                Picker("", selection: $builderKind) {
                    ForEach(StepBuilderKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 8) {
                    stepParameterControl
                    Spacer(minLength: 4)
                    Button {
                        appendStep()
                    } label: {
                        Label(L10n.tr("添加", "Add"), systemImage: "plus")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .primary))
                    .disabled(draft.steps.count >= maxSteps)
                }
            }
        }
        .onAppear {
            if case .actionSequence(let existing) = action {
                draft = existing
            }
        }
    }

    @ViewBuilder
    private var stepParameterControl: some View {
        switch builderKind {
        case .preset:
            Picker("", selection: $selectedPreset) {
                ForEach(PresetAction.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 260)

        case .mouseClick:
            HStack(spacing: 6) {
                Picker("", selection: $clickRegion) {
                    ForEach(WindowCursorRegion.allCases) { region in
                        Text(region.displayName).tag(region)
                    }
                }
                .labelsHidden()
                .frame(width: 145)

                Picker("", selection: $clickKind) {
                    ForEach(MouseClickKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }

        case .mouseScroll:
            HStack(spacing: 6) {
                Picker("", selection: $scrollDir) {
                    ForEach(ScrollDirection.allCases) { dir in
                        Text(dir.displayName).tag(dir)
                    }
                }
                .labelsHidden()
                .frame(width: 130)

                Stepper(
                    L10n.tr("幅度 \(scrollAmount)", "Speed \(scrollAmount)"),
                    value: $scrollAmount,
                    in: 1...10
                )
            }

        case .delay:
            Picker("", selection: $delayMs) {
                ForEach([40, 60, 100, 150, 250, 500], id: \.self) { ms in
                    Text("\(ms) ms").tag(ms)
                }
            }
            .labelsHidden()
            .frame(width: 120)
        }
    }

    private func appendStep() {
        guard draft.steps.count < maxSteps else { return }
        let payload: ActionStepPayload
        switch builderKind {
        case .preset:
            payload = .preset(selectedPreset)
        case .mouseClick:
            payload = .mouseClick(MouseClickAction(kind: clickKind, target: .windowRegion(clickRegion)))
        case .mouseScroll:
            payload = .mouseScroll(MouseScrollAction(direction: scrollDir, mode: .smoothPixel, amount: scrollAmount))
        case .delay:
            payload = .delayMs(delayMs)
        }
        draft.steps.append(ActionSequenceStep(payload: payload))
        commit()
    }

    private func moveStep(at index: Int, offset: Int) {
        let target = index + offset
        guard draft.steps.indices.contains(index), draft.steps.indices.contains(target) else { return }
        draft.steps.swapAt(index, target)
        commit()
    }

    private func commit() {
        action = .actionSequence(draft)
    }
}
