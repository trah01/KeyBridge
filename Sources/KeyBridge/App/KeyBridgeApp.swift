import AppKit
import Combine
import Darwin
import SwiftUI

@main
enum KeyBridgeApp {
    @MainActor
    static func main() {
        guard SingleInstanceLock.shared.acquire() else {
            SingleInstanceLock.activateExistingInstance()
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = KeyBridgeAppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

/// 进程级单实例排他锁：防止多个 KeyBridge 进程同时争抢遥控器 BLE ATVV 连接与 HID 映射。
private final class SingleInstanceLock {
    static let shared = SingleInstanceLock()
    private var fileDescriptor: Int32 = -1

    func acquire() -> Bool {
        if fileDescriptor >= 0 { return true }
        let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = supportDir.appendingPathComponent("KeyBridge", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lockPath = dir.appendingPathComponent("instance.lock").path

        let fd = open(lockPath, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { return true }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 {
            _ = ftruncate(fd, 0)
            let pidText = "\(ProcessInfo.processInfo.processIdentifier)\n"
            _ = pidText.withCString { write(fd, $0, strlen($0)) }
            fileDescriptor = fd
            return true
        }
        close(fd)
        return false
    }

    static func activateExistingInstance() {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let bundleID = Bundle.main.bundleIdentifier ?? "cn.trah.KeyBridge"
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) where app.processIdentifier != currentPID {
            app.activate(options: [.activateAllWindows])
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
