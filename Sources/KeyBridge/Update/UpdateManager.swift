import AppKit
import Combine
import Foundation

/// GitHub Releases 更新检测与应用内下载、校验、覆盖安装并自动重启管理器。
@MainActor
final class UpdateManager: ObservableObject {
    nonisolated static let githubOwner = "trah01"
    nonisolated static let githubRepo = "KeyBridge"
    nonisolated static let repositoryURL = URL(string: "https://github.com/trah01/KeyBridge")!
    nonisolated static let issuesURL = URL(string: "https://github.com/trah01/KeyBridge/issues")!
    nonisolated static let releasesURL = URL(string: "https://github.com/trah01/KeyBridge/releases")!
    nonisolated static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/trah01/KeyBridge/releases/latest")!

    @Published private(set) var state: UpdateState = .idle
    private var activeTask: Task<Void, Never>?

    var currentVersionString: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var currentBuildString: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    var currentVersion: SemanticVersion {
        SemanticVersion(raw: currentVersionString) ?? SemanticVersion(raw: "1.0.0")!
    }

    var hasAvailableUpdate: Bool {
        if case .available = state { return true }
        return false
    }

    func checkForUpdates(manual: Bool) {
        activeTask?.cancel()
        if manual {
            state = .checking
        }

        let localVersion = currentVersion
        let versionHeader = currentVersionString

        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let release = try await Self.fetchLatestRelease(userAgentVersion: versionHeader)
                guard !Task.isCancelled else { return }

                guard let release else {
                    if manual {
                        self.state = .upToDate(detail: L10n.tr(
                            "仓库暂未发布 Release，当前已是最新版本",
                            "No published GitHub Release yet; running latest version"
                        ))
                    }
                    return
                }

                guard !release.draft, let remoteVersion = SemanticVersion(raw: release.tagName) else {
                    if manual {
                        self.state = .upToDate(detail: nil)
                    }
                    return
                }

                if remoteVersion > localVersion {
                    let info = UpdateReleaseInfo(
                        version: remoteVersion,
                        tagName: release.tagName,
                        title: (release.name?.isEmpty == false ? release.name! : release.tagName),
                        notes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        htmlURL: release.htmlURL,
                        asset: release.preferredMacAsset()
                    )
                    self.state = .available(info)
                } else if manual {
                    self.state = .upToDate(detail: nil)
                }
            } catch {
                guard !Task.isCancelled else { return }
                AppLogger.shared.write("UPDATE check_failed error=\(error.localizedDescription)")
                if manual {
                    self.state = .failed(L10n.tr(
                        "检查更新失败：\(error.localizedDescription)",
                        "Update check failed: \(error.localizedDescription)"
                    ))
                }
            }
        }
    }

    func downloadAndInstall(_ info: UpdateReleaseInfo) {
        guard let asset = info.asset else {
            NSWorkspace.shared.open(info.htmlURL)
            return
        }

        activeTask?.cancel()
        state = .downloading(progress: 0.01, info: info)

        activeTask = Task { [weak self] in
            guard let self else { return }
            let stagingDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("KeyBridgeUpdate-\(UUID().uuidString)", isDirectory: true)

            do {
                try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
                let archiveURL = stagingDir.appendingPathComponent(asset.name)

                try await self.downloadAsset(
                    from: asset.browserDownloadURL,
                    expectedBytes: asset.size,
                    to: archiveURL,
                    info: info
                )
                guard !Task.isCancelled else { return }

                self.state = .installing(version: info.tagName)
                let extractedAppURL = try await Task.detached(priority: .userInitiated) {
                    try Self.extractAndVerifyApp(archiveURL: archiveURL, stagingDir: stagingDir)
                }.value

                try self.replaceRunningAppAndRelaunch(stagedAppURL: extractedAppURL, stagingDir: stagingDir, info: info)
            } catch {
                try? FileManager.default.removeItem(at: stagingDir)
                guard !Task.isCancelled else { return }
                AppLogger.shared.write("UPDATE install_failed error=\(error.localizedDescription)")
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    func openRepository() {
        NSWorkspace.shared.open(Self.repositoryURL)
    }

    func openReleasesPage() {
        NSWorkspace.shared.open(Self.releasesURL)
    }

    func openIssuesPage() {
        NSWorkspace.shared.open(Self.issuesURL)
    }

    // MARK: - 网络请求与流式下载

    private nonisolated static func fetchLatestRelease(userAgentVersion: String) async throws -> GitHubReleaseDTO? {
        var request = URLRequest(url: latestReleaseAPIURL)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("KeyBridge/\(userAgentVersion)", forHTTPHeaderField: "User-Agent")

        var lastError: Error?
        for attempt in 1...2 {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw NSError(domain: "KeyBridgeUpdate", code: -1, userInfo: [
                        NSLocalizedDescriptionKey: L10n.tr("无效的服务器响应", "Invalid server response")
                    ])
                }
                if http.statusCode == 404 {
                    return nil
                }
                guard (200...299).contains(http.statusCode) else {
                    throw NSError(domain: "KeyBridgeUpdate", code: http.statusCode, userInfo: [
                        NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"
                    ])
                }
                return try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
            } catch {
                lastError = error
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                }
            }
        }
        throw lastError ?? URLError(.cannotConnectToHost)
    }

    private func downloadAsset(
        from url: URL,
        expectedBytes: Int,
        to destination: URL,
        info: UpdateReleaseInfo
    ) async throws {
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue("KeyBridge/\(currentVersionString)", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "KeyBridgeUpdate", code: -2, userInfo: [
                NSLocalizedDescriptionKey: L10n.tr("下载安装包失败", "Failed to download update archive")
            ])
        }

        let total = max(Int64(expectedBytes), response.expectedContentLength)
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var received: Int64 = 0
        var lastReportedProgress: Double = 0

        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if total > 0 {
                    let progress = min(0.98, Double(received) / Double(total))
                    if progress - lastReportedProgress >= 0.02 {
                        lastReportedProgress = progress
                        self.state = .downloading(progress: progress, info: info)
                    }
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
        }
        self.state = .downloading(progress: 1.0, info: info)
    }

    // MARK: - 解包、签名校验与原子替换重启

    private nonisolated static func extractAndVerifyApp(archiveURL: URL, stagingDir: URL) throws -> URL {
        let unpackDir = stagingDir.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: unpackDir, withIntermediateDirectories: true)

        let lower = archiveURL.lastPathComponent.lowercased()
        if lower.hasSuffix(".zip") {
            try runTool("/usr/bin/ditto", arguments: ["-x", "-k", archiveURL.path, unpackDir.path])
        } else if lower.hasSuffix(".dmg") {
            let mountDir = stagingDir.appendingPathComponent("mnt", isDirectory: true)
            try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)
            try runTool("/usr/bin/hdiutil", arguments: ["attach", "-nobrowse", "-readonly", "-mountpoint", mountDir.path, archiveURL.path])
            defer {
                _ = try? runTool("/usr/bin/hdiutil", arguments: ["detach", mountDir.path, "-force"])
            }
            guard let dmgApp = findAppBundle(in: mountDir) else {
                throw updateError(L10n.tr("磁盘映像中未找到 KeyBridge.app", "KeyBridge.app not found in DMG"))
            }
            let copied = unpackDir.appendingPathComponent("KeyBridge.app", isDirectory: true)
            try runTool("/usr/bin/ditto", arguments: [dmgApp.path, copied.path])
        } else {
            throw updateError(L10n.tr("不支持的更新包格式", "Unsupported archive format"))
        }

        guard let appURL = findAppBundle(in: unpackDir) else {
            throw updateError(L10n.tr("解压后未找到应用包", "Application bundle not found after extraction"))
        }
        let bundleID = Bundle(url: appURL)?.bundleIdentifier
        guard bundleID == "cn.trah.KeyBridge" else {
            throw updateError(L10n.tr("安装包标识校验不匹配", "Bundle identifier mismatch in update archive"))
        }
        try runTool("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", appURL.path])
        return appURL
    }

    private func replaceRunningAppAndRelaunch(
        stagedAppURL: URL,
        stagingDir: URL,
        info: UpdateReleaseInfo
    ) throws {
        let currentBundleURL = Bundle.main.bundleURL
        let parentDir = currentBundleURL.deletingLastPathComponent()

        guard currentBundleURL.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: parentDir.path)
        else {
            state = .downloadedManualInstall(fileURL: stagedAppURL, info: info)
            NSWorkspace.shared.activateFileViewerSelecting([stagedAppURL])
            return
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        PID=\(pid)
        TARGET="$1"
        STAGED="$2"
        STAGE_ROOT="$3"
        for _ in $(seq 1 40); do
          if ! kill -0 "$PID" 2>/dev/null; then break; fi
          sleep 0.2
        done
        rm -rf "$TARGET"
        mv "$STAGED" "$TARGET"
        /usr/bin/xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
        /usr/bin/open "$TARGET"
        rm -rf "$STAGE_ROOT"
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-c", script, "kb-updater", currentBundleURL.path, stagedAppURL.path, stagingDir.path]
        try proc.run()

        AppLogger.shared.write("UPDATE relaunching target=\(currentBundleURL.path) version=\(info.tagName)")
        NSApp.terminate(nil)
    }

    private nonisolated static func findAppBundle(in root: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        for case let url as URL in enumerator {
            if url.pathExtension == "app" {
                return url
            }
        }
        return nil
    }

    @discardableResult
    private nonisolated static func runTool(_ path: String, arguments: [String]) throws -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        proc.standardOutput = Pipe()
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errMsg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw updateError(errMsg.isEmpty ? "Command failed (\(path))" : errMsg)
        }
        return proc.terminationStatus
    }

    private nonisolated static func updateError(_ message: String) -> NSError {
        NSError(domain: "KeyBridgeUpdate", code: -10, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
