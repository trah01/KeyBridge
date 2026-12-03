import SwiftUI

/// 按键监听模式激活时吸顶在方案列表上方的紧凑提示与识别结果条。
struct KeyListenBarView: View {
    let session: KeyListenSession
    let selectedSurface: ActiveDeviceSurface
    let gamepadStyle: GamepadStyle
    let remoteHIDReady: Bool
    let hasConnectedRemote: Bool
    let remoteHIDStatus: String
    let hasActiveSheet: Bool
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            leadingStatusContent

            Spacer(minLength: 8)

            stopButton
        }
        .padding(.horizontal, DesignTokens.spacingLG)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.accentSurface)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DesignTokens.border)
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private var leadingStatusContent: some View {
        if let target = session.detectedTarget {
            StatusDot(state: .active)
            Text(L10n.tr("已识别", "Detected"))
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textSecondary)
            KeyCapBadge(
                text: target.displayName(
                    gamepadStyle: gamepadStyle,
                    remoteLayout: selectedSurface.remotePreset
                ),
                emphasized: true
            )
            Text(trailingHint(for: target))
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textTertiary)
                .lineLimit(1)
        } else if selectedSurface.kind == .remote && !remoteHIDReady && !hasConnectedRemote {
            StatusDot(state: .warning)
            Text(L10n.tr("遥控器未就绪：\(remoteHIDStatus)", "Remote not ready: \(remoteHIDStatus)"))
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textSecondary)
                .lineLimit(1)
        } else {
            StatusDot(state: .active)
            Text(L10n.tr(
                "监听中 · 按下当前设备按键即可高亮定位（已暂停触发映射）",
                "Listening · Press a button on your device to locate (actions paused)"
            ))
            .font(DesignTokens.fontCaption)
            .foregroundStyle(DesignTokens.textSecondary)
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private var stopButton: some View {
        if hasActiveSheet {
            Button(L10n.tr("停止监听", "Stop"), action: onStop)
                .buttonStyle(CleanButtonStyle(variant: .secondary))
        } else {
            Button(L10n.tr("停止监听", "Stop"), action: onStop)
                .buttonStyle(CleanButtonStyle(variant: .secondary))
                .keyboardShortcut(.cancelAction)
        }
    }

    private func trailingHint(for target: KeyListenTarget) -> String {
        switch target {
        case .remoteVoiceKey:
            return L10n.tr("请在「语音输入」页配置", "Configure in Voice Input")
        case .control:
            return L10n.tr("点击下方高亮行可修改映射", "Click the highlighted row to edit")
        }
    }
}
