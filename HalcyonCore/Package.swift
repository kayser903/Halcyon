// swift-tools-version: 5.10
// HalcyonCore — the UI-free scanning, cleanup and security engine behind Halcyon.
//
// It has no third-party dependencies. macOS is the shipping platform; CryptoKit, the Trash and
// OSLog sit behind small fallbacks so the logic could also be exercised on Linux CI.

import PackageDescription

let strictConcurrency: [SwiftSetting] = [
    // Complete concurrency checking (reported as warnings in Swift 5 language mode,
    // so the remaining diagnostics can be burned down before flipping to Swift 6 mode).
    .enableUpcomingFeature("StrictConcurrency"),
]

let package = Package(
    name: "HalcyonCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "HalcyonCore", targets: ["HalcyonCore"]),
    ],
    targets: [
        .target(
            name: "HalcyonCore",
            swiftSettings: strictConcurrency
        ),
        .testTarget(
            name: "HalcyonCoreTests",
            dependencies: ["HalcyonCore"],
            swiftSettings: strictConcurrency
        ),
    ]
)
