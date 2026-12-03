import Foundation

/// 语义化版本号解析与比较（兼容 `v1.2.3`、`1.2`、`1.2.3-beta.1` 等 GitHub Tag）。
struct SemanticVersion: Comparable, Equatable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: String?

    init?(raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }

        let parts = cleaned.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard let core = parts.first, !core.isEmpty else { return nil }
        let nums = core.split(separator: ".").compactMap { Int($0) }
        let rawSegments = core.split(separator: ".")
        guard nums.count == rawSegments.count, (1...3).contains(nums.count) else { return nil }

        self.major = nums[0]
        self.minor = nums.count > 1 ? nums[1] : 0
        self.patch = nums.count > 2 ? nums[2] : 0
        if parts.count > 1, !parts[1].isEmpty {
            self.prerelease = String(parts[1])
        } else {
            self.prerelease = nil
        }
    }

    var description: String {
        if let prerelease {
            return "\(major).\(minor).\(patch)-\(prerelease)"
        }
        return "\(major).\(minor).\(patch)"
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil): return false
        case (.some, nil): return true // 预发布版低于正式版
        case (nil, .some): return false
        case (.some(let lp), .some(let rp)):
            return lp.localizedStandardCompare(rp) == .orderedAscending
        }
    }
}

struct GitHubReleaseAssetDTO: Decodable, Equatable {
    let name: String
    let size: Int
    let browserDownloadURL: URL

    enum CodingKeys: String, CodingKey {
        case name
        case size
        case browserDownloadURL = "browser_download_url"
    }
}

struct GitHubReleaseDTO: Decodable, Equatable {
    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: URL
    let draft: Bool
    let prerelease: Bool
    let publishedAt: String?
    let assets: [GitHubReleaseAssetDTO]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case publishedAt = "published_at"
        case assets
    }

    /// 优先挑选适用于当前架构或通用 macOS 的 `.zip` / `.dmg` 安装包附件。
    func preferredMacAsset(preferArm64: Bool = Self.isAppleSiliconHost) -> GitHubReleaseAssetDTO? {
        let installables = assets.filter {
            let lower = $0.name.lowercased()
            return lower.hasSuffix(".zip") || lower.hasSuffix(".dmg")
        }
        guard !installables.isEmpty else { return nil }

        return installables.max { lhs, rhs in
            assetScore(lhs.name.lowercased(), preferArm64: preferArm64) <
                assetScore(rhs.name.lowercased(), preferArm64: preferArm64)
        }
    }

    private func assetScore(_ lowerName: String, preferArm64: Bool) -> Int {
        var score = 0
        if lowerName.contains("keybridge") { score += 10 }
        if lowerName.hasSuffix(".zip") { score += 6 }
        if lowerName.hasSuffix(".dmg") { score += 4 }
        if lowerName.contains("universal") || lowerName.contains("macos") { score += 5 }
        if preferArm64 {
            if lowerName.contains("arm64") || lowerName.contains("aarch64") { score += 8 }
            if lowerName.contains("x86_64") || lowerName.contains("intel") { score -= 8 }
        } else {
            if lowerName.contains("x86_64") || lowerName.contains("intel") { score += 8 }
            if lowerName.contains("arm64") || lowerName.contains("aarch64") { score -= 8 }
        }
        return score
    }

    private static var isAppleSiliconHost: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }
}

struct UpdateReleaseInfo: Equatable {
    let version: SemanticVersion
    let tagName: String
    let title: String
    let notes: String
    let htmlURL: URL
    let asset: GitHubReleaseAssetDTO?
}

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(detail: String?)
    case available(UpdateReleaseInfo)
    case downloading(progress: Double, info: UpdateReleaseInfo)
    case installing(version: String)
    case downloadedManualInstall(fileURL: URL, info: UpdateReleaseInfo)
    case failed(String)
}
