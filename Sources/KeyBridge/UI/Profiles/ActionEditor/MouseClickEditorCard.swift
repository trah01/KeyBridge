import AppKit
import SwiftUI

/// 模拟鼠标点击与光标定位配置卡片（含窗口预设区域、拖拽取点画布与 3 秒倒计时屏幕/窗口取点）。
struct MouseClickEditorCard: View {
    enum TargetMode: String, CaseIterable, Identifiable {
        case currentCursor
        case windowRegion
        case windowRelative
        case screenPoint

        var id: String { rawValue }

        var title: String {
            switch self {
            case .currentCursor: return L10n.tr("当前光标", "Cursor")
            case .windowRegion: return L10n.tr("窗口区域", "Window Zone")
            case .windowRelative: return L10n.tr("窗口坐标", "Window %")
            case .screenPoint: return L10n.tr("屏幕坐标", "Screen XY")
            }
        }
    }

    @Binding var action: MappedAction

    @State private var clickDraft = MouseClickAction(kind: .leftClick, target: .windowRegion(.rightPane))
    @State private var targetMode: TargetMode = .windowRegion
    @State private var selectedRegion: WindowCursorRegion = .rightPane
    @State private var relX: Double = 0.65
    @State private var relY: Double = 0.50
    @State private var screenX: Double = 600
    @State private var screenY: Double = 400
    @State private var captureCountdown: Int? = nil
    @State private var captureTask: Task<Void, Never>? = nil
    @State private var captureNotice: String? = nil

    private var isClickApplied: Bool {
        if case .mouseClick = action { return true }
        return false
    }

    var body: some View {
        SectionCard(
            title: L10n.tr("点击与定位配置", "Click & Position Settings"),
            trailing: AnyView(
                Group {
                    if isClickApplied {
                        KeyCapBadge(text: clickDraft.summary, emphasized: true)
                    } else {
                        Button(L10n.tr("应用此点击动作", "Apply Click")) {
                            commitClickDraft()
                        }
                        .buttonStyle(CleanButtonStyle(variant: .tinted))
                    }
                }
            )
        ) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("操作类型", "Action Kind"))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(MouseClickKind.allCases) { kind in
                        ActionEditorChip(
                            title: kind.displayName,
                            icon: kind.systemImage,
                            selected: clickDraft.kind == kind
                        ) {
                            clickDraft.kind = kind
                            commitClickDraft()
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.tr("目标位置", "Target Location"))
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)

                Picker("", selection: $targetMode) {
                    ForEach(TargetMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: targetMode) { _, _ in
                    syncClickTargetFromUI()
                }

                switch targetMode {
                case .currentCursor:
                    Text(L10n.tr("直接在当前鼠标光标所在位置执行操作", "Acts directly at the current mouse cursor position"))
                        .font(DesignTokens.fontCaption)
                        .foregroundStyle(DesignTokens.textTertiary)

                case .windowRegion:
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(WindowCursorRegion.allCases) { region in
                            ActionEditorChip(
                                title: region.displayName,
                                icon: region.systemImage,
                                selected: selectedRegion == region
                            ) {
                                selectedRegion = region
                                syncClickTargetFromUI()
                            }
                        }
                    }

                case .windowRelative:
                    windowRelativePicker

                case .screenPoint:
                    screenPointPicker
                }
            }

            if clickDraft.kind != .moveOnly && targetMode != .currentCursor {
                Divider()
                HStack {
                    Text(L10n.tr("点击后恢复原光标位置", "Restore cursor position after click"))
                        .font(DesignTokens.fontBody)
                        .foregroundStyle(DesignTokens.textPrimary)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { clickDraft.restoreCursor },
                        set: { val in
                            clickDraft.restoreCursor = val
                            commitClickDraft()
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }
        }
        .onAppear { loadFromAction() }
        .onDisappear { cancelCapture() }
    }

    private var windowRelativePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(DesignTokens.subtleSurface)
                        Rectangle()
                            .fill(DesignTokens.border)
                            .frame(width: 1, height: proxy.size.height)
                            .offset(x: proxy.size.width * 0.24)
                        Circle()
                            .fill(DesignTokens.accent)
                            .frame(width: 10, height: 10)
                            .position(
                                x: max(5, min(proxy.size.width - 5, proxy.size.width * relX)),
                                y: max(5, min(proxy.size.height - 5, proxy.size.height * relY))
                            )
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(DesignTokens.borderStrong, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged { value in
                            relX = MouseTargetLocation.clampUnit(Double(value.location.x / max(1, proxy.size.width)))
                            relY = MouseTargetLocation.clampUnit(Double(value.location.y / max(1, proxy.size.height)))
                            syncClickTargetFromUI()
                        }
                    )
                }
                .frame(width: 150, height: 92)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text("X").font(DesignTokens.fontMono).foregroundStyle(DesignTokens.textSecondary)
                        Slider(value: $relX, in: 0...1)
                            .onChange(of: relX) { _, _ in syncClickTargetFromUI() }
                        KeyCapBadge(text: "\(Int((relX * 100).rounded()))%")
                    }
                    HStack(spacing: 6) {
                        Text("Y").font(DesignTokens.fontMono).foregroundStyle(DesignTokens.textSecondary)
                        Slider(value: $relY, in: 0...1)
                            .onChange(of: relY) { _, _ in syncClickTargetFromUI() }
                        KeyCapBadge(text: "\(Int((relY * 100).rounded()))%")
                    }
                    captureButton
                }
            }

            if let captureNotice {
                Text(captureNotice)
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.accent)
            }
        }
    }

    private var screenPointPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("X").font(DesignTokens.fontMono).foregroundStyle(DesignTokens.textSecondary)
                    TextField("X", value: $screenX, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                        .onChange(of: screenX) { _, _ in syncClickTargetFromUI() }
                }
                HStack(spacing: 6) {
                    Text("Y").font(DesignTokens.fontMono).foregroundStyle(DesignTokens.textSecondary)
                    TextField("Y", value: $screenY, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 82)
                        .onChange(of: screenY) { _, _ in syncClickTargetFromUI() }
                }
                Spacer()
                captureButton
            }
            if let captureNotice {
                Text(captureNotice)
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.accent)
            }
        }
    }

    private var captureButton: some View {
        Button {
            if captureCountdown != nil {
                cancelCapture()
            } else {
                startCaptureCountdown()
            }
        } label: {
            if let remaining = captureCountdown {
                Label(
                    L10n.tr("请切到目标窗口 (\(remaining)s)…", "Hover target (\(remaining)s)…"),
                    systemImage: "timer"
                )
            } else {
                Label(L10n.tr("3 秒后捕获光标位置", "Capture Cursor (3s)"), systemImage: "scope")
            }
        }
        .buttonStyle(CleanButtonStyle(variant: captureCountdown != nil ? .tinted : .secondary))
    }

    private func loadFromAction() {
        guard case .mouseClick(let existing) = action else { return }
        clickDraft = existing
        switch existing.target {
        case .currentCursor:
            targetMode = .currentCursor
        case .windowRegion(let region):
            targetMode = .windowRegion
            selectedRegion = region
        case .windowRelative(let x, let y):
            targetMode = .windowRelative
            relX = x
            relY = y
        case .screenPoint(let x, let y):
            targetMode = .screenPoint
            screenX = x
            screenY = y
        }
    }

    private func syncClickTargetFromUI() {
        switch targetMode {
        case .currentCursor:
            clickDraft.target = .currentCursor
        case .windowRegion:
            clickDraft.target = .windowRegion(selectedRegion)
        case .windowRelative:
            clickDraft.target = .windowRelative(x: relX, y: relY)
        case .screenPoint:
            clickDraft.target = .screenPoint(x: screenX, y: screenY)
        }
        commitClickDraft()
    }

    private func commitClickDraft() {
        action = .mouseClick(clickDraft)
    }

    private func startCaptureCountdown() {
        cancelCapture()
        captureNotice = nil
        captureCountdown = 3
        captureTask = Task { @MainActor in
            for remaining in stride(from: 3, through: 1, by: -1) {
                captureCountdown = remaining
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
            }
            captureCountdown = nil
            captureTask = nil
            if let captured = WindowGeometryService.captureCurrentCursorTarget() {
                relX = captured.relativeX
                relY = captured.relativeY
                screenX = captured.screenX.rounded()
                screenY = captured.screenY.rounded()
                syncClickTargetFromUI()
                let appLabel = captured.appName ?? L10n.tr("当前窗口", "Window")
                captureNotice = L10n.tr(
                    "已捕获 \(appLabel)：窗口 (\(Int((relX * 100).rounded()))%, \(Int((relY * 100).rounded()))%)",
                    "Captured \(appLabel): (\(Int((relX * 100).rounded()))%, \(Int((relY * 100).rounded()))%)"
                )
                NSSound.beep()
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    private func cancelCapture() {
        captureTask?.cancel()
        captureTask = nil
        captureCountdown = nil
    }
}
