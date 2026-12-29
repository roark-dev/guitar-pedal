// swift-tools-version: 5.9
// PedalCore — protocol codec, model, transports and session for the BTPedal app.
//
// Why a package: everything that does not need SwiftUI or CoreBluetooth lives here so
// it can be unit-tested with `swift test` (on a Mac today; on Linux CI later, since the
// CoreBluetooth transport is compiled only where the framework exists).
import PackageDescription

let package = Package(
    name: "PedalCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "PedalCore", targets: ["PedalCore"]),
    ],
    targets: [
        .target(
            name: "PedalCore",
            swiftSettings: [
                // Strict concurrency as *warnings* (Swift 5 language mode). Cheap to keep
                // on; flip the package to Swift 6 mode once it has compiled clean once.
                .enableExperimentalFeature("StrictConcurrency"),
            ]
        ),
        .testTarget(
            name: "PedalCoreTests",
            dependencies: ["PedalCore"],
            resources: [
                // The draft conformance vectors ship inside the test bundle so
                // `swift test` works from a bare checkout. The official
                // protocol/vectors.json is picked up by path when present.
                .copy("Resources/vectors.draft.json"),
            ]
        ),
    ]
)
