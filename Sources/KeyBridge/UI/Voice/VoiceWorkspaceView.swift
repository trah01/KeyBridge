import SwiftUI

struct VoiceWorkspaceView: View {
    @ObservedObject var coordinator: AppCoordinator

    private var showSystemFnWarning: Bool {
        coordinator.voiceEnvironment.hasSystemFnConflict &&
            coordinator.config.voice.triggerKey.usesHardwareFnMapping &&
            !coordinator.voiceCoordinator.shouldNeutralizeRemoteVoiceF5
    }

    var body: some View {
        VStack(spacing: 0) {
            CompactToolbarHeader(title: L10n.tr("语音输入", "Voice Input")) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        StatusDot(state: coordinator.voiceActiveSource == .idle ? (coordinator.audioOutputReady ? .active : .warning) : .active)
                        Text(coordinator.voiceActiveSource == .idle ? coordinator.audioOutputStatus : coordinator.voiceActiveSource.statusText)
                            .font(DesignTokens.fontCaption)
                            .foregroundStyle(DesignTokens.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(DesignTokens.subtleSurface)
                    .clipShape(Capsule())

                    if !coordinator.config.voice.isRecommendedRemoteDefault {
                        Button {
                            coordinator.resetVoiceSettingsToRecommended()
                        } label: {
                            Label(L10n.tr("恢复默认", "Reset Defaults"), systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(CleanButtonStyle(variant: .secondary))
                        .help(L10n.tr("恢复为遥控器推荐的默认 Fn 按住说话与自动适配配置", "Reset to recommended remote voice defaults"))
                    }

                    Button {
                        coordinator.refreshAudioDevices()
                        coordinator.refreshPermissions()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                    .help(L10n.tr("刷新音频设备与输入法环境", "Refresh Audio & IME State"))

                    Button {
                        coordinator.playVoiceTestTone()
                    } label: {
                        Label(
                            coordinator.isPlayingTestTone
                                ? L10n.tr("播放中…", "Playing…")
                                : L10n.tr("发送测试音", "Play Test Tone"),
                            systemImage: "waveform.path"
                        )
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                    .disabled(!coordinator.audioOutputReady || coordinator.isPlayingTestTone)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spacingLG) {
                    if showSystemFnWarning || coordinator.voiceEnvironment.isSayAllRunning {
                        conflictNoticeCard
                    }
                    voiceToolAdaptCard
                    virtualAudioCard
                    voiceTriggerCard
                    macMicMonitorCard
                }
                .padding(DesignTokens.spacingLG)
            }
        }
        .background(DesignTokens.windowBackground)
    }

    private var conflictNoticeCard: some View {
        InsetGroupCard(title: L10n.tr("环境冲突提示", "Environment Notices")) {
            if showSystemFnWarning {
                SettingRow(
                    icon: "globe",
                    title: L10n.tr(
                        "系统「按下 🌐 键以」当前设为「\(coordinator.voiceEnvironment.systemFnUsageDescription)」",
                        "macOS Globe Key is assigned to \"\(coordinator.voiceEnvironment.systemFnUsageDescription)\""
                    ),
                    subtitle: L10n.tr(
                        "会导致点按只闪一下弹窗、长按不触发语音；建议在系统键盘设置中改为「不执行任何操作」",
                        "Set \"Press 🌐 key to\" -> \"Do Nothing\" in macOS Keyboard Settings so Hold-to-Talk works reliably"
                    )
                ) {
                    Button {
                        VoiceEnvironmentSnapshot.openSystemKeyboardSettings()
                    } label: {
                        Text(L10n.tr("打开键盘设置", "Keyboard Settings"))
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
                }
            }

            if showSystemFnWarning && coordinator.voiceEnvironment.isSayAllRunning {
                HairlineDivider()
            }

            if coordinator.voiceEnvironment.isSayAllRunning {
                SettingRow(
                    icon: "exclamationmark.triangle",
                    title: L10n.tr("检测到 SayAll 正在后台同时运行", "SayAll Is Running Simultaneously"),
                    subtitle: L10n.tr(
                        "两个软件同时争抢同一把遥控器的蓝牙语音通道会导致长按失灵，请退出其中一个",
                        "Quit SayAll so both apps do not compete for the same remote BLE voice service"
                    )
                ) {
                    KeyCapBadge(text: L10n.tr("需关闭其一", "Conflict"))
                }
            }
        }
    }

    private var voiceToolAdaptCard: some View {
        InsetGroupCard(title: L10n.tr("语音工具自动适配", "Voice Tool Adaptation")) {
            SettingRow(
                icon: "character.bubble",
                title: L10n.tr("目标语音输入工具", "Target Voice Tool"),
                subtitle: L10n.tr(
                    "当前生效：\(coordinator.voiceCoordinator.effectivePolicy.summaryText)",
                    "Active policy: \(coordinator.voiceCoordinator.effectivePolicy.summaryText)"
                )
            ) {
                Picker("", selection: Binding<VoiceToolMode>(
                    get: { coordinator.config.voice.voiceTool },
                    set: { mode in coordinator.mutateConfig { $0.voice.voiceTool = mode } }
                )) {
                    ForEach(VoiceToolMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }
        }
    }

    private var virtualAudioCard: some View {
        InsetGroupCard(title: L10n.tr("虚拟声卡输出", "Virtual Audio Output")) {
            SettingRow(
                icon: "speaker.wave.2",
                title: L10n.tr("输出声卡设备", "Output Audio Device"),
                subtitle: L10n.tr(
                    "遥控器语音写入虚拟声卡并自动作为输入法麦克风，系统输出保持蓝牙音箱/扬声器不变",
                    "Streams voice to virtual driver and syncs default mic while keeping system speaker output"
                )
            ) {
                Picker("", selection: Binding<String>(
                    get: { coordinator.config.voice.outputDeviceUID },
                    set: { uid in coordinator.mutateConfig { $0.voice.outputDeviceUID = uid } }
                )) {
                    Text(L10n.tr("未选择", "None")).tag("")
                    ForEach(coordinator.outputDevices) { device in
                        let suffix = device.isRecommendedVirtualDevice
                            ? L10n.tr(" (推荐)", " (Recommended)")
                            : ""
                        Text(device.name + suffix).tag(device.uid)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }

            HairlineDivider()

            SettingRow(
                icon: "speaker.plus",
                title: L10n.tr("输出增益音量", "Output Gain"),
                subtitle: L10n.tr("支持 20% – 300% 软件放大，改善轻声说话识别率", "20% – 300% software gain boost for quiet speech")
            ) {
                HStack(spacing: 10) {
                    Slider(
                        value: Binding(
                            get: { coordinator.config.voice.outputVolumePercent },
                            set: { value in coordinator.mutateConfig { $0.voice.outputVolumePercent = value } }
                        ),
                        in: 20...300,
                        step: 10
                    )
                    .frame(width: 170)

                    KeyCapBadge(text: "\(Int(coordinator.config.voice.outputVolumePercent))%")
                }
            }

            HairlineDivider()

            SettingRow(
                icon: "waveform",
                title: L10n.tr("实时声波电平", "Live Input Level"),
                subtitle: coordinator.voiceActiveSource == .idle
                    ? L10n.tr("按住遥控器语音键或键盘触发键查看实时输入电平", "Hold remote voice button or keyboard trigger to test audio")
                    : coordinator.voiceActiveSource.statusText
            ) {
                SegmentedAudioMeter(level: Double(coordinator.liveAudioLevel))
            }
        }
    }

    private var voiceTriggerCard: some View {
        SectionCard(
            title: L10n.tr("语音触发键与模式", "Voice Trigger Key & Mode"),
            trailing: AnyView(
                Picker("", selection: Binding<VoiceTriggerStyle>(
                    get: { coordinator.config.voice.triggerStyle },
                    set: { style in coordinator.mutateConfig { $0.voice.triggerStyle = style } }
                )) {
                    ForEach(VoiceTriggerStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 320)
            )
        ) {
            VoiceTriggerPickerView(currentKey: coordinator.config.voice.triggerKey) { newKey in
                coordinator.mutateConfig { $0.voice.triggerKey = newKey }
            }
        }
    }

    private var macMicMonitorCard: some View {
        InsetGroupCard(
            title: L10n.tr("本机麦克风与键盘监测", "Mac Microphone & Keyboard Monitor"),
            trailing: AnyView(
                HStack(spacing: 6) {
                    StatusDot(state: coordinator.voiceKeyMonitorRunning ? .active : .idle)
                    Text(
                        coordinator.voiceKeyMonitorRunning
                            ? L10n.tr("键盘触发监听中", "Monitoring Active")
                            : L10n.tr("监听未启用", "Monitor Off")
                    )
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)
                }
            )
        ) {
            SettingRow(
                icon: "mic",
                title: L10n.tr("启用本机麦克风直通虚拟声卡", "Enable Mac Mic Passthrough"),
                subtitle: L10n.tr("未拿遥控器时，直接用 Mac 麦克风向同一虚拟声卡喂音（遥控器收音时会自动优先避让）", "Stream Mac microphone to the same virtual audio device")
            ) {
                Toggle("", isOn: Binding(
                    get: { coordinator.config.voice.macMicEnabled },
                    set: { value in coordinator.mutateConfig { $0.voice.macMicEnabled = value } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            HairlineDivider()

            SettingRow(
                icon: "keyboard",
                title: L10n.tr("监测物理键盘语音触发键", "Monitor Keyboard Voice Trigger"),
                subtitle: L10n.tr(
                    "按下上方设定的 Fn / Cmd / Opt / Ctrl / Shift 或组合键时自动开启收音",
                    "Captures Mac mic when pressing Fn / Cmd / Opt / Ctrl / Shift or chord"
                )
            ) {
                Toggle("", isOn: Binding(
                    get: { coordinator.config.voice.keyboardVoiceMonitorEnabled },
                    set: { value in coordinator.mutateConfig { $0.voice.keyboardVoiceMonitorEnabled = value } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!coordinator.config.voice.macMicEnabled)
            }

            HairlineDivider()

            SettingRow(
                icon: "mic.badge.plus",
                title: L10n.tr("本机输入麦克风", "Physical Input Microphone"),
                subtitle: L10n.tr("选择用于键盘触发收音的物理音频输入设备", "Select hardware microphone used for keyboard/gamepad voice")
            ) {
                Picker("", selection: Binding<String>(
                    get: { coordinator.config.voice.macMicInputDeviceUID },
                    set: { uid in coordinator.mutateConfig { $0.voice.macMicInputDeviceUID = uid } }
                )) {
                    Text(L10n.tr("自动选择系统默认", "System Default")).tag("")
                    ForEach(coordinator.physicalInputDevices) { device in
                        Text(device.name).tag(device.uid)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }
        }
    }
}

private struct SegmentedAudioMeter: View {
    let level: Double
    private let segmentCount = 18

    var body: some View {
        let clamped = min(max(level, 0), 1)
        let activeBars = Int((clamped * Double(segmentCount)).rounded(.up))

        HStack(spacing: 3.5) {
            ForEach(0..<segmentCount, id: \.self) { index in
                let isLit = index < activeBars && clamped > 0.01
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isLit ? barColor(for: index) : DesignTokens.subtleSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(isLit ? Color.clear : DesignTokens.border.opacity(0.8), lineWidth: 0.5)
                    )
                    .frame(width: 6, height: 14)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(DesignTokens.subtleSurface.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .animation(.linear(duration: 0.06), value: activeBars)
    }

    private func barColor(for index: Int) -> Color {
        if index >= 15 {
            return DesignTokens.statusWarning
        }
        return DesignTokens.accent
    }
}
