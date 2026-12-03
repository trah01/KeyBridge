import AppKit
import CoreGraphics
import SwiftUI

private final class NonActivatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 管理输入法风格的悬浮方案切换窗口：不抢占前台焦点、自动对齐前台应用所在屏幕居中、支持定时自动隐藏。
@MainActor
final class HUDWindowController {
    var onSelectProfile: (UUID) -> Void = { _ in }

    private var panel: NonActivatingHUDPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var hideWorkItem: DispatchWorkItem?
    private var appearanceMode: AppearanceMode = .system
    private(set) var isVisible = false
    private(set) var isInteractiveSwitcherVisible = false

    func applyAppearance(_ mode: AppearanceMode) {
        appearanceMode = mode
        panel?.appearance = mode.nsAppearance
    }

    func show(_ presentation: ProfileHUDPresentation, duration: TimeInterval) {
        let root = ProfileSwitcherHUDView(presentation: presentation) { [weak self] profileID in
            self?.onSelectProfile(profileID)
            self?.dismiss()
        }
        present(root, compact: presentation.isCompactToast, duration: duration)
    }

    func showVoiceDisconnected() {
        showStatusToast(
            title: L10n.tr("语音尚未连接", "Voice is not connected"),
            subtitle: nil,
            systemImage: "mic.slash",
            emphasized: false,
            duration: 2.0
        )
    }

    func showStatusToast(
        title: String,
        subtitle: String?,
        systemImage: String,
        emphasized: Bool = true,
        duration: TimeInterval = 1.6
    ) {
        let toast = HStack(spacing: 10) {
            IconBadgeTile(systemImage: systemImage, highlighted: emphasized, size: 24)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DesignTokens.textPrimary)
            if let subtitle, !subtitle.isEmpty {
                Rectangle()
                    .fill(DesignTokens.border)
                    .frame(width: 1, height: 14)
                Text(subtitle)
                    .font(DesignTokens.fontCaption)
                    .foregroundStyle(DesignTokens.textSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(DesignTokens.windowBackground)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.radiusMD, style: .continuous)
                .strokeBorder(DesignTokens.borderStrong, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.16), radius: 14, x: 0, y: 4)
        .padding(10)
        present(toast, compact: true, duration: duration)
    }

    private func present<Content: View>(_ content: Content, compact: Bool, duration: TimeInterval) {
        hideWorkItem?.cancel()
        guard let screen = Self.preferredScreen() ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let host = ensureHostingView()
        host.rootView = AnyView(content.preferredColorScheme(appearanceMode.colorScheme))
        host.layoutSubtreeIfNeeded()

        var size = host.fittingSize
        size.width = min(max(size.width, 200), min(420, screen.visibleFrame.width - 40))
        size.height = min(max(size.height, 48), screen.visibleFrame.height - 80)

        let panel = ensurePanel()
        panel.ignoresMouseEvents = compact
        panel.setContentSize(size)
        host.frame = NSRect(origin: .zero, size: size)

        let visible = screen.visibleFrame
        let x = visible.midX - size.width / 2
        let y: CGFloat = compact
            ? visible.maxY - size.height - 36
            : visible.midY - size.height / 2 + 24

        panel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        isVisible = true
        isInteractiveSwitcherVisible = !compact

        let item = DispatchWorkItem { [weak self] in
            self?.dismiss()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, duration), execute: item)
    }

    func dismiss() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        isVisible = false
        isInteractiveSwitcherVisible = false
        panel?.orderOut(nil)
    }

    private func ensureHostingView() -> NSHostingView<AnyView> {
        if let hostingView { return hostingView }
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        host.autoresizingMask = [.width, .height]
        hostingView = host
        return host
    }

    private func ensurePanel() -> NonActivatingHUDPanel {
        if let panel { return panel }
        let panel = NonActivatingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 110),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.isMovable = false

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 110))
        container.autoresizingMask = [.width, .height]
        let host = ensureHostingView()
        host.frame = container.bounds
        container.addSubview(host)
        panel.contentView = container
        panel.appearance = appearanceMode.nsAppearance
        self.panel = panel
        return panel
    }

    /// 优先显示在前台活动应用窗口所占据面积最大的屏幕上（多屏环境体验自然）。
    private static func preferredScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard screens.count > 1,
              let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else {
            return NSScreen.main ?? screens.first
        }

        let displayRects: [(NSScreen, CGRect)] = screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else {
                return nil
            }
            return (screen, CGDisplayBounds(id))
        }

        var best: (screen: NSScreen, area: CGFloat)?
        for info in windows {
            guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == frontPID,
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  rect.width > 1, rect.height > 1
            else { continue }
            for (screen, displayRect) in displayRects {
                let hit = displayRect.intersection(rect)
                guard !hit.isNull, !hit.isEmpty else { continue }
                let area = hit.width * hit.height
                if area > (best?.area ?? 0) {
                    best = (screen, area)
                }
            }
        }
        return best?.screen ?? NSScreen.main ?? screens.first
    }
}
