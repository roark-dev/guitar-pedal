# Firmware status

Last updated: 2026-12-28 (firmware agent). Scripts live on a `noexec` mount in the
build sandbox, so invoke them as `bash tools/<script>.sh`.

## Chunk table

| Chunk | Status | One-command test | Result |
|---|---|---|---|
| 0 Toolchains | DONE | `bash tools/build-seed3.sh blink && bash tools/build-esp32.sh blink` | Seed3 `btpedal-blink.bin` = 73,160 B; ESP32-C3 `blink_c3.ino.bin` = 281,968 B |
| 1 DSP core | DONE | `BTP_BUILD_DIR=/tmp/b bash tools/test-host.sh` (or `cmake -S seed3/tests -B <build> && cmake --build <build> && ctest --test-dir <build>`) | 19 doctest cases / 1890 assertions pass (suites `param`, `effects`, `knobs`) |
| 2 Demo audio | DONE | `BTP_BUILD_DIR=/tmp/b bash tools/test-host.sh` (renders into `demo-audio/`; exits non-zero on any peak > −0.5 dBFS) | 11 WAVs, 6.0 s, 48 kHz mono 16-bit; all peaks ≤ −4.4 dBFS |
| 3 Protocol | in progress | | |
| 4 OLED UI | pending | | |
| 5 Seed3 hardware glue | pending | | |
| 6 ESP32-C3 bridge | pending | | |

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
| delay-slap.wav | Delay | Time=110ms Feedback=20% Mix=35% (tap 110 ms) | -9.23 | -22.27 |
| delay-long.wav | Delay | Time=450ms Feedback=55% Mix=45% (tap 450 ms) | -8.97 | -20.47 |
| tremolo.wav | Tremolo | Rate=4.1Hz Depth=75% Shape=Sine  | -6.10 | -23.68 |
| tremolo-square.wav | Tremolo | Rate=3.2Hz Depth=90% Shape=Square  | -6.00 | -23.29 |
| reverb-room.wav | Reverb | Size=25% Damp=55% Mix=30%  | -8.88 | -23.42 |
| reverb-hall.wav | Reverb | Size=95% Damp=25% Mix=50%  | -10.58 | -24.25 |
| overdrive.wav | Overdrive | Drive=45% Tone=55% Level=60%  | -4.44 | -7.96 |
| overdrive-hot.wav | Overdrive | Drive=95% Tone=70% Level=50%  | -5.15 | -6.79 |
| chorus.wav | Chorus | Rate=0.8Hz Depth=50% Mix=50%  | -9.50 | -23.46 |
| chorus-deep.wav | Chorus | Rate=0.4Hz Depth=95% Mix=60%  | -10.29 | -23.50 |

Each effect is rendered in 48-sample blocks exactly as on the pedal; the two delay files are set by `SetTempoMs` (tap tempo path) with 1 s of silence first so the 50 ms time slew has settled, as it would between a tap and the next note.

## Assumptions (running list)

1. Audio: 48 kHz, block 48 samples (1 ms). Round-trip latency ≈ 2 blocks + codec ≈ 2 ms + ~1 ms.
2. Knob/param values on the wire are 0–1000; internally params are float 0..1.
3. Flash layout: the firmware is built for internal flash (`APP_TYPE=BOOT_NONE`, 128 KB) while it fits; if the full build exceeds that we switch to the Daisy bootloader (`APP_TYPE=BOOT_SRAM`), which changes the flashing procedure (documented in README when it happens).
4. Mono signal path: only AUDIO IN L is processed; the same signal is written to OUT L and OUT R.

## Open questions for the electrical agent

(collected as they come up; see chunk 5)

## Open questions / resolutions for the app agent

(collected as they come up; see chunk 3)
