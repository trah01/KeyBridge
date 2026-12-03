# KeyBridge

[简体中文](README.md)

Native macOS multi-profile remote & gamepad mapper and full-modifier voice input bridge, built with zero third-party runtime dependencies.

## Overview

`KeyBridge` unifies Bluetooth voice remotes and modern game controllers into a fast macOS desktop control and voice-dictation workflow. It features multi-profile button mapping, a non-activating macOS Input Source style floating switcher HUD, automatic frontmost-app profile switching, full left/right modifier voice triggers (including `Control`, `Shift`, and multi-key chords), live Light/Dark appearance modes, instant Chinese/English switching, and in-app updates powered by GitHub Releases.

## Key Features

1. **Multi-Profile Mapping & Floating Switcher HUD**
   - Responsive multi-row profile grid supporting creation, editing, and deletion of profiles; child profiles inherit base bindings from the Default profile unless overridden per button.
   - Dedicated global switch button on remotes or gamepads brings up a centered, non-activating vertical HUD switcher supporting repeated presses, D-Pad selection, and auto-dismiss.
   - Automatic frontmost-app switching: bind one or more macOS applications to a profile to activate it automatically when focusing those apps and restore the default profile when leaving.
   - Single-click, double-click, long-press, and hold-to-repeat gestures per control, supporting custom recorded shortcuts, system/window/media/mouse presets, app launching, profile switching, and voice input triggering.

2. **Voice Input Bridge & Full Modifier Monitoring**
   - Real-time Xiaomi Bluetooth Voice Remote (RC001 / RC003) BLE ATVV 16 kHz IMA-ADPCM decoding streamed directly into a virtual audio device (`MiRemoteV 2ch` or `BlackHole 2ch`) without altering macOS default audio input/output devices.
   - Full coverage across all 9 standalone hardware modifiers (`Fn`, `Left/Right Command`, `Left/Right Option`, `Left/Right Control`, `Left/Right Shift`), multi-modifier chords (such as `L⌃ + L⇧`), and arbitrary custom shortcuts.
   - Supports both **Hold to Talk** and **Tap to Toggle (Typeless)** modes, plus physical Mac microphone passthrough and gamepad-triggered voice capture.

3. **Unified Remote & Gamepad Support**
   - **Xiaomi Voice Remote (RC001 / RC003)**: BLE voice channel + raw IOHID reports with macOS 27 dual-callback deduplication and clean exit keymap restoration.
   - **Game Controllers**: Background monitoring via Apple's native `GameController` framework for Xbox (Series / One / Elite), PS5 DualSense (including touchpad click), PS4 DualShock, and standard Bluetooth/USB gamepads, with left-stick mouse pointer control and right-stick smooth pixel scrolling in a single collapsible card.

4. **Appearance, Bilingual UI & GitHub Releases Auto-Update**
   - Instant switching between **System**, **Light**, and **Dark** themes; both left-click and right-click on the menu bar icon open the native status & profile menu.
   - Instant live switching between **Simplified Chinese** and **English** with no restart required.
   - Checks [GitHub Releases](https://github.com/trah01/KeyBridge/releases) for updates and supports in-app downloading, code-signature verification, atomic app replacement, and automatic relaunch.

## Requirements & Limitations

- **OS**: macOS 14.0 or later (Apple Silicon / Intel)
- **Toolchain**: Swift 6.0+ (Xcode Command Line Tools, when building from source)
- **Virtual Audio Driver (required for voice bridging)**: Install `MiRemoteV 2ch` or `BlackHole 2ch` and select it as the microphone input inside your dictation app (e.g., Typeless, Doubao, WeChat Input).
- **macOS Permissions**:
  - **Bluetooth**: Connect to the Xiaomi BLE voice stream.
  - **Input Monitoring**: Read raw remote HID reports and monitor physical modifier keys.
  - **Accessibility**: Synthesize custom keyboard shortcuts, modifier chords, and mouse/scroll events.
  - **Microphone (optional)**: Needed only when Mac microphone passthrough or gamepad voice capture is enabled.
- **Limitations**: Builds use a stable ad-hoc designated requirement (`cn.trah.KeyBridge`) so macOS TCC permissions persist across updates. When launching an unnotarized Release archive for the first time, allow it in **System Settings → Privacy & Security** or run `xattr -dr com.apple.quarantine /Applications/KeyBridge.app`.

## Installation & Usage

### Option 1: Prebuilt GitHub Release

1. Download the latest `KeyBridge-macos-*.zip` from [Releases](https://github.com/trah01/KeyBridge/releases).
2. Extract and move `KeyBridge.app` to `/Applications`, launch it, and grant the required permissions in the **Devices** tab.

### Option 2: Build & Test from Source

```bash
git clone https://github.com/trah01/KeyBridge.git
cd KeyBridge

# Run unit tests
swift test

# Build release bundle and GitHub Release zip archive
./scripts/package-app.sh
open dist/KeyBridge.app
```

Build artifacts are generated in `dist/`:
- `dist/KeyBridge.app`: Signed macOS application bundle
- `dist/KeyBridge-macos-<arch>.zip`: Release archive ready to upload to GitHub Releases for in-app updates

## Configuration & Logs

- **Configuration**: `~/Library/Application Support/KeyBridge/config.json`
- **Runtime Log**: `~/Library/Logs/KeyBridge/runtime.log`

## License & Acknowledgements

- **License**: Released under the [`GPL-3.0-only`](LICENSE) license. Any modified or redistributed versions must disclose their full source code under the same `GPL-3.0-only` terms.
- **Acknowledgements**: Technical insights on Xiaomi BLE ATVV 16 kHz ADPCM voice decoding and macOS IOHID/CoreAudio virtual-device bridging were informed by the open-source [SayAll (`remote-mic-app`)](https://github.com/xxb26553663-star/remote-bridge-hub) project. All UI, brand icons (`Resources/AppIcon.svg`), gamepad support, multi-profile HUD, localization, and update systems in `KeyBridge` are independently designed and implemented with no third-party proprietary brand assets.

## Contact & Feedback

- **Repository**: <https://github.com/trah01/KeyBridge>
- **Issues & Feature Requests**: Submit via [GitHub Issues](https://github.com/trah01/KeyBridge/issues).
