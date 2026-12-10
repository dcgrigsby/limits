// swift-tools-version: 6.0

// The Limits helper: the core library, the CoreBluetooth transport, the
// menu-bar app and its command-line tools. The layout follows "Repository
// layout" in plans/epaper-usage-display/implementation-plan.md.

import PackageDescription

let package = Package(
    name: "Limits",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "LimitsApp", targets: ["LimitsApp"]),
        .executable(name: "limits-statusline", targets: ["limits-statusline"]),
        .executable(name: "limits-cli", targets: ["limits-cli"]),
    ],
    targets: [
        // zlib from the macOS SDK. Sources/CZlib/shim.h wraps the deflateInit2
        // and inflateInit2 macros, which Swift cannot call, so the OpenDisplay
        // encoder can deflate with a 512-byte window (windowBits 9).
        .systemLibrary(name: "CZlib"),

        // No UI and no CoreBluetooth: models, normalization, providers, stores,
        // renderer, OpenDisplay protocol and push policy.
        .target(name: "LimitsCore", dependencies: ["CZlib"]),

        // The CoreBluetooth OpenDisplay transport and the device registry.
        .target(name: "LimitsBLE", dependencies: ["LimitsCore"]),

        // The SwiftUI menu-bar app, which scripts/build-app.sh will wrap into Limits.app.
        .executableTarget(name: "LimitsApp", dependencies: ["LimitsCore", "LimitsBLE"]),

        // The Claude Code statusLine tee.
        .executableTarget(name: "limits-statusline", dependencies: ["LimitsCore"]),

        // The developer and QA command line: collect, render, devices, push.
        .executableTarget(name: "limits-cli", dependencies: ["LimitsCore", "LimitsBLE"]),

        .testTarget(name: "LimitsCoreTests", dependencies: ["LimitsCore", "CZlib"]),

        // Advertisement parsing, device matching, the registry and write sizing:
        // everything in LimitsBLE that needs no radio. `swift test --filter BLE`.
        .testTarget(name: "LimitsBLETests", dependencies: ["LimitsBLE", "LimitsCore"]),
    ]
)
