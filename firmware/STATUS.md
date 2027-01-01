# Firmware status

Last updated: 2026-12-31 (firmware agent, chunk 10 done on the host). All ten chunks have
something runnable and tested on the host. **First hardware run 2026-12-31:** `btpedal.bin` boots on Ben's Seed3
(codec alive, DIAG lines, 4 % CPU); the ESP32-C3 bridge crash-looped (NimBLE-Arduino 2.3.6 vs
arduino-esp32 3.3.13 — fixed, see changelog); the old step-0 blink never lit the LED (ladder
built, root cause open). Scripts live on a `noexec` mount in the build sandbox, so they are
invoked as `bash tools/<script>.sh`; host binaries were built with `BTP_BUILD_DIR=/home/claude/build`.

## First hardware data points (Ben's boards, 2026-12-31)

| Measurement | Value | Condition |
|---|---|---|
| Seed3 detected | `board: Seed3` (libDaisy PH6 strap), runs from SRAM via bootloader v6.4 | `btpedal.bin` 164,160 B, dfu-util to 0x90040000 |
| CPU load, factory state (A = Delay cost 22, B = None), 48 kHz / 48, **400 MHz** (libDaisy default, `hw.Init()` without boost) | `cpu avg 4% max 5%` | bare board, nothing wired, no link |
| Input noise floor, peak over 1 s | `in_peak -86.8 dBFS` (first line `0.5` then `-38.6` = power-up transient) | bare Seed3, input pins floating, no input buffer yet |
| Raw ADC, floating pins | `adc 671 609 593 640 tip 671 ring 593` | nothing wired: meaningless but stable — proves the ADC path |
| ESP32-C3 | chip MAC `38:44:be:46:43:18`, 4 MB flash (`Flash ID 164046`), esptool-js write + md5 OK | advertised name therefore `BTPedal-431A` (BLE address = MAC + 2) |
| **BLE end to end (first)** | iPhone nRF Connect sees `BTPedal-431A`, connects, subscribes to TX, writes `ESP?\n`, receives `ESP 0.1.0 -53`; console `tx adv 9 dBm`, `adv active 1` | bridge image `e60f6224…` (NimBLE-Arduino 2.6.1, +9 dBm, name in ADV / NUS UUID in SCAN_RSP); RSSI −53 dBm phone on the bench |
| Seed3 variant | 65 MB SDRAM version confirmed (Ben) | the SDRAM pools (11.6 MB) and `BTP_BIG_BSS` placement are the right design for this board |

Cost-table calibration from the CPU number: 4 % of 400 MHz at 48 kHz ≈ 330 cycles/sample for
the whole callback (Delay graph + the fixed per-block work: peak meter, two slots' fade/bypass
mixing, control-signal blocks). The table predicts Delay at 220 cycles/sample (cost 22 × 10),
so the model is within ~1.5× including overhead — the budget of **100 per slot corresponds to
roughly 12–18 % CPU per slot at 400 MHz**, i.e. both slots maxed out land around 30–40 %.
Nothing changes in the table (it lives in `primitives.json`, byte-identical); the budget is
simply known to be conservative. `hw.Init(true)` (480 MHz) is available if headroom is ever
wanted; not enabled, the measured configuration is the shipped one.

## Chunk table

| Chunk | Status | One-command test | Result |
|---|---|---|---|
| 0 Toolchains | DONE | `bash tools/build-seed3.sh all && bash tools/build-esp32.sh all` | Seed3 `btpedal-blink.bin` = 88,292 B (internal flash; = ladder rung 3), ladder rungs 0–2 = 1,740 / 68,024 / 88,516 B; ESP32-C3 `blink_c3.ino.bin` = 281,968 B, `NimBLE_Server.ino.bin` (bisect example) = 591,552 B |
| 1 DSP core | DONE — re-implemented on the chunk-7 graph engine | `BTP_BUILD_DIR=/tmp/b bash tools/test-host.sh` (suite `graph`) | the six built-ins are graphs; acceptance tests (tap-tempo accuracy ±0.5 %, reverb decay, bounded output, no denormals, no NaN) pass |
| 2 Demo audio | DONE | same script (renders `demo-audio/`, exits non-zero on any peak > −0.5 dBFS) | 12 WAVs, 6.0 s, 48 kHz mono 16-bit; all peaks ≤ −3.2 dBFS; table below |
| 3 Protocol (revised two-slot v1) | DONE | same script (suites `protocol`, `knobs`, `json`; ESP32 `bridge`) | **94 request vectors + 6 framing + 12 bridge vectors replay byte-exactly**; throttling, click-free swaps, modes, tap averaging, persistence tested |
| 4 OLED UI | DONE (knob-map editor removed 2026-12-28 per Ben) | same script (suite `ui`; PNGs in `seed3/tests/out/`) | 9 screens rendered: Home ×4 (incl. CLIP), effect list ×2, settings ×2, tuner; page cycle Home → list A → list B → Settings → Home |
| 5 Seed3 hardware glue | DONE — **runs on Ben's Seed3** (2026-12-31: codec, DIAG, 4 % CPU) | `bash tools/build-seed3.sh` | `btpedal.bin` = **172,416 B** after chunk 10 (Daisy bootloader image, runs from SRAM: 35 % of 480 KB, DTCM 77 %), SDRAM 11.6 MB; `HARDWARE-BRINGUP.md` step 0 rewritten from the real run |
| 6 ESP32-C3 bridge | DONE — crash-loop fixed on hardware (NimBLE-Arduino 2.6.1, boots, banner OK); second image was not seen by scanners while the library example was → **advertising aligned with the example (+9 dBm, name in ADV); awaiting Ben's re-flash** | `bash tools/build-esp32.sh` | `btpedal_bridge.ino.bin` = **607,232 B** (19 % of 3 MB app partition), merged 4 MB image (SHA-256 `e60f6224…`); `esp32c3/TEST-WITH-NRF-CONNECT.md` has the console banner and the crash signature |
| 7 Custom effect graphs | DONE (pitch deferred) | same script (suite `graph` + `protocol` upload vectors) | WobbleVerb example parses/runs/renders; 27 malformed cases rejected with the exact `ERR GRAPH` reasons; chunked upload round-trips; `protocol/primitives.json` generated |
| 9 Virtual pedal (`seed3/virtual/`) | DONE | same script (builds `virtual_pedal`, runs `virtual_tests`: 4 cases / 269 assertions, 93 of 94 request vectors replayed byte-exactly over TCP + bring-up scenario; scripted smoke session) | `virtual_pedal --port 7331 --oled-png /tmp/btpedal-oled.png`; TCP 127.0.0.1:7331, real bridge + Seed3 path, 48 kHz audio thread, 1 kHz control tick, OLED PNG/ASCII, stdin/script controls, file-backed persistence |
| 10 Expression knob 5, phaser, EQ, comp/gate, boost, protocol v1.1 | DONE on the host (2026-12-31; nothing of it on hardware yet) | `BTP_BUILD_DIR=/home/claude/build bash tools/test-host.sh` | 116 request vectors (94 v1 + 22), 12 events; 17 primitives; built-ins 6–9; 5 new demo WAVs; core 48 cases / 3,948 assertions; hostdsp 6 cases / 555; bridge 5 / 48; virtual 115 vectors over TCP |
| 8 Host DSP library + `render_graph` | DONE | same script (builds `hostdsp/` with clang `-std=c++17`, runs its 5 cases / 537 assertions incl. a concurrent load/render test, checks `render_graph` == `render_demo` bit for bit) | `libbtp_dsp.a` (244 KB, clang 18 strict C++17, header compiles as C99); `render_graph` CLI; WobbleVerb via the library is byte-identical to `demo-audio/wobbleverb.wav` |

Totals (after chunk 10): Seed3 core 48 doctest cases / 3,948 assertions; ESP32 bridge 5 cases / 48 assertions; host DSP library 6 cases / 555 assertions (TSan/ASan/UBSan clean on the v1 set); virtual pedal 4 cases (115 of 116 request vectors replayed over TCP + the bring-up scenario).

## Requirement changes received after chunks 0–2 (all absorbed)

1. **PROTOCOL.md revised** (two slots A/B, per-slot on/off, global bypass, `SWMODE`, `TEMPO`, slot-qualified maps, `EV BYPASS` gone) — the single-slot parser/vectors were never shipped; everything targets the revised text.
2. **PINMAP.md v1** — followed in `seed3/src/hw_config.h`: OLED DC D9 / RES D11, knob 4 A3, expression tip A4, ring sense A5, ESP32 UART GPIO4/5, output inverted (`kInvertOutput = true`).
3. **EFFECT_GRAPH.md / chunk 7** — graph engine is the only DSP path (see below).
4. **Four knobs** (Ben) — `BTP_KNOB_COUNT` defaults to 4; three still builds.
5. **Electrical relay** (bootloader menu item, PINMAP final, CPU-load readout) — see "Answers to the electrical agent".

**Architecture decision (recorded, not asked):** the chunk-7 graph engine is the *only* DSP
path. The six built-in effects are graph JSON compiled at boot (`core/builtin_graphs.cpp`);
custom effects (ids 100–115) are the same JSON from flash. The hand-written chunk-1
`effects.cpp` was deleted rather than kept in parallel; its acceptance tests were re-targeted
at the graph versions. One code path to test and budget; the built-ins exercise the
parser/validator on every boot.

## Chunk 0 — toolchains

| Component | Version / commit | Source |
|---|---|---|
| arm-none-eabi-gcc | 13.2.1 (Ubuntu `gcc-arm-none-eabi` 15:13.2.rel1-2) | apt |
| libDaisy | `d74d16d4` (v9.0.0-13 = upstream master 2026-12-14) — v9.0.0 added Seed3 detection (PH6 strap) and 192 kHz; the Seed3 codec is driven through the same reset-pin path as the Seed rev4 (no I2C driver in libDaisy, none needed) — verified: `board: Seed3`, audio alive | github.com/daisyaudio/libDaisy (org renamed from electro-smith; old URLs redirect) |
| DaisySP | `2c72eaf9` (V1.0.0-30) | github.com/daisyaudio/DaisySP |
| DaisySP-LGPL | `c89d380c` (holds ReverbSc) | github.com/daisyaudio/DaisySP-LGPL |
| arduino-cli | 1.6.1 | GitHub release tarball |
| esp32 Arduino core | 3.3.13 (ESP32-C3 tool subset only) | GitHub release assets |
| NimBLE-Arduino | **2.6.1** (was 2.3.6 — crashes at init on arduino-esp32 ≥ 3.3.7; 2.3.8 is the minimum) | GitHub release tarball (vendored into `esp32c3/lib/`, gitignored; `build-esp32.sh` replaces a wrong version) |

Network workarounds (documented, not fought): `espressif.github.io`, `downloads.arduino.cc`
and `www.github.com` are blocked in the sandbox. The identical `package_esp32_index.json`
is attached to every arduino-esp32 GitHub release and every tool URL inside it is on
github.com; `tools/setup-esp32-core.sh` fetches that, trims it to the C3 tool set (saves
~700 MB) and serves it as a `file://` index. arduino-cli's "builtin" tools (ctags,
discoveries) come from their arduino/* GitHub releases and are unpacked into
`packages/builtin/tools/`. DaisySP's LGPL submodule URL is rewritten to `github.com`.
arduino-cli still prints cosmetic "Error initializing instance: library_index.json" lines.

## Chunk 3 + 7 — protocol, graph engine, custom effects (`seed3/core/`)

Files: `json.h/.cpp` (bounded jsmn-style tokenizer: 640 tokens, depth 16, no allocation, no
exceptions), `codec_util` (base64, CRC-32), `primitives.h/.cpp` (catalogue + DSP for 12
primitives), `graph.h/.cpp` (parser/validator → `GraphDesc`, Kahn topological order,
`GraphInstance` runtime with summed inputs and block-rate control signals),
`builtin_graphs.cpp`, `effect_bank` (built-ins + 16 custom slots behind a `GraphStore`
interface: RAM on host, QSPI on target), `knob_mapper` (knob → slot:param), `tap_tempo.h`,
`line_buffer.h`, `pedal.h/.cpp` (slots, modes, events, persistence), `protocol.cpp`.
ESP32 side: `esp32c3/btpedal_bridge/bridge_core.h` (header-only, Arduino-free) + `esp32c3/tests`.

Generated artefacts (regenerated by `tools/test-host.sh`, never hand-edited):
`protocol/primitives.json` (from the C++ table via `seed3/demo/prims_dump`) and
`protocol/vectors.json` (from `tools/gen-vectors.py`, which embeds the firmware's exact
`PRIMS` text and computes the upload example's CRC/base64 chunks).
`protocol/examples/wobbleverb.json` is the spec's example as valid JSON.

**Changelog of the generated files (for the app agent):** v1 2026-12-28 — initial
`vectors.json` (94 requests / 9 events / 6 framing / 12 bridge) and `primitives.json`
(12 primitives, budget 100). No breaking change since. Any future breaking change will be
listed here with a one-liner.

**Firmware changelog:**
- 2026-12-31 (chunk 10, firmware v1.1 — host only) — **(1) Expression pedal = knob 5.** `kMaxKnobs` 4 → 5 (`kExpKnob = 4`), `KnobMapper::UpdateExpression(raw, plugged)` with the pots' smoothing/hysteresis, `ApplyKnob` refuses to drive a parameter while unplugged, `ControlsLogic` plug detection (ring < 98.5 % of the rail, or tip ≥ 3 % below ring; 1 s release), `Pedal::UpdateExpression/SetExpression/SetExpressionUnplugged`, `EV EXP`, `EV KNOB 5`, `MAP 5`, `EXP?`, `MAP?`/`STATE?` append the fifth token only while assigned (v1 replies byte-identical), `KNOBS?` ends in 0 when unplugged, FX emits `EV MAP 5 -` only if it was assigned, persisted in `PedalSettings.map[4]` (old settings read it as unassigned: no reset on Ben's pedal). OLED Home tightens to 16-px cells and adds an "E" row while a pedal is plugged in (`home-expression.png`). hostdsp: knob index 4 accepted everywhere + `btp_engine_set_expression_plugged()`. **(2) Phaser:** `Svf` mode 4 = allpass (`v0 − 2k·v1`), `filter.type allpass`; new `Allpass1` first-order stage; `phaser` primitive (4/6/8 stages, centre_hz, depth_oct via `mod` like `filter.mod_oct`, internal regen, mix; cost 16); built-in **6 Phaser** (Rate/Depth/Regen/Stages, tempo-synced). **(3) EQ:** `Biquad::SetPeaking/SetShelf` (RBJ), `peq` (cost 3), `shelf` low/high (cost 3); built-in **7 EQ** (Low/Mid/High/Level + MidFreq as 5th param). Stability verified at 20 Hz Q 10 ±15 dB and 15 kHz Q 10 (magnitude within 1 dB of target, tails decay, no subnormals). **(4) Comp/gate:** `comp` (feed-forward peak detector per sample, gain computer with fixed 6 dB soft knee once per 1 ms block, ramped; cost 4), `gate` (4 dB hysteresis, range; cost 3); built-in **8 Comp** (Threshold/Ratio/Release/Makeup + Attack 5th). `gain`/`env` semantics untouched. **(5) Boost:** `gain.gain` max 4 → 10 (the only existing-vector effect is the `PPAR gain` line inside the PRIMS vector, which changed anyway; no built-in uses > 4, demo WAVs of the six v1 effects are unchanged); new curve **`db`** (display in dB, node target gets 10^(dB/20)); built-in **9 Boost** (Gain dB 0–20, Tilt ±100 % on the tone bands, Level). **(6)** Correct Tremolo example (depth = D/2, offset = −D/2) written into EFFECT_GRAPH.md "Examples" for the app agent. Docs: PROTOCOL.md v1.1, EFFECT_GRAPH.md v1.1, HARDWARE-BRINGUP.md 3.4/3.4a, this file. `primitives.json` regenerated (17 primitives, curves incl. `db`); `vectors.json` 116 requests / 12 events: the 94 v1 request vectors are byte-identical except `FXLIST` ×2 and `PRIMS` (catalogue grew) and the two "knob out of range" cases (`MAP 5` is legal now; text `knob-must-be-1-to-5`). Demo WAVs: `phaser.wav`, `phaser-8stage.wav`, `eq-scoop.wav`, `comp-squash.wav`, `boost-bright.wav` (no clipping). Tests: +5 graph cases (allpass/phaser notches, peq/shelf extremes, comp static curve + attack, gate hysteresis, gain 10 / db curve / four built-ins), +1 knobs, +3 protocol (incl. ControlsLogic jack detection), UI expression renders, hostdsp v1.1 case, virtual scenario extended (MAP 5, EV EXP, sweep, unplug). Full host pipeline green; both target images rebuilt (sizes below).
- 2026-12-31 (first hardware night) — **Seed3: `btpedal.bin` runs** (bootloader v6.4 via flash.daisy.audio, app via `dfu-util -a 0 -s 0x90040000:leave`; web programmer refuses BOOT_SRAM images). Boot order in `main.cpp` changed so a failure is never silent: raw-register LED on first, USB log before the first SAI call, one line per init step, 1 Hz heartbeat when running. **Bring-up ladder** added (`make LADDER=0..3` → `ladder0-rawled` 1,740 B bare-register LED, `ladder1-led` 68,024 B `hw.Init()`+blink, `ladder2-usblog` 88,516 B one log line per step 500 ms apart, `ladder3-audio` 88,292 B = the new `btpedal-blink.bin`: LED lit before `StartAudio`, log, callback counter); `src/blink_main.cpp` replaced by `src/ladder/*.cpp` + `src/raw_led.h` + `src/boot_probe.h`. Root cause of the old blink's dark LED is **still open** — by inspection libDaisy's Seed3 support is fine (v9.0.0 detects PH6, codec via reset pin, the bootloader proves cold `Init()` works, the main firmware proves `StartAudio` works warm); the ladder bisects cold-boot vs warm. **BOOT_QSPI evaluated and rejected**: libDaisy refuses QSPI writes while executing from QSPI → no persistence (detail in chunk 5). **ESP32-C3: crash-loop root-caused and fixed.** Serial capture: `Instruction access fault`, `MEPC 0x0`, `RA 0x420385d0` = `r_lld_env_init` ← `btdm_controller_init` ← `esp_bt_controller_init` ← `NimBLEDevice::init` (symbolised against the ELF `a65ddef04…`). arduino-esp32 ≥ 3.3.7 frees the BLE controller memory in `initArduino()` unless a library declares BLE use (`bleInUse()` / `esp32-hal-alloc-ble-mem.h`); NimBLE-Arduino 2.3.6 predates that and never did → the controller initialises into freed memory and calls a null pointer. NimBLE-Arduino 2.3.8 (2026-03-02) is the fix ("Crash on init with esp32 devices with Arduino core 3.3.7 and later"); vendored **2.6.1** (2026-12-20), `build-esp32.sh` now replaces a wrong vendored version and builds `--clean` (arduino-cli's cache trusted stale 2.3.6 objects on this mount). Sketch: USB-CDC console (never UART0) with a boot banner (core/NimBLE/IDF versions, chip rev, flash size, name `BTPedal-xxxx`, address, advertising result) and a 5 s status line (adv/connected, RSSI, MTU, line counters, free heap); `g_server->start()` replaces the deprecated `svc->start()`; scan response enabled *before* `setName` so the 128-bit NUS UUID sits in the 31-byte advertisement and the name in the scan response; `adv->start()` result checked and printed. `BridgeCore` gained passive counters (`GetStats()`, `Rssi()`, `Mtu()`; +1 host test case, 5/5 pass). Bisect image `bash tools/build-esp32.sh example` → `build-example/NimBLE_Server.ino.merged.bin`. **Second round, same night (advertising not seen):** the fixed image booted (`advertising`, heap 178,904 free) but no scanner saw `BTPedal-431A`, while NimBLE's own `NimBLE_Server` example (`bash tools/build-esp32.sh example`) appeared on the iPhone at once from the same board. Payload audit against NimBLE-Arduino 2.6.1 found no malformed packet (flags 0x06 always present — constructor `NimBLEAdvertising.cpp:47`; ADV = flags + 128-bit UUID 21 B, SCAN_RSP = name 14 B; legacy `ble_gap_adv_start`, `CONFIG_BT_NIMBLE_EXT_ADV` unset; `start()` cannot return true unless the controller acked `ble_gap_adv_set_data`/`rsp_set_data`/`adv_start`). Concrete differences to the working example: **TX power +3 dBm (`setPower(3)`) vs the core default +9 dBm** (`CONFIG_BT_CTRL_DFT_TX_POWER_LEVEL_P9`; on a Super Mini antenna), and name-only-in-SCAN_RSP vs name-in-ADV. Sketch now mirrors the example: no `setPower` (+9 default), `setName` → `addServiceUUID` → `enableScanResponse` → `start` (name in ADV, NUS UUID in SCAN_RSP = Nordic `ble_app_uart` layout), no explicit `g_server->start()`; banner prints TX power per type and a hex dump + decode of the final ADV and SCAN_RSP payloads, status line adds `adv active`/`tx adv`. `BridgeCore` untouched. Diagnostic variant `bash tools/build-esp32.sh maxpower` (`-DBTPEDAL_MAXPOWER=1 -DBTPEDAL_TX_DBM=20`: +20 dBm, explicit `NimBLEAdvertisementData` objects, 20–40 ms interval) → `esp32c3/build-maxpower/btpedal_bridge.ino.merged.bin`. Also fixed while there: `Link.setRxBufferSize()` was called *after* `begin()` (a no-op on core 3.x, leaving the default 256 B UART RX buffer) — now 4 KB set before `begin()`; console TX timeout 0 so a paused terminal can never stall the bridge. Images: normal `esp32c3/build/btpedal_bridge.ino.merged.bin` SHA-256 `e60f6224…` (app file 607,232 B, ELF `41bbb60d…`); maxpower variant merged `a29fb9cc…`; earlier this night: `8db9701c…` (booted, not seen), `aaa0ab57…` (superseded). Docs: HARDWARE-BRINGUP.md step 0 rewritten from the real run (+ ladder table), `prebuilt/FLASH-FROM-MAC.md` rewritten (flash.daisy.audio, hold-BOOT-to-wait, dfu-util line, factory-demo note, ESP console), TEST-WITH-NRF-CONNECT.md (esptool-js path, console banner, port-drops-on-reset, crash signature), README programmer paragraph, fetch-libs.sh URLs → daisyaudio org. `vectors.json`/`primitives.json` untouched (SHA-256 identical). Not done: nothing on this round ran on hardware yet — Ben's re-flash decides.
- 2026-12-30 (Ben's real-screen finding) — OLED knob labels no longer clip: every `Param` now carries an OLED-only `short_name` (≤ 7 chars) derived in firmware from the protocol name — a dictionary of usual abbreviations (Feedback → Fdbk, PreDelay → PreDly, Resonance → Reso, Threshold → Thresh, Attack → Atk, Release → Rel, …) with a vowel-dropping fallback for anything else (`ShortDisplayName()` in `param.cpp`, tested). Applies to built-ins and graph-defined params alike; EFFECT_GRAPH.md defines no optional short-name field, so nothing was added to the JSON. **No protocol change**: `PRM`/`EV MAP` and `vectors.json`/`primitives.json` byte-identical (SHA-256 checked). OLED renders regenerated (`seed3/tests/out/`: "2A Fdbk", "4B Size"). The virtual-pedal test harness got wider quiescence windows (it had one timing failure right after a clean build on the 2-core sandbox; 4/4 passes since). `seed3/build` refreshed (clean build): `btpedal.bin` 163,472 B, `btpedal-blink.bin` 72,984 B; ESP32 600,640 B.
- 2026-12-30 — chunk 9, virtual pedal (`seed3/virtual/`, see its README for the transport contract). Core seams, all zero-cost on target: `core/controls_logic.h/.cpp` (footswitch/encoder/expression gesture logic moved out of `src/hw_controls.cpp`, which now only debounces and reads the ADC; identical behaviour), `Ui::Reset()`, `Ui::OpenList()` (encoder long-push now opens the list with the cursor on the loaded effect, like the short push). **Real issue found and fixed on target:** after a Seed3 reset while the phone stays connected, the Seed3 did not know the phone was there (no `EV KNOB`) until the next reconnect; the ESP32 bridge now repeats `EV LINK 1` every 2 s while connected (`BridgeCore::Tick`, idempotent on the Seed3; bridge test added). `tools/fetch-libs.sh` skips the ARM builds when no ARM compiler is present (host-only setups). `render_graph` and the virtual pedal share `seed3/demo/wav_io.h`. No protocol change: `vectors.json`/`primitives.json` byte-identical after regeneration (SHA-256 checked). Seed3 image 162,692 B; ESP32 bridge 600,640 B.
- 2026-12-28 22:46 — knob-map editor removed from the OLED per Ben; map is app-configured. No protocol change: `vectors.json`/`primitives.json` are byte-identical after regeneration. Host suites re-run: 38 cases / 3,179 assertions pass (one assertion fewer: the editor test).
- 2026-12-29 (app-agent relay) — slot hand-over made formally race-free: `Slot::pending_swap`/`active`/`on` and `Pedal::bypass_` are `std::atomic` (control: `store(release)`, audio: `load(acquire)`), replacing the plain bool + `atomic_signal_fence`; on the M7 this is plain ldr/str + `dmb` (no `__atomic`/`__sync` calls in the ELF, checked). Host library: the "no audio thread" swap flush and `process()` are mutually excluded by a lock-free try-acquire (`process()` never blocks; if it loses, which needs 200 ms of silence plus a flush at that instant, it passes one block through dry). New test: 40 loads against a live render thread; ThreadSanitizer (gcc libtsan, 3 runs) and ASan/UBSan clean. No protocol change: `vectors.json`/`primitives.json` byte-identical (SHA-256 checked). Seed3 image 162,652 B.
- 2026-12-29 — chunk 8: `firmware/hostdsp/` C library (`btp_dsp.h`, `libbtp_dsp.a`, `sources.txt`, tests) and `render_graph` CLI; `render_demo` now quantizes the dry clip before processing (demo table refreshed, differences ≤ 0.02 dB). Core: `KnobMapper::SetValue`, `Pedal::SetKnobValue/FlushPendingSwaps/SetSlotEnabled/SetBypassed/SetTempoMs`, exact copy paths when fades are settled. No protocol change: `vectors.json`/`primitives.json` byte-identical after regeneration (SHA-256 checked). Seed3 image 162,260 B.
- 2026-12-28 (electrical relay, final) — DIAG log line once a second with raw ADC (knobs 1–4, tip, ring), input peak dBFS and clip flag; `CLIP` marker on Home for 500 ms at |in| ≥ 0.98 FS; bring-up 1.2a/1.2b codec-level measurement, 0.6 power-up note, 3.2 ADC numbers. No protocol change: `vectors.json`/`primitives.json` byte-identical after regeneration. Host suites: 38 cases / 3,181 assertions pass. Seed3 image 162,156 B.

Engine facts:
- Per engine instance: pools of 5 delay lines (2.0 s), 10 moddelay lines (70 ms), 2 ReverbSc + predelay; sized from `budget / cost`, so any graph that passes the cost check always compiles. Two instances per slot (active + staging) × two slots = 11.6 MB, all in SDRAM on target (`BTP_BIG_BSS`, POD-only section).
- Slot switch: the main thread compiles into the staging instance and publishes `pending_swap` with a release-store; the audio thread acquire-loads it, fades the slot to dry over 5 ms, swaps the active index, fades back in. The same atomics make the host library correct under a real second thread (Apple Silicon); parameter floats remain relaxed word-sized writes read once per block (documented in `pedal.h`). ON/OFF and global bypass use the same 5 ms ramps. Test: max sample-to-sample step across an Overdrive→Reverb swap on a 0.5 FS tone < 0.12 (the tone's own slew is 0.05). A slot that is off keeps running its graph (constant CPU, warm buffers); no trails in v1.
- Control ports carry one value per 1 ms block; receivers ramp across the block (gain, mix2, moddelay) or slew (delay time 50 ms, filter coefficients per block).
- Costs (budget 100): reverb 45, delay 20, moddelay 10, shaper 6, filter 4, tone 3, gain/mix2/env/bitcrush 2, lfo/dcblock 1. Built-ins: Delay 22, Tremolo 3, Reverb 47, Overdrive 16, Chorus 13; WobbleVerb 58. Cost ≈ Cortex-M7 cycles/sample ÷ 10, host-estimated; **first calibration point 2026-12-31:** Delay alone measures `cpu avg 4%` at 400 MHz incl. fixed overhead (≈ 330 cycles/sample vs 220 predicted), so budget 100 ≈ 12–18 % CPU per slot — conservative, unchanged (see "First hardware data points").
- `pitch` is deferred and not advertised by `PRIMS`.
- Catalogue extensions over EFFECT_GRAPH.md (in primitives.json): `lfo.depth/offset`, `delay.mod_depth_ms`, `filter.mod_oct`; the shaper includes a 3 Hz DC blocker; exposed params may carry a `values` list (enum display). Shaper is 2× oversampled (4th-order Butterworth both ways).
- Default knob map (pure function, re-applied on every `FX`): one slot loaded → knobs 1..4 = its params 0..3; both loaded → knobs 1..3 = A params 0..2, knob 4 = B param 0; missing params stay `-`.
- Tempo: `TEMPO`/taps set every slot whose graph has a `tempo` section (unit ms → tempo×div[0]; Hz → 1000/(tempo×div[0])). Loading an effect does not apply the current tempo (knobs win; no soft takeover). Tap tempo = average of the last 3 intervals, 2 s timeout, clamped 100–2000 ms.
- `EV KNOB`: ≤ 1 per 50 ms total, round-robin over changed knobs, always the latest value, only while `EV LINK 1`; the priming ADC read never generates events.
- Settings persist 2 s after the last change (`PollSave`), restored at boot with a sanity check on the map.

## Chunk 2 — demo audio (`demo-audio/`)

Dry clip: seven Karplus–Strong plucks (E-minor pentatonic phrase) then a strummed Em chord
(E2 B2 E3 G3 B3 E4, 22 ms per string). Excitation is a triangular initial displacement +
low-passed noise (an FFT check confirmed the fundamental dominates every note and all six
chord notes are present). Normalised to −6.00 dBFS peak and quantized to 16 bits *before*
processing, so `dry.wav` is exactly what the effects saw (lets `render_graph` reproduce the
files bit for bit). Every file is rendered in 48-sample blocks exactly as on the pedal; the delay files are set by `SetTempoMs` (tap-tempo
path) with 1 s of silence first so the 50 ms time slew has settled.

| file | effect | settings | peak dBFS | RMS dBFS |
|---|---|---|---|---|
| dry.wav | - | Karplus-Strong, -6 dBFS | -6.00 | -20.38 |
| delay-slap.wav | Delay | Time=110ms Feedback=20% Mix=35% Tone=70% (tap 110 ms) | -6.80 | -19.56 |
| delay-long.wav | Delay | Time=450ms Feedback=55% Mix=45% Tone=60% (tap 450 ms) | -5.80 | -17.30 |
| tremolo.wav | Tremolo | Rate=4.1Hz Depth=75% Shape=Sine Level=100%  | -6.11 | -23.68 |
| tremolo-square.wav | Tremolo | Rate=3.2Hz Depth=90% Shape=Square Level=100%  | -6.00 | -23.25 |
| reverb-room.wav | Reverb | Size=25% Damp=55% Mix=30% PreDelay=10ms  | -6.94 | -21.39 |
| reverb-hall.wav | Reverb | Size=95% Damp=25% Mix=50% PreDelay=30ms  | -7.55 | -20.93 |
| overdrive.wav | Overdrive | Drive=45% Tone=2.4kHz Level=60% Shape=Soft  | -3.18 | -6.61 |
| overdrive-hot.wav | Overdrive | Drive=94% Tone=3.9kHz Level=50% Shape=Tube  | -5.69 | -9.38 |
| chorus.wav | Chorus | Rate=0.8Hz Depth=3.2ms Mix=50% Feedback=0%  | -6.08 | -20.41 |
| chorus-deep.wav | Chorus | Rate=0.4Hz Depth=7.2ms Mix=60% Feedback=24%  | -3.30 | -19.58 |
| wobbleverb.wav | WobbleVerb | Rate=0.8Hz Depth=4.0ms Mix=40%  | -7.81 | -21.31 |

## Chunk 10 — expression knob, phaser, EQ, comp/gate, boost (firmware v1.1)

Approved after the 2026-12-31 design review; everything host-tested, nothing on hardware yet.

- **Knob 5 rule set** (`knob_mapper.h`, `controls_logic.h`): the pedal is a knob with the
  pots' smoothing/hysteresis/settle-snap, but (a) the default map never assigns it, (b) it
  drives its parameter only while plugged, (c) unplugging leaves the parameter where it was,
  (d) plugging in seeds the smoother at the real position (no sweep). Plug detection from
  PINMAP's table: ring pulled below 98.5 % of 3V3A by the pot **or** tip ≥ 3 % below ring;
  1 s release. Limitation: a pedal with a pot above ~60 kΩ parked at toe-down looks empty
  after 1 s (ring only ~1 % below the rail) — it re-appears as soon as it moves.
- **Wire** (PROTOCOL.md v1.1): `MAP 5`, `EV KNOB 5`, `EV MAP 5`, `EV EXP`, `EXP?`; the fifth
  map token in `MAP?`/`STATE?` exists only while assigned so v1 replies stay byte-identical.
- **Output ceiling (electrical):** the analog output is ≈ **+2 dBu** (DAC 1 V rms into a
  unity output stage) until the deferred ×2 output-stage change. Digital boost beyond that
  clips the DAC, not the amp: Boost's +20 dB, EQ's +15 dB bands and Comp's +24 dB makeup are
  there for quiet sources and for driving the B slot; on a hot humbucker Boost at +20 dB
  will clip (the OLED `CLIP` marker only watches the *input*). The `in_peak` DIAG value
  plus the effect's gain tells you where you are. Recommended: keep Level/Makeup so the
  loudest note stays under 0 dBFS — the firmware does not limit on purpose (v1).
- **Costs:** phaser 16 (8 stages), peq 3, shelf 3, comp 4, gate 3. Built-ins: Phaser 17,
  EQ 11, Comp 4, Boost 7. Budget 100 unchanged.
- **Mirrored sources (`hostdsp/sources.txt`) that changed — run `sync-dsp` in the app:**
  `seed3/core/param.h`, `param.cpp`, `dsp_util.h`, `primitives.h`, `primitives.cpp`,
  `graph.cpp`, `builtin_graphs.cpp`, `effect_bank.h`, `knob_mapper.h`, `knob_mapper.cpp`,
  `pedal.h`, `pedal.cpp`, `protocol.cpp`, plus `hostdsp/btp_dsp.h` / `btp_dsp.cpp`
  (additions only: `btp_engine_set_expression_plugged`, knob index 4 accepted). The list of
  files in `sources.txt` itself is unchanged. `seed3/core/controls_logic.*` and `ui/` are
  not part of the mirror.

## Chunk 9 — virtual pedal (`seed3/virtual/`)

Run: `cmake -S seed3/virtual -B /tmp/btp-virtual && cmake --build /tmp/btp-virtual -j && /tmp/btp-virtual/virtual_pedal --port 7331 --oled-png /tmp/btpedal-oled.png` (macOS: `brew install cmake`, Xcode clang; Linux: cmake + gcc/clang). Host-only; no libDaisy, no third-party dependencies beyond BSD sockets and what the host build already has.

What a client sees on connect: **nothing** — no banner, exactly like BLE (the bridge sends `EV LINK 1` to the Seed3 on the UART side only). The client sends `PING`/`STATE?`; replies and events come back as `\n`-terminated lines with no framing beyond PROTOCOL.md's. The bytes go through the real `BridgeCore` (ESP32 logic) and the real `LineBuffer` → `Pedal::HandleLine` path, so `ESP?` is answered by the bridge (`ESP 0.1.0 -50`), `VER?` is augmented (`VER seed3 0.1.0 esp32 0.1.0`), and everything else is byte-identical to `vectors.json` (93/94 request vectors replayed over the socket; the one skipped is the `ERR BUSY slot-switching` timing case that needs two commands inside one audio block). One client at a time (`ERR BUSY another-client-is-connected` to a second one), reconnectable. `--notify-split N` optionally chops writes into N-byte sends to exercise the app's line buffering.

Runtime fidelity: 1 kHz control tick (knob ADC through the real smoothing/hysteresis, gestures via `ControlsLogic`, `Pedal::Tick`, `BridgeCore::Tick` keepalive, `Ui::Tick`, settings save 2 s after the last change), 20 fps OLED render only on change (PNG at 4×, atomic rename; `--oled ascii`), DIAG line once a second in the target's exact format, a 48 kHz audio thread calling `Pedal::ProcessAudio` on silence (or a looped `--wav`, recording with `--out`) so swaps/fades/ramps happen in real time. Persistence as files in `--state-dir` (settings + the 16 custom-graph records). `reset` = power cycle (settings restored; the phone link is re-learned from the bridge keepalive within 2 s, as on hardware); `factory` wipes.

Noted hardware fact (no change): with nothing in the expression jack the `KN` expression value is **1000** (tip and ring at the pull-up), not 0; the vectors' factory `exp 0` is the pedal object before any ADC read. The app should treat ≥ 980 with a steady ring as "no pedal" until the PINMAP "EXP jack mode" menu setting exists.

## Chunk 8 — host DSP library (`hostdsp/`) and `render_graph`

For the app agent (building the Swift side against `hostdsp/btp_dsp.h`):
- `btp_dsp.h` is the exact contract requested (signatures unchanged) plus additive helpers at the bottom (`btp_engine_param_unit/value/display`, `btp_engine_slot_name`, `btp_engine_get_map`, `btp_dsp_builtin_name`, `btp_dsp_budget`). A C99 translation unit (`c_header_check.c`) includes and links it in the test.
- The engine **is** the firmware's `Pedal` object (heap pools, discarding event sink): default map on load, 5 ms fades, bypass = dry, tempo → graphs with a `tempo` section, knob curves. `set_knob` applies the clean 0–1000 value at once (no ADC smoothing). Knobs never set leave the graph's defaults.
- **Built-in ids are 0..5** (0 None, 1 Delay, 2 Tremolo, 3 Reverb, 4 Overdrive, 5 Chorus) — the request said "1..6"; there is no id 6, `load_builtin(…, 6)` returns `BTP_ERR_ARG`.
- Loading while `process()` is running on another thread fades through dry and swaps on the audio thread; loading while idle (no `process()` for 200 ms) takes effect immediately (that is what makes offline renders bit-identical to the firmware's graph instance). The idle-path flush and `process()` exclude each other with a lock-free try-acquire; `process()` never blocks. Back-to-back loads while audio runs may return `BTP_ERR_BUSY` for ~5 ms — retry. The hand-over is the pedal's own code and is now `std::atomic` release/acquire, so the app's render-counter workaround is no longer needed.
- Block boundaries: audio is processed internally in 48-sample blocks; a `frames` count that is not a multiple of 48 ends with a shorter block (control-rate signals advance per block, inaudible). `render_graph` and `render_demo` use multiples of 48 and are byte-identical.
- `sources.txt` lists the 27 files to mirror into the SwiftPM C++ target (include paths in its header). Compiles with clang 18 at `-std=c++17 -pedantic` (CMake `CXX_EXTENSIONS OFF`); the core has no libDaisy include on the host.
- **Licence flag:** `reverbsc.cpp/.h` (DaisySP-LGPL) is LGPL-2.1 and is the only non-permissive code in the list. Linking it statically into an App Store binary needs the LGPL relinking provision honoured (ship it as a dynamic framework or provide object files) or a permissive reverb instead. Decide before release.
- `render_graph <graph.json|builtin:N> <in.wav> <out.wav> [k1 k2 k3 k4] [--tempo ms] [--slotB spec]`: exit 2 + `ERR GRAPH …` on a bad graph, exit 1 on clipping (> −0.5 dBFS) or NaN. Reads PCM 16/24/32 and float32 WAV, channel 0, any rate (engine runs at the file's rate); writes 16-bit mono.

## Chunk 4 — OLED UI (`seed3/core/ui/`)

128×64 framebuffer in SSD1306 page layout (the target memcpys it into libDaisy's driver
buffer), own 5×7 font (public domain, drawn at 2× for the large size), screens: Home (A/B
badges filled when on, names, BLE icon, BYP tag or tempo, four knob cells "n S ShortName" +
bar + value, read-only; short names ≤ 7 chars are derived from the protocol names, e.g. Fdbk, PreDly), Effect list per slot (cursor, `*` = loaded, `~` = custom,
scrollbar), Settings (footswitch mode, *Update firmware (USB)*, CPU load, link, version),
Tuner placeholder. There is no on-pedal knob-map editor: mapping is configured from the
phone app only (Ben, 2026-12-28); the default map on `FX` load, `MAP`/`MAP?` and `EV MAP`
are unchanged. Navigation is documented at the top of `ui.h` and in
`HARDWARE-BRINGUP.md` §4. In AB mode a short encoder push on Home taps tempo (PROTOCOL.md).
Rendered PNGs: `seed3/tests/out/*.png`.

## Chunk 5 — Seed3 glue (`seed3/src/`)

`hw_config.h` transcribes PINMAP v1. `hw_controls`: footswitches via libDaisy `Switch`
(1 ms debounce; short press on release, hold at 1 s; the right switch in BYPASS_TAP taps on
*press* for tight timing), encoder (rotation, push, 600 ms long push), six ADC channels at
`SPEED_64CYCLES_5`, expression ratiometric tip/ring with the PINMAP plug-detection rule (TS
plug → external switch = tap), LEDs per mode. `HwUart`: USART1 115200, circular DMA RX →
ring → `LineBuffer`, TX FIFO (4 KB) → DMA. `hw_persist`: `PersistentStorage<PedalSettings>`
at QSPI 0x7F0000 and a 16×8 KB custom-graph store at 0x700000 (top of the chip, clear of the
bootloader's app image at 0x40000). `main.cpp`: 48 kHz / 48-sample blocks, FPU flush-to-zero,
mono in → both outputs, polarity negated, 1 kHz control tick, OLED at ≤ 20 fps only when the
frame changed, one DIAG line per second over USB serial (`BTP_DEBUG_LOG`): input peak dBFS + clip flag, raw ADC ×6, CPU load, state.

Flash: the image (164 KB) exceeds the 128 KB internal flash, so the default build is
`APP_TYPE=BOOT_SRAM` (Daisy bootloader, image in QSPI, runs from SRAM). Procedure in
README §4 and `prebuilt/FLASH-FROM-MAC.md`; bootloader once (web programmer or `make
program-boot`), then `make program-dfu` / the `dfu-util` line. **Why not `BOOT_QSPI`** (the
shape the web programmer would accept): libDaisy's `QSPIHandle` refuses every erase/write
while the program executes from QSPI (`CheckProgramMemory()` → `E_INVALID_MODE`, guarding
`WritePage`, `EraseSector`, `EraseBlock64K`, `WriteEnable`), so a QSPI-resident build would
silently lose settings persistence and the 16-record custom-graph store — `UPLOAD`/`COMMIT`
would work until the next power cycle. Execution from QSPI is also slower (libDaisy's own
words: "a fair bit slower"). Not shipped; the one extra `brew install dfu-util` is the price.

Boot sequence since 2026-12-31 (`main.cpp`): the Seed's user LED is driven high with bare
registers as the first instruction of `main()`, `hw.StartLog(false)` comes right after
`hw.Init()` (before any SAI call), each init step logs a line (`btpedal <ver> | board: … |
running from: …`, `sai config`, `audio start`, `audio running`), and once running the LED is
a 1 Hz heartbeat. LED steady = stuck in init and the log names the step; dark = not booting.

## Chunk 6 — ESP32-C3 bridge (`esp32c3/`)

NimBLE-Arduino 2.3.6, NUS UUIDs per PROTOCOL.md, name `BTPedal-xxxx` from the last two
address bytes, MTU request 128, TX power +3 dBm, one central (advertising stops while
connected, restarts on disconnect), `Serial1` on GPIO4/5 at 115200 with a 1 KB RX buffer,
GPIO8 LED active-low = connected, RSSI polled every second for `ESP?`. All protocol
behaviour is in `bridge_core.h` and tested against `vectors.json`'s `bridge` section.

## Electrical agent's final relay (answers received + five requests)

Their answers to my three questions are noted (input ×1.16, no trim, 1 V pk humbucker →
−3.8 dBFS with analog clipping at codec full scale; OLED is the only SPI1 device; ESP32
bursts decoupled, ≈0.15 V dip). The three "open questions" below are therefore closed.
All five requests were cheap and are done:

1. **DIAG build** — not a separate build: the normal firmware (with `BTP_DEBUG_LOG=1`, the default) prints one line per second over USB serial: `in_peak <dBFS> clip <0/1> | adc k1 k2 k3 k4 tip <t> ring <r> | cpu avg max | fx a/b byp mode link`, raw values 0–1000 of the ADC full scale (3V3A).
2. **Clip indicator** — `|in| ≥ 0.98 FS` sets `clip 1` in the log and an inverse `CLIP` tag on the Home screen for 500 ms (`seed3/tests/out/home-clip.png`). Detection is in the audio callback (peak per block), hold/decay in the 1 kHz tick.
3. **Bring-up 1.2a** — 1 kHz tone at a metered level, read `in_peak`, compute full-scale input voltage, write it into `hardware/ANALOG.md`'s "measured" slot (Ben edits that file; I did not touch it). 1.2b checks that hard strumming never shows `CLIP`.
4. **ADC numbers** — knobs are read by libDaisy's continuous DMA ADC: 16-bit result, 32× hardware oversampling (`OVS_32` default), 64.5-cycle sample time (PINMAP's request, up from 8.5), six channels; the firmware samples that at **1 kHz**, smooths with a one-pole of τ ≈ 6 ms, and publishes a change after ≥ 3 counts of 1000 = 0.3 % = **≈ 10 mV** at 3.3 V full scale, or after the smoothed reading has sat on a new count for 50 ms (settle-snap), end stops always reachable. So "no flicker" in bring-up 3.2 means < 10 mV of post-smoothing noise.
5. **Boot-state note** — README §4 and bring-up 0.6: ~2 s of LED pulsing with codec not started (outputs at bias, silent, no pop), OLED dark, footswitch LEDs off; then Home.

## Answers to the electrical agent (relay of 2026-12-28, earlier)

1. **Bootloader menu item — done.** Settings page → *Update firmware (USB)* → push twice.
   `main.cpp::EnterBootloader()` saves settings, stops audio, shows "USB UPDATE MODE" and calls
   `System::ResetToBootloader(DAISY_INFINITE_TIMEOUT)` when built for the Daisy bootloader
   (the default; the bootloader then waits forever for `dfu-util`, no 2 s race) or
   `ResetToBootloader(STM)` for an internal-flash build (ROM DFU at `0x08000000`). It works
   from both build types. Ben's procedure: menu → `cd firmware/seed3 && make program-dfu`
   (which is `dfu-util -a 0 -s 0x90040000:leave -D build/btpedal.bin`); the pedal reboots
   into the new firmware. Power-cycling cancels. The only time BOOT+RESET is still needed is
   the one-time bootloader install (`make program-boot`) — so the panel USB-C hole is worth
   having: after that first flash Ben never opens the box for updates.
2. **PINMAP v1 — followed exactly** (`seed3/src/hw_config.h`). LEDs: left = not-bypassed /
   A-on, right = tempo blink / B-on, as in PROTOCOL.md's table.
3. **CPU load — available two ways:** the Settings page shows `CPU avg% (max%)` from
   libDaisy's `CpuLoadMeter`, and the USB serial log prints `cpu avg N% max N%` every 2 s.
   Not added to `STATE?` (it would change a wire format the app already builds against); a
   `CPU?` debug query can be added later if wanted. Expected load with Delay + Reverb loaded:
   well under 50 % (measured 2026-12-31: Delay alone 4 % at the libDaisy default 400 MHz; see "First hardware data points").

## Assumptions (running list)

1. Audio: 48 kHz, block 48 (1 ms). Latency ≈ 2 blocks DMA + codec group delay ≈ 3 ms.
2. Wire values 0–1000; internally floats 0..1. Four knobs (`BTP_KNOB_COUNT=4`).
3. Mono: only AUDIO IN L is processed; the same (negated) signal goes to both outputs.
4. Factory state: A = Delay, B = None, both on, BYPASS_TAP, tempo 0.
5. Custom-graph JSON ≤ 4096 bytes; 16 ids (100–115); records are 8 KB QSPI sectors.
6. A slot that is off keeps running (constant CPU); no trails on bypass/off in v1.
7. Expression is knob 5 since v1.1 (app-mapped, drives a parameter only while plugged); a TS momentary plug acts as tap tempo. The PINMAP "EXP jack mode" menu setting is not implemented (auto-detect only; the TRS dual-switch box reads as an expression pedal until the menu exists).
8. Tuner is a placeholder screen; no pitch detection in v1.
9. Cost table is host-estimated; the budget of 100 is conservative on purpose (confirmed by the first CPU measurement: ≈ 12–18 % per slot).
10. The hold gesture on the right switch (BYPASS_TAP) also registers the press as a tap; a single tap never changes the tempo so this is harmless unless tapped within the previous 2 s.

## Open questions for the electrical agent

All three earlier questions (OLED hardware NSS, codec input gain, ESP32 current bursts) were
answered in `hardware/STATUS.md` "Answers to the firmware agent" — closed. Nothing open.

## Resolutions for the app agent (all encoded in vectors.json)

1. `ERR <code> <text>`: text is one hyphenated token.
2. Four knobs: `MAPS`/`ST` carry four map tokens; `KN` carries four knob values **then** the expression value.
3. `MAP <knob> -` unassigns; `EV MAP <knob> -` likewise.
4. `PRM <idx> <name> <unit> <min> <max> <curve>` (three extra optional tokens; numbers may be decimals); enum params add `PRV <idx> <i> <label>` lines.
5. `FXL` has no custom flag; ids ≥ 100 are custom.
6. `PRIMS` is multi-line per primitive (`PRIM/PORT/PPAR/PENUM`, `BUDGET`, `END`); same data in `protocol/primitives.json`.
7. After `FX` the pedal emits `EV FX` then `EV MAP` for all four knobs; the app re-sends its own `MAP`s if it keeps per-effect maps.
8. `ON`/`BYP`/`SWMODE` emit their event only on an actual change; the `OK` is always sent. `SWMODE AB` with bypass on also emits `EV BYP 0`.
9. `UPLOAD`/`DEL` of an id loaded in a slot → `ERR BUSY`; a new `UPLOAD` discards a partial one; `COMMIT` ends the session either way; CRC = zlib CRC-32, 8 lowercase hex digits; `GRAPH?` only for stored custom ids.
10. `ERR GRAPH <reason> [detail]` forms: `PARSE at-<byte>`, `SCHEMA <what>`, `UNKNOWN_NODE <type>`, `UNKNOWN_PORT <node.port>`, `KIND_MISMATCH <from> <to>`, `CYCLE`, `TOO_MANY_NODES`, `BUDGET <sum> <max>`, `BAD_PARAM <node.param|param.field>`.
11. `EV LINK` is UART-only; `ESP?` at the Seed3 is `ERR BADCMD`; the ESP32 appends ` esp32 <ver>` to `VER ` lines.
12. The pedal tolerates runs of spaces on input but always emits single spaces.
