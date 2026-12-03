import Foundation

enum RemoteConnectionState: Equatable {
    case stopped
    case bluetoothUnavailable(String)
    case scanning
    case connecting
    case initializing
    case ready(name: String, identifier: UUID)
    case reconnecting
    case failed(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var showsDeviceStatus: Bool {
        switch self {
        case .ready, .bluetoothUnavailable, .failed: return true
        case .stopped, .scanning, .connecting, .initializing, .reconnecting: return false
        }
    }

    var statusText: String {
        switch self {
        case .stopped: return L10n.tr("未启动", "Stopped")
        case .bluetoothUnavailable(let reason): return reason
        case .scanning: return L10n.tr("正在搜索遥控器…", "Scanning for remote…")
        case .connecting: return L10n.tr("正在连接…", "Connecting…")
        case .initializing: return L10n.tr("正在初始化语音通道…", "Initializing voice channel…")
        case .ready(let name, _): return L10n.tr("已连接 · \(name)", "Connected · \(name)")
        case .reconnecting: return L10n.tr("正在重新连接…", "Reconnecting…")
        case .failed(let message): return message
        }
    }
}

enum RemoteBLECandidatePolicy {
    private static let acceptedNames: Set<String> = [
        "mi rc",
        "xiaomi bluetooth remote 2 pro",
        "小米蓝牙语音遥控器",
        "xiaomi rc",
        "chromecast",
        "chromecast remote",
        "chromecast 遥控器",
        "google tv remote",
        "google tv streamer remote",
        "remote g10",
        "remoteg10",
        "g10",
        "g9n9n",
    ]
    private static let rejectedNames: Set<String> = []

    static func isAccepted(name: String?, advertisedName: String?, hasATVVService: Bool) -> Bool {
        let candidateName = advertisedName ?? name
        if isRejectedName(candidateName) { return false }
        if let normalized = candidateName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           acceptedNames.contains(normalized) {
            return true
        }
        return hasATVVService
    }

    static func isRejectedName(_ name: String?) -> Bool {
        guard let name else { return false }
        let normalized = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        return rejectedNames.contains(normalized)
    }
}

/// 调度物理语音键按下后的主机主动 `0x0C` 兜底唤醒与松手后丢 `0x00` 停止包的防锁死看门狗。
final class RemoteVoiceEdgeWatchdog {
    private(set) var isPhysicalVoiceHeld = false
    private var hostMicOpenItem: DispatchWorkItem?
    private var postReleaseStopItem: DispatchWorkItem?

    func cancelAll() {
        hostMicOpenItem?.cancel(); hostMicOpenItem = nil
        postReleaseStopItem?.cancel(); postReleaseStopItem = nil
    }

    func cancelHostMicOpen() {
        hostMicOpenItem?.cancel(); hostMicOpenItem = nil
    }

    func cancelPostReleaseStop() {
        postReleaseStopItem?.cancel(); postReleaseStopItem = nil
    }

    func handleEdge(
        pressed: Bool,
        isReady: Bool,
        isStreaming: Bool,
        onProactiveOpenDue: @escaping () -> Void,
        onPostReleaseCheckDue: @escaping () -> Void
    ) {
        isPhysicalVoiceHeld = pressed
        cancelAll()
        if pressed {
            guard isReady else { return }
            let item = DispatchWorkItem { [weak self] in
                guard self?.isPhysicalVoiceHeld == true else { return }
                onProactiveOpenDue()
            }
            hostMicOpenItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: item)
        } else if isStreaming {
            let item = DispatchWorkItem { [weak self] in
                guard self?.isPhysicalVoiceHeld == false else { return }
                onPostReleaseCheckDue()
            }
            postReleaseStopItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.15, execute: item)
        }
    }
}
