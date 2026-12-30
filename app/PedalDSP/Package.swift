// swift-tools-version: 5.9
// PedalDSP — hear effects in the app without hardware.
//
//  CPedalDSP        the firmware's host DSP library, verbatim copies of the files listed in
//                   firmware/hostdsp/sources.txt (C++17; `make sync-dsp` refreshes them,
//                   `make check` fails if they drift). Exposed to Swift through the C header
//                   btp_dsp.h (`import CPedalDSP`). See Sources/CPedalDSP/LICENSE-NOTE.md —
//                   ReverbSc is LGPL-2.1.
//  CAuditionSupport real-time glue (C11): input selection (demo clip / live ring buffer),
//                   chunking, meters, the load handover guard. Nothing Swift runs on the
//                   audio thread.
//  PedalDSP         Swift: DSPEngine (safe wrapper), WAVFile, AuditionEngine (state machine)
//                   and the AVAudioEngine backend (Apple platforms only).
import PackageDescription

let package = Package(
    name: "PedalDSP",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "PedalDSP", targets: ["PedalDSP"]),
    ],
    targets: [
        .target(
            name: "CPedalDSP",
            path: "Sources/CPedalDSP",
            exclude: ["LICENSE-NOTE.md"],
            publicHeadersPath: "include",
            cxxSettings: [
                // sources.txt: include paths firmware/seed3/core and DaisySP-LGPL/Source;
                // BTPEDAL_TARGET must stay undefined on the host.
                .headerSearchPath("core"),
                .headerSearchPath("DaisySP-LGPL/Source"),
            ],
            linkerSettings: [
                // A pure-Swift app does not link the C++ runtime by itself.
                .linkedLibrary("c++", .when(platforms: [.iOS, .macOS])),
            ]
        ),
        .target(
            name: "CAuditionSupport",
            dependencies: ["CPedalDSP"],
            path: "Sources/CAuditionSupport",
            publicHeadersPath: "include"
        ),
        .target(
            name: "PedalDSP",
            dependencies: ["CPedalDSP", "CAuditionSupport"],
            path: "Sources/PedalDSP",
            resources: [
                // firmware/demo-audio/dry.wav (48 kHz mono, 6 s), mirrored by `make sync-dsp`.
                .copy("Resources/dry.wav"),
            ],
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency"),
            ]
        ),
        .testTarget(
            name: "PedalDSPTests",
            dependencies: ["PedalDSP"],
            resources: [
                .copy("Resources/wobbleverb.json"),
            ]
        ),
    ],
    cxxLanguageStandard: .cxx17
)
