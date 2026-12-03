import AppKit
import ApplicationServices
import AVFoundation
import CoreBluetooth
import Foundation
import IOKit.hid

struct PermissionSnapshot: Equatable {
    var bluetooth: CBManagerAuthorization
    var inputMonitoring: Bool
    var accessibility: Bool
    var microphone: AVAuthorizationStatus

    static let initial = PermissionSnapshot(
        bluetooth: .notDetermined,
        inputMonitoring: false,
        accessibility: false,
        microphone: .notDetermined
    )
}

/// 异步权限探测器：所有 TCC 同步查询都在后台串行队列执行，绝不阻塞主线程。
final class PermissionMonitor: @unchecked Sendable {
    static let shared = PermissionMonitor()

    private let queue = DispatchQueue(label: "cn.trah.KeyBridge.permissions", qos: .userInitiated)
    private let lock = NSLock()
    private var isQuerying = false
    private var callbacks: [(PermissionSnapshot) -> Void] = []

    func fetch(_ completion: @escaping (PermissionSnapshot) -> Void) {
        let shouldStart: Bool
        lock.lock()
        callbacks.append(completion)
        shouldStart = !isQuerying
        if shouldStart { isQuerying = true }
        lock.unlock()

        guard shouldStart else { return }
        queue.async { [self] in
            drain()
        }
    }

    private func drain() {
        while true {
            lock.lock()
            let batch = callbacks
            callbacks.removeAll()
            if batch.isEmpty {
                isQuerying = false
                lock.unlock()
                return
            }
            lock.unlock()

            let snapshot = PermissionSnapshot(
                bluetooth: CBManager.authorization,
                inputMonitoring: IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted,
                accessibility: AXIsProcessTrusted(),
                microphone: AVCaptureDevice.authorizationStatus(for: .audio)
            )
            DispatchQueue.main.async {
                batch.forEach { $0(snapshot) }
            }
        }
    }

    static func requestAccessibilityPrompt() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func requestInputMonitoringPrompt() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    static func requestMicrophoneAccess(completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    static func openPrivacyPane(_ anchor: String) {
        let urlString = "x-apple.systempreferences:com.apple.preference.security?\(anchor)"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}
