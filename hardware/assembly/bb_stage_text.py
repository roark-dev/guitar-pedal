#!/usr/bin/env python3
"""Per-stage prose for the breadboard build: title, images, intro and the checkpoint table.

Shared by build_assembly_md.py (ASSEMBLY.md Part 1) and build_breadboard_steps.py (the
step-by-step viewer), so both show the same expected readings.
BB_STAGE[stage] = (title, [image files], intro markdown, checkpoint table markdown)
"""
from checks_breadboard import table_md

BB_STAGE = {
    "A": ("Power rails from the 9 V supply (Board A)", ["bb_stageA_A.png"],
          "Power **off** (adapter unplugged) while placing parts. Rail colours: top red = +9V, top blue = GND, bottom red = +3V3A, bottom blue = GND on boards A and B; on board C both red rails are +3V3A.",
          table_md("A")),
    "B": ("Bias voltages — op-amps powered (Board B)", ["bb_stageB_B.png"],
          "Both op-amps — U1 is the **TLC2272** (or a TL072 until it arrives, same pinout), U2 a TL072 — go in with the **notch pointing LEFT** (toward column 1). Then row f (below the channel) holds pins 1-2-3-4 left→right and row e holds pins 8-7-6-5. Look from the side: every pin must be in a hole, none folded under.",
          table_md("B")),
    "C": ("Input buffer and clamps (Board B)", ["bb_stageC_B.png"],
          "This stage also wires the input jack: tip lug → white wire → B col 18 bottom half; sleeve lug → black → board B bottom GND rail. R31 (1 MΩ from the tip column to GND) is the plug-in-pop fix from the design review: it holds the unplugged tip at 0 V. Measure your phone's tone output first and call it V_in.",
          table_md("C")),
    "D": ("Seed3 in — USB first, then 9 V (Boards A + B)", ["bb_stageD_A.png", "bb_stageD_B.png"],
          "Adapter **unplugged**. Seat the Seed3 with its USB-C pointing **left**: pin 1 (the corner pin nearest the USB connector) goes to column 34 row h; pins 1–20 run along row h to column 53; pins 40–21 run along row d from column 34 to 53. Press it in evenly. Flash it per `firmware/HARDWARE-BRINGUP.md` step 0 (bootloader once, then the firmware) over USB **before** adding the 9 V.",
          table_md("D")),
    "E": ("Output buffer(s) (Board B)", ["bb_stageE_B.png"],
          "Output jack L: tip lug → white → B col 40 bottom; sleeve → black → bottom GND rail. The R channel (C32, R27–R30, C34, jack J3) is optional; its steps are marked and can be skipped for a mono pedal.",
          table_md("E")),
    "F": ("Pots, footswitches, encoder, LEDs, expression (Boards A + C)", ["bb_stageF_C.png", "bb_stageF_A.png"],
          "All of this works on USB power alone. Pot lugs, looking at the back of the pot with the shaft toward you: 1 (left) → black → GND rail, 2 (middle, wiper) → green → the knob column, 3 (right) → orange → +3V3A rail. LED long leg = anode → the resistor; short leg → GND. Knob readings show on the OLED after stage G (or on the firmware's serial log).",
          table_md("F")),
    "G": ("OLED (Board A)", ["bb_stageG_A.png"],
          "Wire the module **by the names printed on it** (GND, VCC, SCK or D0, SDA or D1, RES, DC, CS); the physical order differs between modules. Works on USB power alone.",
          table_md("G")),
    "H": ("ESP32-C3 and the UART cross-wiring (Boards A + C)", ["bb_stageH_C.png", "bb_stageH_A.png"],
          "The ESP32-C3 Super Mini straddles board C columns 2–9 with its USB-C pointing **left** (it overhangs the board edge — fine). Pin names on the diagram assume the common Super Mini layout: check them against the silkscreen on yours before powering. **Do the resistance checks before powering.**",
          table_md("H")),
}


# ---- Part 0 (steps 1-6 of ASSEMBLY.md), also the viewer's intro screen
PART0 = [
    "**Tools.** Multimeter (DC V, AC V, resistance/continuity, diode mode; DC amps is a bonus), small flush cutters, needle-nose pliers, wire strippers for 22 AWG, a temperature-controlled soldering iron (330 °C, fine tip) with 0.5–0.8 mm leaded or SAC solder, flux pen, desoldering braid, heat-shrink (2 and 3 mm), a USB-C cable that carries data, your phone with a 1 kHz tone, a 3.5 mm-to-1/4\" adapter, the 9 V centre-negative adapter (≥ 1 A). All at Noisebridge.",
    "**Parts.** Tick the rows of `hardware/BOM.csv` against what you have; buy the short list in `hardware/SHOPPING-DELTA.md` (2 × 100 Ω, 680 Ω, 220 Ω, the fourth B10K pot, one more 100 µF, one more female header strip). Until the 100 Ω/680 Ω/220 Ω arrive, 1 kΩ works in their places (quieter LEDs, −0.8 dB output into a 10 kΩ amp); until the TLC2272 arrives, a TL072 works in U1's socket.",
    "**Resistor colours.** 1 % resistors have five bands; the first three are digits, the fourth the multiplier, the fifth (brown) the tolerance. Every step names the bands, but **measure each resistor with the meter before using it** — it is faster than reading bands.",
    "**Reading the breadboard diagrams.** Columns are numbered 1–63 left→right, rows a–e above the centre channel and f–j below. \"col 13b\" = column 13, row b. The five holes a–e of one column are connected underneath; so are f–j; a–e and f–j are not. Rails run along the top and bottom (red = positive, blue = GND). Full-colour parts = place in this step; faded parts = already there. Dashed lines = wires that go to a panel part. Boards sit side by side **B · A · C** (left to right).",
    "**Polarity reminders.** Electrolytic capacitors: long leg = +, the stripe marks −. Diodes: the band is the cathode (pin 1 in all tables here). LEDs: long leg = anode (+). TLC2272 / TL072: notch/dot marks pin 1's end. Daisy Seed3: pin 1 is the corner pin next to the USB-C connector. Never insert or remove the Seed3, the ESP32 or an op-amp with power applied.",
    "**The 9 V adapter** is centre-negative: the plug's centre pin is 0 V and the outer sleeve is +9 V. Our DC jack is wired accordingly (Part 3, J4). Any other pedal supply with the same marking works; a centre-positive supply will simply do nothing (D1 blocks it).",
]


# ---- link to the step-by-step viewer (top of ASSEMBLY.md Part 1)
VIEWER_NOTE = ("**Prefer one part at a time?** Open `hardware/assembly/breadboard-steps.html` on your phone or laptop: "
               "the same steps, same numbers, one placement per screen with the board auto-zoomed, a check screen after every stage, "
               "and tick-boxes that remember where you were. It is generated from the same layout file as the pictures below "
               "(`python3 hardware/assembly/build_breadboard_steps.py`).")

# ---- play test after Checkpoint H (ASSEMBLY.md section + the viewer's last screen)
PLAY_TEST_INTRO = (
    "The three breadboards are the whole pedal: everything the boxed version does can be played and checked now, before any soldering. "
    "**Power-up order:** 9 V first (the first time on a bench supply at 9.0 V with the current limit at ~300 mA, then the wall adapter), "
    "wait for the OLED home screen, then switch the amp on with its volume low and bring it up. Guitar into J1, J2 into the amp, both jacks on "
    "**leads of 15 cm or less** to the breadboard. **Expect more hum and hiss than the finished pedal**: the breadboard has no metal box around it, "
    "the jumpers and the jack wires are unshielded antennas, and the ground is a chain of rail jumpers instead of a solid plane — the perfboard in the "
    "enclosure fixes all three. A steady low hum that drops when you touch the guitar strings is normal here; a loud buzz that changes when you move "
    "the jack leads means a sleeve wire is off. **Laptop plugged in while you play = extra hum**: its USB ground meets the pedal's audio ground "
    "(and the amp's mains earth) — a ground loop, not a fault. Flash, then unplug the USB before judging the sound.")

# (what to do, what you should hear/see, if not -> where to look)
PLAY_TEST_ROWS = [
    ("Red LED off (bypass) — play", "Dry guitar, unchanged, no echo.", "Stage D (pass-through) and stages C / E (buffers); bring-up 1.1"),
    ("Red LED on, slot A = Delay (factory default) — play a note", "The note plus an echo about 350 ms later, fading over a few repeats.", "Stage D / E; bring-up 1.2 (`cpu 0%` in the log = codec not running)"),
    ("Encoder: push, turn to **Tremolo**, push — strum a chord", "The volume pulses about five times a second.", "List does not move: stage F (encoder); nothing on screen: stage G (OLED)"),
    ("Same for **Reverb** — stop a chord dead", "A room-sized tail hangs on for a second or two.", "Stage D / E"),
    ("Same for **Overdrive** — dig in", "Louder and crunchy, sustains; cleans up when you roll the guitar volume back.", "Stage C (input level, R6); if it is harsh even when clean: STATUS.md note on omitting R6"),
    ("Same for **Chorus** — hold a chord", "A gentle shimmer / slight detune, like two guitars.", "Stage D / E"),
    ("Back to **Delay**; sweep knobs 1–4 one at a time", "Knob 1 Time, 2 Feedback, 3 Mix, 4 Tone each change the sound and the OLED bar follows the knob, with no flicker when you let go.", "Stage F (pots, 100 nF caps); bring-up 3.1–3.3; reversed knob: swap its two end wires"),
    ("Left footswitch", "Bypass toggles; the red LED is lit when the effect is in.", "Stage F (SW1, D6, R18); bring-up 2.1"),
    ("Right footswitch: tap four times at a steady beat (Delay or Tremolo loaded)", "The blue LED blinks at your tempo and the echo spacing / tremolo speed follows it.", "Stage F (SW2, D7, R19); bring-up 2.2"),
    ("Hold the right footswitch for 1 s", "Slot B toggles on/off (OLED B badge); nothing audible yet while B is empty.", "bring-up 2.3"),
    ("Phone: connect in the app over BLE, open **Console**, send `PING`", "`PONG`, the OLED shows the Bluetooth icon, the ESP32's own LED is on.", "Stage H (ESP32 power, UART 1 kΩ cross-wiring); bring-up 5.1–5.2"),
    ("App: load **Reverb** into slot B; in Settings set the footswitch mode to **AB**", "Delay into Reverb. Left switch now toggles A, right toggles B, each LED follows its slot.", "`EV FX`/`EV SWMODE` missing in the Console: stage H link; protocol/PROTOCOL.md modes; bring-up 5.3"),
    ("Expression pedal into the TRS jack (skip if you have none); or a TS lead with a momentary switch tip–sleeve", "App/Console `KNOBS?` 5th value sweeps 0 → 1000; the TS switch acts as tap tempo.", "Stage F (J5, R22–R25, C16/C17); bring-up 3.4–3.5"),
    ("App Library: upload **WobbleVerb** to slot B (or the Console sequence in bring-up §6)", "`OK COMMIT …`, B shows *WobbleVerb*, and you hear a slow-wobbling reverb.", "bring-up §6; `ERR` lines = link or firmware, not wiring"),
    ("Unplug the 9 V for 5 s, plug it back in", "The same effects, footswitch mode and knob maps come back by themselves.", "bring-up 5.4 (settings save 2 s after a change); if not, report it to the firmware agent — it is not a wiring fault"),
]
