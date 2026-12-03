import AppKit
import Foundation
import SwiftUI

enum ResolvedLanguage: String, Equatable {
    case zhHans = "zh-Hans"
    case en = "en"
}

enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case system
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.tr("跟随系统", "Follow System")
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> ResolvedLanguage {
        switch self {
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        case .system:
            guard let primary = preferredLanguages.first?.lowercased() else { return .zhHans }
            return primary.hasPrefix("zh") ? .zhHans : .en
        }
    }
}

enum AppearanceMode: String, CaseIterable, Codable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.tr("跟随系统", "System")
        case .light: return L10n.tr("浅色", "Light")
        case .dark: return L10n.tr("深色", "Dark")
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// 线程安全轻量双语本地化引擎（切换语言即刻生效，无需重启应用）。
enum L10n {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var currentResolved: ResolvedLanguage = AppLanguage.system.resolved()

    static func setLanguage(_ language: AppLanguage, preferredLanguages: [String] = Locale.preferredLanguages) {
        let next = language.resolved(preferredLanguages: preferredLanguages)
        lock.lock()
        currentResolved = next
        lock.unlock()
    }

    static var activeLanguage: ResolvedLanguage {
        lock.lock()
        defer { lock.unlock() }
        return currentResolved
    }

    static func tr(_ zh: String, _ en: String) -> String {
        activeLanguage == .en ? en : zh
    }

    static func tr(_ zh: String, _ en: String, language: ResolvedLanguage) -> String {
        language == .en ? en : zh
    }
}
