import Foundation
import Testing
@testable import KeyBridge

@Suite("Profile Resolver Tests")
struct ProfileResolverTests {
    private func makeFixture() -> (AppConfig, UUID, UUID, UUID) {
        let defaultID = UUID()
        let codeID = UUID()
        let mediaID = UUID()

        let defaultProfile = MappingProfile(
            id: defaultID,
            name: "通用默认",
            isDefault: true,
            remoteBindings: [
                .ok: ButtonGestureBinding(singleClick: .preset(.returnKey)),
                .back: ButtonGestureBinding(singleClick: .preset(.deleteBackward)),
            ],
            gamepadBindings: [
                .buttonA: ButtonGestureBinding(singleClick: .preset(.returnKey)),
            ]
        )

        let codeProfile = MappingProfile(
            id: codeID,
            name: "开发",
            isDefault: false,
            boundApps: [AppBinding(bundleIdentifier: "com.apple.dt.Xcode", displayName: "Xcode")],
            remoteBindings: [
                .ok: ButtonGestureBinding(singleClick: .preset(.save)),
            ],
            gamepadBindings: [:]
        )

        let mediaProfile = MappingProfile(
            id: mediaID,
            name: "影音",
            isDefault: false,
            boundApps: [AppBinding(bundleIdentifier: "com.apple.Safari", displayName: "Safari")]
        )

        var config = AppConfig(
            activeManualProfileID: defaultID,
            profiles: [defaultProfile, codeProfile, mediaProfile]
        )
        config.switcher.globalRemoteSwitchButton = .tv
        config.switcher.globalGamepadSwitchControl = .buttonOptions
        return (config, defaultID, codeID, mediaID)
    }

    @Test("Cycles forward and backward across profiles")
    func cycleProfiles() {
        let (config, defaultID, codeID, mediaID) = makeFixture()
        #expect(ProfileResolver.nextProfileID(after: defaultID, in: config.profiles) == codeID)
        #expect(ProfileResolver.nextProfileID(after: codeID, in: config.profiles) == mediaID)
        #expect(ProfileResolver.nextProfileID(after: mediaID, in: config.profiles) == defaultID)
        #expect(ProfileResolver.previousProfileID(before: defaultID, in: config.profiles) == mediaID)
    }

    @Test("Auto-switches to bound frontmost app and restores manual profile for unbound app")
    func frontmostAppAutoSwitch() {
        let (config, defaultID, codeID, _) = makeFixture()

        let toXcode = ProfileResolver.resolveForFrontmostApp(
            bundleIdentifier: "com.apple.dt.xcode",
            appName: "Xcode",
            config: config,
            currentActiveProfileID: defaultID
        )
        #expect(toXcode?.profileID == codeID)
        #expect(toXcode?.source == .autoMatchedApp(appName: "Xcode"))

        let toNotes = ProfileResolver.resolveForFrontmostApp(
            bundleIdentifier: "com.apple.Notes",
            appName: "Notes",
            config: config,
            currentActiveProfileID: codeID
        )
        #expect(toNotes?.profileID == defaultID)
        #expect(toNotes?.source == .autoRestoredDefault)
    }

    @Test("Resolves explicit override, inherited fallback, and global switch button priority")
    func bindingResolutionAndInheritance() {
        let (config, _, codeID, _) = makeFixture()

        let overridden = ProfileResolver.resolveRemoteBinding(button: .ok, activeProfileID: codeID, in: config)
        #expect(overridden.binding.singleClick == .preset(.save))
        #expect(!overridden.isInherited)

        let inherited = ProfileResolver.resolveRemoteBinding(button: .back, activeProfileID: codeID, in: config)
        #expect(inherited.binding.singleClick == .preset(.deleteBackward))
        #expect(inherited.isInherited)

        let globalSwitch = ProfileResolver.resolveRemoteBinding(button: .tv, activeProfileID: codeID, in: config)
        #expect(globalSwitch.binding.singleClick == .switchProfile)
        #expect(!globalSwitch.isInherited)

        let padGlobal = ProfileResolver.resolveGamepadBinding(control: .buttonOptions, activeProfileID: codeID, in: config)
        #expect(padGlobal.binding.singleClick == .switchProfile)
    }
}
