import CoreGraphics
import Foundation
import Testing
@testable import KeyBridge

@Suite("Mouse, Scroll, Sequence & Template Action Tests")
struct MouseAndSequenceActionTests {
    @Test("Resolves window cursor regions accurately across narrow, standard, and ultrawide windows")
    func windowCursorRegions() {
        let standard = CGRect(x: 100, y: 50, width: 1200, height: 800)
        let left = WindowCursorRegion.leftSidebar.resolvePoint(in: standard, currentCursor: nil)
        let right = WindowCursorRegion.rightPane.resolvePoint(in: standard, currentCursor: nil)
        let center = WindowCursorRegion.center.resolvePoint(in: standard, currentCursor: nil)

        #expect(left.x == 245) // 100 + min(max(48, 1200 * 0.13), 145) = 245
        #expect(left.y == 450)
        #expect(right.x == 880) // 100 + 1200 * 0.65
        #expect(right.y == 450)
        #expect(center == CGPoint(x: 700, y: 450))

        // 超宽屏窗口左侧栏落点保持在侧边栏合理宽度内（不越界到内容区）
        let ultrawide = CGRect(x: 0, y: 25, width: 2560, height: 1055)
        let ultraLeft = WindowCursorRegion.leftSidebar.resolvePoint(in: ultrawide, currentCursor: nil)
        #expect(ultraLeft.x == 145)

        // 左右区切换：光标在左栏时跳右区，在右区时跳左栏
        let jumpToRight = WindowCursorRegion.toggleLeftRight.resolvePoint(
            in: standard,
            currentCursor: CGPoint(x: 200, y: 400)
        )
        #expect(jumpToRight.x == right.x)

        let jumpToLeft = WindowCursorRegion.toggleLeftRight.resolvePoint(
            in: standard,
            currentCursor: CGPoint(x: 900, y: 400)
        )
        #expect(jumpToLeft.x == left.x)
    }

    @Test("Computes window tiling frames within visible screen bounds")
    func windowTilingFrames() {
        let visible = CGRect(x: 0, y: 25, width: 1920, height: 1005)
        #expect(WindowGeometryService.tilingFrame(for: .leftHalf, inVisibleFrame: visible)
            == CGRect(x: 0, y: 25, width: 960, height: 1005))
        #expect(WindowGeometryService.tilingFrame(for: .rightHalf, inVisibleFrame: visible)
            == CGRect(x: 960, y: 25, width: 960, height: 1005))
        #expect(WindowGeometryService.tilingFrame(for: .maximize, inVisibleFrame: visible) == visible)

        let centered = WindowGeometryService.tilingFrame(for: .center, inVisibleFrame: visible)
        #expect(centered.width > 700 && centered.width < visible.width)
        #expect(abs(centered.midX - visible.midX) <= 1)
        #expect(abs(centered.midY - visible.midY) <= 1)
    }

    @Test("ButtonMotionEngine curves accelerate smoothly after hold delay")
    func motionAccelerationCurves() {
        #expect(ButtonMotionEngine.cursorFrameSpeed(elapsedSeconds: 0.05) == 0)
        let early = ButtonMotionEngine.cursorFrameSpeed(elapsedSeconds: 0.15)
        let mid = ButtonMotionEngine.cursorFrameSpeed(elapsedSeconds: 0.50)
        let maxSpeed = ButtonMotionEngine.cursorFrameSpeed(elapsedSeconds: 1.50)
        #expect(early > 0 && mid > early && maxSpeed > mid)
        #expect(maxSpeed == 19.0)

        #expect(ButtonMotionEngine.scrollFramePixels(amount: 5, elapsedSeconds: 0.05) == 0)
        let slowScroll = ButtonMotionEngine.scrollFramePixels(amount: 2, elapsedSeconds: 0.20)
        let fastScroll = ButtonMotionEngine.scrollFramePixels(amount: 8, elapsedSeconds: 0.20)
        let boostedScroll = ButtonMotionEngine.scrollFramePixels(amount: 8, elapsedSeconds: 1.00)
        #expect(slowScroll > 0 && fastScroll > slowScroll && boostedScroll > fastScroll)
    }

    @Test("VirtualMouseModeMapper maps navigation keys and never traps toggle/switch/voice keys")
    func virtualMouseModeMapping() {
        let plain = ButtonGestureBinding(singleClick: .preset(.arrowUp))
        #expect(VirtualMouseModeMapper.command(for: .remote(.up), binding: plain) == .cursorMove(dx: 0, dy: -1))
        #expect(VirtualMouseModeMapper.command(for: .remote(.right), binding: plain) == .cursorMove(dx: 1, dy: 0))
        #expect(VirtualMouseModeMapper.command(for: .remote(.ok), binding: plain) == .leftButton)
        #expect(VirtualMouseModeMapper.command(for: .remote(.back), binding: plain) == .rightClick)
        #expect(VirtualMouseModeMapper.command(for: .remote(.menu), binding: plain) == .toggleLeftRightPane)
        #expect(VirtualMouseModeMapper.command(for: .remote(.swipeDown), binding: plain) == .smoothScroll(.down))
        #expect(VirtualMouseModeMapper.command(for: .gamepad(.buttonA), binding: plain) == .leftButton)
        #expect(VirtualMouseModeMapper.command(for: .remote(.volumeUp), binding: plain) == .passthrough)

        // 绑定了切换鼠标模式、切换方案或语音输入的按键必须直通，防止无法退出鼠标模式
        let toggleOnLong = ButtonGestureBinding(singleClick: .preset(.returnKey), longPress: .toggleMouseMode)
        #expect(VirtualMouseModeMapper.command(for: .remote(.ok), binding: toggleOnLong) == .passthrough)

        let globalSwitch = ButtonGestureBinding(singleClick: .switchProfile)
        #expect(VirtualMouseModeMapper.command(for: .remote(.menu), binding: globalSwitch) == .passthrough)

        let voice = ButtonGestureBinding(singleClick: .triggerVoice)
        #expect(VirtualMouseModeMapper.command(for: .remote(.back), binding: voice) == .passthrough)
    }

    @Test("RemoteTouchSwipeRecognizer computes mouse cursor delta with inverted CG Y axis")
    func appleTouchpadMouseCursorDelta() {
        var recognizer = RemoteTouchSwipeRecognizer()
        #expect(recognizer.mouseMoveDelta(x: 0.0, y: 0.0, sensitivity: 5) == nil)
        #expect(recognizer.mouseMoveDelta(x: 0.1, y: 0.1, sensitivity: 5) == nil)

        let move = recognizer.mouseMoveDelta(x: 0.2, y: 0.3, sensitivity: 5)
        #expect(move != nil)
        #expect((move?.deltaX ?? 0) > 0)
        #expect((move?.deltaY ?? 0) < 0) // 触控向上滑动对应 CoreGraphics 光标 Y 减小

        #expect(recognizer.mouseMoveDelta(x: 0, y: 0, sensitivity: 5) == nil)
        #expect(recognizer.mouseMoveDelta(x: 0.5, y: 0.5, sensitivity: 5) == nil)
    }

    @Test("Round-trips custom mouse click, scroll, sequence, toggleMouseMode, and templates via SettingsStore")
    func newActionsPersistenceAndTemplates() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KeyBridgeActionTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SettingsStore(fileURL: dir.appendingPathComponent("config.json"))
        var cfg = AppConfig.makeDefault()

        let senPlayerProfile = ProfileTemplate.senPlayerMedia.makeProfile(
            name: "SenPlayer",
            iconName: "play.rectangle",
            boundApps: [AppBinding(bundleIdentifier: "com.senplayer.mac", displayName: "SenPlayer")]
        )
        #expect(senPlayerProfile.remoteBindings[.menu]?.singleClick == .preset(.cursorToggleLeftRight))
        #expect(senPlayerProfile.remoteBindings[.ok]?.longPress == .toggleMouseMode)
        #expect(senPlayerProfile.remoteBindings[.up]?.singleClick.continuousSmoothScroll?.direction == .up)

        var customProfile = senPlayerProfile
        let customClick = MouseClickAction(
            kind: .doubleClick,
            target: .windowRelative(x: 0.72, y: 0.45),
            restoreCursor: true
        )
        let customScroll = MouseScrollAction(
            direction: .right,
            mode: .smoothPixel,
            amount: 7,
            target: .windowRegion(.rightPane)
        )
        let sequence = ActionSequence.moveToRightPaneAndClick

        customProfile.remoteBindings[.youtube] = ButtonGestureBinding(
            singleClick: .mouseClick(customClick),
            doubleClick: .mouseScroll(customScroll),
            longPress: .actionSequence(sequence)
        )
        cfg.profiles.append(customProfile)
        cfg.remote.appleTouchpadMode = .mouseCursor
        store.save(cfg)

        let reloaded = store.load()
        #expect(reloaded.remote.appleTouchpadMode == .mouseCursor)
        let loadedProfile = reloaded.profiles.first { $0.id == customProfile.id }
        #expect(loadedProfile?.remoteBindings[.youtube]?.singleClick == .mouseClick(customClick))
        #expect(loadedProfile?.remoteBindings[.youtube]?.doubleClick == .mouseScroll(customScroll))
        #expect(loadedProfile?.remoteBindings[.youtube]?.longPress == .actionSequence(sequence))

        // 验证连续动作特征属性
        #expect(MappedAction.preset(.mouseMoveRight).continuousCursorVector?.dx == 1)
        #expect(MappedAction.mouseScroll(customScroll).continuousSmoothScroll == customScroll)
        #expect(MappedAction.mouseScroll(MouseScrollAction(direction: .down, mode: .lineWheel, amount: 3)).continuousSmoothScroll == nil)
        #expect(MappedAction.mouseScroll(MouseScrollAction(direction: .down, mode: .lineWheel, amount: 3)).allowsRepeat)
    }
}
