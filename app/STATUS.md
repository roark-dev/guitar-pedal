# iOS/macOS app — STATUS

_Owner: iOS engineer agent. Updated at the end of every chunk; the coordinator builds and
tests on Ben's Mac and returns exact failures._

## `make xcode`: NOT needed for the v1.1 round

`project.yml`, both Info.plists and the entitlements are untouched this round and no new
source file was added (synced folders pick up edits anyway). If the ask-C `make xcode`
(network-client entitlement) has not been run yet, it is still owed once — that is the
only reason to run it.

## Latest round (2026-12-31): firmware v1.1 — expression pedal, built-ins 6–9, new primitives — DONE, awaiting Mac build

Everything below is written and lint-clean (`tools/swiftlint_lite.py`, 59 files) but
**uncompiled Swift** — no toolchain here. The protocol rules were verified instead with
the Python mirror (`tools/refcodec.py`: **1093/1093** checks against the official v1.1
`protocol/vectors.json`, 116 requests / 12 events, incl. the five changed v1 entries) and
the hostdsp v1.1 behaviour with a clang harness before the Swift/DSP tests were written.

**1 · Protocol / model** (`ProtocolConstants`, `LineParser`, `Message`, `Command`,
`ReplyCollector`, `PedalModel`)
- `knobRange = 1...5`, `expressionKnob = 5`, curves + `db`. `MAPS` 3…5 tokens, `ST`
  10…12 tokens, new `EXP <plugged> <value> <slot:param|->` reply (`Command.expression`
  = `EXP?`), `EV EXP 0/1` → `Event.expressionPlugged`, `EV KNOB 5` / `EV MAP 5`.
  Error text `knob-must-be-1-to-5` (mock + friendly text). `ParamInfo.displayValue`:
  `db` is linear in dB ("10dB"), unknown curves → lin.
- Model: `expressionMap`, `expressionPlugged`, `expression` (0 while unplugged),
  `expressionKnob` readout (`KnobReadout.isExpression/.title`), `knobsWithExpression`.
  `applyMaps`: tokens == pots+1 → last is the expression map; == pots → none.
  `applyKnobs` learns the **pot count** from `KNOBS?` (values − 1) — the one place a
  3-pot build is detected (shrinking 4→3 moves the 4th map into the expression slot).
  `EV KNOB 5` also marks the pedal plugged (firmware only sends it while plugged).
- `PedalSession`: handshake runs `EXP?` after `KNOBS?` (failure ignored — v1.0 firmware
  answers `ERR`), post-FX refresh re-reads `EXP?` when plugged/mapped, `refresh()` too.
  Saved maps are now pots + knob 5 (old 4-token presets still load); re-send after FX
  includes `MAP 5 …` / `MAP 5 -` like the others.

**2 · Knob-map UI** — `MappingView`: a fifth section **Expression pedal** appears only
while plugged (or while knob 5 is still assigned after an unplug, so it can be cleared);
same picker (slot + param, incl. 5th params EQ MidFreq / Comp Attack), same `MAP 5 …` /
`MAP 5 -`; map summary shows "Exp". Home: an **EXP** tile while plugged (`Components`
capsule, VoiceOver "Expression pedal"). Console tags unchanged.

**3 · Effects list / Audition** — built-ins 6–9 come from `FXLIST` + `PRM` (nothing
hard-codes 6; `V1Effects.all` has 10 entries for the mock, verbatim from the vectors).
`DSPEngine.builtinIDs` probes `btp_dsp_builtin_name` (0…9 now), `expressionKnobIndex = 4`,
`setExpressionPlugged`. `AuditionEngine`: `expressionPlugged/Value/Param`,
`availableParams` (all params of the loaded effect, incl. the 5th), `setExpression` (plugs
in), `setExpressionParam` (`set_map` knob 4 → slot 0 param), re-applied after each load.
`AuditionCard`: toggle *Expression pedal* → *Drives* picker → heel→toe slider — the wah
sweep on the Mac. `AppModel.auditionTarget` accepts any id hostdsp names.

**4 · Composer** — `PrimitiveCatalogue.compiledIn` = v1.1 (gain max 10, filter allpass,
phaser/peq/shelf/comp/gate); bundled `primitives.json` re-copied; `EffectGraph.Curve.db`,
unknown curve kept raw and reported as `BAD_PARAM <name> curve` by `GraphValidator`
(decoder no longer throws on it); FoundationModels schema + prompt rules + recipes
(tremolo **depth = D/2, offset = −D/2, two targets from one Depth knob**, wah → expression
pedal, phaser, 3-band EQ, compressor, boost, gate); `FakeBackend` answers for those words.
`GraphExamples`: tremolo fixed per firmware doc v1.1; new phaser, eq3, compressor, boost
(db curve), wah (Sweep first, notes say "map to knob 5"); 9 examples.

**5 · TCP / virtual pedal** — `FakePedalServer.act(_:)` mutates the fake's `MockPedal`
and pushes its events through the bridge; `testExpressionPedalOverTCP` covers
`EV EXP 1` → `MAP 5 0 2` → sweep `EV KNOB 5 900` → `MAP 5 -` → `EV EXP 0`.

**Demo** — `DemoScript` gained one step (plug → map knob 5 → A Mix → sweep → unmap →
unplug); `DEMO.md` table updated (10 effects, step 8). `tools/refcodec.py` mirrored to
v1.1. `make sync-dsp` re-run (only `dry.wav` had drifted; `make check-dsp` = 26 in sync).

**Tests** (by `func test` count): PedalCore **110** (Codec 49, Session 26, Vector 8,
Composer 13, TCP 14) · PedalDSP **29** (Smoke 10, Audition 19). New this round:
`testModelExpressionPedalV11`, `testDbCurveDisplaysInDecibels`,
`testTremoloExampleModulatesBelowUnity`, `testDbCurveAndUnknownCurveInGraphs`,
`testExpressionPedalMapAndPreset`, `testBuiltins6To9AndFifthParams`,
`testExpressionPedalOverTCP`, `testV11BuiltinsLoadAndProcess`,
`testExpressionKnobDrivesOnlyWhilePlugged`, `testLocalExpressionPedalSweepsAParameter`;
the vector replay extended with `@plug` / `@exp` steps and `EXP?`.

**Assumptions recorded**
- hostdsp's `set_knob(4, …)` applies even before `set_expression_plugged(1)` (verified
  in C; the header says a knob-4 write counts as plugged) — the DSP test asserts that,
  and `AuditionEngine.setExpression` plugs in explicitly anyway.
- Unplugging does **not** clear knob 5's map on the pedal (no rule says so); the app keeps
  showing the Expression row while a map remains, so Ben can unassign it.
- `EXP?` on a v1.0 pedal returns `ERR`; the handshake ignores that and the app behaves as
  before (no row, no tile).

## Previous round (2026-12-30): ask C — `TCPTransport` for the virtual pedal + silent launch — DONE, awaiting Mac build

**Transport** — `PedalCore/Sources/PedalCore/Transport/TCPTransport.swift`
- `TCPTransport` (`@MainActor`, `Transport`): `Endpoint(host, port)` default
  127.0.0.1:7331, `Options.connectTimeout` 5 s, display name "Virtual pedal (host:port)",
  console tag `TCP`. Same event contract as BLE (`connecting` → `connected` →
  `disconnected(reason)`), raw bytes into the session's `LineAssembler` (no line
  assembly in the transport, like BLE), whole lines written per `send`. Reconnect is
  the session's existing `ReconnectPolicy`: a refused connection is reported as
  "cannot reach 127.0.0.1:7331 — nothing is listening (is virtual_pedal running?)" and
  retried with back-off; peer close → "connection closed by the pedal"; connect timeout
  → "connect to … timed out". The virtual pedal's one-client rule is recognised: its
  `ERR BUSY another-client-is-connected` + close becomes "the virtual pedal already has
  a client (one at a time) — close the other one". No mock behaviour; the peer is the pedal.
- Socket seam: `ByteLink` protocol (`start(handler)`, `send`, `cancel`) with
  `NWByteLink` on Network.framework (`NWConnection`, TCP no-delay, `.waiting` treated as
  failure + cancel so *our* policy owns retries, 8 KiB receive loop) and an
  `UnavailableByteLink` where Network.framework does not exist (Linux CI).
- `Transport.consoleTag` (default "LINK"; BLE / TCP / DEMO) → `ConsoleLog.tag` stamps
  every `ConsoleEntry.tag`; the Console screen shows a coloured tag column and a header
  with the link's tag + name + state, and the transcript reads `[TCP] → PING` / `[TCP] ← PONG`.
- `SessionOptions.expectsBridge` (default true): the handshake skips `ESP?` and the RSSI
  poll when false. **Kept true for the virtual pedal**: I read
  `firmware/seed3/virtual/virtual_pedal.{h,cpp}` — the program includes the real
  `BridgeCore`, so `ESP?` is answered (`--rssi`, default -50) and `VER` carries the
  esp32 pair, exactly like BLE. (The option exists for a future bare-UART link.)

**App**
- `AppSettings.transport: TransportChoice` (bluetooth / virtual / demo; legacy
  `useSimulator` still decoded, no longer written), `virtualHost` / `virtualPort`.
  `AppModel`: `connectVirtual()`, `setVirtualEndpoint`, `chooseTransport`, `connect()`,
  `retryNow()`, `activeTransport`, `isVirtual`; launch connects the demo or the virtual
  pedal according to the saved choice (Bluetooth waits for the Connect screen).
- Settings → Connection: segmented **Bluetooth / Virtual pedal / Demo**, state, transport
  name, host:port editor (Apply / Return) when virtual, Connect/Disconnect, footnote per
  link; ESP? polling toggle only for Bluetooth. Connect screen: "Connect to the virtual
  pedal" card. Status bar: **Retry now** while a reconnect is pending (skip the back-off
  right after starting `virtual_pedal`).
- SETUP-MAC §8 (build/run `virtual_pedal`, choose the link, what the Console shows,
  entitlement notes), README, troubleshooting rows.

**Tests** — `Tests/PedalCoreTests/FakePedalServer.swift` (in-process stand-in for
`virtual_pedal`: accepts `ByteLink`s, routes bytes through `MockBridge` + the
vectors-faithful `MockPedal`, optional byte-chunked replies, refuses a second client
with the virtual pedal's exact line, can drop links / push unsolicited `EV`s, bare-UART
mode) and `TCPTransportTests.swift` (12): defaults/tag; connect + framing with replies
cut into 5-byte pieces and two lines per write; refused connection reason then success;
connect timeout; peer close; second-client refusal; unsolicited events; **full session
handshake like the virtual pedal** (ESP? answered, VER with esp32, console tags both
ways, FX/EV behave as over BLE) and on a bare UART link (no ESP?); session reconnect
when the virtual pedal restarts; give-up when nothing listens; **all setup-free
request vectors from `protocol/vectors.json` sent over the transport** (byte-chunked
replies) and compared; plus one real loopback socket round trip through `NWByteLink`
(`NWListener` on an ephemeral 127.0.0.1 port; skips itself where it cannot bind).
No external network anywhere.

**Silent launch (AudioConverter warning)** — `PedalDSP/Sources/PedalDSP/AVAuditionAudio.swift`:
the `AVAudioEngine` is now created on first use (first Play / sample-rate query), not in
`init`, and the input node is never instantiated or probed unless Live input was chosen
and permission granted (that was already the only place it was touched; the launch-time
log came from the engine object existing at startup). Dry/Effect, Play once, A/B and Loop
do not touch the input path at all — unchanged.

**Virtual pedal status (firmware side, FYI):** `firmware/seed3/virtual/` landed while I
worked (no README yet). I built it here and probed it over TCP: the first revision never
accepted a client because `Loop()`'s "way behind" check used unsigned arithmetic
(`if(now - next_tick > 200)`) and spun on tick 1 forever; the firmware agent has since
changed it to `static_cast<int32_t>(…)` in the tree (verified). The connect sequence I
implemented matches its code: nothing is sent on accept ("nothing is sent until it
talks, as over BLE"), replies may be split by `--notify-split`, one client at a time.

**Mirror housekeeping:** `firmware/demo-audio/dry.wav` changed again (now exactly 6.000 s);
re-synced into PedalDSP (`make check-dsp` in sync at hand-off — if the firmware tree moves
before the Mac build, `make sync-dsp` is the one command to run).

**First-compile risks:** `TCPTransport.swift` (Network.framework API use: `NWConnection`
state cases, `NWError` patterns, `NWProtocolTCP.Options`), `Transport.consoleTag`
default-in-extension vs `nonisolated` overrides, `VirtualEndpointEditor`'s
`TextField(value:format:)`, the `LegacyKeys` decode of `useSimulator`, and the
`#if canImport(Network)` loopback test's `NWListener(using:on: .any)`.

## Previous round (2026-12-30): audition follow-up — Dry/Effect, Play once, A/B, loop gap — built clean on the Mac, works

No `project.yml` change, **no change to any C source** (neither the mirrored firmware
files nor `CAuditionSupport`; `make check-dsp` still in sync). Swift only:

- `PedalDSP/Sources/PedalDSP/AuditionEngine.swift`
  - `setDry(_:)` = the local engine's bypass (`btp_engine_set_bypass`; the pedal's 5 ms
    crossfade, playback continues). `bypassed` drives the card's **Dry / Effect** toggle
    and the status label ("Loop · Dry", "Once · Effect", "Live · Dry").
  - Programs: `AuditionProgram` **loop / once / abDryThenEffect**; `clipMode` (loop|once,
    what Play does) and `program` / `phase` (loop, single, dryPass, effectPass, tail).
    `play(_:program:)`, `playAB(_:)`, `setClipMode(_:)` (a running loop takes it at the
    next pass boundary). `.once`: clip, then `tailSeconds` (2 s) of silence through the
    effect so the tail rings, then stop. **A/B**: bypass on → dry pass → in the 0.5 s
    silence the bypass crossfades off → effect pass → tail → stop, ending on Effect; a
    cancelled A/B restores the Dry/Effect setting it found.
  - **Loop gap**: the clip buffer handed to the C side is clip + 0.5 s of zeros
    (`clipGapSeconds`), so every wrap has an audible phrase boundary and A/B's silence
    comes for free; the effect's tail rings through it (desired).
  - Sequencing is done from the 20 Hz `tick()` using the render-frame counter
    (`cycleOrigin` / `passIndex`), so a pass boundary is never missed, and all switches
    happen inside the silence where they are inaudible. Rewinding the clip (needed by
    Play once / A/B) re-sets the clip buffer, which is only legal while nothing renders —
    so those two restart the audio hardware briefly when something is already playing;
    Loop ↔ Loop target switches and Dry/Effect never restart.
- `PedalApp/Shared/Components/AuditionCard.swift`: second row **Dry | Effect** (disabled
  while an A/B pass runs) and **Loop | Play once**; button **"A/B: dry, then effect"**;
  status text per phase. `AuditionSheet` (composer "Hear it") auto-starts the A/B and
  stops playback when dismissed.
- Tests (`AuditionEngineTests`, fake backend + fake clock, +7): Dry toggle keeps playing
  with no hardware restart and the output equals the input after the fade; the loop
  inserts exactly 0.5 s of silence at the wrap; Play once → tail → stop by the clock and
  restarts from the beginning; A/B dry → (silence, bypass off) → effect → tail → stop on
  Effect; A/B rewinds (one restart) while Loop switches never restart, cancel restores
  Dry/Effect, completion ends on Effect; clip-mode change applies at the next boundary;
  live input has no clip program and the mode resumes on return to the clip.
- README table row and SETUP-MAC §7 updated.
- Mirror housekeeping: the firmware tree moved on since ask B (`btp_dsp.cpp` and
  `pedal.h` now use `std::atomic` with release/acquire for `pending_swap` / `active` /
  `on` / `bypass_` — the TSan finding below is addressed — and `dry.wav` changed in its
  last few ms). The cpp copy was already current; `dry.wav` re-synced; `make check-dsp`
  in sync. Re-verified here with the updated library: firmware `ctest` passes; my C
  harness for the new behaviour (loop gap silent, wrap, dry peaks in == out, silence
  freezes the position) passes; the TSan stress (40 loads while rendering) now reports
  only the intended knob-float reads (`LfoProcess`/`ShaperProcess` vs `SetParam`).

**Mac:** `make test` (PedalDSP tests), BTPedal-macOS ⌘R → Library → Wobble Verb → card:
Play (Loop, hear the gap), Dry/Effect while playing, Play once, A/B; Composer → Hear it
should start dry then effect by itself. First-compile risks: only new Swift in the two
files above (`Picker` with `Bool` tags, `AuditionProgram` tags).

## Previous round (2026-12-29): ask B — audition (hear effects in the app) — built clean on the Mac, works

(Mac result: PedalDSP C++ + Swift compiled first try; Wobble Verb plays, knobs relabel
Rate 0.8Hz / Depth 4.0ms / Mix 40% / knob 4 "—", cost 58 of 100 = app estimate 58.)

**What exists now**

- `app/PedalDSP/` — SwiftPM package, `cxxLanguageStandard: .cxx17`:
  - `Sources/CPedalDSP/` — verbatim copies of the 25 files in `firmware/hostdsp/sources.txt`
    (`include/btp_dsp.h` public + `module.modulemap` → `import CPedalDSP`, `btp_dsp.cpp`,
    `core/*` = seed3 core, `DaisySP-LGPL/Source/Effects/reverbsc.*` kept as its own
    group; `LICENSE-NOTE.md` explains the LGPL-2.1 situation; README too).
    `tools/sync_dsp.py` mirrors them (+ `firmware/demo-audio/dry.wav` into
    `Sources/PedalDSP/Resources/`); **`make sync-dsp`** refreshes, **`make check`** (via
    `check-dsp`) fails on any drift or stale file. Header search paths `core` and
    `DaisySP-LGPL/Source`; `BTPEDAL_TARGET` undefined; `link "c++"` in the module map plus
    `linkedLibrary("c++")` so the pure-Swift app links the C++ runtime.
  - `Sources/CAuditionSupport/` — C11 real-time glue (`aud_*`): clip loop, live-input SPSC
    ring with prefill cushion and linear resampling (input rate ≠ engine rate), chunking
    to the engine's max block, in/out peak meters, output clamp ±2 and NaN guard, mute,
    and the **load handover guard** `aud_set_loading` (see "threading" below). The Swift
    render closures are one C call each; no Swift object is touched on audio threads.
  - `Sources/PedalDSP/` — `DSPEngine` (safe wrapper over every `btp_*` call incl. the
    additive helpers), `WAVFile` (RIFF reader PCM 8/16/24/32 + float, mono mix, resample;
    `bundledDryClip()`), `AuditionEngine` (`@MainActor @Observable` state machine:
    idle → starting → playing / failed; targets `.builtin(id)` / `.graph(json)`; input
    clip / live with permission flow and fallback; four local knobs with pedal semantics
    — unprimed knobs show the effect's defaults, moved knobs keep their position across
    loads, Reset rebuilds the engine; engine cost via `btp_engine_graph_cost`; meters,
    clip position, elapsed, auto-stop after 20 min; restart on audio configuration
    change), `AVAuditionAudio` (AVAudioEngine: `AVAudioSourceNode` → `aud_render`,
    `AVAudioSinkNode` on the input node → `aud_push_input_*`; iOS session
    playAndRecord/playback; mic permission via `AVAudioApplication` / `AVCaptureDevice`),
    `FakeAuditionAudio` + `FakeClock` for tests and previews.
  - `Tests/PedalDSPTests/` — `DSPSmokeTests` (8: library facts, wobbleverb cost 58/100 and
    `ERR GRAPH` text, **load wobbleverb.json + 1 s processing: no NaN, output ≠ input**,
    bypass identity after the fade, knobs/maps/built-ins incl. default-map rule, tempo
    call, bundled clip decodes 48 kHz/6 s, synthetic WAV formats) and
    `AuditionEngineTests` (11, fake backend + **fake clock**: start/labels/meters, switch
    targets without hardware restart + graph cost, defaults vs primed knobs + reset,
    stop/toggle, live permission denied/granted + ring flow, auto-stop by clock, start
    failure recoverable, configuration change rebuilds at 44.1 kHz, cost without audio,
    refused load keeps the previous effect).
- App: `AppModel.audition` (`AVAuditionAudio` live, `FakeAuditionAudio` in previews),
  `auditionTarget(forBuiltin:)` / `auditionTarget(for:)` (graph → the same wire bytes the
  upload sends); `Shared/Components/AuditionCard.swift` ("Audition on this device":
  Play/Stop, Demo clip / Live input picker, in/out meters, engine cost of budget **next to
  the validator's estimate** (highlighted when they differ), four sliders under the label
  **"Audition knobs (this device only)"** with the engine's param names and OLED-style
  values, Reset, footnote that the pedal's knobs are never set) + `AuditionSheet`;
  `GraphDetailView` shows the card under the pedal actions; `EffectsView` built-in rows
  get an ear button (and leading swipe "Hear") that opens the card inline; the composer's
  proposal card has **"Hear it"** next to **"Try on pedal"** (opens the sheet). The app
  stops the audition when it goes to the background (no background-audio mode).
- `project.yml`, `Makefile` (`test` = both packages, `sync-dsp`, `check-dsp`, `check`),
  `.gitignore`, README, SETUP-MAC §7 (how to hear effects on the Mac, mic permission).

**What ran HERE (Linux):** the C/C++ side was compiled and exercised for real with the
system clang/gcc — the firmware's own `cmake … && ctest` (passes), then my harness over
the *mirrored* copies + `CAuditionSupport` under **AddressSanitizer + UBSan** (cost
58/100, built-in names 0..5, wobbleverb params/map/display, 1 s processing no NaN and
output ≠ input, bypass identity, knob → param, map/unmap, Delay param names, clip loop
across chunk/wrap, ring prime/underrun/overrun, 44.1→48 k resampling, mute, meters) and a
**ThreadSanitizer** stress test (40 loads of built-ins/graphs while another thread renders
every 10 ms, knobs/maps/input switching). No Swift compiled here (no toolchain);
`swiftlint_lite` 56 files clean; `sync_dsp --check` in sync.

**Threading finding for the firmware agent (not a blocker, handled on the app side):**
`Pedal::LoadSlot` hands the compiled staging graph to the audio thread with a plain
`bool pending_swap` and `std::atomic_signal_fence` — right on the single-core Seed3, a
formal data race on the host (TSan flags `pedal.cpp:125/360`, `graph.cpp:504-517`,
`ReverbSc::Init`, `DelayBuffer::Init` …), and on arm64 the compiler-only fence does not
order the stores. The app therefore never overlaps a load with `process()`:
`AuditionEngine` waits until the previous swap has been consumed (fade 240 frames + two
render blocks, bounded 250 ms), raises `aud_set_loading` (render passes dry and skips the
engine; the flag is seq_cst and `frames_rendered` is release/acquire, giving a proper
happens-before edge), loads, lowers the flag. After that TSan reports only the intended
"control writes a scalar, audio reads it" pattern (`bypass_`, `s.active`, param floats
from `SetParam`) — benign on arm64/x86 (aligned word stores) but would be cleaner as
`std::atomic<…>` relaxed. Suggest for `hostdsp`: `std::atomic_thread_fence(release)` in
`LoadSlot` and an acquire load of `pending_swap` in `ProcessSlot` when `!BTPEDAL_TARGET`.

**First-compile risks (all new, uncompiled Swift):** the whole `PedalDSP` Swift target
and its tests; C macro constants (`BTP_OK`, `AUD_INPUT_*`) import as `Int32`/`Int` — I
convert explicitly; `withUnsafeTemporaryAllocation` in the sink block; `Result { … }`
pattern matches with `as DSPError`; `.task(id:)` on `AuditionTarget` (Hashable);
XcodeGen scheme `package: PedalDSP/PedalDSPTests`. If SwiftPM complains about the custom
`module.modulemap` + `publicHeadersPath`, delete `Sources/CPedalDSP/include/module.modulemap`
(SwiftPM then generates an equivalent umbrella module) and keep `linkedLibrary("c++")`.

## Previous round (2026-12-29): ask A — on-device composer on the Mac — built clean on the Mac, works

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

## Where we are

All seven chunks plus asks A, B, C and the firmware v1.1 round are **written**. Everything up to and including ask A
builds clean and runs on Ben's Mac (BTPedal-iOS as "My Mac, Designed for iPad") against
the simulator. Ask B (PedalDSP + audition) is uncompiled Swift over a C/C++ core that was
compiled and sanitizer-tested here. Next step: `make xcode`, `make test`, run.

## Chunk table (order per orchestrator: 0, 1, 2, 5, 3, 6, 4)

| Chunk | Status | Where it stands |
|---|---|---|
| 0 Skeleton, `project.yml`, README, Makefile, docs | written | `project.yml` now uses `type: syncedFolder` (XcodeGen 2.49+, `projectFormat: xcode16_0`), macOS target first-class (sandbox + bluetooth entitlement, document type, test action runs the package tests). README, SETUP-MAC, TESTING-WITH-ESP32, DEMO, Makefile, .gitignore. |
| 1 Codec + model + tests vs vectors | written, re-ported to official vectors | `VectorTests` replay all request / event / framing / bridge / upload_example / PRIMS cases from `protocol/vectors.json` (by path when `protocol/` is beside `app/`, else the bundled copy). `CodecTests` 45, `SessionTests` 24, `VectorTests` 8 test functions. |
| 2 MockTransport + five screens + previews + demo | written; previously built OK on Mac | Mock reproduces the vectors exactly (factory state, default-map rule, BUSY window, uploads). Screens: Home, Effects, Mapping, Console, Settings (+ Connect, Library, Graph detail, Composer). `DemoScript` is also a unit test. |
| 5 Custom effects: graph, validation, storage, upload, screens | written | `EffectGraph` (Codable, wire = compact sorted-key JSON of the full graph), `GraphValidator` in firmware order with firmware reason strings, `GraphLibrary` file-per-graph (+ iCloud folder), `SettingsStore`, UPLOAD/DATA/COMMIT with zlib CRC-32, Library + Graph detail. |
| 3 BLETransport + Connect + TESTING-WITH-ESP32.md | written | CoreBluetooth transport (NUS, MTU 128 request, chunked writes, reassembly, RSSI, connect timeout) + scanner; `@preconcurrency import CoreBluetooth` after the 47 warnings. Doc written. |
| 6 AI composer | written; A-round changes await Mac build | `ComposerBackend` protocol; **FoundationModels on-device backend preferred whenever available, regardless of transport**; Auto / On-device / Canned preference; availability reason never hidden (Settings + Compose header); dynamic schema from the catalogue, few-shot, validate + retry up to 2 more attempts with friendly notes; `FakeBackend` ("Canned answers (offline)") for fallback/tests; no cloud backend, no API key anywhere. Try on pedal (115) / Save / Keep on pedal; edits pass the current graph and show a parameter diff. 12 composer tests. |
| B Audition (PedalDSP + AuditionEngine + cards) | built clean on the Mac, works, incl. Dry/Effect, Play once, A/B, loop gap | Firmware DSP engine in the app. C side verified here under ASan/UBSan/TSan. |
| C Virtual pedal link (`TCPTransport`) | written; awaiting Mac build | Network.framework transport + link picker + console tags; tested against an in-process fake virtual pedal. |
| v1.1 Expression pedal, built-ins 6–9, new primitives | written; awaiting Mac build | Knob 5 end-to-end (protocol → model → Mapping row / Home tile → saved maps → audition slider); 10 built-ins from FXLIST; catalogue/validator/composer recipes on v1.1 primitives; tremolo example fixed. |
| 4 Polish | written | Reconnect back-off policy (Settings), toasts for every session error with plain-language texts for all firmware `ERR` reasons, VoiceOver labels/values on every control and tile, original app icon (`tools/make_icon.py` → `PedalApp/Resources/Assets.xcassets`). |

## What was executed WHERE

**This container (Linux, no Swift toolchain — swift.org blocked):** nothing Swift was
compiled or run here. What did run here, on the current tree:

- `python3 -I tools/refcodec.py --check ../protocol` → **781/781 official checks pass**
  (Python mirror of parser, serializer, assembler, validator, simulated Seed3 + bridge).
- `python3 -I tools/refcodec.py --selftest ../protocol` → 21/21.
- `python3 -I tools/swiftlint_lite.py PedalCore PedalDSP PedalApp` → 56 files, no structural findings.
- C/C++: firmware `cmake`+`ctest` pass; mirrored sources + glue under ASan/UBSan (harness) and TSan (load-while-rendering stress) — see the ask B section.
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
make xcode                # REQUIRED this round (network.client entitlement, NSLocalNetworkUsageDescription)
make test                 # swift test --package-path PedalCore && swift test --package-path PedalDSP
# Virtual pedal: cmake -S firmware/seed3/virtual -B build/virtual && cmake --build build/virtual
#                ./build/virtual/virtual_pedal   → app: Settings → Connection → Virtual pedal
# In Xcode: scheme BTPedal-macOS ⌘R → Library → Wobble Verb → Audition on this device → Play
#           (demo clip through the firmware DSP); Live input asks for the microphone.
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

- **2026-12-31 (v1.1)** Pot count is learned from `KNOBS?` (values − 1), not from `MAPS`
  (whose 5th token is the expression map only while assigned). Expression row/tile shown
  only while plugged or still mapped. Presets store pots + knob 5; an unmapped knob 5 is
  re-sent as `MAP 5 -` after FX only when the preset says so. Unknown `curve` words are
  kept and rejected by the validator (`BAD_PARAM <name> curve`) rather than failing decode.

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
