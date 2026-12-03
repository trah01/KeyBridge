import Foundation
import Testing
@testable import KeyBridge

@Suite("Update, Appearance & Localization Tests", .serialized)
struct UpdateAndLocalizationTests {
    @Test("Parses and compares semantic versions including v-prefix and prereleases")
    func semanticVersionComparison() throws {
        let v100 = try #require(SemanticVersion(raw: "v1.0.0"))
        let v101 = try #require(SemanticVersion(raw: "1.0.1"))
        let v12 = try #require(SemanticVersion(raw: "v1.2"))
        let v110 = try #require(SemanticVersion(raw: "v1.10.0"))
        let beta = try #require(SemanticVersion(raw: "v1.2.0-beta.1"))

        #expect(v100 < v101)
        #expect(v101 < v12)
        #expect(v12 < v110)
        #expect(beta < v12)
        #expect(SemanticVersion(raw: "invalid") == nil)
    }

    @Test("Selects preferred macOS zip/dmg asset from GitHub release JSON")
    func githubReleaseAssetSelection() throws {
        let json = """
        {
          "tag_name": "v1.1.0",
          "name": "KeyBridge 1.1.0",
          "body": "- Unified collapsible gamepad card\\n- Dark mode",
          "html_url": "https://github.com/trah01/KeyBridge/releases/tag/v1.1.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "checksums.txt",
              "size": 128,
              "browser_download_url": "https://github.com/trah01/KeyBridge/releases/download/v1.1.0/checksums.txt"
            },
            {
              "name": "KeyBridge-1.1.0-macos-x86_64.zip",
              "size": 2048000,
              "browser_download_url": "https://github.com/trah01/KeyBridge/releases/download/v1.1.0/KeyBridge-1.1.0-macos-x86_64.zip"
            },
            {
              "name": "KeyBridge-1.1.0-macos-arm64.zip",
              "size": 2096000,
              "browser_download_url": "https://github.com/trah01/KeyBridge/releases/download/v1.1.0/KeyBridge-1.1.0-macos-arm64.zip"
            }
          ]
        }
        """.data(using: .utf8)!

        let release = try JSONDecoder().decode(GitHubReleaseDTO.self, from: json)
        let armAsset = release.preferredMacAsset(preferArm64: true)
        let intelAsset = release.preferredMacAsset(preferArm64: false)

        #expect(armAsset?.name == "KeyBridge-1.1.0-macos-arm64.zip")
        #expect(intelAsset?.name == "KeyBridge-1.1.0-macos-x86_64.zip")
    }

    @Test("Backward-compatibly loads v1 config JSON without appearance, language, or update keys")
    func backwardCompatibleConfigDecoding() throws {
        let initial = AppConfig.makeDefault()
        let rawData = try JSONEncoder().encode(initial)
        var jsonObject = try #require(try JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        jsonObject["schemaVersion"] = 1
        jsonObject.removeValue(forKey: "appearanceMode")
        jsonObject.removeValue(forKey: "language")
        jsonObject.removeValue(forKey: "update")
        let legacyJSON = try JSONSerialization.data(withJSONObject: jsonObject)

        let decoded = try JSONDecoder().decode(AppConfig.self, from: legacyJSON)
        #expect(decoded.profiles.count == initial.profiles.count)
        #expect(decoded.appearanceMode == .system)
        #expect(decoded.language == .system)
        #expect(decoded.update.autoCheckOnLaunch == true)
    }

    @Test("Resolves Chinese and English localization dynamically")
    func localizationSwitching() {
        #expect(AppLanguage.system.resolved(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["en-US", "zh-Hans"]) == .en)

        L10n.setLanguage(.en)
        #expect(L10n.tr("按键方案", "Profiles") == "Profiles")
        #expect(RemoteButton.up.displayName == "Up")

        L10n.setLanguage(.zhHans)
        #expect(L10n.tr("按键方案", "Profiles") == "按键方案")
        #expect(RemoteButton.up.displayName == "方向上")
    }
}
