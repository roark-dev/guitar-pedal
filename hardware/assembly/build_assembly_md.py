#!/usr/bin/env python3
"""Assemble hardware/ASSEMBLY.md from the generated step lists and tables.

Run after render_breadboard.py, render_perfboard.py, render_panel.py:
    python3 hardware/assembly/build_assembly_md.py
"""
import os, re
HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.join(HERE, "generated")
OUT = os.path.join(HERE, "..", "ASSEMBLY.md")


# ---- harness lookup (single source: generated/harness.md from render_panel.py) ----
HARNESS = {}
for line in open(os.path.join(GEN, "harness.md")):
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) != 6 or cells[0] in ("Panel part", "---"):
        continue
    part, lug, colour, length, hole, net = cells
    ref = part.split()[0]
    HARNESS[(ref, lug)] = dict(colour=colour, length=length, hole=hole, net=net)


def H(ref, lug):
    return HARNESS[(ref, lug)]


def pad(ref, lug):
    return f"**{H(ref, lug)['hole']}**"


def wire(ref, lug):
    h = H(ref, lug)
    return f"{h['colour']} {h['length']}"

step_no = [0]


def step(text):
    step_no[0] += 1
    return f"**Step {step_no[0]}.** {text}"


def steps_from(fname):
    """Turn a generated numbered list into Step N lines."""
    out = []
    for line in open(os.path.join(GEN, fname)):
        line = line.strip()
        if not line:
            continue
        line = re.sub(r"^\d+\.\s*", "", line)
        out.append(step(line))
    return "\n\n".join(out)


def table(fname):
    return open(os.path.join(GEN, fname)).read().strip()


BB_STAGE = {
    "A": ("Power rails from the 9 V supply (Board A)", ["bb_stageA_A.png"],
          "Power **off** (adapter unplugged) while placing parts. Rail colours: top red = +9V, top blue = GND, bottom red = +3V3A, bottom blue = GND on boards A and B; on board C both red rails are +3V3A.",
          "| Where | Expect | If not |\n|---|---|---|\n| between the DC jack's red and black wire ends, adapter in | +9.0 V (8.5–9.8) | −9 V: swap the two wires on the jack |\n| +9V rail vs GND rail, power off, resistance | OL (> 1 MΩ) | beep: a jumper in the wrong rail, or two leads touching |\n| A col 2 | 9.0 V (8.5–9.8) | 0: adapter/jack |\n| top red rail (+9V), measured at col 5 AND at col 60 | 8.6 V (8.2–9.5) at both | one end dead: the rail is split in the middle — add jumpers across the gap on both rails |\n| A col 11 (+5V) | 5.00 V (4.90–5.10) | 0: 7805 legs in the wrong columns (IN must be col 9); 8.6 V: unplug at once, IN/OUT swapped |\n| A col 18 (ESP_5V) | 4.7 V (4.5–4.9) | 0: D3 band must point to col 18 |\n| A col 24 (SEED_VIN) | 8.5 V (≈ +9V rail − 0.1) | 0: jumper at col 21 |\n| board B top red rail, board C blue rails | 8.6 V / 0 V | missing link jumpers |\n| heatsink after 5 minutes | barely warm | hot: wrong 7805 pinout |"),
    "B": ("Bias voltages — TL072s powered (Board B)", ["bb_stageB_B.png"],
          "Both TL072s go in with the **notch pointing LEFT** (toward column 1). Then row f (below the channel) holds pins 1-2-3-4 left→right and row e holds pins 8-7-6-5. Look from the side: every pin must be in a hole, none folded under.",
          "| Where | Expect | If not |\n|---|---|---|\n| B col 10 row e (U1 pin 8) | 8.6 V | red-rail jumper |\n| B col 13 row f (U1 pin 4) | 0.00 V | blue-rail jumper |\n| B col 13 top (VDIV_IN) | 5.15 V (4.9–5.4) | 4.3: R26 missing; 8.6: R2 missing |\n| B col 11 top (VBIAS_IN) | = VDIV_IN ± 0.03 V | 1.5 or 7 V: jumper col 11↔12 missing or chip reversed |\n| B col 33 top (VBIAS_OUT) | 4.30 V (4.1–4.6) | 8.6: R15; 0: R14 |\n| B col 32 row f (U2 pin 3) | 4.30 V | jumper col 32 bottom ↔ col 33 top |\n| 9 V current | 6–15 mA | > 40 mA: a chip is in backwards (hot) — unplug |"),
    "C": ("Input buffer and clamps (Board B)", ["bb_stageC_B.png"],
          "This stage also wires the input jack: tip lug → white wire → B col 18 bottom half; sleeve lug → black → board B bottom GND rail. Measure your phone's tone output first and call it V_in.",
          "| Where | Expect | If not |\n|---|---|---|\n| B col 12 row f (U1 pin 3), DC | 5.15 V ± 0.05 | 0: jumper from col 20 bottom to col 11 top |\n| B col 10 row f (U1 pin 1), DC | = pin 3 ± 0.03 | volts off: feedback jumper col 11 ↔ col 7 |\n| B col 10 row f, AC with the tone in | 1.21 × V_in (±6 %) | = V_in: R6 open; 0: C20/R4 |\n| B col 5 bottom, AC | ≈ 0.96 × V_in now; 1.16 × V_in once the Seed3 is in (stage D) | much lower: D5 conducting because VMID is missing (R16/R17/C27) |\n| power off, diode mode: red probe col 5 bottom, black on the 3V3A rail | 0.55–0.70 V (D4); swapped: OL | 0.0: short; OL both ways: wrong column |\n| diode mode: red on GND rail, black col 5 bottom | 0.55–0.70 V (D5); swapped: OL | — |"),
    "D": ("Seed3 in — USB first, then 9 V (Boards A + B)", ["bb_stageD_A.png", "bb_stageD_B.png"],
          "Adapter **unplugged**. Seat the Seed3 with its USB-C pointing **left**: pin 1 (the corner pin nearest the USB connector) goes to column 34 row h; pins 1–20 run along row h to column 53; pins 40–21 run along row d from column 34 to 53. Press it in evenly. Flash it per `firmware/HARDWARE-BRINGUP.md` step 0 (bootloader once, then the firmware) over USB **before** adding the 9 V.",
          "| Where | Expect | If not |\n|---|---|---|\n| USB only: A col 36 top (3V3D) | 3.30 V (3.20–3.40) | 0: Seed not seated / USB cable charge-only |\n| USB only: A col 53 top and every bottom red rail (3V3A) | 3.30 V | 0 on the rails: jumper A col 53 → bottom red rail |\n| USB only: B col 5 bottom (SEED_IN node) and B col 4 top (VMID) | 1.65 V (1.55–1.75) | 0: 3V3A not reaching board B |\n| + 9 V plugged: A col 35 top (pin 39) | 8.5 V | jumper from A col 24 |\n| 9 V current | 0.10–0.25 A | > 0.4 A: stop |\n| pass-through, tone in, **bypass** (tap A col 34 bottom = Seed pin 1 to GND for a moment with a jumper — that is footswitch 1; a tap under ½ s toggles bypass, a 1 s hold opens the tuner page instead): AC at A col 51 bottom (Seed pin 18) | **≈ 0.91 × V_in** (Seed datasheet levels); 1.16× or 1.10× = other codec full-scale cases, both fine — write down which | 0: codec not running (serial log `cpu 0%`), see bring-up 1.2; wobbling: not in bypass |\n| DC at A col 51 bottom, no tone | ≈ 0 V (< 0.1) | 1.6 V: Seed3 output not AC-coupled — harmless, C23 handles it |"),
    "E": ("Output buffer(s) (Board B)", ["bb_stageE_B.png"],
          "Output jack L: tip lug → white → B col 40 bottom; sleeve → black → bottom GND rail. The R channel (C32, R27–R30, C34, jack J3) is optional; its steps are marked and can be skipped for a mono pedal.",
          "| Where | Expect | If not |\n|---|---|---|\n| B col 30 row f (U2 pin 1), DC | 4.30 V ± 0.1 | far off: jumper col 30 → col 35 (R10 feedback) |\n| B col 40 bottom (jack tip), DC | 0.00 V (< 0.05 after 10 s) | 4.3 V: C25 in the wrong columns |\n| jack tip, AC, tone in, bypass | 0.98 × the pin-18 reading (≈ 0.89 × V_in) | 0: C23/R9; half: R12 in the wrong column |\n| B col 55 top (jack R tip), AC | ≈ same as L | — |\n| amp on OUT L | dry guitar in bypass, echoes with Delay | hum: jack sleeve wire |"),
    "F": ("Pots, footswitches, encoder, LEDs, expression (Boards A + C)", ["bb_stageF_C.png", "bb_stageF_A.png"],
          "All of this works on USB power alone. Pot lugs, looking at the back of the pot with the shaft toward you: 1 (left) → black → GND rail, 2 (middle, wiper) → green → the knob column, 3 (right) → orange → +3V3A rail. LED long leg = anode → the resistor; short leg → GND. Knob readings show on the OLED after stage G (or on the firmware's serial log).",
          "| Where | Expect | If not |\n|---|---|---|\n| knob column (C col 25 top / 29 top / 25 bottom / 29 bottom), knob anticlockwise → clockwise | 0.00 → 3.30 V | reversed: swap the pot's two end wires |\n| A col 34 / 35 bottom (footswitch 1 / 2) | 3.3 V released, 0 V pressed | always 0: wrong lug pair |\n| A cols 38, 39 bottom (encoder A, B) | 3.3 V, flickers while turning | stuck: common lug not on GND |\n| A col 40 bottom (encoder push) | 3.3 V / 0 pressed | — |\n| across R18 (C col 12 ↔ 16 bottom) with LED 1 lit | 1.3 V (680 Ω → 1.9 mA; 1 kΩ → 1.3 mA) | LED dark: legs swapped |\n| across R19 with LED 2 lit | 0.45 V (220 Ω → 2.0 mA) | — |\n| C col 40 top (EXP tip), nothing plugged | 3.30 V | 0: R23 |\n| C col 32 bottom (EXP ring), nothing / TS plug / 10 k pedal | 3.30 / 0 / 3.00 V | 3.3 with a pedal: ring not wired |"),
    "G": ("OLED (Board A)", ["bb_stageG_A.png"],
          "Wire the module **by the names printed on it** (GND, VCC, SCK or D0, SDA or D1, RES, DC, CS); the physical order differs between modules. Works on USB power alone.",
          "| Where | Expect | If not |\n|---|---|---|\n| OLED VCC pin | 3.30 V (3.20–3.40), also with the screen all-white | sagging: move VCC to the +5V rail (A col 11) and report it |\n| screen | home screen within 1 s of reset (`HARDWARE-BRINGUP.md` 4.1) | blank: RES must be on pin 12 (A col 45 bottom), DC on pin 10 (A col 43 bottom); module strapped to I²C — check its solder jumpers |"),
    "H": ("ESP32-C3 and the UART cross-wiring (Boards A + C)", ["bb_stageH_C.png", "bb_stageH_A.png"],
          "The ESP32-C3 Super Mini straddles board C columns 2–9 with its USB-C pointing **left** (it overhangs the board edge — fine). Pin names on the diagram assume the common Super Mini layout: check them against the silkscreen on yours before powering. **Do the resistance checks before powering.**",
          "| Probe pair / point | Expect | If not |\n|---|---|---|\n| power off: Seed pin 14 (A col 47 bottom) ↔ ESP GPIO4 (C col 5 bottom) | ≈ 1.0 kΩ | OL: jumper missing |\n| power off: Seed pin 15 (A col 48 bottom) ↔ ESP GPIO5 (C col 2 top) | ≈ 1.0 kΩ | — |\n| power off: Seed pin 14 ↔ ESP GPIO5 | OL | 1 kΩ: TX→TX — swap at the ESP end |\n| power on: ESP 5V pin (C col 2 bottom) | 4.7 V (4.5–4.9) | — |\n| ESP 3V3 pin (C col 4 bottom) | 3.30 V | 0: module dead |\n| GPIO4 and GPIO5, both boards running, idle | ≈ 3.3 V each | 0 on one side: that firmware is not on UART1 pins 4/5 |\n| phone, nRF Connect | `BTPedal-xxxx`, `PING` → `PONG` (`HARDWARE-BRINGUP.md` 5.x) | — |"),
}

doc = []
A = doc.append
A("# ASSEMBLY — from an empty breadboard to a closed pedal\n")
A("A complete step-by-step guide for a first-time builder. Every placing/connecting step has a picture; "
  "every stage ends with multimeter readings and what to do if they are wrong. The engineering behind the "
  "numbers is in POWER.md, ANALOG.md, BREADBOARD.md and PERFBOARD.md; the circuit itself is `schematic/btpedal.pdf`. "
  "All diagrams are generated from the same netlist as the schematic and checked against it "
  "(`python3 hardware/assembly/layout_breadboard.py`, `layout_perfboard.py` → \"MATCHES SCHEMATIC\").\n")
A("Regenerate this file and its pictures: `cd hardware/assembly && python3 render_breadboard.py && python3 render_perfboard.py && python3 render_panel.py && python3 build_assembly_md.py`.\n")
A("## Contents\n\n- Part 0 — tools, parts, conventions\n- Part 1 — breadboard, stages A–H\n- Part 2 — perfboard\n- Part 3 — panel parts into lid and base, harness\n- Part 4 — closing up and first power-on\n")

A("## Part 0 — tools, parts, conventions\n")
A(step("**Tools.** Multimeter (DC V, AC V, resistance/continuity, diode mode; DC amps is a bonus), small flush cutters, needle-nose pliers, wire strippers for 22 AWG, a temperature-controlled soldering iron (330 °C, fine tip) with 0.5–0.8 mm leaded or SAC solder, flux pen, desoldering braid, heat-shrink (2 and 3 mm), a USB-C cable that carries data, your phone with a 1 kHz tone, a 3.5 mm-to-1/4\" adapter, the 9 V centre-negative adapter (≥ 1 A). All at Noisebridge."))
A(step("**Parts.** Tick the rows of `hardware/BOM.csv` against what you have; buy the short list in `hardware/SHOPPING-DELTA.md` (2 × 100 Ω, 680 Ω, 220 Ω, the fourth B10K pot, one more 100 µF, one more female header strip). Until the 100 Ω/680 Ω/220 Ω arrive, 1 kΩ works in their places (quieter LEDs, −0.8 dB output into a 10 kΩ amp)."))
A(step("**Resistor colours.** 1 % resistors have five bands; the first three are digits, the fourth the multiplier, the fifth (brown) the tolerance. Every step names the bands, but **measure each resistor with the meter before using it** — it is faster than reading bands."))
A(step("**Reading the breadboard diagrams.** Columns are numbered 1–63 left→right, rows a–e above the centre channel and f–j below. \"col 13b\" = column 13, row b. The five holes a–e of one column are connected underneath; so are f–j; a–e and f–j are not. Rails run along the top and bottom (red = positive, blue = GND). Full-colour parts = place in this step; faded parts = already there. Dashed lines = wires that go to a panel part. Boards sit side by side **B · A · C** (left to right)."))
A(step("**Polarity reminders.** Electrolytic capacitors: long leg = +, the stripe marks −. Diodes: the band is the cathode (pin 1 in all tables here). LEDs: long leg = anode (+). TL072: notch/dot marks pin 1's end. Daisy Seed3: pin 1 is the corner pin next to the USB-C connector. Never insert or remove the Seed3, the ESP32 or a TL072 with power applied."))
A(step("**The 9 V adapter** is centre-negative: the plug's centre pin is 0 V and the outer sleeve is +9 V. Our DC jack is wired accordingly (Part 3, J4). Any other pedal supply with the same marking works; a centre-positive supply will simply do nothing (D1 blocks it)."))

A("\n## Part 1 — breadboard\n")
A("Follow the stages in order; each assumes the previous passed. Every parts list below is machine-generated from the layout file and matches the picture exactly.\n")
for st in "ABCDEFGH":
    title, imgs, intro, checks = BB_STAGE[st]
    A(f"\n### Stage {st} — {title}\n")
    A(intro + "\n")
    for im in imgs:
        A(f"![stage {st}](assembly/img/{im})\n")
    A(steps_from(f"bb_stage_{st}.md"))
    A("\n" + step(f"**Checkpoint {st}.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage {st}):\n\n" + checks))
A("\n### Finished breadboards\n\n![A](assembly/img/bb_final_A.png)\n![B](assembly/img/bb_final_B.png)\n![C](assembly/img/bb_final_C.png)\n")

A("\n## Part 2 — perfboard\n")
A("Only start this after the breadboard passes stage H: the perfboard is the breadboard made permanent, part for part. "
  "Board orientation: row A = rear wall (DC jack side), row X = front (footswitches), column 1 = left wall (output jacks, Seed3 USB-C), column 30 = right wall (input jack). "
  "Coordinates are \"column + row\", e.g. 24C = column 24, row C. PERFBOARD.md has the zone reasoning and the full wire list.\n")
A("![zones](assembly/img/pb_zones.png)\n![top](assembly/img/pb_top.png)\n![bottom](assembly/img/pb_bottom.png)\n")
A(step("**Prepare the board.** Decide which face is the top (component side) and mark row A / column 1 with a permanent marker on both faces (on the bottom face column 1 is on the *right*). Drill the four Ø3.2 mm standoff holes 4 mm in from each corner (the enclosure's printed Ø8 posts match that), unless your board already has mounting holes — then tell the enclosure agent their positions. The Ø8 post tops reach to 8 mm from each edge: the pads at 30A and 30X (ends of the GND bus) are 4.5 mm from the post centres, so keep their solder joints low, or trim the bus to end at column 29 if a joint touches a post. Clean the copper with isopropyl alcohol."))
A(step("**Sockets.** Cut the female header strip into two 1×20 pieces (score with a knife at the 21st position and snap; you lose one position per cut), two 1×8 pieces and, if the OLED needs it, one 1×7. Place the two 1×20 strips in holes 6R…25R and 6X…25X. Plug the Seed3 into them *before* soldering so they stay parallel, solder one end pin of each strip, check they sit flat, solder the rest, then unplug the Seed3. Same for the ESP32's two 1×8 strips in column 2 rows B…I and column 8 rows B…I (ESP plugged in while soldering), and for the two DIP-8 sockets: U1 pins in 26I 27I 28I 29I / 26L 27L 28L 29L, U2 in 10I…13I / 10L…13L, notch (the little cut-out at one short end) toward column 1 — the lower-numbered column end."))
A(step("**Buses.** On the bottom face, lay bare 0.6 mm wire along these runs and solder it to every pad it crosses: GND row A cols 9–30; GND row G cols 9–30; GND column 19 rows H–Q; GND column 30 rows H–P; GND column 5 rows S–X; GND row X cols 26–30; +9V row F cols 9–30; +3V3A row Q cols 25–26; +3V3A row E cols 9–16. Tack one end, pull the wire straight with pliers, solder along. Then with the meter: every GND run OL to the +9V run and to the 3V3A runs (they are joined only later by the link wires)."))
A(step("**Flat resistors.** Insert each at its two holes (table below), bend the leads outward 30° on the bottom, solder, trim. Measure the value before inserting."))
A(step("**Diodes** D1 and D3 (1N5817, black body, white band) and D2, D4, D5 (1N4148, glass, black band): the band goes at the pin-1 hole of the table."))
A(step("**Standing resistors** (R3, R5, R10, R11, R12, R13, R23, R24, R28, R29, R30): body vertical in the first hole, the other lead bent over the top and down into the neighbouring hole. **Exception — R23 (15E–15D) sits under the DC jack body**, which leaves only 9 mm of headroom there (columns 13–18, rows A–G): fit R23 as a hairpin lying flat (body horizontal 2 mm above the board, lead folded back down into the neighbouring hole) and keep everything else in that patch under 9 mm tall (the ceramics and diodes there are)."))
A(step("**Ceramic and film capacitors** (no polarity): C2, C3, C5, C7, C9, C11, C13, C14, C16, C17, C20, C27, C28–C31."))
A(step("**Electrolytics**: + leg (long) in the pin-1 hole, striped − leg in the pin-2 hole. C22, C23, C25, C32, C34 have their + toward the op-amp side; C1, C4, C6, C8, C10, C12, C15, C26 have − on a GND pad. Double-check each against the table — a reversed 10 µF across 5 V will not explode, but a reversed C1 on 9 V may."))
A(step("**Ferrite beads** FB1 (4O–4S) and FB2 (30E–30B): no polarity."))
A(step("**7805**: with the printed face toward you (toward the front, row X) and the metal tab at the back (toward row A), the legs are IN–GND–OUT left to right — they go into **24C (IN), 25C (GND), 26C (OUT)**. Body upright, heatsink clipped on, fins vertical. Solder, then **before plugging any IC in**, apply 9 V to the DC pads (sleeve wire 18E, centre wire 18A): expect 8.6 V on row F, 5.00 V at 28C, 4.7 V at 25B, 0 V on every GND bus."))
A("\nPlacement table (also in PERFBOARD.md):\n\n" + table("pb_parts.md") + "\n")
A(step("**Solder bridges and insulated wires** on the bottom face, in the order of the list below (GND first, then +9V, then 3V3A, then signal nets). A bridge = a blob of solder joining two neighbouring pads. A wire = 22 AWG solid, stripped 3 mm each end, soldered onto the pad (or onto the joint where a lead already is). Keep wires flat and short; route around the bus runs, never along them. Tick each row as you go."))
A("\n" + table("pb_wires.md") + "\n")
A(step("**Checkpoint P1 (continuity, power off, nothing plugged into the sockets).** Resistance between: +9V bus (row F) and GND bus (row A) = OL until the TL072s are in (then ≈ 20 kΩ+, falling as caps charge — no beep); 3V3A bus (25Q) to GND = OL; Seed socket pin 16 (21X) to 22P = 0 Ω, and 22P to 26P = 1.0 kΩ (R7); Seed socket pin 18 (23X) to 14P = 0 Ω; U2 socket pin 2 (11L) to 14N ≈ 10 kΩ (R9); Seed socket pin 14 (19X) to ESP socket GPIO4 (8F) ≈ 1.0 kΩ; Seed pin 15 (20X) to ESP GPIO5 (2I) ≈ 1.0 kΩ; Seed pin 14 to GPIO5 = OL; every pot pad on row E (10E 11E 12E 16E) = 0 Ω to 25Q; every GND pad on row A = 0 Ω to 5X."))
A(step("**Checkpoint P2 (voltages).** Plug in the two TL072s (notch toward column 1), then apply 9 V: VBIAS_IN at 27I (U1 pin 7, probe the socket pin from below) = 5.15 V (4.9–5.4); VBIAS_OUT at 18J = 4.30 V (4.1–4.6); U1 pin 1 (26L) = 5.15 V; U2 pin 1 (10L) = 4.3 V; current 10–20 mA. Then unplug, insert the Seed3 (USB-C toward column 1) and the ESP32 (antenna toward row A), repeat the stage-D and stage-H checks of Part 1 on the corresponding pads (3V3D at 1P, 3V3A at 25Q, SEED_IN node at 22P = 1.65 V, ESP 5V pin 8I = 4.7 V)."))

A("\n## Part 3 — panel parts into lid and base, and the harness\n")
A("Solder the wires to each panel part **before** mounting it (easier on the bench, heat-shrink on every lug), cut to the lengths in the table, and label each wire's free end with a flag of masking tape (\"RV1 lug 2\"). Mount the parts, route the bundles, then solder the wire ends to the board pads listed. Hole sizes and thread data (from the enclosure agent's DIMENSIONS.md — lid 4 mm with pockets, base walls 4 mm — and the parts' datasheets). Thread lengths marked TYP are typical for the part class: measure yours (enclosure MUST-MEASURE 3, 6, 8, 9, 10, 11) before trusting a tight row:\n")
A("| Part | Hole | Thread / bushing | Panel it can clamp | Our panel | Mounting order (outside → inside) |\n|---|---|---|---|---|---|\n"
  "| Alpha 16 mm pot ×4 | 7 mm (+ Ø2.5 tab hole 8 mm from centre, or snap the tab off) | M7 × 0.75, 7 mm long | ≤ 4 mm | 2.5 mm (lid pocket) ✓ | nut, (washer), lid, lock washer, pot |\n"
  "| EC11 encoder | 7 mm | M7 × 0.75, **5 mm** on most EC11s (7 mm on some) | ≤ 2.5 mm with the 5 mm bushing | 2.0–2.5 mm pocket — **measure first** | nut, lid, encoder |\n"
  "| SPST footswitch ×2 | 12 mm | M12 × 1, 10–11 mm long | ≤ 6 mm | 4 mm ✓ | nut + flat washer, lid, lock washer/second nut, switch |\n"
  "| 5 mm LED bezel ×2 | 8 mm | ≈ M8 × 0.75, ≈ 6 mm long | ≤ 3.5 mm | 3 mm (lid pocket) ✓ | bezel from outside, nut inside, then the LED pushed into the bezel from inside with its clip |\n"
  "| 1/4\" TS jack ×3, TRS ×1 | 9.5 mm (3/8\") | 3/8\"-32, 7–9.5 mm long depending on type | ≤ 4.5 mm (7 mm bushing) / ≤ 6 mm (Switchcraft 11) | **4 mm walls: OK only if the bushing is ≥ 7.5 mm; otherwise ask the enclosure agent for a 3 mm pocket at each jack** (MUST-MEASURE 10) | nut, (washer), wall, jack |\n"
  "| DC-099 | 12 mm (some are 11 mm — the gauge plate tells) | M12 × 0.75 or M11, ≈ 7.5 mm | ≤ 4.5 mm | 4 mm ✓ (tight: check with the nut before gluing anything) | nut, wall, jack |\n"
  "| OLED 2.42\" | window + 4 pilot holes | M2.5 self-tappers into the lid's pilots | — | — | glass down into the recess, screws from inside |\n")
A(step(f"**J4, the DC jack** (rear wall, centre). Wires: {wire('J4','sleeve')} on the SLEEVE lug, {wire('J4','centre pin')} on the CENTRE-PIN lug, nothing on the third (switch) lug. Heat-shrink both. Before mounting, plug the adapter in and measure between the two wire ends: red probe on the {H('J4','sleeve')['colour']} wire must read **+9 V**; if it reads −9 V, you have the lugs swapped (the lug diagram shows the usual arrangement, but jacks vary). Mount: nut outside the rear wall. Route the pair to board pads {pad('J4','sleeve')} ({H('J4','sleeve')['colour']}, +9V_RAW) and {pad('J4','centre pin')} ({H('J4','centre pin')['colour']}, GND).\n\n![J4](assembly/img/lug_J4.png)"))
A(step(f"**J1 input jack** (right wall). {wire('J1','tip')} on the TIP lug, {wire('J1','sleeve')} on the SLEEVE lug (the lug joined to the threaded bushing — confirm with the meter: bushing ↔ lug = 0 Ω). Twist the pair. Mount nut-outside with the lugs pointing toward the board. Pads: tip → {pad('J1','tip')}, sleeve → {pad('J1','sleeve')}.\n\n![J1](assembly/img/lug_J1.png)"))
A(step(f"**J2 output L and J3 output R** (left wall; J3 optional). Same as J1 with {H('J2','tip')['length']} wires. J2: tip → {pad('J2','tip')}, sleeve → {pad('J2','sleeve')}. J3: tip → {pad('J3','tip')}, sleeve → {pad('J3','sleeve')}."))
A(step(f"**J5 expression/switch TRS jack** (rear wall, right of the vents). {wire('J5','tip')} on TIP, {wire('J5','ring')} on RING, {wire('J5','sleeve')} on SLEEVE. Identify tip/ring/sleeve with a TRS cable plugged in and the meter against the plug. Pads: tip → {pad('J5','tip')}, ring → {pad('J5','ring')}, sleeve → {pad('J5','sleeve')}. Route: the jack sits at the right end of the rear wall and its pads are left of centre, so run the twisted triple along the inside of the rear wall just under the lip (Z ≈ 45 mm), which passes ≥ 10 mm above the 7805 heatsink, then drop to the board at column 9.\n\n![J5](assembly/img/lug_J5.png)"))
A(step(f"**RV1–RV4, the pots** (lid, top row, knob 1 on the left when you look at the pedal from the player's position). Looking at the **back** of the pot with the shaft toward you and the lugs at the bottom: lug 1 (left) {H('RV1','lug 1 (CCW end)')['colour']}, lug 2 (middle, wiper) {H('RV1','lug 2 (wiper)')['colour']}, lug 3 (right) {H('RV1','lug 3 (CW end)')['colour']}; {H('RV1','lug 1 (CCW end)')['length']} for RV1–RV3, {H('RV4','lug 1 (CCW end)')['length']} for RV4. Lug 3 to 3V3A makes clockwise = more. Mount with the lugs facing the rear wall. Pads (lug 1 / lug 2 / lug 3) — "
       + "; ".join(f"{r}: {H(r,'lug 1 (CCW end)')['hole']} / {H(r,'lug 2 (wiper)')['hole']} / {H(r,'lug 3 (CW end)')['hole']}" for r in ('RV1','RV2','RV3','RV4'))
       + ".\n\n![RV1](assembly/img/lug_RV1.png)"))
A(step(f"**ENC1, the encoder** (lid, right of the OLED). Three lugs on one side: A, C (middle), B; two on the other: S1, S2. {H('ENC1','A')['colour']} {H('ENC1','A')['length']} on A, B, S1; {H('ENC1','C')['colour']} {H('ENC1','C')['length']} on C and S2. Pads: A → {pad('ENC1','A')}, B → {pad('ENC1','B')}, C → {pad('ENC1','C')}, S1 → {pad('ENC1','S1')}, S2 → {pad('ENC1','S2')}. If turning later goes the wrong way, swap A and B at the board.\n\n![ENC1](assembly/img/lug_ENC1.png)"))
A(step(f"**D6 red and D7 blue LEDs** (lid, between pots and footswitches). Solder {wire('D6','anode (long leg)')} to the **long leg (anode)** and {wire('D6','cathode (short leg)')} to the **short leg (cathode)**, heat-shrink each leg separately (they are 2.5 mm apart). Bezels from the outside, nut inside, LED pushed in from inside with its retaining clip. Pads: D6 anode → {pad('D6','anode (long leg)')}, cathode → {pad('D6','cathode (short leg)')}; D7 anode → {pad('D7','anode (long leg)')}, cathode → {pad('D7','cathode (short leg)')}. The series resistors are already on the board.\n\n![D6](assembly/img/lug_D6.png)"))
A(step(f"**SW1 and SW2 footswitches** (lid, bottom row). {wire('SW1','1')} and {wire('SW1','2')} on the two lugs that are **open until pressed** (meter: OL, beep while pressed). Mount with the big nut and washer outside, lock washer inside; tighten firmly — these take the stomp. Pads: SW1 {H('SW1','1')['colour']} → {pad('SW1','1')}, {H('SW1','2')['colour']} → {pad('SW1','2')}; SW2 {H('SW2','1')['colour']} → {pad('SW2','1')}, {H('SW2','2')['colour']} → {pad('SW2','2')}.\n\n![SW1](assembly/img/lug_SW1.png)"))
A(step(f"**J6, the OLED** (lid, centre). Solder a 7-wire lead to the module's header *by the names on its silkscreen*: GND {H('J6','GND')['colour']}, VCC {H('J6','VCC')['colour']}, SCK (D0) {H('J6','SCK')['colour']}, SDA (D1) {H('J6','SDA')['colour']}, RES {H('J6','RES')['colour']}, DC {H('J6','DC')['colour']}, CS {H('J6','CS')['colour']} — mark the five same-coloured ones with tape flags, {H('J6','GND')['length']} each. Mount the glass into the lid recess with the M2.5 screws. Pads: GND → {pad('J6','GND')}, VCC → {pad('J6','VCC')}, SCK → {pad('J6','SCK')}, SDA → {pad('J6','SDA')}, RES → {pad('J6','RES')}, DC → {pad('J6','DC')}, CS → {pad('J6','CS')}.\n\n![J6](assembly/img/lug_J6.png)"))
A(step("**Route and relieve.** Bundle each part's wires with small zip ties every 50 mm; the pot/encoder/LED/OLED bundles run along the inside of the lid to the rear edge and drop to the board together, with a 60 mm service loop so the lid can lie face-down next to the base while open. Jack and DC bundles run along the walls. Anchor each bundle once near the board with a zip tie around a standoff (or a dab of hot glue on the base), never on a solder joint. Keep every wire ≥ 10 mm from the 7805 heatsink. Twist each audio tip wire with its own sleeve (GND) wire.\n\n![harness](assembly/img/harness.png)"))
A("\nHarness table (generated; also `assembly/generated/harness.md`):\n\n" + table("harness.md") + "\n")

A("\n## Part 4 — closing up and first power-on\n")
A(step("**Board in.** The base has four printed Ø8 × 8 mm posts with heat-set M3 inserts (set them per `enclosure/PRINT.md`). Board on the posts, column 1 at the left wall, row A at the rear wall, four M3 × 6 screws. Checks: the Seed3's USB-C points at the left wall with ≥ 30 mm free in front of it; the 7805 at 24C–26C lands under the far-wall exhaust slots (enclosure global X ≈ +24, Y ≈ +35: inside the agreed X 12–40 / Y 28–46 window, ≈ 13 mm from the far wall) with its fins vertical and nothing above it; the DC jack body sits over columns 13–18 rows A–G where nothing stands taller than 9 mm (R23 hairpin, Part 2); the ESP32's antenna end faces the rear wall in the rear-left corner."))
A(step("**Last look before power.** With the meter: +9V bus to GND bus = no beep (a few kΩ reading that climbs is normal); every jack sleeve to a GND pad = 0 Ω; no wire touches the heatsink; every socketed part fully seated (Seed3: all 40 pins; TL072 notches toward column 1; ESP32 antenna to the rear). Pots turn freely, knobs not yet fitted."))
A(step("**First power-on (lid open, nothing in the jacks).** Plug in the 9 V adapter with the meter in series if you can: **0.15–0.35 A** settling after 2 s, OLED home screen, Seed3 power LED on, ESP32 LED off (no phone yet). Over 0.5 A or anything hot: unplug and go back to the P1/P2 checkpoints. Flashing is never done here — the firmware and bootloader were loaded in Part 1 stage D per `firmware/HARDWARE-BRINGUP.md` step 0; if the Seed3 is new or blank, do that step over USB now, lid open."))
A(step("**Function pass.** Run `firmware/HARDWARE-BRINGUP.md` sections 1–5 (audio path, footswitches and LEDs, knobs and expression, OLED, ESP32 link) exactly as written. They are the acceptance test for the whole pedal; the electrical expectations behind them are the Part 1 checkpoints."))
A(step("**Close.** Fit the knobs (grub screw on the D flat, 1 mm gap to the lid), screw the lid down with the four M3 countersunk screws into the corner-post inserts (10–12 mm long; do not overtighten PETG), add the rubber feet. Play. If the 7805 heatsink is uncomfortably hot after 30 minutes with the lid closed (> 60 °C, cannot hold a finger on it for 3 s through the vent), fit the TSR 1-2450 drop-in switching regulator listed in STATUS.md — same three holes."))

A("\n---\nGenerated by `hardware/assembly/build_assembly_md.py`; step texts for the breadboard come from `layout_breadboard.py`, perfboard tables from `layout_perfboard.py`.\n")

open(OUT, "w").write("\n\n".join(doc))
print("wrote", OUT, "steps:", step_no[0])
