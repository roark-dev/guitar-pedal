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


from bb_stage_text import BB_STAGE, PART0, PLAY_TEST_INTRO, PLAY_TEST_ROWS, VIEWER_NOTE
from checks_breadboard import CHECKS, MODE_BADGE


def probe_grid(st):
    """the probe-placement pictures for one checkpoint, two per row, with the row number and the meter mode as caption"""
    cells, skipped = [], []
    for i, r in enumerate(CHECKS[st], 1):
        img = os.path.join(HERE, "img", f"probe_{st}_{i}.png")
        if r["probes"] and os.path.exists(img):
            power = {"on": "9 V on", "off": "power off", "usb": "USB only"}[r["power"]]
            cells.append(f"![probe {st}{i}](assembly/img/probe_{st}_{i}.png) **{st}{i}** · {MODE_BADGE[r['mode']]} · {power} — {r['where']}")
        else:
            skipped.append(f"{st}{i} ({r['where']})")
    if not cells:
        return ""
    out = ["\nWhere the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; " +
           "a probe drawn on a wire end means the flying lead to that panel part):\n", "| | |", "|---|---|"]
    for k in range(0, len(cells), 2):
        pair = cells[k:k + 2] + ([""] if len(cells[k:k + 2]) == 1 else [])
        out.append("| " + " | ".join(pair) + " |")
    if skipped:
        out.append("\nNo picture for: " + "; ".join(skipped) + " — nothing to probe, just look/touch.\n")
    return "\n".join(out) + "\n"

doc = []
A = doc.append
A("# ASSEMBLY — from an empty breadboard to a closed pedal\n")
A("A complete step-by-step guide for a first-time builder. Every placing/connecting step has a picture; "
  "every stage ends with multimeter readings and what to do if they are wrong. The engineering behind the "
  "numbers is in POWER.md, ANALOG.md, BREADBOARD.md and PERFBOARD.md; the circuit itself is `schematic/btpedal.pdf`. "
  "All diagrams are generated from the same netlist as the schematic and checked against it "
  "(`python3 hardware/assembly/layout_breadboard.py`, `layout_perfboard.py` → \"MATCHES SCHEMATIC\").\n")
A("Regenerate this file and its pictures: `cd hardware/assembly && python3 render_breadboard.py && python3 render_perfboard.py && python3 render_panel.py && python3 render_probes.py && python3 build_assembly_md.py && python3 build_breadboard_steps.py`.\n")
A("## Contents\n\n- Part 0 — tools, parts, conventions\n- Part 1 — breadboard, stages A–H\n- Part 2 — perfboard\n- Part 3 — panel parts into lid and base, harness\n- Part 4 — closing up and first power-on\n")

A("## Part 0 — tools, parts, conventions\n")
for _t in PART0:
    A(step(_t))
A("\n## Part 1 — breadboard\n")
A("Follow the stages in order; each assumes the previous passed. Every parts list below is machine-generated from the layout file and matches the picture exactly.\n")
A(VIEWER_NOTE + "\n")
for st in "ABCDEFGH":
    title, imgs, intro, checks = BB_STAGE[st]
    A(f"\n### Stage {st} — {title}\n")
    A(intro + "\n")
    for im in imgs:
        A(f"![stage {st}](assembly/img/{im})\n")
    A(steps_from(f"bb_stage_{st}.md"))
    A("\n" + step(f"**Checkpoint {st}.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage {st}):\n\n" + checks))
    A(probe_grid(st))
A("\n### Play test — the breadboard is the whole pedal\n")
A(PLAY_TEST_INTRO + "\n")
A("| Do | Expect | If not → where to look |\n|---|---|---|\n" + "\n".join(f"| {a} | {b} | {c} |" for a, b, c in PLAY_TEST_ROWS) + "\n")
A("\n### Finished breadboards\n\n![A](assembly/img/bb_final_A.png)\n![B](assembly/img/bb_final_B.png)\n![C](assembly/img/bb_final_C.png)\n")

A("\n## Part 2 — perfboard\n")
A("Only start this after the breadboard passes stage H: the perfboard is the breadboard made permanent, part for part. "
  "Board orientation: row A = rear wall (DC jack side), row X = front (footswitches), column 1 = left wall (output jacks, Seed3 USB-C), column 30 = right wall (input jack). "
  "Coordinates are \"column + row\", e.g. 24C = column 24, row C. PERFBOARD.md has the zone reasoning and the full wire list.\n")
A("![zones](assembly/img/pb_zones.png)\n![top](assembly/img/pb_top.png)\n![bottom](assembly/img/pb_bottom.png)\n")
A(step("**Prepare the board.** Decide which face is the top (component side) and mark row A / column 1 with a permanent marker on both faces (on the bottom face column 1 is on the *right*). Drill the four Ø3.2 mm standoff holes 4 mm in from each corner (the enclosure's printed Ø8 posts match that), unless your board already has mounting holes — then tell the enclosure agent their positions. The Ø8 post tops reach to 8 mm from each edge: the pads at 30A and 30X (ends of the GND bus) are 4.5 mm from the post centres, so keep their solder joints low, or trim the bus to end at column 29 if a joint touches a post. Clean the copper with isopropyl alcohol."))
A(step("**Sockets.** Cut the female header strip into two 1×20 pieces (score with a knife at the 21st position and snap; you lose one position per cut), two 1×8 pieces and, if the OLED needs it, one 1×7. Place the two 1×20 strips in holes 6R…25R and 6X…25X. Plug the Seed3 into them *before* soldering so they stay parallel, solder one end pin of each strip, check they sit flat, solder the rest, then unplug the Seed3. Same for the ESP32's two 1×8 strips in column 2 rows B…I and column 8 rows B…I (ESP plugged in while soldering), and for the two DIP-8 sockets: U1 pins in 26I 27I 28I 29I / 26L 27L 28L 29L, U2 in 10I…13I / 10L…13L, notch (the little cut-out at one short end) toward column 1 — the lower-numbered column end."))
A(step("**Buses.** On the bottom face, lay bare 0.6 mm wire along these runs and solder it to every pad it crosses: GND row A cols 9–30; GND row G cols 9–30; GND column 19 rows H–Q; GND column 30 rows H–P and U–X; GND column 5 rows S–X; GND row X cols 26–30; +9V row F cols 9–30; +3V3A row Q cols 25–26; +3V3A row E cols 9–16. Tack one end, pull the wire straight with pliers, solder along. Then with the meter: every GND run OL to the +9V run and to the 3V3A runs (they are joined only later by the link wires)."))
A(step("**Flat resistors.** Insert each at its two holes (table below), bend the leads outward 30° on the bottom, solder, trim. Measure the value before inserting. (R31, the 1 MΩ tip bleed at 30R–30U, is new since the design review; R12/R30 are now 10 kΩ, not 100 kΩ.)"))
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
A(step("**Checkpoint P2 (voltages).** Plug in U1 (TLC2272, or a TL072 until it arrives) and U2 (TL072), notch toward column 1, then apply 9 V: VBIAS_IN at 27I (U1 pin 7, probe the socket pin from below) = 5.15 V (4.9–5.4); VBIAS_OUT at 18J = 4.30 V (4.1–4.6); U1 pin 1 (26L) = 5.15 V; U2 pin 1 (10L) = 4.3 V; current 10–20 mA; jack tip pads 30Q (input) and 11P (output L) = 0.00 V. Then unplug, insert the Seed3 (USB-C toward column 1) and the ESP32 (antenna toward row A), repeat the stage-D and stage-H checks of Part 1 on the corresponding pads (3V3D at 1P, 3V3A at 25Q, SEED_IN node at 22P = 1.65 V, ESP 5V pin 8I = 4.7 V)."))

A("\n## Part 3 — panel parts into lid and base, and the harness\n")
A("Solder the wires to each panel part **before** mounting it (easier on the bench, heat-shrink on every lug), cut to the lengths in the table, and label each wire's free end with a flag of masking tape (\"RV1 lug 2\"). Mount the parts, route the bundles, then solder the wire ends to the board pads listed. Hole sizes and thread data (from the enclosure agent's DIMENSIONS.md — lid 4 mm with pockets, base walls 3 mm — and the parts' datasheets). Thread lengths marked TYP are typical for the part class: measure yours (enclosure MUST-MEASURE 3, 6, 8, 9, 10, 11) before trusting a tight row:\n")
A("| Part | Hole | Thread / bushing | Panel it can clamp | Our panel | Mounting order (outside → inside) |\n|---|---|---|---|---|---|\n"
  "| Alpha 16 mm pot ×4 | 7 mm (+ Ø2.5 tab hole 8 mm from centre, or snap the tab off) | M7 × 0.75, 7 mm long | ≤ 4 mm | 2.5 mm (lid pocket) ✓ | nut, (washer), lid, lock washer, pot |\n"
  "| EC11 encoder | 7 mm | M7 × 0.75, **5 mm** on most EC11s (7 mm on some) | ≤ 2.5 mm with the 5 mm bushing | 2.0–2.5 mm pocket — **measure first** | nut, lid, encoder |\n"
  "| SPST footswitch ×2 | 12 mm | M12 × 1, 10–11 mm long | ≤ 6 mm | 4 mm ✓ | nut + flat washer, lid, lock washer/second nut, switch |\n"
  "| 5 mm LED bezel ×2 | 8 mm | ≈ M8 × 0.75, ≈ 6 mm long | ≤ 3.5 mm | 3 mm (lid pocket) ✓ | bezel from outside, nut inside, then the LED pushed into the bezel from inside with its clip |\n"
  "| 1/4\" TS jack ×3, TRS ×1 | 9.5 mm (3/8\") | 3/8\"-32, 7–9.5 mm long depending on type | ≤ 4.5 mm (7 mm bushing) / ≤ 6 mm (Switchcraft 11) | 3 mm walls ✓ for every common bushing (≈ 4 mm of a 7 mm thread left for the nut; the enclosure's optional 1 mm inside pocket stays off — MUST-MEASURE 10) | nut, (washer), wall, jack |\n"
  "| DC-099 | 12 mm (some are 11 mm — the gauge plate tells) | M12 × 0.75 or M11, ≈ 7.5 mm | ≤ 4.5 mm | 3 mm ✓ | nut, wall, jack |\n"
  "| OLED 2.42\" | window + 4 pilot holes | M2.5 self-tappers into the lid's pilots | — | — | glass down into the recess, screws from inside |\n"
  "| USB-C panel extension J7 (flanged, SparkFun CAB-15455 / Amazon type) | rectangular cut-out + 2 holes on 18 mm centres (per DIMENSIONS.md) | 2 × M3 × 8–10 (or M2.5 self-tappers) | any — flange screws through the wall | 3 mm ✓ | flange on the wall, screws through, pigtail to the Seed3 with a loop + one zip tie |\n")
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
A(step("**J7, the rear USB-C port** (base wall, position and hole per `enclosure/DIMENSIONS.md`). A flanged panel-mount USB-C extension: the female socket sits on the flange outside, the 20–30 cm pigtail ends in a USB-C plug. Offer the flange to the wall from the inside or outside as the enclosure drawing shows, fit the **two M3 screws** (supplied pan-heads, or the countersunk ones the enclosure agent specifies — M2.5 self-tappers if the wall has pilot holes instead), snug only, PETG strips. Nothing else connects to it: it is the Seed3's own USB brought to the wall."))
A(step("**J7 pigtail.** Plug the USB-C into the Seed3 (socket at the left wall) with a **gentle loop** — no tight bend at either plug — and fix the cable once with **one zip tie around the nearest board standoff**, so a tug on the outside socket pulls on the tie, not on the Seed3's connector. Keep the loop away from the 7805 heatsink and off the analog area around U1 (the cable is shielded, but the loop is a handy place for the 9 V wiring to rest against otherwise)."))
A(step("**Route and relieve.** Bundle each part's wires with small zip ties every 50 mm; the pot/encoder/LED/OLED bundles run along the inside of the lid to the rear edge and drop to the board together, with a 60 mm service loop so the lid can lie face-down next to the base while open. Jack and DC bundles run along the walls. Anchor each bundle once near the board with a zip tie around a standoff (or a dab of hot glue on the base), never on a solder joint. Keep every wire ≥ 10 mm from the 7805 heatsink. Twist each audio tip wire with its own sleeve (GND) wire.\n\n![harness](assembly/img/harness.png)"))
A("\nHarness table (generated; also `assembly/generated/harness.md`):\n\n" + table("harness.md") + "\n")

A("\n## Part 4 — closing up and first power-on\n")
A(step("**Board in.** The base has four printed Ø8 × 8 mm posts with heat-set M3 inserts (set them per `enclosure/PRINT.md`). Board on the posts, column 1 at the left wall, row A at the rear wall, four M3 × 6 screws. Checks: the Seed3's USB-C points at the left wall with ≥ 30 mm free in front of it; the 7805 at 24C–26C lands under the far-wall exhaust slots (enclosure global X ≈ +24, Y ≈ +35: inside the agreed X 12–40 / Y 28–46 window, ≈ 13 mm from the far wall) with its fins vertical and nothing above it; the DC jack body sits over columns 13–18 rows A–G where nothing stands taller than 9 mm (R23 hairpin, Part 2); the ESP32's antenna end faces the rear wall in the rear-left corner."))
A(step("**Last look before power.** With the meter: +9V bus to GND bus = no beep (a few kΩ reading that climbs is normal); every jack sleeve to a GND pad = 0 Ω; no wire touches the heatsink; every socketed part fully seated (Seed3: all 40 pins; op-amp notches toward column 1, TLC2272 in U1; ESP32 antenna to the rear). Pots turn freely, knobs not yet fitted."))
A(step("**First power-on (lid open, nothing in the jacks).** Plug in the 9 V adapter with the meter in series if you can: **0.15–0.35 A** settling after 2 s, OLED home screen, Seed3 power LED on, ESP32 LED off (no phone yet). Over 0.5 A or anything hot: unplug and go back to the P1/P2 checkpoints. Flashing is never done here — the firmware and bootloader were loaded in Part 1 stage D per `firmware/HARDWARE-BRINGUP.md` step 0; if the Seed3 is new or blank, do that step over USB now, lid open."))
A(step("**Function pass.** Run `firmware/HARDWARE-BRINGUP.md` sections 1–5 (audio path, footswitches and LEDs, knobs and expression, OLED, ESP32 link) exactly as written. They are the acceptance test for the whole pedal; the electrical expectations behind them are the Part 1 checkpoints."))
A(step("**Rear-port check (closed box).** Screw the lid on, plug a laptop into the rear USB-C port with the 9 V still connected: a serial terminal on the Seed3's port shows the one-line DIAG log every second (`in_peak … | adc … | cpu …`); on the pedal, encoder long-push three times to **Settings → Update firmware (USB)**, push twice — the OLED says *USB UPDATE MODE* and `dfu-util -l` on the laptop lists `0483:df11` (the bootloader then waits; `make program-dfu` flashes and restarts the pedal, or power-cycle to leave it without flashing). Both work with the box closed = the port is good. While the laptop is attached the amp may hum (ground loop) — normal; unplug the USB after flashing. If DFU does not enumerate: cable is charge-only, or the plug is not fully home in the Seed3."))
A(step("**Close.** Fit the knobs (grub screw on the D flat, 1 mm gap to the lid), screw the lid down with the four M3 countersunk screws into the corner-post inserts (10–12 mm long; do not overtighten PETG), add the rubber feet. Play. If the 7805 heatsink is uncomfortably hot after 30 minutes with the lid closed (> 60 °C, cannot hold a finger on it for 3 s through the vent), fit the TSR 1-2450 drop-in switching regulator listed in STATUS.md — same three holes."))

A("\n---\nGenerated by `hardware/assembly/build_assembly_md.py`; step texts for the breadboard come from `layout_breadboard.py`, perfboard tables from `layout_perfboard.py`.\n")

open(OUT, "w").write("\n\n".join(doc))
print("wrote", OUT, "steps:", step_no[0])
