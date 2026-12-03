import AppKit
import Combine
import Foundation

/// 菜单栏状态图标控制器：左键单击与右键单击统一弹出原生菜单（支持中英双语、快速切换方案、检查更新、查看设备状态与打开主窗口）。
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let coordinator: AppCoordinator
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var statusItem: NSStatusItem?
    private let statusMenu = NSMenu()
    private var cancellables = Set<AnyCancellable>()

    init(
        coordinator: AppCoordinator,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        super.init()
        setupStatusItem()
        observeChanges()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = Self.makeMatrixMenuBarIcon(voiceActive: false)
        }
        statusMenu.delegate = self
        item.menu = statusMenu
        statusItem = item
    }

    private func observeChanges() {
        coordinator.$voiceActiveSource
            .receive(on: RunLoop.main)
            .sink { [weak self] source in
                guard let button = self?.statusItem?.button else { return }
                button.image = Self.makeMatrixMenuBarIcon(voiceActive: source != .idle)
            }
            .store(in: &cancellables)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let openItem = NSMenuItem(
            title: L10n.tr("打开 KeyBridge 主窗口…", "Open KeyBridge Window…"),
            action: #selector(openSettingsAction),
            keyEquivalent: ","
        )
        openItem.target = self
        openItem.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        menu.addItem(openItem)

        menu.addItem(.separator())

        let remotePrefix = L10n.tr("遥控器：", "Remote: ")
        let remoteTitle: String
        if let first = coordinator.connectedRemotes.first {
            let names = coordinator.connectedRemotes.map(\.name).joined(separator: ", ")
            let batterySuffix = (first.batteryPercent ?? coordinator.remoteBatteryPercent).map { " (\($0)%)" } ?? ""
            remoteTitle = "\(remotePrefix)\(names)\(batterySuffix)"
        } else if coordinator.remoteHIDReady {
            remoteTitle = "\(remotePrefix)\(coordinator.remoteHIDStatus)"
        } else {
            remoteTitle = "\(remotePrefix)\(L10n.tr("未连接", "Disconnected"))"
        }
        let remoteStatus = NSMenuItem(title: remoteTitle, action: nil, keyEquivalent: "")
        remoteStatus.isEnabled = false
        remoteStatus.image = NSImage(systemSymbolName: "av.remote", accessibilityDescription: nil)
        menu.addItem(remoteStatus)

        if coordinator.shouldShowGamepadInUI {
            let padText = L10n.tr("手柄：", "Gamepad: ") + coordinator.connectedGamepads.map(\.name).joined(separator: ", ")
            let padStatus = NSMenuItem(title: padText, action: nil, keyEquivalent: "")
            padStatus.isEnabled = false
            padStatus.image = NSImage(systemSymbolName: "gamecontroller", accessibilityDescription: nil)
            menu.addItem(padStatus)
        }

        let voiceStatus = NSMenuItem(
            title: L10n.tr("语音触发键：", "Voice Trigger: ") + coordinator.config.voice.triggerKey.shortLabel,
            action: nil,
            keyEquivalent: ""
        )
        voiceStatus.isEnabled = false
        voiceStatus.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
        menu.addItem(voiceStatus)

        let mouseModeItem = NSMenuItem(
            title: L10n.tr("虚拟鼠标模式", "Virtual Mouse Mode"),
            action: #selector(toggleMouseModeAction),
            keyEquivalent: ""
        )
        mouseModeItem.target = self
        mouseModeItem.state = coordinator.isMouseModeActive ? .on : .off
        mouseModeItem.image = NSImage(systemSymbolName: "cursorarrow.motionlines", accessibilityDescription: nil)
        menu.addItem(mouseModeItem)

        menu.addItem(.separator())

        let profileHeader = NSMenuItem(title: L10n.tr("切换按键方案", "Switch Profile"), action: nil, keyEquivalent: "")
        profileHeader.isEnabled = false
        menu.addItem(profileHeader)

        for profile in coordinator.config.profiles {
            let suffix = profile.boundApps.first.map { " · \($0.displayName)" } ?? ""
            let item = NSMenuItem(
                title: profile.name + suffix,
                action: #selector(selectProfileFromMenu(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = profile.id
            item.state = profile.id == coordinator.activeProfileID ? .on : .off
            item.image = NSImage(systemSymbolName: profile.iconName, accessibilityDescription: nil)
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let openConfigItem = NSMenuItem(
            title: L10n.tr("打开按键配置文件 (keybindings.json)", "Open Keybindings File…"),
            action: #selector(openKeybindingsFileAction),
            keyEquivalent: ""
        )
        openConfigItem.target = self
        openConfigItem.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
        menu.addItem(openConfigItem)

        let reconnectItem = NSMenuItem(
            title: L10n.tr("重新连接遥控器", "Reconnect Remote"),
            action: #selector(reconnectAction),
            keyEquivalent: ""
        )
        reconnectItem.target = self
        reconnectItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(reconnectItem)

        let updateTitle = coordinator.updater.hasAvailableUpdate
            ? L10n.tr("发现新版本，前往更新…", "Update Available…")
            : L10n.tr("检查更新…", "Check for Updates…")
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(checkUpdateAction), keyEquivalent: "")
        updateItem.target = self
        updateItem.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        menu.addItem(updateItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.tr("退出 KeyBridge", "Quit KeyBridge"),
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    private static func makeMatrixMenuBarIcon(voiceActive: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            NSColor.labelColor.set()
            let strokeWidth: CGFloat = 1.6

            NSBezierPath(roundedRect: NSRect(x: 2, y: 2, width: 6, height: 6), xRadius: 1.6, yRadius: 1.6).fill()

            let topRight = NSBezierPath(roundedRect: NSRect(x: 10, y: 2, width: 6, height: 6), xRadius: 1.6, yRadius: 1.6)
            if voiceActive {
                topRight.fill()
            } else {
                topRight.lineWidth = strokeWidth
                topRight.stroke()
            }

            let bottomLeft = NSBezierPath(roundedRect: NSRect(x: 2, y: 10, width: 6, height: 6), xRadius: 1.6, yRadius: 1.6)
            bottomLeft.lineWidth = strokeWidth
            bottomLeft.stroke()

            NSBezierPath(roundedRect: NSRect(x: 10, y: 10, width: 6, height: 6), xRadius: 1.6, yRadius: 1.6).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "KeyBridge"
        return image
    }

    @objc private func selectProfileFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        coordinator.selectProfileManually(id, showHUD: true)
    }

    @objc private func toggleMouseModeAction() {
        coordinator.toggleMouseMode()
    }

    @objc private func openKeybindingsFileAction() {
        coordinator.openKeybindingsFile()
    }

    @objc private func reconnectAction() {
        coordinator.reconnectRemote()
    }

    @objc private func checkUpdateAction() {
        onOpenSettings()
        coordinator.updater.checkForUpdates(manual: true)
    }

    @objc private func openSettingsAction() {
        onOpenSettings()
    }

    @objc private func quitAction() {
        onQuit()
    }
}
