# Testing the ESP32-C3 bridge alone (before the Seed3 is wired)

You need: the ESP32-C3 Super Mini on USB, a jumper wire, and the free
**nRF Connect for Mobile** app (Nordic Semiconductor) on your phone.

## 1. Flash

**No toolchain (the Mac):** Chrome → https://espressif.github.io/esptool-js/ → *Connect*
(pick the "USB JTAG/serial debug unit" port; if it is not offered, hold **BOOT**, tap
**RESET**, release BOOT, retry) → Flash Address **`0`** → file
`firmware/prebuilt/esp32c3_bridge_merged.bin` (a full 4 MB image: bootloader + partition
table + app) → *Program*. Expect "Wrote 4194304 bytes … Flash md5 verified". Then tap RESET.

**From a source tree:**

```sh
cd firmware
bash tools/build-esp32.sh                     # -> esp32c3/build/btpedal_bridge.ino{.bin,.merged.bin}
arduino-cli upload --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc -p /dev/cu.usbmodem* \
    --input-dir esp32c3/build esp32c3/btpedal_bridge
```

If the board is not found: hold **BOOT**, tap **RESET**, release BOOT, run the
upload again. After flashing, tap RESET. The blue LED on the board stays **off**
(nothing connected yet).

### 1a. The USB console — read this before scanning

The Super Mini's USB-C is the C3's own USB-serial port ("USB JTAG/serial debug unit").
Open it at any baud (115200 is fine) with the Chrome serial terminal
(https://googlechromelabs.github.io/serial-terminal/), Arduino IDE's monitor or
`screen /dev/cu.usbmodem* 115200`. **The port disappears at every RESET** (the USB
device itself restarts) — after a reset, reconnect the terminal; do not press RESET
again to "wake it up", you would only restart the cycle. The first lines are printed
~0.5 s after reset, so with the terminal reconnected a little late you still get the
5-second status lines.

What a healthy bridge prints:

```
btpedal bridge 0.1.0 | arduino-esp32 3.3.13 | NimBLE-Arduino 2.6.1 | ESP-IDF v5.5.6-436-ga45de8ccca1 | ESP32-C3 rev 4, 4096 KB flash
name BTPedal-431A | address 38:44:be:46:43:1a | advertising
tx power: adv 9 dBm, scan 9 dBm, conn 9 dBm | legacy ADV_IND, public address, default interval 30-60 ms
ADV      (17 bytes): 02 01 06 0D 09 42 54 50 65 64 61 6C 2D 34 33 31 41  = [flags 0x06] [name "BTPedal-431A"]
SCAN_RSP (18 bytes): 11 07 9E CA DC 24 0E E5 A9 E0 93 F3 A3 B5 01 00 40 6E  = [128-bit UUID x1]
[5 s] advertising | rssi 0 | mtu 23 | lines phone->pedal 0, pedal->phone 0, notifications 0 | heap 17xxxx free | adv active 1 | tx adv 9 dBm
[10 s] advertising | ...
connected: 5c:xx:xx:xx:xx:xx        <- nRF Connect tapped Connect
mtu 128                              <- or whatever the phone negotiated
[15 s] connected | rssi -48 | mtu 128 | lines phone->pedal 2, pedal->phone 2, notifications 3 | heap ...
disconnected (reason 531), advertising restarted
```

The advertised name is **`BTPedal-` + the last four hex digits of the Bluetooth address**
(the address the banner prints, which is the Wi-Fi MAC + 2: MAC `…:43:18` → BLE
`…:43:1a` → `BTPedal-431A`). The banner tells you the exact string to look for.

`IDLE (not advertising!)` in a status line, `adv active 0`, or `advertising FAILED` in the
banner, means NimBLE refused to start (or the controller stopped) advertising — copy the lines
and report; the phone cannot see the board in that state. The two payload lines are the exact
bytes on air: flags 0x06 (LE General Discoverable + BR/EDR not supported) and the complete
name in the advertisement, the Nordic UART Service UUID in the scan response — the same layout
as Nordic's reference `ble_app_uart`, and the same call order as NimBLE's own server example.

History: the image of 2026-12-31 20:05 (merged SHA `8db9701c…`) booted and said `advertising`
but no scanner saw it, while NimBLE's example on the same board appeared at once. Differences
removed since: it ran the radio at +3 dBm (`setPower(3)`; the example and the current image use
the core default +9 dBm, `CONFIG_BT_CTRL_DFT_TX_POWER_LEVEL_P9`) and it put the name only in the
scan response with the 128-bit UUID in the advertisement. `tools/build-esp32.sh maxpower`
builds a +20 dBm variant with the same dump if range is ever in question.

### 1b. Crash-loop signature (fixed 2026-12-31; here so nobody chases it again)

If the console repeats this every ~1 s the image was built with a NimBLE-Arduino older than
2.3.8 on arduino-esp32 3.3.7 or newer:

```
btdm: bss start 0x3fcdf0a8, len 40
btdm: data start 0x3fcdf09c, data start rom 0x400591fc, len 12
MAGIC fadebead VERSION 0001000b
MAGIC fadebead VERSION 00010001
Guru Meditation Error: Core  0 panic'ed (Instruction access fault). Exception was unhandled.
MEPC    : 0x00000000  RA      : 0x420385d0 ...   MCAUSE  : 0x00000001  MTVAL   : 0x00000000
```

(`RA` symbolises to `r_lld_env_init` ← `btdm_controller_init` ← `esp_bt_controller_init`
← `NimBLEDevice::init`.) Cause: since core 3.3.7 `initArduino()` frees the BLE controller's
memory before `setup()` unless a library declares it uses BLE (`bleInUse()` /
`esp32-hal-alloc-ble-mem.h`); NimBLE-Arduino ≤ 2.3.7 never did, so the controller
initialises into freed memory and calls through a null pointer. Our first image had
NimBLE-Arduino 2.3.6 + core 3.3.13 and did exactly this on Ben's board. `tools/build-esp32.sh`
now vendors NimBLE-Arduino 2.6.1 (replacing an older copy in `esp32c3/lib/` automatically)
and builds with `--clean`. Bisect image: `bash tools/build-esp32.sh example` →
`esp32c3/build-example/NimBLE_Server.ino.merged.bin` (`prebuilt/esp32c3_nimble_example_merged.bin`),
the library's own server example with the same core, library and board flags: flash it at 0,
it prints "Advertising Started" and shows up as **`NimBLE-Server`**. If that crashes
identically the toolchain/library pair is wrong; if it runs and the bridge does not, the bug
is in our sketch.

## 2. Loopback jumper

Connect **GPIO4 to GPIO5** with the jumper. Everything the bridge sends to the
"Seed3" now comes straight back as if the Seed3 echoed it.

## 3. Connect with nRF Connect

1. Scan. You should see **`BTPedal-xxxx`** (xxxx = last four hex digits of the
   board's Bluetooth address). Signal around −40 to −60 dBm with the phone next
   to it.
2. Tap **Connect**. The board's blue LED turns **on**.
3. Expand **Nordic UART Service** (`6E400001-…`). You see two characteristics:
   - **TX** `6E400003-…` (Notify): tap the three-arrows icon to **subscribe**.
   - **RX** `6E400002-…` (Write): this is where you type.
4. In nRF Connect's settings for the write, choose **Text (UTF-8)** and make
   sure a newline is sent. In the app you can type `\n` at the end of the text
   or enable "add newline" depending on the version; the bridge only acts on a
   line once it sees the newline.

## 4. What to expect

| You write to RX | You receive on TX | Why |
|---|---|---|
| `ESP?` + newline | `ESP 0.1.0 -52` (your RSSI) | Answered by the ESP32 itself, never forwarded. |
| `PING` + newline | `PING` | With the loopback jumper the bridge forwards `PING` to UART, it comes back, and the bridge forwards it to you. (The real Seed3 would answer `PONG`.) |
| `VER?` + newline | `VER? esp32 0.1.0`? No: `VER?` | Only lines that *start with `VER `* (a reply) get the suffix. Try writing `VER seed3 0.0.0` instead: you receive `VER seed3 0.0.0 esp32 0.1.0`. |
| `PI` then `NG` + newline as two writes | `PING` | Split packets are reassembled. |
| a line of 70 characters | the same 70 characters | Over-long lines pass through raw; the Seed3 is the one that rejects them. |

Also expected, invisible here: on connect the bridge sends `EV LINK 1` to the
UART, on disconnect `EV LINK 0`. With the jumper these come back to you too, so
right after connecting you will see **`EV LINK 1`** appear on TX — that is a
good first sign that the whole path works.

Disconnect in nRF Connect: the LED goes off and the board advertises again
within a second.

## 5. If something is off

- **No `BTPedal-xxxx` in the scan**: open the USB console (1a). No banner and no
  status lines → the sketch did not start (a crash prints a register dump and
  "Rebooting…", see 1b); banner with `advertising` but nothing in nRF Connect →
  check the phone's Bluetooth is on and the scanner's filter (the name is in the
  scan response; iOS lists it by name, some Android scanners need "show unnamed"
  off). Make sure you flashed with `CDCOnBoot=cdc` (the build script does).
- **Connects, but nothing comes back, not even `EV LINK 1`**: the jumper is
  not between GPIO4 and GPIO5 (on the Super Mini they are labelled `4` and `5`
  on the same side as `GND`), or notifications are not subscribed.
- **Characters arrive but lines are split oddly**: normal; the app must buffer
  until the newline. nRF Connect shows each notification as a separate line.
- **`ESP?` works but `PING` does not come back**: UART side problem — jumper.
- **LED never turns on**: GPIO8 is active low; the sketch drives it LOW when
  connected. If your board has no LED on GPIO8, ignore it.

## 6. Then wire the Seed3

Remove the jumper. Seed3 **D13 → 1 kΩ → GPIO4**, **GPIO5 → 1 kΩ → D14**,
grounds common. Repeat step 3; now `PING` answers `PONG` and `STATE?` answers
with the pedal's snapshot. Continue in `firmware/HARDWARE-BRINGUP.md` §5.
