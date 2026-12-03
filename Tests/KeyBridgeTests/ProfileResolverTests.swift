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

    @Test("Differentiates directional vs touch-surface remote layouts and hides gamepad unless connected")
    func remoteLayoutsAndDynamicDeviceSurfaces() {
        #expect(!RemoteLayoutPreset.appleTouchSurface.hasDirectionalPad)
        #expect(!RemoteLayoutPreset.appleTouchSurface.supports(.up))
        #expect(!RemoteLayoutPreset.appleTouchSurface.supports(.down))
        #expect(RemoteLayoutPreset.appleTouchSurface.supports(.ok))
        #expect(RemoteLayoutPreset.appleTouchSurface.supports(.siriOrVoice))

        #expect(RemoteLayoutPreset.appleClickpad.hasDirectionalPad)
        #expect(RemoteLayoutPreset.appleClickpad.supports(.up))
        #expect(RemoteLayoutPreset.chromeGoogleTV.supports(.youtube))
        #expect(RemoteLayoutPreset.chromeGoogleTV.supports(.netflix))

        let config = AppConfig.makeDefault()

        // 默认未连接任何手柄时，即使 gamepad.enabled == true 也不展示手柄表面
        let defaultSurfaces = DeviceSurfaceResolver.availableSurfaces(
            config: config,
            connectedRemotes: [],
            connectedGamepads: []
        )
        #expect(defaultSurfaces == [.remote(.xiaomiStandard)])
        #expect(!defaultSurfaces.contains(.gamepad))

        // 自动识别到 1 代无方向键 Apple 遥控器时，首页直接切换为触控面布局
        let appleTouchRemote = ConnectedRemoteInfo(
            id: "apple_1",
            name: "Siri Remote",
            brand: .apple,
            matchedPreset: .appleTouchSurface,
            transport: .hid,
            batteryPercent: 75,
            isExclusive: true
        )
        let appleSurfaces = DeviceSurfaceResolver.availableSurfaces(
            config: config,
            connectedRemotes: [appleTouchRemote],
            connectedGamepads: []
        )
        #expect(appleSurfaces == [.remote(.appleTouchSurface)])

        // 自动识别不到具体型号时，返回 autoUnidentified 并按 manualLayout 展示供用户选择
        let unknownRemote = ConnectedRemoteInfo(
            id: "unknown_1",
            name: "Generic TV Remote",
            brand: .generic,
            matchedPreset: nil,
            transport: .hid,
            batteryPercent: nil,
            isExclusive: false
        )
        var manualConfig = config
        manualConfig.remote.manualLayout = .chromeGoogleTV
        let unknownResolution = DeviceSurfaceResolver.resolveRemoteLayouts(
            settings: manualConfig.remote,
            connectedRemotes: [unknownRemote]
        )
        #expect(unknownResolution.layouts == [.chromeGoogleTV])
        #expect(unknownResolution.status == .autoUnidentified(deviceNames: ["Generic TV Remote"], fallback: .chromeGoogleTV))

        // 连接手柄后才在首页展示手柄设备表面
        let connectedPad = GamepadDeviceInfo(
            id: "pad_1",
            name: "DualSense",
            productCategory: "DualSense",
            style: .playStation,
            batteryPercent: 80,
            isCharging: false,
            hasTouchpad: true
        )
        let withPadSurfaces = DeviceSurfaceResolver.availableSurfaces(
            config: config,
            connectedRemotes: [appleTouchRemote],
            connectedGamepads: [connectedPad]
        )
        #expect(withPadSurfaces == [.remote(.appleTouchSurface), .gamepad])
    }

    @Test("Stores global switch button independently per remote layout and toggles Apple touch swipe group")
    func perLayoutGlobalSwitchAndTouchpadModes() {
        var config = AppConfig.makeDefault()
        config.switcher.setGlobalSwitchButton(.tv, for: .xiaomiStandard)
        config.switcher.setGlobalSwitchButton(.inputSource, for: .chromeGoogleTV)
        config.switcher.setGlobalSwitchButton(.playPause, for: .appleTouchSurface)

        let xiaomiTV = ProfileResolver.resolveRemoteBinding(
            button: .tv,
            layout: .xiaomiStandard,
            activeProfileID: config.profiles[1].id,
            in: config
        )
        #expect(xiaomiTV.binding.singleClick == .switchProfile)

        let chromeInput = ProfileResolver.resolveRemoteBinding(
            button: .inputSource,
            layout: .chromeGoogleTV,
            activeProfileID: config.profiles[1].id,
            in: config
        )
        #expect(chromeInput.binding.singleClick == .switchProfile)

        // Apple 触控面款仅配置了 playPause 为切方案键，不影响 Xiaomi 或 Chrome
        let applePlay = ProfileResolver.resolveRemoteBinding(
            button: .playPause,
            layout: .appleTouchSurface,
            activeProfileID: config.profiles[1].id,
            in: config
        )
        #expect(applePlay.binding.singleClick == .switchProfile)

        let xiaomiPlay = ProfileResolver.resolveRemoteBinding(
            button: .playPause,
            layout: .xiaomiStandard,
            activeProfileID: config.profiles[0].id,
            in: config
        )
        #expect(xiaomiPlay.binding.singleClick == .preset(.playPause))

        // 触控面手势分组按 AppleTouchpadMode 实时显隐
        #expect(RemoteLayoutPreset.appleTouchSurface.supports(.swipeUp, appleTouchpadMode: .directionalSwipe))
        #expect(!RemoteLayoutPreset.appleTouchSurface.supports(.swipeUp, appleTouchpadMode: .smoothScroll))
        #expect(!RemoteLayoutPreset.appleTouchSurface.supports(.swipeUp, appleTouchpadMode: .off))
    }
}
