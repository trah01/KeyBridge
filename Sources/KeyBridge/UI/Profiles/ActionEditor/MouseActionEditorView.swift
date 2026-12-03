import SwiftUI

/// 动作编辑器内复用的克制单选胶囊按钮（遵循纯色边框与统一间距）。
struct ActionEditorChip: View {
    let title: String
    let icon: String
    let selected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                Text(title)
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                    .lineLimit(1)
            }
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

/// 模拟鼠标点击、光标定位与模拟滚轮滚动编辑器入口。
struct MouseActionEditorView: View {
    enum EditorSubMode: String, CaseIterable, Identifiable {
        case clickAndMove
        case scroll

        var id: String { rawValue }

        var title: String {
            switch self {
            case .clickAndMove: return L10n.tr("模拟点击与光标定位", "Click & Cursor Jump")
            case .scroll: return L10n.tr("模拟鼠标滚动", "Mouse Scroll")
            }
        }
    }

    @Binding var action: MappedAction
    @State private var subMode: EditorSubMode = .clickAndMove
    @State private var scrollDraft = MouseScrollAction(direction: .down, mode: .smoothPixel, amount: 4)

    private var isScrollApplied: Bool {
        if case .mouseScroll = action { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spacingMD) {
            Picker("", selection: $subMode) {
                ForEach(EditorSubMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if subMode == .clickAndMove {
                MouseClickEditorCard(action: $action)
            } else {
                scrollEditorCard
            }
        }
        .onAppear {
            if case .mouseScroll(let existing) = action {
                scrollDraft = existing
                subMode = .scroll
            } else {
                subMode = .clickAndMove
            }
        }
    }

    private var scrollEditorCard: some View {
        SectionCard(
            title: L10n.tr("滚轮与平滑滚动配置", "Mouse Scroll Settings"),
            trailing: AnyView(
                Group {
                    if isScrollApplied {
                        KeyCapBadge(text: scrollDraft.summary, emphasized: true)
                    } else {
                        Button(L10n.tr("应用此滚动动作", "Apply Scroll")) {
                            action = .mouseScroll(scrollDraft)
                        }
                        .buttonStyle(CleanButtonStyle(variant: .tinted))
                    }
                }
            )
        ) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("滚动方向", "Scroll Direction"))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)

                HStack(spacing: 6) {
                    ForEach(ScrollDirection.allCases) { dir in
                        ActionEditorChip(
                            title: dir.displayName,
                            icon: dir.systemImage,
                            selected: scrollDraft.direction == dir
                        ) {
                            scrollDraft.direction = dir
                            action = .mouseScroll(scrollDraft)
                        }
                    }
                }
            }

            Divider()

            HStack(spacing: 12) {
                Text(L10n.tr("滚动模式", "Scroll Mode"))
                    .font(DesignTokens.fontBody)
                    .foregroundStyle(DesignTokens.textPrimary)
                Spacer()
                Picker("", selection: Binding(
                    get: { scrollDraft.mode },
                    set: { mode in
                        scrollDraft.mode = mode
                        action = .mouseScroll(scrollDraft)
                    }
                )) {
                    ForEach(ScrollMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            HStack(spacing: 10) {
                Text(L10n.tr("滚动幅度 / 速度", "Scroll Speed"))
                    .font(DesignTokens.fontBody)
                    .foregroundStyle(DesignTokens.textPrimary)
                Spacer()
                Slider(
                    value: Binding(
                        get: { Double(scrollDraft.clampedAmount) },
                        set: { val in
                            scrollDraft.amount = Int(val.rounded())
                            action = .mouseScroll(scrollDraft)
                        }
                    ),
                    in: 1...10,
                    step: 1
                )
                .frame(width: 170)
                KeyCapBadge(text: "\(scrollDraft.clampedAmount)")
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("滚动落点区域（如 SenPlayer 可直接锁定右区滚动）", "Scroll Target Zone (e.g. lock right pane for SenPlayer)"))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)

                let targetChoices: [(String, String, MouseTargetLocation)] = [
                    (L10n.tr("当前光标", "Current Cursor"), "cursorarrow", .currentCursor),
                    (L10n.tr("窗口左栏", "Left Sidebar"), "sidebar.left", .windowRegion(.leftSidebar)),
                    (L10n.tr("窗口右区", "Right Pane"), "rectangle.righthalf.inset.filled", .windowRegion(.rightPane)),
                    (L10n.tr("窗口中央", "Window Center"), "dot.scope", .windowRegion(.center)),
                ]
                HStack(spacing: 6) {
                    ForEach(targetChoices, id: \.0) { title, icon, target in
                        ActionEditorChip(
                            title: title,
                            icon: icon,
                            selected: scrollDraft.target == target
                        ) {
                            scrollDraft.target = target
                            action = .mouseScroll(scrollDraft)
                        }
                    }
                }
            }
        }
    }
}
