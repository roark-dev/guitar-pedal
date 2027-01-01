# Flashing from the Mac with no toolchain

Everything in this folder was built from the repo at the commit that added it (see
`SHA256SUMS`); you don't need the ARM or ESP32 compilers on the Mac to get the boards
running. You need: a USB-C cable that carries data (a charge-only cable is the #1 cause
of "nothing shows up"), Chrome, `brew install dfu-util` (one command, for the pedal
firmware), and the Seed3 / ESP32-C3 on the desk. Nothing else wired.

This is the sequence that worked on Ben's boards on 2026-12-31.

| File | What | Goes to |
|---|---|---|
| `daisy_bootloader_v6_4.bin` | Daisy bootloader (flash once per board) — the web programmer has its own copy, this one is for `dfu-util` | Seed3 internal flash `0x08000000` |
| `btpedal.bin` | The pedal firmware (164 KB, `BOOT_SRAM`: stored in QSPI, runs from SRAM) | Seed3 via the bootloader, `0x90040000`, **dfu-util only** |
| `btpedal-blink.bin` | Step-0 prove-out / ladder rung 3: user LED blinks 1 Hz, audio passes through, USB log | Seed3 internal flash `0x08000000` (overwrites the bootloader) |
| `ladder0-rawled.bin` … `ladder3-audio.bin` | Bring-up ladder (HARDWARE-BRINGUP.md 0.x), only if the firmware does not come up | same |
| `esp32c3_bridge_merged.bin` | The BLE ↔ UART bridge (full 4 MB image) | ESP32-C3, address `0x0` |
| `esp32c3_blink_merged.bin` | ESP32-C3 prove-out: on-board LED blinks (short on, long off) | ESP32-C3, address `0x0` |
| `esp32c3_nimble_example_merged.bin` | NimBLE-Arduino's own server example, same toolchain (bisect image, advertises as `NimBLE-Server`) | ESP32-C3, address `0x0` |

## Seed3

Two things a fresh Seed3 does that are **not** faults: out of the box its user LED blinks
sharply (factory test program), and after you install bootloader v6.4 the LED breathes for
~2.5 s and then that same sharp blink comes back — a copy of the factory demo sits in QSPI
and the new bootloader found it there and ran it. Writing `btpedal.bin` replaces it.

1. **Bootloader, once per board.** Chrome → https://flash.daisy.audio (the old
   electro-smith.github.io/Programmer address is a dead redirect). Hold **BOOT**, tap
   **RESET**, release BOOT (LED dark = STM32 ROM DFU). *Connect* → "DFU in FS Mode" →
   **Bootloader** tab → **v6.4** → flash → tap RESET. The LED breathes for ~2.5 s at every
   power-up from now on; that is the bootloader waiting for DFU.
2. **Pedal firmware.** Tap RESET and, while the LED breathes, **hold BOOT** — a few quick
   flickers acknowledge it and the bootloader now waits indefinitely (no 2 s race). Then:
   ```sh
   cd firmware/prebuilt
   dfu-util -a 0 -s 0x90040000:leave -D btpedal.bin -d ,0483:df11
   ```
   "File downloaded successfully" and the board restarts by itself. The user LED now blinks
   once a second (firmware heartbeat). The web programmer cannot do this step: it refuses
   `btpedal.bin` ("Attempting to flash an incompatible binary") because it only accepts
   internal-flash and QSPI-resident images and ours runs from SRAM (the fast option; a
   QSPI-resident build would also lose settings persistence, see firmware/STATUS.md).
3. **Check.** Open a serial monitor on the Seed's USB-C at 115200 (Chrome:
   https://googlechromelabs.github.io/serial-terminal/, or Arduino IDE's monitor). You see
   `Daisy is online`, `btpedal 0.1.0 | board: Seed3 | running from: SRAM (BOOT_SRAM via
   bootloader)`, `sai config 48 kHz / 48`, `audio start`, `audio running`, then one `DIAG`
   line per second (`in_peak -86.8dBFS clip 0 | adc … | cpu avg 4% max 5% | fx 1/0 byp 0 mode
   BYPASS_TAP link 0`). That is `HARDWARE-BRINGUP.md` step 0.4 passed.

Later updates: step 2 again, or from the pedal's Settings page → *Update firmware (USB)*
(the bootloader then waits indefinitely, no buttons at all).

Reading the Seed's user LED from now on: **breathing** = bootloader waiting (first 2.5 s, or
no valid app) · **1 Hz blink** = firmware running · **steady on** = firmware alive but stuck
in init (the serial log names the step) · **dark** = no power, or nothing bootable.

### Only if step 3 never shows DIAG lines: the ladder

`btpedal-blink.bin` and `ladder0…3` are internal-flash images: BOOT + RESET (ROM DFU), web
programmer **File Upload** tab → the file → flash → RESET (or `dfu-util -a 0 -s
0x08000000:leave -D <file> -d ,0483:df11`). Each one overwrites the bootloader, so when you
are done redo steps 1 and 2. Rung 0 toggles the LED with no library at all, rung 1 adds
libDaisy's init, rung 2 adds the USB log with one line per init step, rung 3 is the blink.
The first rung that fails is the answer; the table in `HARDWARE-BRINGUP.md` 0.x says what
each failure means.

## ESP32-C3 Super Mini — web flasher (Chrome, no install)

Open https://espressif.github.io/esptool-js/ in Chrome. Plug the C3 in and *Connect*
(the port is called "USB JTAG/serial debug unit"); if it is not offered, hold **BOOT**, tap
**RESET**, release BOOT, then *Connect*. In the *Flash Address* box type `0` and pick the
file (they are complete 4 MB images: bootloader + partition table + app):

1. `esp32c3_blink_merged.bin` → *Program* → "Flash md5 verified" → tap RESET: the board's
   blue LED blinks (0.2 s on, 0.8 s off). Nothing is printed; the LED is the whole test.
2. `esp32c3_bridge_merged.bin` → *Program* → RESET. Open the serial terminal on the same
   port (it **drops at every RESET** — reconnect, don't reset again): within a second you get
   ```
   btpedal bridge 0.1.0 | arduino-esp32 3.3.13 | NimBLE-Arduino 2.6.1 | ESP-IDF v5.5.6-… | ESP32-C3 rev 4, 4096 KB flash
   name BTPedal-431A | address 38:44:be:46:43:1a | advertising
   tx power: adv 9 dBm, scan 9 dBm, conn 9 dBm | legacy ADV_IND, public address, default interval 30-60 ms
   ADV      (17 bytes): 02 01 06 0D 09 42 54 50 65 64 61 6C 2D 34 33 31 41  = [flags 0x06] [name "BTPedal-431A"]
   SCAN_RSP (18 bytes): 11 07 9E CA DC 24 0E E5 A9 E0 93 F3 A3 B5 01 00 40 6E  = [128-bit UUID x1]
   [5 s] advertising | rssi 0 | mtu 23 | lines phone->pedal 0, pedal->phone 0, notifications 0 | heap … free | adv active 1 | tx adv 9 dBm
   ```
   (`431A` = last four hex digits of the Bluetooth address, which is the chip's MAC + 2.)
   Now follow `firmware/esp32c3/TEST-WITH-NRF-CONNECT.md` on the iPhone: the pedal
   advertises as **BTPedal-431A**, nRF Connect can read/write the UART characteristic.
   With nothing wired to the Seed3 yet you'll see your own bytes echoed back only if the
   GPIO4–GPIO5 loopback jumper is in — that's expected.
3. If the console shows `Guru Meditation Error … Instruction access fault` repeating:
   that is the old image (NimBLE-Arduino 2.3.6); re-flash the current
   `esp32c3_bridge_merged.bin`. `esp32c3_nimble_example_merged.bin` is the neutral
   reference: it must print "Advertising Started" and appear as `NimBLE-Server`.
