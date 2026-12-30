# Virtual pedal

The real firmware core — `Pedal`, protocol, graph engine, OLED UI, plus the real ESP32
bridge logic — running as a Mac/Linux program behind a TCP port. The app talks to it exactly
as it will talk to the hardware over BLE; the knobs, footswitches, encoder and expression jack
are typed commands. No ARM toolchain, no hardware.

## Build and run on a Mac

```sh
brew install cmake                     # Xcode's clang is already there (xcode-select --install if not)
cd firmware
bash tools/fetch-libs.sh               # once: DaisySP sources (ReverbSc); no ARM compiler needed for this
cmake -S seed3/virtual -B /tmp/btp-virtual && cmake --build /tmp/btp-virtual -j
/tmp/btp-virtual/virtual_pedal
```

(`fetch-libs.sh` skips the ARM library builds when `arm-none-eabi-gcc` is absent; the host build
only needs the sources it clones. `bash tools/test-host.sh` builds and tests everything host-side,
including this program.)

Exact run command used by the orchestrator / the app:

```sh
/tmp/btp-virtual/virtual_pedal --port 7331 --oled-png /tmp/btpedal-oled.png
```

Options (all optional):

| Option | Default | Meaning |
|---|---|---|
| `--port N` | 7331 | TCP port on 127.0.0.1 (`0` = any free port, printed at start) |
| `--oled-png PATH` | `/tmp/btpedal-oled.png` | PNG of the OLED, rewritten on every screen change (atomic rename); `none` disables |
| `--oled ascii` | off | also print the screen as text on every change |
| `--oled-scale N` | 4 | PNG upscale |
| `--state-dir DIR` | `/tmp/btpedal-virtual` | settings + custom graphs persist here across runs (`none` = volatile) |
| `--factory` | off | first boot from factory settings, custom graphs erased |
| `--wav in.wav` | silence | loop this file through the effect chain (PCM 16/24/32 or float32, channel 0) |
| `--out out.wav` | — | record the output (written on exit, 16-bit mono 48 kHz, max 10 min) |
| `--script FILE` | — | replay control commands from a file instead of stdin |
| `--no-stdin`, `--no-diag`, `--quiet` | | no stdin commands / no DIAG line / no `[virtual]` notes |
| `--notify-split N` | 0 | split every write to the client into N-byte sends (simulates BLE notification boundaries) |
| `--rssi N` | −50 | what `ESP?` reports |

## What a client sees — the transport contract

- Connect to **127.0.0.1:7331** (TCP). **One client at a time**: a second connection receives
  `ERR BUSY another-client-is-connected\n` and is closed. Reconnecting after a disconnect works
  immediately.
- **On connect the pedal sends nothing.** There is no hello/banner, exactly like BLE: the bridge
  tells the Seed3 `EV LINK 1` on the UART side (not visible to you), and the Seed3 starts sending
  `EV KNOB` events only from then on. Send `PING` / `STATE?` / `FXLIST` to begin.
- **Framing is PROTOCOL.md's**: one command per line, `\n` terminated (`\r\n` accepted), ≤ 64 bytes
  including the newline. Replies and events are `\n`-terminated lines. TCP preserves bytes, not
  boundaries: buffer until `\n` (same rule as BLE). With `--notify-split 20` the server deliberately
  sends in 20-byte pieces to exercise that buffering.
- The bytes are the **real bridge + Seed3 path** (`esp32c3/btpedal_bridge/bridge_core.h` in front
  of `seed3/core/protocol.cpp`), so the bridge's observable behaviour is included:
  - `ESP?` → `ESP 0.1.0 -50` (answered by the bridge, never reaches the Seed3);
  - `VER?` → `VER seed3 0.1.0 esp32 0.1.0` (the Seed3's `VER seed3 0.1.0` with the bridge suffix);
  - over-long lines (> 64 bytes) pass through and the Seed3 answers `ERR BADCMD line-too-long`;
  - everything else — `OK …`, `ERR …`, `EV …`, `FXL`/`PRM`/`PRIM` lists ending in `END` — is byte-identical
    to `protocol/vectors.json` (the scenario suite replays 93 of the 94 request vectors over this socket).
- Timing is real: a slot switch fades through dry over 5 ms on a 48 kHz audio thread, settings save 2 s
  after the last change, `EV KNOB` is throttled to 20/s, tap tempo needs real intervals.
- Expression value in `KN`: **1000 when nothing is plugged** (tip and ring both at the pull-up), as on
  hardware; `exp 0.5` plugs a virtual pedal at half travel.

## Stdout

- `[virtual] …` notes: client connect/disconnect, LED changes (left; right when not blinking), "LED right
  blinking at N ms", `oled: <Screen> -> /tmp/btpedal-oled.png` on every screen change, settings saved,
  "USB UPDATE MODE requested" when the Settings page's update item is confirmed (the real pedal would reboot
  into DFU here).
- One **DIAG line per second**, the exact text the Seed3 prints on its USB serial port:
  `in_peak -99.9dBFS clip 0 | adc 500 500 500 500 tip 1000 ring 1000 | cpu avg 0% max 2% | fx 1/0 byp 0 mode BYPASS_TAP link 1`
  (`adc` = knob positions ×1000; `cpu` is the host's time per 1 ms block, not the M7's).

## Physical controls (stdin, or `--script FILE`)

```
knob <1-4> <0..1>       knob position (goes through the real ADC smoothing/hysteresis)
fs1|fs2 press           short press (down 60 ms, up)
fs1|fs2 hold            press and hold 1.05 s (fires the hold gesture: tuner / toggle B)
fs1|fs2 down|up         manual timing
enc +N|-N               rotate N detents
enc push|hold           short push / long push (650 ms)
exp <0..1>|unplug       expression pedal position; unplug = nothing in the jack
ext press|release       a mono (TS) plug with a momentary switch (= tap tempo)
reset                   power cycle: settings saved and restored, link re-learned within 2 s
factory                 factory settings, custom graphs erased, then reset
oled                    print the screen as text now
state                   one-line state summary
sleep <s>               (scripts) wait
help, quit
```

`seed3/virtual/examples/smoke.txt` is a complete scripted session; `tools/test-host.sh` runs it.

## Tests

`virtual_tests` (part of `bash tools/test-host.sh`): starts the server in-process, connects a socket and
checks connect/refuse/reconnect behaviour, replays the request vectors over TCP, runs a bring-up scenario
(FX, MAP, knob events, chunked UPLOAD/COMMIT, slot B, bypass from phone and footswitch, tap tempo, hold
gestures, encoder navigation, expression jack, AB mode, power cycle with settings persistence and link
re-learning, OLED PNG), and the `--notify-split` path. ~45 s because the timings are real.

## What is and is not emulated

Emulated: everything in `seed3/core` (the same object files the firmware is built from), the bridge
logic, the main-loop cadence (1 kHz control tick, 20 fps OLED, 1 Hz DIAG), the audio thread, QSPI
persistence (as files), LEDs (as notes), `ResetToBootloader` (as a note).
Not emulated: ADC noise (knob values are clean), the codec, USB DFU, BLE radio behaviour (MTU
negotiation, connection intervals), the M7's CPU load figures.
