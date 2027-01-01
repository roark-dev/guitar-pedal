# Seed3 hardware bring-up checklist

## Step −1: the virtual pedal (no hardware needed)

Before any soldering you can run the complete firmware on the Mac:
`cd firmware && cmake -S seed3/virtual -B /tmp/btp-virtual && cmake --build /tmp/btp-virtual -j && /tmp/btp-virtual/virtual_pedal`
(needs only `brew install cmake`; details in `seed3/virtual/README.md`). It listens on
127.0.0.1:7331 and behaves exactly like the pedal behind its Bluetooth bridge: the app connects
to it instead of a real pedal, `/tmp/btpedal-oled.png` shows the OLED, and you type the
physical controls (`knob 1 0.5`, `fs1 press`, `fs2 hold`, `enc +1`, `enc push`, `exp 0.3`,
`reset`, `help`). The stdout DIAG line is the same text the real Seed3 prints over USB. Use it to
learn the controls, the footswitch modes and the app before the first power-up; everything in
steps 2–6 below (except the LEDs, which appear as `[virtual] LED …` notes) can be rehearsed there.

Do these in order; each step depends on the previous one. "USB serial" means
the Seed3's own USB-C port opened at 115200 with any terminal (macOS:
`screen /dev/tty.usbmodem* 115200`, or the Arduino IDE serial monitor).
Pin numbers refer to `hardware/PINMAP.md` v1.

## 0. Before anything is wired

Verified on Ben's Seed3 on 2026-12-31 (first hardware run): bootloader v6.4 from the web
programmer, `btpedal.bin` with `dfu-util`, DIAG lines at 115200. Everything here is done with
the bare Seed3 on a USB-C cable — no 9 V, nothing wired.

**Two facts about a fresh Seed3 that look like faults and are not:**
- Out of the box the user LED blinks sharply (factory test program). **A copy of that demo
  also sits in QSPI**: after you install bootloader v6.4 (0.3) the LED breathes for ~2.5 s
  and then… the sharp blink is back — the new bootloader found a valid app at QSPI
  `0x90040000` and jumped to it. It is gone as soon as `btpedal.bin` is written over it (0.4).
  (Seen on Ben's board; presumably the factory image is bootloader + QSPI demo, which is why
  flashing our internal-flash blink removed the blink entirely.)
- The web programmer (https://flash.daisy.audio — the old electro-smith.github.io/Programmer
  address is a dead redirect) refused `btpedal.bin` with "Attempting to flash an incompatible
  binary": it inspects the image's reset vector and only accepts internal-flash images
  (`0x0800….`) and, for the bootloader, QSPI-resident apps (`0x9004….`). Ours is a
  `BOOT_SRAM` image (vector `0x2400….`: code copied to SRAM, the fast option). It goes in with
  `dfu-util`, one command. A `BOOT_QSPI` build would be accepted, but libDaisy refuses QSPI
  erase/write while executing from QSPI, which would kill settings persistence and the custom
  effect store — so we don't ship one (STATUS.md has the detail).

| Step | Do | Expect | If not |
|---|---|---|---|
| 0.1 | Power the bare Seed3 from USB-C only (a data cable — charge-only cables are the #1 "nothing shows up"). | Red power LED on; user LED blinks sharply (factory demo). | Try another cable/port. Nothing else matters until this works. |
| 0.2 | Chrome → https://flash.daisy.audio. Hold **BOOT**, tap **RESET**, release BOOT (user LED goes dark: STM32 ROM DFU). *Connect* → pick "DFU in FS Mode". | The page shows the device connected. | macOS: no driver step. Windows: Zadig (linked from the page). `dfu-util -l` (after `brew install dfu-util`) must list `0483:df11`. |
| 0.3 | **Bootloader, once per board:** *Bootloader* tab → **v6.4** → flash. Tap RESET. | User LED *breathes* (slow sine) for ~2.5 s, then the factory demo's sharp blink takes over (see above). | No breathe at all: redo 0.2 and check the page said Done. |
| 0.4 | **Pedal firmware:** tap RESET and, while the LED breathes, hold **BOOT** (a few quick flickers = the bootloader now waits indefinitely, no 2 s race). Then `cd firmware/prebuilt && dfu-util -a 0 -s 0x90040000:leave -D btpedal.bin -d ,0483:df11` (from a source tree: `cd firmware/seed3 && make program-dfu`). | "File downloaded successfully"; the Seed restarts by itself. The user LED now blinks 1 Hz (firmware heartbeat). Serial monitor at 115200 (Chrome: https://googlechromelabs.github.io/serial-terminal/, or Arduino IDE / `screen /dev/cu.usbmodem* 115200`): `Daisy is online`, `btpedal 0.1.0 \| board: Seed3 \| running from: SRAM (BOOT_SRAM via bootloader)`, `sai config 48 kHz / 48`, `audio start`, `audio running`, then one DIAG line per second: `in_peak -86.8dBFS clip 0 \| adc 671 609 593 640 tip 671 ring 593 \| cpu avg 4% max 5% \| fx 1/0 byp 0 mode BYPASS_TAP link 0` (the numbers are Ben's bare board: floating ADC pins read mid-scale-ish garbage, the first line's `in_peak` is the power-up transient). | `dfu-util: No DFU capable USB device`: the bootloader was not held — RESET, hold BOOT during the breathe, retry. LED steady (not blinking) after the flash = alive but stuck in init; the last serial line names the step — run the ladder below and report. |
| 0.5 | **Later updates**, same as 0.4, or from the pedal's Settings page → *Update firmware (USB)* (the bootloader then waits indefinitely, no buttons). | Same. | — |
| 0.6 | **What normal power-up looks like** (every time, not a fault): for the first ~2.5 s the Seed's user LED breathes while the bootloader waits for DFU; the codec is not started, so the output jack sits at its bias point (silence, no pop), the OLED is dark and both footswitch LEDs are off. Then the app starts: the user LED switches to a 1 Hz heartbeat, OLED shows Home, the red LED lights (not bypassed), audio passes. | ~2.5 s of silence, then Home. | Breathing for more than ~4 s with nothing on the OLED: the app image is missing or failed to start — redo 0.4. User LED *steady*: stuck in init, see the ladder. |

### 0.x The bring-up ladder (only if 0.4 fails, or to bisect a dead board)

Four tiny internal-flash images that add one thing each. They are all `BOOT_NONE`: flash them
from the web programmer's **File Upload** tab with the Seed in ROM DFU (0.2) — the page
accepts internal-flash images — or `dfu-util -a 0 -s 0x08000000:leave -D <file> -d ,0483:df11`.
**Each one overwrites the bootloader; when you are done, redo 0.3 and 0.4.**
Files are in `firmware/prebuilt/` (copies of `firmware/seed3/build/`, `make LADDER=n`).

| Rung | Image | What it adds | Pass | Fail means |
|---|---|---|---|---|
| 0 | `ladder0-rawled.bin` (1.7 KB) | Nothing: bare registers toggle PC7, no libDaisy call at all. | User LED blinks ~1 Hz. | The image does not run or the LED is not PC7: flashing/boot problem (wrong tab/address, board not reset after flashing), not our code. Check the page said Done, tap RESET, try `dfu-util` with the exact address. |
| 1 | `ladder1-led.bin` | `hw.Init()` (clocks, QSPI, SDRAM, SAI peripheral, codec reset line) — libDaisy's own Blink. | Blinks 1 Hz. | `hw.Init()` hangs or faults on this board: libDaisy/Seed3 init issue. Report; nothing above this rung will run. |
| 2 | `ladder2-usblog.bin` | USB serial log. LED steady after Init, one line per step 500 ms apart: `init ok`, `board: … \| running from: …`, `sai config`, `sai config done`, `audio start`, `audio running`, then blinks and prints `alive N s \| stage … \| audio callbacks M` every second. | Blinking; callbacks climb by 1000/s. | LED steady + last line `sai config` → `SetAudioSampleRate` hung (SAI re-init); last line `audio start` → `StartAudio` hung; blinking but callbacks stuck at 0 → SAI/DMA not running (codec clock). Send the last three lines. |
| 3 | `ladder3-audio.bin` = `btpedal-blink.bin` | The pedal firmware's exact audio bring-up (48 kHz / 48, pass-through) with the LED lit before `StartAudio` and a log. | Blinks; audio in → out unchanged; `alive` lines with climbing callback count. | As rung 2. |

`ladder3` is the image that used to be the step-0 prove-out. Its first version (72,984 B,
LED only *after* `StartAudio`) never lit the LED on Ben's Seed3 while the main firmware's
identical init sequence runs fine from the bootloader; the difference is cold boot from
internal flash vs. starting after the bootloader's own init. The rungs exist to pin that
down — the pedal itself does not need it any more (its prove-out is 0.4).

## 1. Audio path (needs: input/output buffers wired, 9 V supply)

| Step | Do | Expect | If not |
|---|---|---|---|
| 1.1 | Power from 9 V (USB can stay plugged for the log). Nothing in the jacks. | Serial log shows `fx 1/0` (Delay in A). No loud hum from an amp on the output. | Hum: check AGND–DGND tie (pin 20 to 40) and the input-buffer ground. |
| 1.2 | Guitar in, amp out, play. | Dry signal plus a 350 ms echo (factory Delay at 35 % feedback, 40 % mix). | Silence: codec not running — the log would show `cpu 0%`; check VIN and that the firmware is the bootloader build (step 0.5). Distortion at normal levels: input buffer gain too high. |
| 1.2a | **Codec level measurement** (the electrical agent needs this number). Feed a 1 kHz sine from a phone/audio interface into the input and measure its level with a multimeter on AC (most meters are fine at 1 kHz): note `V_rms`, so `V_pk = 1.414 × V_rms`. Keep it well below clipping (aim for −12 … −6 dBFS). Read `in_peak` from the DIAG line while the tone plays. | e.g. tone 0.30 V rms (0.424 V pk) → log shows `in_peak -8.1dBFS`. Full-scale input voltage = `V_pk / 10^(dBFS/20)` = 0.424 / 10^(−8.1/20) = **1.08 V pk**. Expected ≈ 1.0 V pk from the ×1.16 input buffer (electrical says a 1 V pk humbucker lands at −3.8 dBFS). | Write the measured value into `hardware/ANALOG.md`'s "measured full-scale input" slot. If it is off by more than ±20 %, the input buffer gain is not what the schematic says — report before trusting any level numbers. |
| 1.2b | Strum hard with the hottest pickup. | `clip 0` in the log and no `CLIP` tag on the OLED; the tag appears only on deliberate overload (|input| ≥ 0.98 FS, held 500 ms). | `CLIP` on normal playing: input buffer gain too high (or the measured full scale in 1.2a is far below 1 V pk). |
| 1.3 | Note the polarity: the firmware negates samples because the output stage inverts (`kInvertOutput`). | Scope: output in phase with input in bypass. | If your output stage does *not* invert, set `kInvertOutput = false` in `src/hw_config.h`. Not audible on its own; matters when blending with a dry path. |
| 1.4 | Read `cpu avg` with Delay (A) and Reverb (B) loaded later (step 4). | Well under 50 %. | Above 70 %: report it; the per-primitive cost table needs calibrating. |

## 2. Footswitches and LEDs

| Step | Do | Expect | If not |
|---|---|---|---|
| 2.1 | Press left footswitch. | Red LED toggles; sound goes dry/wet. Serial log `byp` flips. | No toggle: check pin 1 to GND through the switch; the pull-up is internal, no resistor needed. Toggles twice per press: bad switch bounce beyond 1 ms debounce — add 100 nF across the switch. |
| 2.2 | Tap right footswitch 4 times at a steady beat. | Blue LED blinks at your tempo; the Delay time follows it. | LED never blinks: check pin 2. Blinks but delay unchanged: Delay's `Time` knob was moved after the tap (knobs win, by design). |
| 2.3 | Hold right footswitch 1 s. | Slot B toggles (OLED B badge). | — |
| 2.4 | Hold left footswitch 1 s. | OLED shows the TUNER placeholder; press left again to exit. | — |

## 3. Knobs and expression

| Step | Do | Expect | If not |
|---|---|---|---|
| 3.1 | Turn knob 1 fully both ways. | OLED cell "1 A Time" goes 20ms → 2000ms (or 2.0k); bar follows. | Stuck at one end: wiper/ends swapped or pot open. Reversed: swap the two end wires. |
| 3.2 | Leave all knobs alone, watch the OLED values and the DIAG `adc` numbers for 30 s. | No flicker on the OLED; the raw `adc` values wander by at most ±1–2 counts (of 1000). | Flicker on one knob: missing 100 nF wiper cap or a long unshielded lead. The firmware only publishes a change after ≥ 3 counts = 0.3 % = **10 mV** (raw ADC: 16-bit, 32× hardware oversampling, 64.5-cycle sample time, read at 1 kHz through a ~6 ms one-pole smoother), so visible flicker means > 10 mV of noise *after* smoothing. |
| 3.3 | Knobs 2, 3, 4. | Feedback, Mix, Tone respond. | Knob 4 missing: PINMAP v1 moved it to A3 (pin 25). |
| 3.4 | Nothing in the TRS jack: `EXP?` over nRF Connect. | `EXP 0 0 -` (nothing plugged), `KNOBS?` ends in `0`, DIAG shows `tip` ≈ `ring` ≈ 1000, the OLED Home has four cells and no "E" row. | `EXP 1 …` with an empty jack: ring is being pulled below 98.5 % of the rail (leak to sleeve) or tip reads > 3 % below ring (tip pull-up missing: 1 MΩ to 3V3A). |
| 3.4a | Plug an expression pedal in (10–50 kΩ pot, wiper on tip), sweep it. | `EV EXP 1` arrives; DIAG `tip` sweeps 0 → ≈ `ring` (ring steady near 900–990); `EV KNOB 5 <v>` events and `KNOBS?`'s 5th value follow 0 → 1000; the OLED Home tightens its cells and shows an "E" row at the bottom (label `-` until something is mapped). Then `MAP 5 0 2` (A Mix): the bar in the "E" row and the parameter follow the pedal. Pull it out: `EV EXP 0` after ~1 s, the parameter stays where it was, the "E" row disappears. | Stuck at 1000 with the pedal plugged: ring not reaching the pin (check the 1 kΩ from 3V3A to ring). `ring` near 0 with nothing plugged: ring shorted to sleeve. A 100 kΩ pedal parked at toe-down reads as unplugged after 1 s (ring only 1 % below the rail): move it off the stop — documented limitation. |
| 3.5 | Plug a mono (TS) cable with a momentary switch tip↔sleeve, press it. | Acts as tap tempo. | — |

## 4. OLED (SPI1: CS D7, SCK D8, DC D9, MOSI D10, RES D11)

| Step | Do | Expect | If not |
|---|---|---|---|
| 4.1 | Power up. | Home screen: `A Delay`, `B -`, four knob cells. | Blank: VCC must be 3V3D (pin 38) per PINMAP v1; check RES on D11 (not D12 as in v0) and DC on D9 (not D11). Garbage/offset: the module is wired for I2C — it needs the SPI solder-jumper configuration. |
| 4.2 | Push the encoder, turn it, push again. | Effect list for slot A; selection loads the effect; Home shows the new name. | Turning does nothing: swap A/B encoder wires if the direction is wrong; if neither turn registers, check the encoder common is on GND. |
| 4.3 | Long-push the encoder (0.6 s) repeatedly. | Pages cycle: list A → list B → Settings → Home. (Knob mapping is done from the phone app; the Home cells show the current map read-only.) | — |

## 5. ESP32-C3 link (do `esp32c3/TEST-WITH-NRF-CONNECT.md` first)

| Step | Do | Expect | If not |
|---|---|---|---|
| 5.1 | Wire Seed3 D13 → 1 kΩ → ESP32 GPIO4, D14 ← 1 kΩ ← GPIO5, common GND. Power both. | Connect with nRF Connect; the OLED shows the Bluetooth icon; serial log `link 1`. | No icon: TX/RX crossed — swap. The ESP32's own LED (GPIO8) on = connected, so you can tell which side is silent. |
| 5.2 | Send `PING` from nRF Connect. | `PONG`. | `PONG` works but nothing else: fine, that is the whole link. Nothing at all: baud or wiring. |
| 5.3 | Send `FX 1 3` then `STATE?`. | `OK FX 1 3`, `EV FX 1 3`, four `EV MAP` lines; `ST 1 1 3 1 0 BYPASS_TAP ...`; OLED B badge shows Reverb; knob 4 now says `B Size`. | — |
| 5.4 | Power-cycle the pedal. | Same effects/mode come back (settings are saved 2 s after the last change). | They do not: QSPI write failed; serial log would show nothing — report. |

## 6. Custom effect upload (needs the link)

Use the `protocol/vectors.json` → `upload_example.lines` sequence (30 lines) in
nRF Connect or the app's debug console. Expect `OK UPLOAD 100`, `OK DATA 36` …
`OK DATA 1034`, `OK COMMIT 100 58`; then `FX 1 100` loads *WobbleVerb* into B
and the OLED shows its three knobs.
