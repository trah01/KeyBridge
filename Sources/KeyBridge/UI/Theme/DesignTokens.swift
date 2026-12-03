import AppKit
import SwiftUI

/// 严格遵循纯白亮色 / 近黑暗色、无渐变、无紫色、无深绿/浅绿背景、无 emoji 规范，融入 Apple HIG 与 Fluent 细腻光影层次。
enum DesignTokens {
    // 表面色：亮色统一纯白底面，暗色近黑中性底面
    static let windowBackground = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedWhite: 1.0, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.059, green: 0.067, blue: 0.082, alpha: 1.0)
    ))
    static let sidebarBackground = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.965, green: 0.969, blue: 0.978, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.082, green: 0.090, blue: 0.110, alpha: 1.0)
    ))
    static let cardBackground = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedWhite: 1.0, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.098, green: 0.108, blue: 0.132, alpha: 1.0)
    ))
    static let subtleSurface = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.957, green: 0.963, blue: 0.974, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.133, green: 0.145, blue: 0.175, alpha: 1.0)
    ))
    static let hoverSurface = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.973, green: 0.978, blue: 0.986, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.122, green: 0.135, blue: 0.165, alpha: 1.0)
    ))
    static let keycapSurface = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedWhite: 1.0, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.150, green: 0.165, blue: 0.198, alpha: 1.0)
    ))

    // 边框与分割线
    static let border = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.894, green: 0.904, blue: 0.922, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.176, green: 0.192, blue: 0.227, alpha: 1.0)
    ))
    static let divider = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.925, green: 0.933, blue: 0.947, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.153, green: 0.168, blue: 0.200, alpha: 1.0)
    ))
    static let borderStrong = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.796, green: 0.816, blue: 0.851, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.255, green: 0.278, blue: 0.325, alpha: 1.0)
    ))

    // 文字色
    static let textPrimary = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.082, green: 0.094, blue: 0.118, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.949, green: 0.957, blue: 0.973, alpha: 1.0)
    ))
    static let textSecondary = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.365, green: 0.396, blue: 0.451, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.620, green: 0.655, blue: 0.718, alpha: 1.0)
    ))
    static let textTertiary = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.537, green: 0.569, blue: 0.624, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.447, green: 0.482, blue: 0.545, alpha: 1.0)
    ))

    // 强调色（克制系统蓝）
    static let accent = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.059, green: 0.424, blue: 0.741, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.278, green: 0.620, blue: 0.961, alpha: 1.0)
    ))
    static let accentSurface = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.933, green: 0.963, blue: 0.992, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.102, green: 0.173, blue: 0.259, alpha: 1.0)
    ))
    static let accentBorder = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.667, green: 0.812, blue: 0.949, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.208, green: 0.400, blue: 0.608, alpha: 1.0)
    ))
    static let accentFlashSurface = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.812, green: 0.902, blue: 0.988, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.145, green: 0.278, blue: 0.435, alpha: 1.0)
    ))

    // 语义状态色
    static let statusReady = accent
    static let statusWarning = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.745, green: 0.459, blue: 0.016, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.953, green: 0.686, blue: 0.224, alpha: 1.0)
    ))
    static let statusError = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedRed: 0.784, green: 0.169, blue: 0.196, alpha: 1.0),
        dark: NSColor(calibratedRed: 0.953, green: 0.376, blue: 0.392, alpha: 1.0)
    ))

    // 卡片微阴影色（亮色轻柔、暗色深邃，纯色无渐变）
    static let cardShadow = Color(nsColor: adaptiveColor(
        light: NSColor(calibratedWhite: 0.0, alpha: 0.04),
        dark: NSColor(calibratedWhite: 0.0, alpha: 0.24)
    ))

    // 统一间距与圆角
    static let spacingXS: CGFloat = 6
    static let spacingSM: CGFloat = 10
    static let spacingMD: CGFloat = 14
    static let spacingLG: CGFloat = 22

    static let radiusSM: CGFloat = 7
    static let radiusMD: CGFloat = 10
    static let radiusLG: CGFloat = 13

    // 统一无衬线字体规范
    static let fontPageTitle = Font.system(size: 16, weight: .semibold)
    static let fontSectionTitle = Font.system(size: 12.5, weight: .semibold)
    static let fontBody = Font.system(size: 13, weight: .regular)
    static let fontBodyMedium = Font.system(size: 13, weight: .medium)
    static let fontCaption = Font.system(size: 11.5, weight: .regular)
    static let fontMono = Font.system(size: 11.5, weight: .medium, design: .monospaced)

    private static func adaptiveColor(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }
}
