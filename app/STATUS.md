# iOS/macOS app — STATUS

_Owner: iOS engineer agent. Updated at the end of every chunk; the coordinator builds and
tests on Ben's Mac and returns exact failures._

## Latest round (2026-12-29): ask A — on-device composer on the Mac — DONE, awaiting Mac build

Mac result from the previous round: app builds and runs (BTPedal-iOS as "My Mac
(Designed for iPad)"), all screens work against the simulator incl. the Wobble Verb
upload. The coordinator's `public init` on `KnobReadout` is in this tree; an audit of the
other public structs found none the app constructs without a public init
(`DiscoveredPedal`, `GraphDiff.Change`, `MockPedal.StoredGraph/Upload` are only built
inside the package).

What changed for A:

- `Composer/FoundationModelsBackend.swift`: new `ComposerPreference` (auto / onDevice /
  canned; legacy "fake" reads as canned), `OnDeviceModelState` (available, notCompiledIn,
  osTooOld, appleIntelligenceOff, modelDownloading, deviceNotEligible, unknown) with plain
  words for each, `ComposerStatus` (headline + detail), and `ComposerBackends.resolve(_:)`.
  **The on-device model is preferred whenever `SystemLanguageModel.default.availability`
  is `.available`, regardless of transport**; `auto` falls back to canned and says why;
  `onDevice` never falls back (composing shows the reason); `canned` is by choice.
  `FakeBackend.name` is now "Canned answers (offline)".
- `AppModel`: `composerStatus`, `setComposerPreference`, `refreshComposerBackend(force:)`
  (re-resolves; swaps the engine's backend when the answer changed; toasts when the
  on-device model becomes available). Called on scene `.active`, and when Settings'
  composer section or the Compose header appear. The transport swap no longer touches the
  composer.
- `SettingsView` → "AI composer": segmented Auto / On-device / Canned, "In use", the
  on-device state in short + plain words (e.g. "Apple Intelligence is turned off. Turn it
  on in System Settings → Apple Intelligence & Siri…"), **Check again** button when the
  state can change, the "Try on pedal loads into" picker.
- `ComposerView` header shows the same headline and, when not on-device, the reason.
- `AppSettings.composerPreference` (computed over the stored `composerBackend` string).
- New `Tests/PedalCoreTests/ComposerTests.swift` (12 tests: preference parsing, resolve
  for all three preferences in whatever state the test host is in, every state has words,
  FakeBackend picking/editing within catalogue ranges, engine validate-and-retry with the
  friendly note, iteration diff, unavailable backend, prompt contents, FoundationModels
  decode/sanitize/schema under `#if canImport`).
- `SETUP-MAC.md` §6 rewritten: turn on Apple Intelligence, wait for the download, Settings
  shows the state, preference semantics, first prompt to try. README updated.
- macOS target check (A3): sandbox entitlements are app-sandbox + device.bluetooth +
  files.user-selected; FoundationModels needs no entitlement, so nothing blocks it. No
  `project.yml` change for A (no `xcodegen` run needed).

**To test on the Mac (macOS 26.6.2, Apple Silicon):** `make test` → BTPedal-macOS ⌘R →
Settings → AI composer. With Apple Intelligence on and downloaded it must read "In use:
On-device (Apple Intelligence)"; with it off, the exact reason + Check again. Then
Compose → "a slow chorus into a dark hall" → card → Try on pedal (simulator is fine).
First-compile risks: `ComposerStatus`/`OnDeviceModelState`/`ComposerTests` are new and
uncompiled; everything else in this round is UI wiring over existing APIs.

### Ask B — audition (hear effects in the app) — NOT STARTED, plan acknowledged

Order after the A build: `app/PedalDSP/` SwiftPM C++17 target with a module map over
`btp_dsp.h` (sources = committed copies of `firmware/hostdsp/*` per `sources.txt`,
`make sync-dsp` to refresh, `make check` fails on drift); `DSPEngine` protocol with a
stub until the firmware files land; `AuditionEngine` on `AVAudioEngine` +
`AVAudioSourceNode` at 48 kHz, demo clip (`firmware/demo-audio/dry.wav` copied into
Resources, looped) or live input (mic permission; `NSMicrophoneUsageDescription` in both
Info.plists; `com.apple.security.device.audio-input` on macOS), real-time-safe
`process()` with atomics for knobs; "Audition on this device" card on GraphDetailView
and built-in effect rows (Play/Stop, input picker, four **local-only** knobs labelled
"Audition knobs (this device only)", cost/budget from `btp_engine_graph_cost` beside the
validator's estimate); composer card gets "Hear it" next to "Try on pedal"; tests: PedalDSP
smoke (wobbleverb.json, 1 s, no NaN, output ≠ input) and AuditionEngine state machine
with a fake clock. **Linking PedalDSP into the app targets changes `project.yml`, so Ben
will need ONE more `xcodegen generate` (`make xcode`) when B lands.**

## Where we are

All seven chunks are **written**. Chunks 0–2 and the codec/model part of 5 were compiled
and tested once on Ben's Mac (results below); since then the whole protocol layer was
re-ported to the **official** `protocol/vectors.json` / `primitives.json` /
`examples/wobbleverb.json` and the firmware rulings, the knob-map presets were added, and
chunks 3, 4, 6 and the docs were finished. **This revision has not been compiled yet.**
Next step is the Mac build loop (commands at the bottom).

## Chunk table (order per orchestrator: 0, 1, 2, 5, 3, 6, 4)

| Chunk | Status | Where it stands |
|---|---|---|
| 0 Skeleton, `project.yml`, README, Makefile, docs | written | `project.yml` now uses `type: syncedFolder` (XcodeGen 2.49+, `projectFormat: xcode16_0`), macOS target first-class (sandbox + bluetooth entitlement, document type, test action runs the package tests). README, SETUP-MAC, TESTING-WITH-ESP32, DEMO, Makefile, .gitignore. |
| 1 Codec + model + tests vs vectors | written, re-ported to official vectors | `VectorTests` replay all request / event / framing / bridge / upload_example / PRIMS cases from `protocol/vectors.json` (by path when `protocol/` is beside `app/`, else the bundled copy). `CodecTests` 45, `SessionTests` 24, `VectorTests` 8 test functions. |
| 2 MockTransport + five screens + previews + demo | written; previously built OK on Mac | Mock reproduces the vectors exactly (factory state, default-map rule, BUSY window, uploads). Screens: Home, Effects, Mapping, Console, Settings (+ Connect, Library, Graph detail, Composer). `DemoScript` is also a unit test. |
| 5 Custom effects: graph, validation, storage, upload, screens | written | `EffectGraph` (Codable, wire = compact sorted-key JSON of the full graph), `GraphValidator` in firmware order with firmware reason strings, `GraphLibrary` file-per-graph (+ iCloud folder), `SettingsStore`, UPLOAD/DATA/COMMIT with zlib CRC-32, Library + Graph detail. |
| 3 BLETransport + Connect + TESTING-WITH-ESP32.md | written | CoreBluetooth transport (NUS, MTU 128 request, chunked writes, reassembly, RSSI, connect timeout) + scanner; `@preconcurrency import CoreBluetooth` after the 47 warnings. Doc written. |
| 6 AI composer | written; A-round changes await Mac build | `ComposerBackend` protocol; **FoundationModels on-device backend preferred whenever available, regardless of transport**; Auto / On-device / Canned preference; availability reason never hidden (Settings + Compose header); dynamic schema from the catalogue, few-shot, validate + retry up to 2 more attempts with friendly notes; `FakeBackend` ("Canned answers (offline)") for fallback/tests; no cloud backend, no API key anywhere. Try on pedal (115) / Save / Keep on pedal; edits pass the current graph and show a parameter diff. 12 composer tests. |
| 4 Polish | written | Reconnect back-off policy (Settings), toasts for every session error with plain-language texts for all firmware `ERR` reasons, VoiceOver labels/values on every control and tile, original app icon (`tools/make_icon.py` → `PedalApp/Resources/Assets.xcassets`). |

## What was executed WHERE

**This container (Linux, no Swift toolchain — swift.org blocked):** nothing Swift was
compiled or run here. What did run here, on the current tree:

- `python3 -I tools/refcodec.py --check ../protocol` → **781/781 official checks pass**
  (Python mirror of parser, serializer, assembler, validator, simulated Seed3 + bridge).
- `python3 -I tools/refcodec.py --selftest ../protocol` → 21/21.
- `python3 -I tools/swiftlint_lite.py PedalCore PedalApp` → 47 files, no structural findings.
- `python3 -I tools/make_icon.py PedalApp/Resources` → 11 icon PNGs + `Contents.json`.
- A manual cross-check of every `session.`/`model.`/`library.`/`engine.` member the app
  uses against the public API of PedalCore (grep-based, all present).

**Ben's Mac (Xcode 26.6), previous revision:** `swift test` compiled after two one-line
fixes (internal typealias in a public let; `base64Chunks` needed `nonisolated`), had 47
CoreBluetooth Sendable warnings (fixed with `@preconcurrency import`), 2 failures from
`"\r\n"` being one `Character` (fixed: `isNewline`), 1 skip because the official vectors
were not found from Xcode (fixed: bundled copies + `#filePath` lookup).

### What Ben (or the coordinator) must run on the Mac now

```sh
cd app
make test                 # swift test --package-path PedalCore
make xcode                # xcodegen generate (needs XcodeGen ≥ 2.49) && open the project
# In Xcode: scheme BTPedal-macOS ⌘R (simulator mode works at once; Connect tab for the pedal)
#           scheme BTPedal-iOS, destination = iPhone, ⌘R
```

Likely first-compile risks in this revision (all mechanical): new files/APIs never
compiled — `PedalErrorText`, `GraphIssue.describe`, `PedalSession.presetTokens/presets(fromTokens:)`,
the `didSet` on `knobMapPresets` inside an `@Observable` class, `MappingView` preset
section, `KnobTile` value text, `DemoScript` preset parking, and the XcodeGen keys
`projectFormat` / `type: syncedFolder` / `package: PedalCore/PedalCoreTests` in a scheme's
test action (if XcodeGen rejects the scheme `package:` form, delete the two `test:` blocks
in `project.yml`; `make test` is unaffected).

## Decisions / assumptions (running log, newest first)

- **Knob-map presets are keyed by the pair `fxA-fxB`** (e.g. `1-3`), stored in
  `settings.json` as four `slot:param`/`-` tokens. After every `FX` the session fetches
  `MAP?` and re-sends only the knobs that differ from the saved map, one `MAP` each; a
  knob that points at a parameter the new effect lacks gets `ERR NOPARAM` and is skipped.
  "Per-effect map" with one slot loaded is the special case `fx-0` / `0-fx`.
- **MappingView is the single map editor.** Per knob: slot segmented control
  (Unassigned / A / B) + parameter menu; Save / Update / Send now / Forget for the current
  pair; "Back to pedal defaults" re-loads both slots (the protocol has no reset command).
- **Four knobs:** `PedalProtocol.defaultKnobCount = 4`, `minKnobCount = 3`; the live count
  follows the `MAPS` token count; `KN` values beyond the knob count are the expression pedal.
- **Compatibility rule:** Seed3 semver major ≤ `PedalProtocol.supportedMajor` (1) — the
  firmware reports 0.1.0 and the contract says "refuses across a major mismatch", so 0.x
  is accepted; the app disconnects on purpose when the major is greater.
- **Composer: on-device first, transport-independent.** `ComposerBackends.resolve`
  returns FoundationModels whenever `SystemLanguageModel.default.availability` is
  available; `auto` falls back to `FakeBackend` and reports why, `onDevice` reports an
  `UnavailableBackend` with the reason, `canned` is by choice. Availability is re-checked
  when the app becomes active and when the composer/settings appear. Anthropic/cloud
  backend intentionally not built; the protocol leaves room for it.
- **Official vectors adopted; draft vectors deleted.** Package resources are copies of
  `protocol/primitives.json`, `protocol/vectors.json`, `protocol/examples/wobbleverb.json`
  (`make sync-protocol` refreshes them). `VectorTests` prefers the live `protocol/` folder.
- **Firmware rulings implemented in app + mock:** factory A=Delay on, B=None "on",
  BYPASS_TAP, tempo 0, knobs 500, map `0:0 0:1 0:2 0:3`; `FX` emits `EV FX` + 4×`EV MAP`
  and does not change on/off; default map = one slot loaded → knobs 1–4 = its params 0–3,
  both → knobs 1–3 = A 0–2, knob 4 = B 0, missing → `-`; `ON`/`BYP`/`SWMODE` emit `EV`
  only on change; `SWMODE AB` while bypassed → `EV SWMODE AB` then `EV BYP 0`; second `FX`
  to the same slot in the swap window → `ERR BUSY slot-switching`; `UPLOAD`/`DEL` of a
  loaded id → `ERR BUSY effect-loaded-in-a-slot`; new `UPLOAD` discards a partial one;
  `COMMIT` ends the session either way; bytes 2–4096; name not validated; bad base64
  aborts; `OK DATA n` = cumulative decoded bytes; CRC = zlib CRC-32, 8 lowercase hex sent
  (0x/uppercase accepted); `GRAPH?` only for stored custom ids; PRIM units `none`/`%`
  allowed; pitch not in the catalogue; budget 100; limits from `primitives.json`.
- Custom effects in `FXLIST` are recognised by `id ≥ 100` (ids 100–115, 115 scratch).
- Unassign is `MAP <knob> -` (app sends it; mock and vectors accept it).
- `ERR` texts are one hyphenated token; the app maps the known ones to plain language
  (`PedalErrorText`) and shows unknown ones raw. The Console always has the raw line.
- Toolchain: `swift-tools-version 5.9`, Swift 5 mode + `StrictConcurrency` warnings
  (README explains the one-line move to Swift 6 mode). iOS 17 / macOS 14 targets;
  FoundationModels gated by `#if canImport(FoundationModels) && !BTPEDAL_NO_FM` +
  `@available(iOS 26, macOS 26, *)`.
- iCloud Drive for the library is opt-in and degrades gracefully without the entitlement
  (free Apple ID): the toggle explains and the library stays local.

## Protocol notes still worth a sentence in PROTOCOL.md (not blockers)

1. `KN <v1…v4> <exp>`: the knob count is implied by `MAPS`; say so in the spec (the app
   relies on it for a three-knob build).
2. `ERR GRAPH` reasons may contain spaces (`BUDGET 110 100`, `KIND_MISMATCH a b`) while all
   other `ERR` texts are one token — fine for the app, but the "one token" rule should be
   stated as "except GRAPH".
3. `VER` from the Seed3 alone (bridge not appending `esp32 x.y.z`) is accepted; the app then
   takes the bridge version from `ESP?`.
4. Order of `OK` vs the `EV` lines a command triggers is not specified; the app matches
   replies and events independently so either order works. The mock sends `OK` first.
5. `PRIMS` has no per-primitive description text; the composer prompt carries its own
   one-line hints per type (`ComposerPrompt`). If the firmware ever adds a `PDESC` line the
   parser will report it as `unknown` and the app ignores it.
