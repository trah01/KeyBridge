import SwiftUI

/// 交互式快捷键录制控件：支持单修饰键（含左右 Ctrl/Shift/Opt/Cmd/Fn）、修饰键组合及常规快捷键。
struct ShortcutRecorderView: View {
    let currentDisplayText: String?
    let allowModifierChord: Bool
    let onCaptured: (ShortcutCaptureResult) -> Void

    @State private var isRecording = false
    @State private var liveModifiers: [StandaloneModifier] = []
    @State private var errorMessage: String?
    @State private var recorder: ShortcutRecorder?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isRecording ? "record.circle" : "keyboard")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isRecording ? DesignTokens.accent : DesignTokens.textSecondary)
                        Text(buttonTitle)
                            .font(DesignTokens.fontMono)
                            .foregroundStyle(isRecording ? DesignTokens.accent : DesignTokens.textPrimary)
                        Spacer(minLength: 8)
                        Text(isRecording ? L10n.tr("按 Esc 取消", "Press Esc to cancel") : L10n.tr("点击录制", "Click to record"))
                            .font(DesignTokens.fontCaption)
                            .foregroundStyle(DesignTokens.textTertiary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(isRecording ? DesignTokens.accentSurface : DesignTokens.subtleSurface)
                    .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                            .strokeBorder(
                                isRecording ? DesignTokens.accent : DesignTokens.borderStrong,
                                lineWidth: isRecording ? 1.5 : 1
                            )
                    )
                }
                .buttonStyle(.plain)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.statusError)
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var buttonTitle: String {
        if isRecording {
            if !liveModifiers.isEmpty {
                return liveModifiers.map(\.shortLabel).joined(separator: " + ") + " …"
            }
            return L10n.tr("请按下按键或组合键…", "Press key or chord…")
        }
        return currentDisplayText ?? L10n.tr("未录制快捷键", "No shortcut recorded")
    }

    private func startRecording() {
        errorMessage = nil
        let instance = ShortcutRecorder(allowModifierChord: allowModifierChord)
        instance.onLiveModifiersChanged = { mods in
            liveModifiers = mods
        }
        instance.onCapture = { result in
            isRecording = false
            liveModifiers = []
            recorder = nil
            onCaptured(result)
        }
        instance.onCancel = {
            isRecording = false
            liveModifiers = []
            recorder = nil
        }

        if instance.start() {
            recorder = instance
            isRecording = true
        } else {
            errorMessage = L10n.tr(
                "需要授予「辅助功能」权限后才能录制系统快捷键",
                "Accessibility permission is required to record shortcuts"
            )
        }
    }

    private func stopRecording() {
        recorder?.stop()
        recorder = nil
        isRecording = false
        liveModifiers = []
    }
}
