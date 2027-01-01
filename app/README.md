# BTPedal — iPhone & Mac app for the DIY Bluetooth pedal

A calm, dark, one-hand app that talks to the pedal over Bluetooth LE (Nordic UART
Service). It shows what the pedal is doing and lets you choose effects, map the four
physical knobs, and build your own effects — **it never sets a parameter value**. The
knobs on the pedal do that; the app only tells the pedal *which* parameter each knob
drives.

```
app/
├── Makefile                 make test | make xcode | make sync-protocol | make icon | make check
├── PedalCore/               Swift package: protocol codec, model, transports, session,
│   │                        effect-graph model + validator, library/settings storage,
│   │                        composer backends. Unit-tested with `swift test`.
│   ├── Sources/PedalCore/
│   │   ├── Protocol/        line parser/serializer, commands, replies, reply collector
│   │   ├── Model/           PedalModel (pure value; every change comes from apply(…))
│   │   ├── Transport/       Transport protocol, MockTransport (simulated ESP32 + Seed3),
│   │   │                    TCPTransport (virtual pedal over Network.framework)
│   │   ├── BLE/             BLETransport + BLEScanner (CoreBluetooth; iOS + macOS)
│   │   ├── Session/         PedalSession (@Observable), handshake, reconnection, demo
│   │   ├── Graph/           EffectGraph, PrimitiveCatalogue, GraphValidator, CRC32
│   │   ├── Storage/         GraphLibrary (file per graph), SettingsStore (settings.json)
│   │   ├── Composer/        ComposerBackend, FoundationModels backend, FakeBackend, engine
│   │   └── Resources/       primitives.json (copy of protocol/primitives.json)
│   └── Tests/PedalCoreTests VectorTests (official vectors.json), CodecTests, SessionTests
├── PedalDSP/                Swift package: the firmware's DSP engine on this device
│   ├── Sources/CPedalDSP/   verbatim copies of firmware/hostdsp + seed3/core (+ ReverbSc,
│   │                        LGPL-2.1 — see LICENSE-NOTE.md); `make sync-dsp` refreshes
│   ├── Sources/CAuditionSupport/  C11 real-time glue: clip loop, live-input ring, meters
│   ├── Sources/PedalDSP/    DSPEngine, WAVFile, AuditionEngine, AVAudioEngine backend
│   └── Tests/PedalDSPTests  DSP smoke test (wobbleverb.json), audition state machine
├── PedalApp/                SwiftUI app, one code base for iOS and macOS
│   ├── project.yml          XcodeGen spec (synced folders → generate once)
│   ├── Shared/              App/ (AppModel, Theme), Components/, Screens/
│   └── Resources/           Assets.xcassets (app icon)
├── tools/                   refcodec.py (Python mirror of the codec, run against the
│                            vectors), sync_dsp.py, swiftlint_lite.py, make_icon.py
├── SETUP-MAC.md             first build on the Mac, signing, Bluetooth, iCloud
├── TESTING-WITH-ESP32.md    testing against the real bridge / loopback / nRF Connect
├── DEMO.md                  the scripted simulator demo, step by step
└── STATUS.md                what is done, what ran where, assumptions, open questions
```

## Build & test (Mac, Xcode 26.6)

```sh
brew install xcodegen            # once
cd app
make test                        # swift test for PedalCore and PedalDSP
make xcode                       # xcodegen generate && open PedalApp/BTPedal.xcodeproj
```

In Xcode pick the **BTPedal-macOS** scheme and press ⌘R to run on the Mac (the fastest
way to test real Bluetooth: no provisioning profile needed beyond "Sign to run locally"),
or **BTPedal-iOS** with your iPhone selected. Both schemes also run the package tests
with ⌘U. See [SETUP-MAC.md](SETUP-MAC.md) for signing and the Bluetooth permission.

The project uses Xcode 16+ *synchronized folders*, so you run `xcodegen` once; files added
later under `PedalApp/Shared` or `PedalApp/Resources` are picked up automatically.
`BTPedal.xcodeproj` is generated output and is git-ignored.

## What the app does

| Screen | What it shows / does | Protocol |
|---|---|---|
| **Home** | link status, slot **A** and **B** cards (effect name, on/off), global **Bypass**, tempo with **Tap**, four knob tiles (what each knob drives + its value in real units when the firmware sends a range) | `STATE?`, `KNOBS?`, `ON`, `BYP`, `TEMPO`, `EV *` |
| **Effects** | pick an effect for a slot (built-in and your custom ones), empty a slot | `FXLIST`, `PARAMS`, `FX <slot> <id>` |
| **Mapping** | the single place the knob map is edited: per knob choose slot + parameter or *Unassigned*; a fifth row for the **expression pedal** (knob 5, v1.1) appears while one is plugged in; save the map for the current pair of effects so the app re-sends it after every effect change; restore the pedal's default | `MAP <knob> <slot> <param>`, `MAP <knob> -`, `MAP?`, `EXP?` |
| **Audition** (card on Graph detail, built-in effect rows, composer "Hear it") | hear the effect through the pedal's own DSP running on this device: Play/Stop, demo clip (Loop with a 0.5 s gap, or Play once) or live input, **Dry / Effect** toggle (click-free, keeps playing), one-tap **A/B: dry, then effect** (the composer's "Hear it" starts with it), the pedal's cost/budget, four knobs that drive **only the local engine** ("Audition knobs (this device only)") | none — no hardware involved |
| **Library** | your custom effects (file per graph in Application Support, optionally iCloud Drive), import/export `.pedalfx.json`, validation report, signal diagram, upload to a pedal id 100–114, try on the scratch id 115, delete from the pedal | `PRIMS`, `UPLOAD`/`DATA`/`COMMIT`, `DEL`, `GRAPH?` |
| **Compose** | describe an effect in words; the on-device model (Apple Intelligence, iOS 26 / macOS 26) proposes a graph, the app validates it against the catalogue and retries with the reasons; *Try on pedal*, *Save*, *Keep on pedal*; edits show a parameter diff | as Library |
| **Console** | every line sent and received, with quick commands and a free-form line (for debugging the firmware) | anything |
| **Settings** | pedal / simulator, reconnection policy, footswitch mode, iCloud, composer backend, versions | `SWMODE`, `VER?`, `ESP?` |
| **Connect** | scan for `BTPedal-*` / NUS devices, remember the last one, auto-reconnect; or the **virtual pedal** (the real firmware core as a program on the Mac, TCP 127.0.0.1:7331); or the in-app **demo** pedal | — |

**Three links** (Settings → Connection): **Bluetooth** (the pedal), **Virtual pedal**
(`firmware/seed3/virtual/virtual_pedal` over TCP — the real firmware, no hardware; see
SETUP-MAC §8) and **Demo**. The Console stamps every line `BLE` / `TCP` / `DEMO`.

**Demo mode** (the default on first launch) runs the whole app
against `MockTransport`, a simulated ESP32 bridge + Seed3 that reproduces every case in
`protocol/vectors.json`. Everything works without hardware; the composer uses Apple's
on-device model whenever it is available (simulator or pedal alike) and the offline
`FakeBackend` otherwise — Settings → AI composer always says which and why.
*Run demo* plays the scripted tour in [DEMO.md](DEMO.md).

## Hear it on this device (no hardware)

`PedalDSP` compiles the firmware's graph engine (`firmware/hostdsp`, `firmware/seed3/core`)
into the app. The same code that will run on the Seed3 — default knob map, curves, tap
tempo, bypass, 5 ms fades — renders through `AVAudioEngine` at the device's sample rate.
Input is the bundled dry guitar clip (looped) or, after a microphone permission prompt,
the default input device (guitar interface). The four on-screen knobs move parameters of
the **local** engine only; nothing is ever sent to the pedal from them.

The copies under `PedalDSP/Sources/CPedalDSP/` are generated: `make sync-dsp` mirrors the
files listed in `firmware/hostdsp/sources.txt` (plus `firmware/demo-audio/dry.wav`) and
`make check` fails when they differ from the firmware tree. **Licence:** ReverbSc
(DaisySP-LGPL) is LGPL-2.1 — fine for a personal build; before distributing, honour the
relinking clause or swap the reverb (details in `PedalDSP/Sources/CPedalDSP/LICENSE-NOTE.md`).

## Design rules baked in

- **No parameter values from the app.** There is no API in `PedalModel`/`PedalSession` to
  write a knob value; knob tiles are read-only.
- **The pedal is the source of truth.** The app sends a command and updates its state only
  from the pedal's `OK`/`EV` lines; optimistic UI is limited to button highlight.
- **Four knobs, but a constant.** `PedalProtocol.defaultKnobCount = 4`; the live pot count
  follows the `KNOBS?` reply (pots, then the expression value), so a three-knob firmware
  still works. The expression pedal is knob 5 (protocol v1.1): never set by the firmware's
  default map, shown only while plugged in, re-sent from a saved map like the pots.
- **Knob map lives in the app.** Firmware resets the map to its default after every `FX`;
  the app re-sends your saved map for that pair of effects (`PedalSession.applyCurrentPreset`).
- **One hand, on a dark stage.** Large rounded type, 44-pt+ targets, amber accent, slot A
  sky / slot B lilac, no light theme, VoiceOver labels on every control.

## Switching to Swift 6 language mode

The package compiles in Swift 5 mode with strict-concurrency warnings enabled. To move to
Swift 6 mode: in `PedalCore/Package.swift` set `swift-tools-version: 6.0`, replace the
`.enableExperimentalFeature("StrictConcurrency")` setting with `swiftLanguageModes: [.v6]`
on the package, and set `SWIFT_VERSION: "6.0"` in `PedalApp/project.yml`. Fix whatever the
compiler then flags (expected: a handful of `Sendable` captures in the BLE delegate proxy).

## If `FoundationModelsBackend.swift` does not compile

The on-device composer uses the `FoundationModels` framework (Xcode 26 SDK). If your SDK
rejects it, add `BTPEDAL_NO_FM` to `SWIFT_ACTIVE_COMPILATION_CONDITIONS` in
`PedalApp/project.yml` (and `-D BTPEDAL_NO_FM` for `swift test`); the composer then uses the
offline `FakeBackend` everywhere and says so in Settings.

## Protocol files

The app's copies of `protocol/primitives.json`, `protocol/vectors.json` and
`protocol/examples/wobbleverb.json` live inside the package so `swift test` works from a
bare checkout. After the firmware team changes a contract file run `make sync-protocol`
and `make test`; `VectorTests` also prefers the live `protocol/` folder when it is next to
`app/`.
