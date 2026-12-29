// swift-tools-version: 5.9
// PedalCore — protocol codec, model, transports, session, custom-effect graphs and the
// AI composer backends for the BTPedal app.
//
// Why a package: everything that does not need SwiftUI lives here so it can be
// unit-tested with `swift test` (on a Mac today; on Linux CI later, since the
// CoreBluetooth transport and the FoundationModels backend compile only where those
// frameworks exist).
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
            resources: [
                // Copy of the official protocol/primitives.json (the firmware's primitive
                // catalogue). `make sync-protocol` refreshes it from the contract folder.
                .copy("Resources/primitives.json"),
            ],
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
                // Copies of the official conformance vectors and the upload example ship
                // inside the test bundle so `swift test` works from a bare checkout or an
                // Xcode test plan. When the repo's protocol/ folder is present next to
                // app/, VectorTests prefers those files (always the newest truth).
                .copy("Resources/vectors.json"),
                .copy("Resources/wobbleverb.json"),
            ]
        ),
    ]
)
