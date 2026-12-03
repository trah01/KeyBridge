import AppKit
import Combine
import SwiftUI

@main
enum KeyBridgeApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = KeyBridgeAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

@MainActor
final class KeyBridgeAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let coordinator = AppCoordinator()
    private var menuBarController: MenuBarController?
    private var mainWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppLogger.shared.write("APP launched")
        coordinator.start()
        applyAppearanceAndDockPolicy(coordinator.config)

        coordinator.$config
            .receive(on: RunLoop.main)
            .sink { [weak self] cfg in
                self?.applyAppearanceAndDockPolicy(cfg)
            }
            .store(in: &cancellables)

        menuBarController = MenuBarController(
            coordinator: coordinator,
            onOpenSettings: { [weak self] in self?.showMainWindow() },
            onQuit: { NSApp.terminate(nil) }
        )
        showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.shutdown()
        AppLogger.shared.write("APP terminated")
    }

    func showMainWindow() {
        if mainWindow == nil {
            let rootView = MainWindowView(coordinator: coordinator)
            let hosting = NSHostingController(rootView: rootView)
            let window = NSWindow(contentViewController: hosting)
            window.title = "KeyBridge"
            window.setContentSize(NSSize(width: 980, height: 680))
            window.minSize = NSSize(width: 880, height: 600)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = false
            window.appearance = coordinator.config.appearanceMode.nsAppearance
            window.center()
            window.isReleasedWhenClosed = false
            window.delegate = self
            mainWindow = window
        }
        NSApp.setActivationPolicy(.regular)
        mainWindow?.appearance = coordinator.config.appearanceMode.nsAppearance
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        coordinator.setKeyListening(false)
        if !coordinator.config.showDockIcon {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        coordinator.setKeyListening(false)
    }

    private func applyAppearanceAndDockPolicy(_ config: AppConfig) {
        let nsAppAppearance = config.appearanceMode.nsAppearance
        NSApp.appearance = nsAppAppearance
        mainWindow?.appearance = nsAppAppearance
        coordinator.hudController.applyAppearance(config.appearanceMode)

        if config.showDockIcon {
            NSApp.setActivationPolicy(.regular)
        } else if mainWindow?.isVisible != true {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
