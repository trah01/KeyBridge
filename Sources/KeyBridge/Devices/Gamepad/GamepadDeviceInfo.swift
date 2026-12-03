import Foundation
import GameController

struct GamepadDeviceInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let productCategory: String
    let style: GamepadStyle
    let batteryPercent: Int?
    let isCharging: Bool
    let hasTouchpad: Bool

    static func classifyStyle(
        vendorName: String?,
        productCategory: String,
        isDualSense: Bool,
        isDualShock: Bool
    ) -> GamepadStyle {
        if isDualSense || isDualShock {
            return .playStation
        }
        let combined = "\(vendorName ?? "") \(productCategory)".lowercased()
        if combined.contains("dualsense") || combined.contains("dualshock") || combined.contains("playstation") || combined.contains("ps5") || combined.contains("ps4") {
            return .playStation
        }
        if combined.contains("xbox") || combined.contains("microsoft") {
            return .xbox
        }
        return .generic
    }

    static func from(controller: GCController) -> GamepadDeviceInfo {
        let isDualSense = controller.physicalInputProfile is GCDualSenseGamepad
        let isDualShock = controller.physicalInputProfile is GCDualShockGamepad
        let style = classifyStyle(
            vendorName: controller.vendorName,
            productCategory: controller.productCategory,
            isDualSense: isDualSense,
            isDualShock: isDualShock
        )
        let name = (controller.vendorName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        } ?? controller.productCategory

        var percent: Int?
        var charging = false
        if let battery = controller.battery {
            if battery.batteryLevel >= 0 {
                percent = Int((battery.batteryLevel * 100).rounded())
            }
            charging = battery.batteryState == .charging
        }

        let identifier = "\(ObjectIdentifier(controller).hashValue)"
        return GamepadDeviceInfo(
            id: identifier,
            name: name,
            productCategory: controller.productCategory,
            style: style,
            batteryPercent: percent,
            isCharging: charging,
            hasTouchpad: isDualSense || isDualShock
        )
    }
}
