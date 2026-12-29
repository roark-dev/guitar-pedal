# Testing the ESP32-C3 bridge alone (before the Seed3 is wired)

You need: the ESP32-C3 Super Mini on USB, a jumper wire, and the free
**nRF Connect for Mobile** app (Nordic Semiconductor) on your phone.

## 1. Flash

```sh
cd firmware
bash tools/build-esp32.sh                     # -> esp32c3/build/btpedal_bridge.ino.bin
arduino-cli upload --fqbn esp32:esp32:esp32c3:CDCOnBoot=cdc -p /dev/cu.usbmodem* \
    --input-dir esp32c3/build esp32c3/btpedal_bridge
```

If the board is not found: hold **BOOT**, tap **RESET**, release BOOT, run the
upload again. After flashing, tap RESET. The blue LED on the board stays **off**
(nothing connected yet).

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

- **No `BTPedal-xxxx` in the scan**: the sketch did not start. Open a serial
  monitor on the USB port at 115200 and press RESET; a crash prints a
  backtrace. Make sure you flashed with `CDCOnBoot=cdc` (the build script does).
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
