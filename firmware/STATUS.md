# Firmware status

Last updated: 2026-12-28 (firmware agent). Scripts live on a `noexec` mount in the
build sandbox, so invoke them as `bash tools/<script>.sh`.

## Chunk table

| Chunk | Status | One-command test | Result |
|---|---|---|---|
| 0 Toolchains | DONE | `bash tools/build-seed3.sh blink && bash tools/build-esp32.sh blink` | Seed3 `btpedal-blink.bin` = 73,160 B; ESP32-C3 `blink_c3.ino.bin` = 281,968 B |
| 1 DSP core | DONE (re-implemented on the graph engine, see chunk 7) | `BTP_BUILD_DIR=/tmp/b bash tools/test-host.sh` | built-in effects now graphs; same acceptance tests (tap-tempo accuracy, reverb decay, boundedness, no denormals) pass on the graph versions |
| 2 Demo audio | DONE | `BTP_BUILD_DIR=/tmp/b bash tools/test-host.sh` (renders into `demo-audio/`; exits non-zero on any peak > −0.5 dBFS) | 12 WAVs (incl. `wobbleverb.wav` from the spec example), 6.0 s, 48 kHz mono 16-bit; all peaks ≤ −3.2 dBFS |
| 3 Protocol (two-slot v1) | DONE | `BTP_BUILD_DIR=/tmp/b bash tools/test-host.sh` (suites `protocol`, `knobs`, `json`; esp32 `bridge`) | 94 request vectors + 6 framing + 12 bridge vectors replay byte-exactly; throttling, click-free swap, modes, tap averaging, persistence tested |
| 7 Custom effect graphs | DONE (pitch deferred) | `BTP_BUILD_DIR=/tmp/b bash tools/test-host.sh` (suite `graph`) | WobbleVerb example parses/runs; 27 malformed cases rejected with exact reasons; upload round-trip; built-ins validate |
| 4 OLED UI | pending | | |
| 5 Seed3 hardware glue | pending | | |
| 6 ESP32-C3 bridge | pending | | |

## Requirement changes received 2026-12-28 (after chunks 0–2)

1. **PROTOCOL.md revised**: two slots A/B in series, per-slot on/off, global bypass, footswitch modes `BYPASS_TAP`/`AB`, `TEMPO`, slot-qualified maps, `EV BYPASS` gone. All chunk-3 parser/vector work targets the revised text only.
2. **PINMAP.md v1**: OLED DC→D9, RES→D11, expression tip→A4, knob 4→A3, new ring sense A5, ESP32 UART on GPIO4/5, output stage inverts polarity. Chunk 5/6 follow v1. (The chunk-0 PINMAP check below was against v0 and is superseded.)
3. **EFFECT_GRAPH.md (new chunk 7)**: user-composed effect graphs uploaded over the protocol.

**Architecture decision (recorded here, not asked):** the chunk-7 graph engine becomes the *only* DSP path. The six built-in effects are graph JSON compiled at boot (`core/builtin_graphs.cpp`), custom effects (ids 100–115) are the same JSON from flash. The hand-written `effects.cpp` from chunk 1 is deleted, not kept in parallel; its tests (tap-tempo accuracy, reverb decay, boundedness) are re-targeted at the graph versions so nothing regresses. Reasons: one code path to test and budget, built-ins exercise the parser/compiler/validator on every boot, and the per-primitive cost table is calibrated by the same code the user graphs run on.


## Chunk 0 details

Toolchain versions pinned in this sandbox (all reproducible by the scripts in `tools/`):

| Component | Version / commit | Source |
|---|---|---|
| arm-none-eabi-gcc | 13.2.1 (Ubuntu `gcc-arm-none-eabi` 15:13.2.rel1-2) | apt |
| libDaisy | `d74d16d4` (v9.0.0-13) — first line with Seed3/TAC5242 support | github.com/electro-smith/libDaisy |
| DaisySP | `2c72eaf9` (V1.0.0-30) | github.com/electro-smith/DaisySP |
| DaisySP-LGPL | `c89d380c` (holds ReverbSc) | github.com/Electro-smith/DaisySP-LGPL |
| arduino-cli | 1.6.1 | GitHub release tarball |
| esp32 Arduino core | 3.3.13 (ESP32-C3 tool subset only) | GitHub release assets |

Network workarounds (documented, not fought):
- `espressif.github.io` (board index) and `downloads.arduino.cc` (Arduino's own index + "builtin" tools) are blocked. The identical `package_esp32_index.json` is attached to every arduino-esp32 GitHub release, and every tool URL inside it is on github.com. `tools/setup-esp32-core.sh` downloads that, trims it to the C3 tool set (saves ~700 MB of other chips' SDKs), and serves it to arduino-cli as a `file://` index.
- arduino-cli's `ctags`/`serial-discovery`/`mdns-discovery`/`serial-monitor` "builtin" tools are fetched from their arduino/* GitHub release pages and unpacked into `packages/builtin/tools/`, which arduino-cli accepts as already-installed.
- `www.github.com` (DaisySP's `.gitmodules` URL for DaisySP-LGPL) is blocked; `github.com` serves the same repo, `fetch-libs.sh` overrides the URL.
- Remaining "Error initializing instance: library_index.json" lines from arduino-cli are cosmetic (we never install from the Arduino library index).

PINMAP.md verified against libDaisy `daisy_seed.h` @ d74d16d4: every row's libDaisy pin exists, and the peripheral roles agree with libDaisy's alternate-function tables:
- D7=PG10 (SPI1 NSS), D8=PG11 (SPI1 SCK), D9=PB4 (SPI1 MISO), D10=PB5 (SPI1 MOSI) — matches libDaisy's `SSD130x4WireSpiTransport` defaults except DC/RESET, which we set explicitly (D11/D12).
- D13=PB6 (USART1 TX), D14=PB7 (USART1 RX) — `UartHandler::Config::Peripheral::USART_1` with these pins is a valid combination in `uart.cpp`.
- A0–A4 = D15–D19 are ADC-capable. No conflicts found. (Physical pin numbers were not re-verified — that is the electrical agent's job; libDaisy only knows port/pin.)

## Chunk 3 + 7 details — protocol, graph engine, custom effects (`seed3/core/`)

Files: `json.h/.cpp` (bounded jsmn-style tokenizer, 640 tokens, depth 16, no allocation), `codec_util` (base64, CRC-32), `primitives.h/.cpp` (catalogue + DSP for 12 primitives), `graph.h/.cpp` (parser/validator → `GraphDesc`, Kahn topological order, `GraphInstance` runtime with per-port summed inputs and block-rate control signals), `builtin_graphs.cpp` (the six built-ins as JSON), `effect_bank` (built-ins + 16 custom slots behind a `GraphStore` interface: RAM on host, QSPI on target), `knob_mapper` (knob → slot:param), `tap_tempo.h`, `line_buffer.h`, `pedal.h/.cpp` (slots, modes, events, persistence), `protocol.cpp` (commands/replies). ESP32 side: `esp32c3/btpedal_bridge/bridge_core.h` (header-only, Arduino-free) + `esp32c3/tests`.

Generated artefacts (regenerated by `tools/test-host.sh`, never hand-edited): `protocol/primitives.json` (from the C++ table via `seed3/demo/prims_dump`), `protocol/vectors.json` (from `tools/gen-vectors.py`, which embeds the firmware's exact `PRIMS` text and computes the upload example's CRC/base64 chunks). `protocol/examples/wobbleverb.json` is the spec's example as valid JSON.

Engine facts:
- Per engine instance: pools of 5 delay lines (2.0 s each), 10 moddelay lines (70 ms), 2 ReverbSc + predelay; sized from `budget / cost` so any graph that passes the cost check always compiles. Two instances per slot (active + staging) × two slots ≈ 11.6 MB, all in SDRAM on target (`BTP_BIG_BSS`).
- Slot switch: main thread compiles into the staging instance, sets `pending_swap`; the audio thread fades the slot to dry over 5 ms, swaps the pointer, fades back in. ON/OFF and global bypass use the same 5 ms ramps. Measured in the test: max sample-to-sample step across an Overdrive→Reverb swap on a 0.5 FS tone < 0.12 (the tone's own slew is 0.05). A slot that is off keeps running its graph (constant CPU, buffers stay warm); no trails in v1.
- Control ports: one value per 1 ms block; receivers ramp linearly across the block (gain, mix2, moddelay) or slew (delay time 50 ms, filter coefficients per block).
- Costs (budget 100): reverb 45, delay 20, moddelay 10, shaper 6, filter 4, tone 3, gain/mix2/env/bitcrush 2, lfo/dcblock 1. Built-ins: Delay 22, Tremolo 3, Reverb 47, Overdrive 16, Chorus 13; WobbleVerb 58. Cost ≈ Cortex-M7 cycles/sample ÷ 10 estimated on the host; **to be calibrated on hardware** (chunk 5 prints CPU load).
- `pitch` is deferred and not advertised by PRIMS (the app must not assume it).
- Catalogue extensions over EFFECT_GRAPH.md (documented in primitives.json): `lfo.depth/offset`, `delay.mod_depth_ms`, `filter.mod_oct`; the shaper includes a 3 Hz DC blocker; exposed params may carry a `values` list (enum display).
- Default knob map (pure function of what is loaded, re-applied on every FX): one slot loaded → knobs 1..4 = its params 0..3; both loaded → knobs 1..3 = A params 0..2, knob 4 = B param 0.
- Tempo: `TEMPO`/taps set every slot whose graph has a `tempo` section (unit ms → tempo×div[0], Hz → 1000/(tempo×div[0])). Loading an effect does not apply the current tempo (knobs win; no soft takeover).

## Chunk 1 details — core DSP (`seed3/core/`)

- `param.h/.cpp`: `Param` descriptor (name, unit token, default, scale Linear/Log/Percent/Enum, display range) with `ToDisplay`/`FromDisplay`/`Format`. Wire values 0–1000 ↔ float 0..1 via `NormToWire`/`WireToNorm` (exact on the 0.001 grid, tested).
- `effect.h`: `Effect` interface (Name, NumParams, ParamAt, DefaultMap, Init, Process, tempo hook). Parameter storage is in the base class; `Process` reads params once per block, so main-loop writes never tear a block.
- `effects.h/.cpp`: Bypass, Delay, Tremolo, Reverb, Overdrive, Chorus + `EffectBank` (IDs 0–5 in that order, part of the protocol).
- `knob_mapper.h/.cpp`: knobs → param index, default map per effect, one-pole smoothing + 3-count hysteresis + settle-snap, end stops always reachable. Priming on the first ADC sample avoids a boot-time parameter sweep.
- `dsp_util.h`: one-pole LP/HP, soft clipper, fractional delay buffer, LFO, `BTP_BIG_BSS` (SDRAM placement on target).

Design notes / deviations:
- DaisySP is used for **ReverbSc** (as specified). Tremolo and Chorus are written on DaisySP-style primitives instead of `daisysp::Tremolo`/`daisysp::Chorus` because (a) DaisySP's square-wave tremolo clicks (no gain smoothing) and (b) `daisysp::ChorusEngine` hard-wires a 50 % dry mix and 0.2 feedback, which contradicts a user-facing Mix knob. Overdrive is our own soft clipper + tone filter as requested.
- Delay: 20–2000 ms log-scaled, feedback 0–95 %, soft clipper + 5 kHz low-pass in the feedback loop (bounded even at 95 %), 50 ms time slew (tap-tempo jumps glide like tape). Tap tempo clamps into 20–2000 ms. Buffer (96064 floats) and the ReverbSc object (~396 KB) live in SDRAM on target.
- Reverb wet return is padded −4.4 dB because ReverbSc's tank exceeded full scale with sustained full-scale input.
- Overdrive has no post-clipper DC blocker: a 10 Hz one would add ~10 % ripple on clipped low notes (measured); the 70 Hz input high-pass already removes DC and the clipper is odd-symmetric. No oversampling in v1 (aliasing at high drive is audible on bright chords — candidate for v2).
- Latency: block 48 @ 48 kHz = 1 ms; DMA in + out = 2 ms, plus codec group delay (< 1 ms) ≈ 3 ms total.
- Denormals: feedback paths flush below 1e-15; on target `main()` additionally sets the FPU flush-to-zero bit. Tests assert no subnormal output after 6 s of silence.

## Chunk 2 details — demo audio (`demo-audio/`)

Dry clip: seven Karplus–Strong plucks (E-minor pentatonic phrase) then a strummed Em chord (E2 B2 E3 G3 B3 E4, 22 ms per string). Excitation is a triangular initial displacement + low-passed noise (an FFT check confirms the fundamental dominates every note and all six chord notes are present). Normalised to −6.00 dBFS peak.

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

Each effect is rendered in 48-sample blocks exactly as on the pedal; the two delay files are set by `SetTempoMs` (tap tempo path) with 1 s of silence first so the 50 ms time slew has settled, as it would between a tap and the next note.

## Assumptions (running list)

1. Audio: 48 kHz, block 48 samples (1 ms). Round-trip latency ≈ 2 blocks + codec ≈ 2 ms + ~1 ms.
2. Knob/param values on the wire are 0–1000; internally params are float 0..1.
3. Flash layout: the firmware is built for internal flash (`APP_TYPE=BOOT_NONE`, 128 KB) while it fits; if the full build exceeds that we switch to the Daisy bootloader (`APP_TYPE=BOOT_SRAM`), which changes the flashing procedure (documented in README when it happens).
4. Mono signal path: only AUDIO IN L is processed; the same signal is written to OUT L and OUT R.

## Open questions for the electrical agent

(collected as they come up; see chunk 5)

## Resolutions for the app agent (protocol ambiguities decided in firmware; all encoded in vectors.json)

1. `ERR <code> <text>`: text is one hyphenated token (e.g. `ERR BADARG tempo-must-be-100-2000-ms`) so every line splits on single spaces.
2. Four knobs: `MAPS` and `ST` carry exactly four map tokens; `KN` carries four knob values **then the expression value** (five numbers). Knob count is a compile-time constant (`BTP_KNOB_COUNT`).
3. `MAP <knob> -` unassigns a knob; `OK MAP <knob> -` / `EV MAP <knob> -`.
4. `PRM <idx> <name> <unit> <min> <max> <curve>`: three extra tokens after the spec's three (numbers may be decimals like `0.5`); enum params add `PRV <idx> <i> <label>` lines. A parser that only reads the first three tokens still works.
5. `FXL` has no `custom` flag (PROTOCOL.md's 4-token form wins over EFFECT_GRAPH.md's remark); ids ≥ 100 are custom.
6. `PRIMS` is multi-line per primitive (`PRIM/PORT/PPAR/PENUM`, then `BUDGET`, `END`) because the one-line form cannot fit 64 bytes; the same data is in `protocol/primitives.json` for bundling.
7. After `FX <slot> <id>` the pedal emits `EV FX` and then `EV MAP` for **all four** knobs (the default map is recomputed for both slots); an app that keeps per-effect maps re-sends its `MAP`s afterwards.
8. `ON`/`BYP`/`SWMODE` emit their event only when the state actually changed; the `OK` reply is always sent.
9. `SWMODE AB` with bypass on emits `EV SWMODE AB` then `EV BYP 0`.
10. `UPLOAD` while the id is loaded in a slot → `ERR BUSY`; `DEL` likewise. A new `UPLOAD` silently discards a partial one. `COMMIT` ends the session either way. CRC is zlib CRC-32 as 8 lowercase hex digits (`0x`/uppercase accepted on input). `GRAPH?` answers only for stored custom ids.
11. `ERR GRAPH <reason> [detail]`: `PARSE at-<byte>`, `SCHEMA <what>`, `UNKNOWN_NODE <type>`, `UNKNOWN_PORT <node.port>`, `KIND_MISMATCH <from> <to>`, `CYCLE`, `TOO_MANY_NODES`, `BUDGET <sum> <max>`, `BAD_PARAM <node.param|param.field>`.
12. `EV LINK` is UART-only; the Seed3 answers nothing to it. `ESP?` reaching the Seed3 is `ERR BADCMD`.
13. The ESP32 appends ` esp32 <ver>` to a `VER ` line; the Seed3 sends `VER seed3 <ver>`.
14. Factory state (what every vector starts from): A = Delay, B = None, both on, not bypassed, BYPASS_TAP, tempo 0, knobs 500, map `0:0 0:1 0:2 0:3`.
