// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KeyBridge",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "KeyBridge", targets: ["KeyBridge"]),
    ],
    targets: [
        .target(
            name: "AudioExceptionGuard",
            path: "Sources/AudioExceptionGuard",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("AVFAudio"),
            ]
        ),
        .executableTarget(
            name: "KeyBridge",
            dependencies: ["AudioExceptionGuard"],
            path: "Sources/KeyBridge",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("GameController"),
                .linkedFramework("IOKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "KeyBridgeTests",
            dependencies: ["KeyBridge"],
            path: "Tests/KeyBridgeTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
