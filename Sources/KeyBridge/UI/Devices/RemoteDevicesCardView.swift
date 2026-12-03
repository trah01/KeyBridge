import SwiftUI

/// 设备连接页的遥控器卡片：汇总 Apple / Chrome / 小米在线遥控器、布局识别模式与信道指标。
struct RemoteDevicesCardView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        let resolution = coordinator.remoteLayoutResolution
        InsetGroupCard(title: L10n.tr("遥控器连接与布局识别", "Remotes & Layout Detection")) {
            headerRow
            HairlineDivider(leadingInset: 14)

            SettingRow(
                icon: "wand.and.stars",
                title: L10n.tr("布局识别模式", "Layout Detection"),
                subtitle: L10n.tr(
                    "自动识别已连接遥控器型号；识别不到时可手动指定布局方案",
                    "Auto-detect connected remote model or pick a layout manually"
                )
            ) {
                Picker("", selection: Binding<RemoteLayoutSelectionMode>(
                    get: { coordinator.config.remote.selectionMode },
                    set: { mode in coordinator.mutateConfig { $0.remote.selectionMode = mode } }
                )) {
                    ForEach(RemoteLayoutSelectionMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 196)
            }

            HairlineDivider()

            SettingRow(
                icon: coordinator.config.remote.manualLayout.systemImage,
                title: coordinator.config.remote.selectionMode == .auto
                    ? L10n.tr("回退 / 手动布局方案", "Fallback / Manual Layout")
                    : L10n.tr("当前手动布局方案", "Selected Layout Preset"),
                subtitle: coordinator.config.remote.manualLayout.layoutSummary
            ) {
                Picker("", selection: Binding<RemoteLayoutPreset>(
                    get: { coordinator.config.remote.manualLayout },
                    set: { preset in coordinator.mutateConfig { $0.remote.manualLayout = preset } }
                )) {
                    ForEach(RemoteLayoutPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }

            if coordinator.primaryRemoteLayout.brand == .apple ||
                coordinator.connectedRemotes.contains(where: { $0.brand == .apple }) {
                HairlineDivider()

                SettingRow(
                    icon: "hand.draw",
                    title: L10n.tr("Apple 触控面滑动手势", "Apple Touchpad Gestures"),
                    subtitle: L10n.tr(
                        "支持映射四向轻扫按键或触控面平滑滚动桌面页面",
                        "Map 4-way touchpad swipes or use continuous smooth scrolling"
                    )
                ) {
                    HStack(spacing: 10) {
                        if coordinator.config.remote.appleTouchpadMode == .smoothScroll ||
                            coordinator.config.remote.appleTouchpadMode == .mouseCursor {
                            Slider(
                                value: Binding(
                                    get: { coordinator.config.remote.touchpadScrollSensitivity },
                                    set: { val in coordinator.mutateConfig { $0.remote.touchpadScrollSensitivity = val } }
                                ),
                                in: 1...10,
                                step: 1
                            )
                            .frame(width: 92)
                            KeyCapBadge(text: "\(Int(coordinator.config.remote.touchpadScrollSensitivity))")
                        }
                        Picker("", selection: Binding<AppleTouchpadMode>(
                            get: { coordinator.config.remote.appleTouchpadMode },
                            set: { mode in coordinator.mutateConfig { $0.remote.appleTouchpadMode = mode } }
                        )) {
                            ForEach(AppleTouchpadMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 316)
                    }
                }
            }

            HairlineDivider(leadingInset: 14)

            VStack(alignment: .leading, spacing: 10) {
                connectedRemotesSection(status: resolution.status)
                metricsRow
                if !coordinator.activeRemoteButtons.isEmpty {
                    liveButtonsRow
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            IconBadgeTile(
                systemImage: coordinator.primaryRemoteLayout.systemImage,
                highlighted: coordinator.hasAnyConnectedRemote,
                size: 36
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.tr("Apple / Chrome / 小米蓝牙遥控器", "Apple / Chrome / Xiaomi Remotes"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.textPrimary)
                Text(L10n.tr(
                    "支持 Apple Siri Remote、Chrome / Chromecast 遥控器与小米 RC001/RC003",
                    "Supports Apple Siri Remote, Chrome / Chromecast & Xiaomi RC001/RC003"
                ))
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textTertiary)
            }
            Spacer()
            HStack(spacing: 8) {
                Text(L10n.tr("启用按键映射", "Button Mapping"))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)
                Toggle("", isOn: Binding(
                    get: { coordinator.config.remoteMappingEnabled },
                    set: { value in coordinator.mutateConfig { $0.remoteMappingEnabled = value } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private func connectedRemotesSection(status: RemoteRecognitionStatus) -> some View {
        if coordinator.connectedRemotes.isEmpty {
            HStack(spacing: 10) {
                StatusDot(state: .idle)
                Text(L10n.tr(
                    "未检测到已连接遥控器 — 请在系统蓝牙中配对 Apple / Chrome / 小米遥控器",
                    "No remote connected — pair Apple, Chrome, or Xiaomi remote in Bluetooth Settings"
                ))
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(DesignTokens.subtleSurface)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
        } else {
            ForEach(coordinator.connectedRemotes) { remote in
                HStack(spacing: 10) {
                    IconBadgeTile(
                        systemImage: remote.matchedPreset?.systemImage ?? remote.brand.systemImage,
                        highlighted: true,
                        size: 28
                    )
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(remote.name)
                            .font(DesignTokens.fontBodyMedium)
                            .foregroundStyle(DesignTokens.textPrimary)
                        Text(remote.matchedPreset?.displayName ?? L10n.tr("未识别具体型号 · 使用上方所选布局", "Model unrecognized · Using selected layout"))
                            .font(DesignTokens.fontCaption)
                            .foregroundStyle(DesignTokens.textTertiary)
                    }
                    Spacer()
                    KeyCapBadge(text: remote.brand.displayName, emphasized: remote.matchedPreset != nil)
                    KeyCapBadge(text: remote.transport.displayName)
                    if let battery = remote.batteryPercent {
                        KeyCapBadge(text: "\(battery)%")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(DesignTokens.subtleSurface)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
            }

            if case .autoUnidentified = status {
                HStack(spacing: 8) {
                    StatusDot(state: .warning)
                    Text(L10n.tr(
                        "当前遥控器未能自动匹配键位，请在上方「回退 / 手动布局方案」中选择对应布局",
                        "Remote layout could not be auto-detected; pick the matching preset above"
                    ))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.statusWarning)
                    Spacer()
                }
            }
        }
    }

    private var metricsRow: some View {
        HStack(spacing: 10) {
            if coordinator.remoteBLEState.showsDeviceStatus {
                metricTile(
                    icon: "dot.radiowaves.left.and.right",
                    label: L10n.tr("BLE 语音通道", "BLE Voice"),
                    value: coordinator.remoteBLEState.statusText,
                    state: coordinator.remoteBLEState.isReady ? .active : .warning
                )
            }
            metricTile(
                icon: "square.grid.3x3",
                label: L10n.tr("HID 按键通道", "HID Buttons"),
                value: coordinator.remoteHIDStatus,
                state: coordinator.remoteHIDReady ? .active : .idle
            )
            metricTile(
                icon: "battery.100",
                label: L10n.tr("遥控器电量", "Battery"),
                value: effectiveBatteryPercent.map { "\($0)%" } ?? L10n.tr("连接后读取", "Pending"),
                state: {
                    guard let bat = effectiveBatteryPercent else { return .idle }
                    return bat > 20 ? .active : .warning
                }()
            )
        }
    }

    private var effectiveBatteryPercent: Int? {
        coordinator.connectedRemotes.compactMap(\.batteryPercent).first ?? coordinator.remoteBatteryPercent
    }

    private var liveButtonsRow: some View {
        HStack(spacing: 8) {
            Text(L10n.tr("实时按键监测", "Pressed"))
                .font(DesignTokens.fontCaption)
                .foregroundStyle(DesignTokens.textSecondary)
            ForEach(Array(coordinator.activeRemoteButtons), id: \.id) { button in
                KeyCapBadge(
                    text: button.displayName(in: coordinator.primaryRemoteLayout),
                    emphasized: true
                )
            }
            Spacer()
        }
    }

    private func metricTile(
        icon: String,
        label: String,
        value: String,
        state: StatusDot.State
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.textTertiary)
                Text(label)
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textTertiary)
            }
            HStack(spacing: 6) {
                StatusDot(state: state)
                Text(value)
                    .font(DesignTokens.fontBodyMedium)
                    .foregroundStyle(DesignTokens.textPrimary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignTokens.subtleSurface)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous)
                .strokeBorder(DesignTokens.border.opacity(0.75), lineWidth: 1)
        )
    }
}
