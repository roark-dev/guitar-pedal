# Flashing from the Mac with no toolchain

Everything in this folder was built from the repo at the commit that added it (see
`SHA256SUMS`); you don't need the ARM or ESP32 compilers on the Mac to get the boards
running. You need: a USB-C cable that carries data (a charge-only cable is the #1 cause
of "nothing shows up"), Chrome, and the Seed3 / ESP32-C3 on the desk. Nothing else wired.

| File | What | Goes to |
|---|---|---|
| `btpedal-blink.bin` | Step-0 prove-out: user LED blinks at 1 Hz, audio passes through | Seed3 internal flash `0x08000000` |
| `daisy_bootloader_v6_4.bin` | Daisy bootloader (flash once per board) | Seed3 internal flash `0x08000000` |
| `btpedal.bin` | The pedal firmware (162 KB, runs via the bootloader) | Seed3, through the bootloader (QSPI `0x90040000`) |
| `esp32c3_blink_merged.bin` | ESP32-C3 prove-out: on-board LED blinks (short on, long off) | ESP32-C3, address `0x0` |
| `esp32c3_bridge_merged.bin` | The BLE ↔ UART bridge | ESP32-C3, address `0x0` |

## Seed3 — Daisy Web Programmer (Chrome, no install)

Open https://electro-smith.github.io/Programmer/ in Chrome (WebUSB; Safari won't do).

1. **Blink first** (proves cable + board). Hold **BOOT**, tap **RESET**, release BOOT.
   Click *Connect* → pick "DFU in FS Mode" → *Choose file* → `btpedal-blink.bin` →
   *Program*. When it says done, tap RESET: the user LED blinks once a second.
   (This is `HARDWARE-BRINGUP.md` steps 0.1–0.3.)
2. **Bootloader, once.** BOOT + RESET again → *Flash Bootloader Image* (the page has its
   own copy of the same v6 bootloader; `daisy_bootloader_v6_4.bin` is here only for
   `dfu-util`). After RESET the LED *pulses* for ~2 s, then goes dark: the bootloader is
   waiting with no app yet. That pulse is normal at every power-up from now on.
3. **Pedal firmware.** Tap RESET and, within the 2 s pulse, click *Connect* → pick the
   device → *Choose file* → `btpedal.bin` → *Flash to Bootloader* (not *Program*; the
   address differs). It restarts into the firmware by itself. Open a serial monitor
   (Chrome: https://googlechromelabs.github.io/serial-terminal/ at 115200, or Arduino
   IDE's monitor) and you should see one `DIAG` line per second
   (`in_peak -99.9dBFS clip 0 | adc ... | cpu avg 3% ...`). That is step 0.5 passed.

Later updates: step 3 again, or from the pedal's Settings page → *Update firmware (USB)*
(waits indefinitely, no 2 s race). Flashing the blink again overwrites the bootloader;
redo step 2 afterwards.

Terminal alternative (`brew install dfu-util`), same order:

```sh
cd firmware/prebuilt
dfu-util -a 0 -s 0x08000000:leave -D btpedal-blink.bin -d ,0483:df11      # BOOT+RESET first
dfu-util -a 0 -s 0x08000000:leave -D daisy_bootloader_v6_4.bin -d ,0483:df11
dfu-util -a 0 -s 0x90040000:leave -D btpedal.bin -d ,0483:df11            # within the 2 s pulse
```

## ESP32-C3 Super Mini — web flasher (Chrome, no install)

Open https://espressif.github.io/esptool-js/ in Chrome. Plug the C3 in; if it doesn't
show up, hold **BOOT**, tap **RESET**, release BOOT, then *Connect* (115200 is fine, or
460800). In the *Flash Address* box type `0` and pick the file:

1. `esp32c3_blink_merged.bin` → *Program*. Tap RESET: the board's blue LED blinks
   (0.2 s on, 0.8 s off). Nothing is printed; the LED is the whole test.
2. `esp32c3_bridge_merged.bin` → *Program* → RESET. Now follow
   `firmware/esp32c3/TEST-WITH-NRF-CONNECT.md` on your iPhone: the pedal advertises as
   **BTPedal**, and nRF Connect can read/write the UART characteristic. With nothing
   wired to the Seed3 yet, you'll see your own bytes echoed in the serial log and no
   replies — that's expected.

Terminal alternative: `pip3 install esptool` then
`esptool.py --chip esp32c3 write_flash 0x0 esp32c3_bridge_merged.bin`.

## When this folder goes stale

The agents rebuild these whenever firmware source changes and the coordinator re-copies
them; `SHA256SUMS` lets you check which build you have. If a binary is older than the
latest source change, ask for a refresh rather than installing the toolchains yourself.
