import AVFoundation
import CoreBluetooth
import SwiftUI

struct DevicesWorkspaceView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        VStack(spacing: 0) {
            CompactToolbarHeader(title: L10n.tr("设备连接", "Devices")) {
                HStack(spacing: 8) {
                    Button {
                        coordinator.refreshPermissions()
                    } label: {
                        Label(L10n.tr("刷新权限", "Refresh Permissions"), systemImage: "checkmark.shield")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .secondary))

                    Button {
                        coordinator.reconnectRemote()
                    } label: {
                        Label(L10n.tr("重新连接遥控器", "Reconnect Remote"), systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(CleanButtonStyle(variant: .primary))
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: DesignTokens.spacingLG) {
                    remoteDeviceCard
                    unifiedGamepadCard
                    permissionsSection
                }
                .padding(DesignTokens.spacingLG)
                .animation(.easeInOut(duration: 0.18), value: coordinator.config.gamepad.enabled)
                .animation(.easeInOut(duration: 0.18), value: coordinator.config.remoteMappingEnabled)
            }
        }
        .background(DesignTokens.windowBackground)
    }

    // MARK: - 小米蓝牙语音遥控器

    private var remoteDeviceCard: some View {
        SectionCard(title: L10n.tr("小米蓝牙语音遥控器", "Xiaomi Voice Remote")) {
            HStack(spacing: 12) {
                IconBadgeTile(
                    systemImage: "av.remote",
                    highlighted: coordinator.remoteBLEState.isReady,
                    size: 36
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("Xiaomi RC001 / RC003 蓝牙语音遥控器", "Xiaomi RC001 / RC003 Bluetooth Voice Remote"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(DesignTokens.textPrimary)
                    Text(L10n.tr(
                        "自动接管 BLE ATVV 16kHz 语音流与 HID 全按键自定义映射",
                        "BLE ATVV 16kHz voice stream & full HID button remapping"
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

            HStack(spacing: 10) {
                if coordinator.remoteBLEState.showsDeviceStatus {
                    metricTile(
                        icon: "dot.radiowaves.left.and.right",
                        label: "蓝牙语音通道",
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
                    label: L10n.tr("设备电量", "Battery"),
                    value: coordinator.remoteBatteryPercent.map { "\($0)%" } ?? L10n.tr("连接后读取", "Pending"),
                    state: {
                        guard let bat = coordinator.remoteBatteryPercent else { return .idle }
                        return bat > 20 ? .active : .warning
                    }()
                )
            }
            .padding(.top, 4)

            if !coordinator.activeRemoteButtons.isEmpty {
                HStack(spacing: 8) {
                    Text(L10n.tr("实时按键监测", "Pressed"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textSecondary)
                    ForEach(Array(coordinator.activeRemoteButtons), id: \.id) { button in
                        KeyCapBadge(text: button.displayName, emphasized: true)
                    }
                    Spacer()
                }
                .padding(.top, 4)
            }
        }
    }

    // MARK: - 合并后的游戏手柄卡片（未启用时自动收起全部子项）

    private var unifiedGamepadCard: some View {
        InsetGroupCard(title: L10n.tr("游戏手柄", "Game Controllers")) {
            HStack(spacing: 12) {
                IconBadgeTile(
                    systemImage: "gamecontroller",
                    highlighted: coordinator.config.gamepad.enabled && !coordinator.connectedGamepads.isEmpty,
                    size: 34
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr(
                        "Xbox / PS5 DualSense / 标准蓝牙与有线手柄",
                        "Xbox / PS5 DualSense / Standard Bluetooth & USB Controllers"
                    ))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.textPrimary)

                    Text(L10n.tr(
                        "支持后台事件监听、PS5 触控板按键及双摇杆模拟鼠标与滚轮",
                        "Background input monitoring, PS5 touchpad click & dual-stick mouse/scroll"
                    ))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textTertiary)
                }
                Spacer(minLength: 12)
                HStack(spacing: 8) {
                    Text(L10n.tr("启用手柄映射", "Enable Gamepad"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textSecondary)
                    Toggle("", isOn: Binding(
                        get: { coordinator.config.gamepad.enabled },
                        set: { value in
                            withAnimation(.easeInOut(duration: 0.18)) {
                                coordinator.mutateConfig { $0.gamepad.enabled = value }
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if coordinator.config.gamepad.enabled {
                HairlineDivider(leadingInset: 14)

                // 在线手柄列表或等待连接状态
                VStack(alignment: .leading, spacing: 8) {
                    if coordinator.connectedGamepads.isEmpty {
                        HStack(spacing: 10) {
                            StatusDot(state: .idle)
                            Text(L10n.tr(
                                "当前未检测到在线手柄 — 通过系统蓝牙或 USB 连接 Xbox / PS5 手柄后自动识别",
                                "No controller connected — pair an Xbox or PS5 controller via Bluetooth or USB"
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
                        ForEach(coordinator.connectedGamepads) { pad in
                            HStack(spacing: 10) {
                                IconBadgeTile(systemImage: "gamecontroller", highlighted: true, size: 28)
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(pad.name)
                                        .font(DesignTokens.fontBodyMedium)
                                        .foregroundStyle(DesignTokens.textPrimary)
                                    Text(pad.productCategory)
                                        .font(DesignTokens.fontCaption)
                                        .foregroundStyle(DesignTokens.textTertiary)
                                }
                                Spacer()
                                KeyCapBadge(text: pad.style.displayName, emphasized: true)
                                if pad.hasTouchpad {
                                    KeyCapBadge(text: L10n.tr("触控板键", "Touchpad"))
                                }
                                if let battery = pad.batteryPercent {
                                    let batLabel = pad.isCharging
                                        ? L10n.tr("\(battery)% 充电中", "\(battery)% Charging")
                                        : "\(battery)%"
                                    KeyCapBadge(text: batLabel)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(DesignTokens.subtleSurface)
                            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusSM, style: .continuous))
                        }
                    }

                    if !coordinator.activeGamepadControls.isEmpty {
                        HStack(spacing: 8) {
                            Text(L10n.tr("实时按键监测", "Pressed"))
                                .font(DesignTokens.fontCaption)
                                .foregroundStyle(DesignTokens.textSecondary)
                            ForEach(Array(coordinator.activeGamepadControls), id: \.id) { ctl in
                                KeyCapBadge(
                                    text: ctl.displayName(style: coordinator.preferredGamepadStyle),
                                    emphasized: true
                                )
                            }
                            Spacer()
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                HairlineDivider()

                SettingRow(
                    icon: "cursorarrow.motionlines",
                    title: L10n.tr("左摇杆控制鼠标指针", "Left Stick Mouse Pointer"),
                    subtitle: L10n.tr("轻推微调、满推加速移动桌面光标", "Precision cursor movement with smooth acceleration")
                ) {
                    HStack(spacing: 12) {
                        if coordinator.config.gamepad.leftStickMouseEnabled {
                            Slider(
                                value: Binding(
                                    get: { coordinator.config.gamepad.mouseSensitivity },
                                    set: { val in coordinator.mutateConfig { $0.gamepad.mouseSensitivity = val } }
                                ),
                                in: 4...32,
                                step: 1
                            )
                            .frame(width: 120)
                            KeyCapBadge(text: "\(Int(coordinator.config.gamepad.mouseSensitivity))")
                        }

                        Toggle("", isOn: Binding(
                            get: { coordinator.config.gamepad.leftStickMouseEnabled },
                            set: { value in coordinator.mutateConfig { $0.gamepad.leftStickMouseEnabled = value } }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }

                HairlineDivider()

                SettingRow(
                    icon: "arrow.up.and.down.text.horizontal",
                    title: L10n.tr("右摇杆平滑滚动页面", "Right Stick Smooth Scroll"),
                    subtitle: L10n.tr("模拟触控板像素级连续上下左右滚动", "Continuous pixel-level vertical & horizontal scrolling")
                ) {
                    HStack(spacing: 12) {
                        if coordinator.config.gamepad.rightStickScrollEnabled {
                            Slider(
                                value: Binding(
                                    get: { coordinator.config.gamepad.scrollSensitivity },
                                    set: { val in coordinator.mutateConfig { $0.gamepad.scrollSensitivity = val } }
                                ),
                                in: 1...15,
                                step: 1
                            )
                            .frame(width: 120)
                            KeyCapBadge(text: "\(Int(coordinator.config.gamepad.scrollSensitivity))")
                        }

                        Toggle("", isOn: Binding(
                            get: { coordinator.config.gamepad.rightStickScrollEnabled },
                            set: { value in coordinator.mutateConfig { $0.gamepad.rightStickScrollEnabled = value } }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - 系统权限 2×2 矩阵

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.tr("系统权限状态", "macOS Permissions"))
                .font(DesignTokens.fontSectionTitle)
                .foregroundStyle(DesignTokens.textSecondary)
                .padding(.horizontal, 2)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                permissionCard(
                    icon: "keyboard.badge.eye",
                    title: L10n.tr("输入监控", "Input Monitoring"),
                    subtitle: L10n.tr("拦截遥控器原生键值与监听修饰键", "Read raw HID reports & modifier keys"),
                    granted: coordinator.permissions.inputMonitoring
                ) {
                    PermissionMonitor.requestInputMonitoringPrompt()
                    PermissionMonitor.openPrivacyPane("Privacy_ListenEvent")
                }

                permissionCard(
                    icon: "hand.point.up.left",
                    title: L10n.tr("辅助功能", "Accessibility"),
                    subtitle: L10n.tr("向目标软件注入自定义快捷键与鼠标事件", "Inject shortcuts & mouse events"),
                    granted: coordinator.permissions.accessibility
                ) {
                    PermissionMonitor.requestAccessibilityPrompt()
                    PermissionMonitor.openPrivacyPane("Privacy_Accessibility")
                }

                permissionCard(
                    icon: "antenna.radiowaves.left.and.right",
                    title: L10n.tr("蓝牙访问", "Bluetooth"),
                    subtitle: L10n.tr("连接小米遥控器 BLE 语音传输通道", "Connect Xiaomi BLE voice stream"),
                    granted: coordinator.permissions.bluetooth == .allowedAlways
                ) {
                    PermissionMonitor.openPrivacyPane("Privacy_Bluetooth")
                }

                permissionCard(
                    icon: "mic",
                    title: L10n.tr("麦克风访问", "Microphone"),
                    subtitle: L10n.tr("启用本机麦克风直通虚拟声卡时所需", "Required for Mac mic passthrough"),
                    granted: coordinator.permissions.microphone == .authorized
                ) {
                    PermissionMonitor.requestMicrophoneAccess { _ in
                        coordinator.refreshPermissions()
                    }
                }
            }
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

    private func permissionCard(
        icon: String,
        title: String,
        subtitle: String,
        granted: Bool,
        onRequest: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            IconBadgeTile(systemImage: icon, highlighted: granted, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DesignTokens.fontBodyMedium)
                    .foregroundStyle(DesignTokens.textPrimary)
                Text(subtitle)
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if granted {
                HStack(spacing: 4) {
                    StatusDot(state: .active)
                    Text(L10n.tr("已授权", "Granted"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DesignTokens.accent)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(DesignTokens.accentSurface)
                .clipShape(Capsule())
            } else {
                Button(L10n.tr("前往授权", "Grant"), action: onRequest)
                    .buttonStyle(CleanButtonStyle(variant: .secondary))
            }
        }
        .padding(12)
        .background(DesignTokens.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                .strokeBorder(DesignTokens.border, lineWidth: 1)
        )
        .shadow(color: DesignTokens.cardShadow, radius: 6, x: 0, y: 2)
    }
}
