import SwiftUI

/// 语音触发键选择器：仿 Apple Magic Keyboard 微立体物理键帽矩阵，完整覆盖 Fn、左/右 Command、左/右 Option、左/右 Control、左/右 Shift 及组合键。
struct VoiceTriggerPickerView: View {
    let currentKey: VoiceTriggerKey
    let onSelect: (VoiceTriggerKey) -> Void

    @State private var hoveredModifier: StandaloneModifier?
    @State private var hoveredChordIndex: Int?

    private var quickChords: [(String, VoiceTriggerKey)] {
        [
            (L10n.tr("左⌃ + 左⇧", "L⌃ + L⇧"), .modifierChord([.leftControl, .leftShift])),
            (L10n.tr("右⌃ + 右⇧", "R⌃ + R⇧"), .modifierChord([.rightControl, .rightShift])),
            (L10n.tr("左⌃ + 左⌥", "L⌃ + L⌥"), .modifierChord([.leftControl, .leftOption])),
            (L10n.tr("左⌃ + Space", "L⌃ + Space"), .shortcut(RecordedShortcut(keyCode: 49, modifierFlags: .control, keyLabel: "Space"))),
            (L10n.tr("左⌥ + Space", "L⌥ + Space"), .shortcut(RecordedShortcut(keyCode: 49, modifierFlags: .option, keyLabel: "Space"))),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spacingMD) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L10n.tr("单修饰键（区分左右物理按键）", "Single Modifier Keys (Left / Right Distinct)"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textSecondary)
                    Spacer()
                    HStack(spacing: 6) {
                        Text(L10n.tr("当前生效", "Active"))
                            .font(DesignTokens.fontCaption)
                            .foregroundStyle(DesignTokens.textTertiary)
                        KeyCapBadge(text: currentKey.displayText, emphasized: true)
                    }
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 108), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(StandaloneModifier.allCases) { mod in
                        modifierKeycapTile(mod)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.tr("常用双修饰键与组合键", "Common Modifier Chords"))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(Array(quickChords.enumerated()), id: \.offset) { idx, pair in
                        chordTile(index: idx, label: pair.0, key: pair.1)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.tr(
                    "自定义录制（支持单键、Ctrl / Shift 多修饰键组合或任意快捷键）",
                    "Custom Recorder (single key, Ctrl / Shift modifier chords, or any shortcut)"
                ))
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textSecondary)

                ShortcutRecorderView(
                    currentDisplayText: currentKey.displayText,
                    allowModifierChord: true
                ) { result in
                    onSelect(result.asVoiceTriggerKey)
                }
            }
        }
    }

    private func modifierKeycapTile(_ mod: StandaloneModifier) -> some View {
        let candidate = VoiceTriggerKey.singleModifier(mod)
        let selected = currentKey == candidate
        let hovered = hoveredModifier == mod
        let meta = Self.keycapLegend(for: mod)

        return Button {
            onSelect(candidate)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Spacer(minLength: 0)
                    if mod == .function {
                        Image(systemName: "globe")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                    } else {
                        Text(meta.symbol)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textSecondary)
                    }
                }

                Text(meta.label)
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                selected
                    ? DesignTokens.accentSurface
                    : (hovered ? DesignTokens.hoverSurface : DesignTokens.keycapSurface)
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        selected ? DesignTokens.accent : (hovered ? DesignTokens.borderStrong : DesignTokens.borderStrong.opacity(0.75)),
                        lineWidth: selected ? 1.5 : 1
                    )
            )
            .shadow(
                color: selected ? DesignTokens.accent.opacity(0.08) : Color.black.opacity(0.06),
                radius: 1.5,
                x: 0,
                y: 1.5
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            hoveredModifier = isHovering ? mod : (hoveredModifier == mod ? nil : hoveredModifier)
        }
    }

    private func chordTile(index: Int, label: String, key: VoiceTriggerKey) -> some View {
        let selected = currentKey == key
        let hovered = hoveredChordIndex == index

        return Button {
            onSelect(key)
        } label: {
            Text(label)
                .font(DesignTokens.fontMono)
                .foregroundStyle(selected ? DesignTokens.accent : DesignTokens.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .padding(.horizontal, 8)
                .background(
                    selected
                        ? DesignTokens.accentSurface
                        : (hovered ? DesignTokens.hoverSurface : DesignTokens.keycapSurface)
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            selected ? DesignTokens.accent : (hovered ? DesignTokens.borderStrong : DesignTokens.border),
                            lineWidth: selected ? 1.5 : 1
                        )
                )
                .shadow(color: Color.black.opacity(0.04), radius: 1, x: 0, y: 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            hoveredChordIndex = isHovering ? index : (hoveredChordIndex == index ? nil : hoveredChordIndex)
        }
    }

    private static func keycapLegend(for mod: StandaloneModifier) -> (symbol: String, label: String) {
        switch mod {
        case .function: return ("globe", "fn")
        case .leftCommand: return ("⌘", L10n.tr("左 Command", "L Command"))
        case .rightCommand: return ("⌘", L10n.tr("右 Command", "R Command"))
        case .leftOption: return ("⌥", L10n.tr("左 Option", "L Option"))
        case .rightOption: return ("⌥", L10n.tr("右 Option", "R Option"))
        case .leftControl: return ("⌃", L10n.tr("左 Control", "L Control"))
        case .rightControl: return ("⌃", L10n.tr("右 Control", "R Control"))
        case .leftShift: return ("⇧", L10n.tr("左 Shift", "L Shift"))
        case .rightShift: return ("⇧", L10n.tr("右 Shift", "R Shift"))
        }
    }
}
