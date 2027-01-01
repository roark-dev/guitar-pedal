# BT-Pedal firmware

Two programs:

| Board | Dir | Build output | Role |
|---|---|---|---|
| Electrosmith Daisy Seed3 | `seed3/` | `seed3/build/btpedal.bin` | audio DSP, OLED, knobs, footswitches, protocol |
| ESP32-C3 Super Mini | `esp32c3/` | `esp32c3/build/btpedal_bridge.ino.bin` | BLE (Nordic UART Service) ⇄ UART bridge |

Everything that does not touch hardware (`seed3/core/`, `esp32c3/btpedal_bridge/bridge_core.h`)
also compiles on a Mac/Linux host and is covered by unit tests. Read `STATUS.md` for what
is done, tested and assumed.

## 1. Install tools (macOS)

```sh
brew install cmake python3 dfu-util
brew install --cask gcc-arm-embedded      # arm-none-eabi-gcc 13 (any 10+ works)
brew install arduino-cli                   # or let tools/setup-esp32-core.sh fetch it
```

Linux: `apt install gcc-arm-none-eabi cmake dfu-util python3`.

Then from this directory:

```sh
bash tools/fetch-libs.sh        # libDaisy + DaisySP (+LGPL) at pinned commits, builds them
bash tools/setup-esp32-core.sh  # arduino-cli + esp32 core 3.3.13 (ESP32-C3 tools only)
```

Both scripts are idempotent. They pull everything from github.com (the sandbox that
produced this repo could not reach the official Arduino/Espressif index hosts; the scripts
use the identical files attached to the GitHub releases, see `STATUS.md`).

## 2. Host tests, demo audio, OLED screenshots — one command

```sh
bash tools/test-host.sh
```

This builds the host tools, regenerates `../protocol/primitives.json` and
`../protocol/vectors.json` from the firmware's own tables, runs every test suite
(`param json graph knobs protocol ui` for the Seed3 core, `bridge` for the ESP32),
renders `demo-audio/*.wav` (fails if anything would clip) and `seed3/tests/out/*.png`
(every OLED screen, 3× scale).

If the repository sits on a mount that forbids executing binaries, point the build
elsewhere: `BTP_BUILD_DIR=/tmp/btp bash tools/test-host.sh`.

Run one suite by hand:

```sh
cmake -S seed3/tests -B /tmp/btp/t && cmake --build /tmp/btp/t -j && /tmp/btp/t/core_tests --test-suite=protocol
```

### Host DSP library (for the app) and `render_graph`

`hostdsp/` is a C library over the same engine (`btp_dsp.h`, built by `tools/test-host.sh`
into `<build>/hostdsp/libbtp_dsp.a`; `sources.txt` lists the files the app mirrors). To hear
a custom graph on the Mac:

```sh
/tmp/btp/demo/render_graph ../protocol/examples/wobbleverb.json demo-audio/dry.wav /tmp/wobble.wav
/tmp/btp/demo/render_graph builtin:1 my-riff.wav /tmp/delay.wav 500 200 350 700 --tempo 450 --slotB builtin:3
```

Exit 2 with `ERR GRAPH <reason>` for a graph the pedal would reject, exit 1 on clipping.

### Virtual pedal (run the firmware on the Mac, no hardware)

`seed3/virtual/` builds `virtual_pedal`: the firmware core + bridge logic behind TCP
127.0.0.1:7331, with the OLED as a PNG and the physical controls on stdin. Built and tested by
`tools/test-host.sh`; see `seed3/virtual/README.md` for the transport contract and the commands.

```sh
cmake -S seed3/virtual -B /tmp/btp-virtual && cmake --build /tmp/btp-virtual -j
/tmp/btp-virtual/virtual_pedal --port 7331 --oled-png /tmp/btpedal-oled.png
```

## 3. Build the firmware

```sh
bash tools/build-seed3.sh          # -> seed3/build/btpedal.bin        (Daisy bootloader image)
bash tools/build-seed3.sh blink    # -> seed3/build/btpedal-blink.bin  (step-0 pass-through + blink)
bash tools/build-seed3.sh ladder   # -> seed3/build/ladder{0-rawled,1-led,2-usblog,3-audio}.bin
bash tools/build-esp32.sh          # -> esp32c3/build/btpedal_bridge.ino{.bin,.merged.bin}
bash tools/build-esp32.sh blink    # -> esp32c3/build-blink/blink_c3.ino{.bin,.merged.bin}
bash tools/build-esp32.sh example  # -> esp32c3/build-example/NimBLE_Server.ino.merged.bin (bisect image)
```

Build options (`make` variables in `seed3/`): `BTP_DEBUG_LOG=0` silences the USB-serial
CPU-load log; `BTP_KNOB_COUNT=3` (add `C_DEFS += -DBTP_KNOB_COUNT=3`) builds for three
knobs; `APP_TYPE=BOOT_NONE` is only possible for images under 128 KB (the blink).

## 4. Flash the Seed3

The full firmware is ~160 KB, larger than the Seed's 128 KB internal flash, so it runs
through the **Daisy bootloader**: the image is stored in the Seed's 8 MB QSPI flash and
executed from SRAM. Two different DFU targets exist; `dfu-util` tells them apart only by
timing, so follow the order:

1. **Once per board — install the bootloader.** Hold **BOOT**, tap **RESET**, release
   BOOT (the Seed is now the STM32 ROM DFU device, `dfu-util -l` shows `0483:df11`), then
   ```sh
   cd seed3 && make program-boot
   ```
   After this the Seed's user LED pulses for 2 s at every power-up while the bootloader
   waits for DFU, then it starts the app. During those 2 s the pedal is intentionally
   silent: the codec is not started yet (outputs sit at bias, no pop), the OLED is dark and
   the footswitch LEDs are off. That is normal, not a fault.
2. **Every firmware update.** Either
   - from the pedal: encoder long-push three times to the **Settings** page → *Update firmware (USB)* →
     push twice. The OLED says "USB UPDATE MODE" and the bootloader waits indefinitely; or
   - tap RESET and act within the 2 s window.
   Then:
   ```sh
   cd seed3 && make program-dfu        # = dfu-util -a 0 -s 0x90040000:leave -D build/btpedal.bin
   ```
   The pedal restarts into the new firmware by itself.

The [Daisy Web Programmer](https://flash.daisy.audio) (Chrome; the old
electro-smith.github.io/Programmer address is a dead redirect) flashes the bootloader
(*Bootloader* tab → v6.4) and internal-flash images (*File Upload* tab), but it **refuses
`btpedal.bin`**: the page inspects the reset vector and our `BOOT_SRAM` image (vector in
SRAM, `0x2400….`) is not one of the two shapes it accepts. `dfu-util` is the one command
that does it (`brew install dfu-util`; exact line above). `firmware/prebuilt/FLASH-FROM-MAC.md`
is the no-toolchain walk-through, verified on Ben's board.

The blink and the bring-up ladder (`make BLINK=1`, `make LADDER=0..3`) are internal-flash
images: BOOT+RESET, then `program-dfu` (address `0x08000000`) or the web programmer's File
Upload tab. Flashing one overwrites the bootloader; redo step 1 afterwards.

## 5. Flash the ESP32-C3

```sh
arduino-cli upload --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc -p /dev/cu.usbmodem* \
    --input-dir esp32c3/build esp32c3/btpedal_bridge
```

If the port is not found, hold BOOT, tap RESET, release BOOT, retry. Test the bridge on
its own with `esp32c3/TEST-WITH-NRF-CONNECT.md` before wiring it to the Seed3, then
follow `HARDWARE-BRINGUP.md`.

## 6. Layout

```
firmware/
  README.md, STATUS.md, HARDWARE-BRINGUP.md
  tools/            fetch-libs.sh setup-esp32-core.sh build-seed3.sh build-esp32.sh
                    test-host.sh gen-vectors.py
  seed3/
    Makefile        wraps libDaisy's core Makefile (APP_TYPE=BOOT_SRAM by default)
    core/           hardware-independent: param, json, codec_util, primitives (DSP),
                    graph (parser/validator/runtime), builtin_graphs, effect_bank,
                    knob_mapper, tap_tempo, line_buffer, pedal (+protocol.cpp), ui/
    src/            target glue: main.cpp, hw_config.h (PINMAP v1), hw_controls (gestures live in core/controls_logic), hw_persist,
                    raw_led.h/boot_probe.h (boot diagnostics), ladder/ (bring-up rungs 0-3; rung 3 = btpedal-blink)
    tests/          doctest suites; out/ holds the rendered OLED screens
    demo/           render_demo (WAVs), render_graph (CLI over hostdsp), prims_dump
    lib/            libDaisy, DaisySP (gitignored; fetch-libs.sh)
  esp32c3/
    btpedal_bridge/ sketch + bridge_core.h    tests/ host tests    blink_c3/ chunk-0 blink
    lib/NimBLE-Arduino (vendored 2.6.1 by build-esp32.sh; >= 2.3.8 required with core 3.3.7+)
    TEST-WITH-NRF-CONNECT.md
  hostdsp/          btp_dsp.h/.cpp C library over the engine for the app, sources.txt, tests
  seed3/virtual/    virtual_pedal: firmware core + bridge behind TCP, OLED PNG, stdin controls, tests
  demo-audio/       dry.wav + one WAV per effect setting + wobbleverb.wav
```
