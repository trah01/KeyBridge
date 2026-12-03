import AppKit
import Foundation

struct FrontmostAppInfo: Equatable {
    let bundleIdentifier: String
    let displayName: String
}

/// 监听 macOS 前台活动应用变更，驱动按键方案自动识别切换。
final class FrontmostAppMonitor {
    var onFrontmostAppChanged: (FrontmostAppInfo) -> Void = { _ in }

    private var observer: NSObjectProtocol?
    private(set) var currentApp: FrontmostAppInfo?

    func start() {
        stop()
        if let front = NSWorkspace.shared.frontmostApplication,
           let info = Self.makeInfo(from: front) {
            currentApp = info
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let info = Self.makeInfo(from: app)
            else { return }
            guard info != self.currentApp else { return }
            self.currentApp = info
            self.onFrontmostAppChanged(info)
        }
    }

    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }

    private static func makeInfo(from app: NSRunningApplication) -> FrontmostAppInfo? {
        guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty else { return nil }
        let name = app.localizedName ?? bundleID
        return FrontmostAppInfo(bundleIdentifier: bundleID, displayName: name)
    }

    deinit { stop() }
}

/// 扫描本机已安装的 macOS 应用程序（用于方案绑定软件 & 打开应用动作选择）。
enum InstalledAppScanner {
    static func scanInstalledApps() -> [AppBinding] {
        let fm = FileManager.default
        let searchRoots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        ]
        var byBundleID: [String: AppBinding] = [:]

        for root in searchRoots {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let url as URL in enumerator {
                guard url.pathExtension.lowercased() == "app" else { continue }
                guard let bundle = Bundle(url: url),
                      let bundleID = bundle.bundleIdentifier,
                      !bundleID.isEmpty
                else { continue }
                let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                byBundleID[bundleID] = AppBinding(
                    bundleIdentifier: bundleID,
                    displayName: displayName,
                    applicationPath: url.path
                )
            }
        }

        // 也纳入当前正在运行的普通 GUI 应用（例如位于自定义目录的开发工具）。
        for running in NSWorkspace.shared.runningApplications where running.activationPolicy == .regular {
            guard let bundleID = running.bundleIdentifier,
                  byBundleID[bundleID] == nil
            else { continue }
            byBundleID[bundleID] = AppBinding(
                bundleIdentifier: bundleID,
                displayName: running.localizedName ?? bundleID,
                applicationPath: running.bundleURL?.path
            )
        }

        return byBundleID.values.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }
}
