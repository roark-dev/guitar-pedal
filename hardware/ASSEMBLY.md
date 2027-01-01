# ASSEMBLY — from an empty breadboard to a closed pedal


A complete step-by-step guide for a first-time builder. Every placing/connecting step has a picture; every stage ends with multimeter readings and what to do if they are wrong. The engineering behind the numbers is in POWER.md, ANALOG.md, BREADBOARD.md and PERFBOARD.md; the circuit itself is `schematic/btpedal.pdf`. All diagrams are generated from the same netlist as the schematic and checked against it (`python3 hardware/assembly/layout_breadboard.py`, `layout_perfboard.py` → "MATCHES SCHEMATIC").


Regenerate this file and its pictures: `cd hardware/assembly && python3 render_breadboard.py && python3 render_perfboard.py && python3 render_panel.py && python3 render_probes.py && python3 build_assembly_md.py && python3 build_breadboard_steps.py`.


## Contents

- Part 0 — tools, parts, conventions
- Part 1 — breadboard, stages A–H
- Part 2 — perfboard
- Part 3 — panel parts into lid and base, harness
- Part 4 — closing up and first power-on


## Part 0 — tools, parts, conventions


**Step 1.** **Tools.** Multimeter (DC V, AC V, resistance/continuity, diode mode; DC amps is a bonus), small flush cutters, needle-nose pliers, wire strippers for 22 AWG, a temperature-controlled soldering iron (330 °C, fine tip) with 0.5–0.8 mm leaded or SAC solder, flux pen, desoldering braid, heat-shrink (2 and 3 mm), a USB-C cable that carries data, your phone with a 1 kHz tone, a 3.5 mm-to-1/4" adapter, the 9 V centre-negative adapter (≥ 1 A). All at Noisebridge.

**Step 2.** **Parts.** Tick the rows of `hardware/BOM.csv` against what you have; buy the short list in `hardware/SHOPPING-DELTA.md` (2 × 100 Ω, 680 Ω, 220 Ω, the fourth B10K pot, one more 100 µF, one more female header strip). Until the 100 Ω/680 Ω/220 Ω arrive, 1 kΩ works in their places (quieter LEDs, −0.8 dB output into a 10 kΩ amp); until the TLC2272 arrives, a TL072 works in U1's socket.

**Step 3.** **Resistor colours.** 1 % resistors have five bands; the first three are digits, the fourth the multiplier, the fifth (brown) the tolerance. Every step names the bands, but **measure each resistor with the meter before using it** — it is faster than reading bands.

**Step 4.** **Reading the breadboard diagrams.** Columns are numbered 1–63 left→right, rows a–e above the centre channel and f–j below. "col 13b" = column 13, row b. The five holes a–e of one column are connected underneath; so are f–j; a–e and f–j are not. Rails run along the top and bottom (red = positive, blue = GND). Full-colour parts = place in this step; faded parts = already there. Dashed lines = wires that go to a panel part. Boards sit side by side **B · A · C** (left to right).

**Step 5.** **Polarity reminders.** Electrolytic capacitors: long leg = +, the stripe marks −. Diodes: the band is the cathode (pin 1 in all tables here). LEDs: long leg = anode (+). TLC2272 / TL072: notch/dot marks pin 1's end. Daisy Seed3: pin 1 is the corner pin next to the USB-C connector. Never insert or remove the Seed3, the ESP32 or an op-amp with power applied.

**Step 6.** **The 9 V adapter** is centre-negative: the plug's centre pin is 0 V and the outer sleeve is +9 V. Our DC jack is wired accordingly (Part 3, J4). Any other pedal supply with the same marking works; a centre-positive supply will simply do nothing (D1 blocks it).


## Part 1 — breadboard


Follow the stages in order; each assumes the previous passed. Every parts list below is machine-generated from the layout file and matches the picture exactly.


**Prefer one part at a time?** Open `hardware/assembly/breadboard-steps.html` on your phone or laptop: the same steps, same numbers, one placement per screen with the board auto-zoomed, a check screen after every stage, and tick-boxes that remember where you were. It is generated from the same layout file as the pictures below (`python3 hardware/assembly/build_breadboard_steps.py`).



### Stage A — Power rails from the 9 V supply (Board A)


Power **off** (adapter unplugged) while placing parts. Rail colours: top red = +9V, top blue = GND, bottom red = +3V3A, bottom blue = GND on boards A and B; on board C both red rails are +3V3A.


![stage A](assembly/img/bb_stageA_A.png)


**Step 7.** **U4 7805** — Board A, columns 9–11, pins in rows c. U4 7805 + heatsink.

**Step 8.** **C2** 100n — Board A: col 2a → col 3a. ceramic, across the DC jack.

**Step 9.** **D1** 1N5817 — Board A: col 6b → col 2b — **band (cathode) toward col 6**. reverse-polarity series diode.

**Step 10.** **C1** 100u/25V — Board A: col 6a → col 7a — **+ leg (the longer one) in col 6**, − leg (stripe side) in col 7. 9 V bulk.

**Step 11.** **C3** 100n — Board A: col 9a → col 10a. ceramic at 7805 IN.

**Step 12.** **D2** 1N4148 — Board A: col 8b → col 11b — **band (cathode) toward col 8**. 7805 reverse-current protection (OUT->IN).

**Step 13.** **C4** 100u/25V — Board A: col 11a → col 12a — **+ leg (the longer one) in col 11**, − leg (stripe side) in col 12. 5 V bulk.

**Step 14.** **C5** 100n — Board A: col 11d → col 12d. ceramic at 7805 OUT.

**Step 15.** **FB2** 76R@100MHz — Board A: col 11e → col 14e. bead to ESP32 branch.

**Step 16.** **D3** 1N5817 — Board A: col 18a → col 14a — **band (cathode) toward col 18**. blocks USB back-feed into the 5 V rail.

**Step 17.** **C6** 100u/25V — Board A: col 18b → col 19b — **+ leg (the longer one) in col 18**, − leg (stripe side) in col 19. ESP32 TX-burst reservoir.

**Step 18.** **C7** 100n — Board A: col 18c → col 19c. ceramic at ESP32 5V pin.

**Step 19.** **FB1** 76R@100MHz — Board A: col 21a → col 24a. bead to Seed3 VIN.

**Step 20.** **C8** 47u/25V — Board A: col 24b → col 25b — **+ leg (the longer one) in col 24**, − leg (stripe side) in col 25. Seed3 VIN bulk.

**Step 21.** **C9** 100n — Board A: col 24c → col 25c. ceramic at Seed3 VIN.

**Step 22.** Jumper (black): Board A col 3b (top half) → Board A top blue rail (GND).

**Step 23.** Jumper (red): Board A col 6c (top half) → Board A top red rail (+9V).

**Step 24.** Jumper (black): Board A col 7b (top half) → Board A top blue rail (GND).

**Step 25.** Jumper (red): Board A top red rail (+9V) → Board A col 9b (top half).

**Step 26.** Jumper (red): Board A col 8a (top half) → Board A col 9d (top half).

**Step 27.** Jumper (black): Board A col 10b (top half) → Board A top blue rail (GND).

**Step 28.** Jumper (black): Board A col 12b (top half) → Board A top blue rail (GND).

**Step 29.** Jumper (black): Board A col 19a (top half) → Board A top blue rail (GND).

**Step 30.** Jumper (red): Board A top red rail (+9V) → Board A col 21b (top half).

**Step 31.** Jumper (black): Board A col 25a (top half) → Board A top blue rail (GND).

**Step 32.** Jumper (black): Board A top blue rail (GND) → Board A bottom blue rail (GND).

**Step 33.** Jumper (red): Board A top red rail (+9V) → Board B top red rail (+9V).

**Step 34.** Jumper (black): Board A top blue rail (GND) → Board B top blue rail (GND).

**Step 35.** Jumper (black): Board B top blue rail (GND) → Board B bottom blue rail (GND).

**Step 36.** Jumper (black): Board A bottom blue rail (GND) → Board C top blue rail (GND).

**Step 37.** Jumper (black): Board C top blue rail (GND) → Board C bottom blue rail (GND).

**Step 38.** Wire (red): J4 DC-099 2.1mm **sleeve** → Board A col 2c (top half).

**Step 39.** Wire (black): J4 DC-099 2.1mm **centre pin** → Board A col 3c (top half).


**Step 40.** **Checkpoint A.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage A):

| Where | Expect | If not |
|---|---|---|
| between the DC jack's red and black wire ends, adapter in | +9.0 V (8.5–9.8) | −9 V: swap the two wires on the jack |
| +9V rail vs GND rail, power off, resistance | OL (> 1 MΩ) | beep: a jumper in the wrong rail, or two leads touching |
| A col 2 | 9.0 V (8.5–9.8) | 0: adapter/jack |
| top red rail (+9V), measured at col 5 AND at col 60 | 8.6 V (8.2–9.5) at both | one end dead: the rail is split in the middle — add jumpers across the gap on both rails |
| A col 11 (+5V) | 5.00 V (4.90–5.10) | 0: 7805 legs in the wrong columns (IN must be col 9); 8.6 V: unplug at once, IN/OUT swapped |
| A col 18 (ESP_5V) | 4.7 V (4.5–4.9) | 0: D3 band must point to col 18 |
| A col 24 (SEED_VIN) | 8.5 V (≈ +9V rail − 0.1) | 0: jumper at col 21 |
| board B top red rail, board C blue rails | 8.6 V / 0 V | missing link jumpers |
| heatsink after 5 minutes | barely warm | hot: wrong 7805 pinout |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe A1](assembly/img/probe_A_1.png) **A1** · DC V 20 · 9 V on — between the DC jack's red and black wire ends, adapter in | ![probe A2](assembly/img/probe_A_2.png) **A2** · Ω 2M · power off — +9V rail vs GND rail, power off, resistance |
| ![probe A3](assembly/img/probe_A_3.png) **A3** · DC V 20 · 9 V on — A col 2 | ![probe A4](assembly/img/probe_A_4.png) **A4** · DC V 20 · 9 V on — top red rail (+9V), measured at col 5 AND at col 60 |
| ![probe A5](assembly/img/probe_A_5.png) **A5** · DC V 20 · 9 V on — A col 11 (+5V) | ![probe A6](assembly/img/probe_A_6.png) **A6** · DC V 20 · 9 V on — A col 18 (ESP_5V) |
| ![probe A7](assembly/img/probe_A_7.png) **A7** · DC V 20 · 9 V on — A col 24 (SEED_VIN) | ![probe A8](assembly/img/probe_A_8.png) **A8** · DC V 20 · 9 V on — board B top red rail, board C blue rails |

No picture for: A9 (heatsink after 5 minutes) — nothing to probe, just look/touch.




### Stage B — Bias voltages — op-amps powered (Board B)


Both op-amps — U1 is the **TLC2272** (or a TL072 until it arrives, same pinout), U2 a TL072 — go in with the **notch pointing LEFT** (toward column 1). Then row f (below the channel) holds pins 1-2-3-4 left→right and row e holds pins 8-7-6-5. Look from the side: every pin must be in a hole, none folded under.


![stage B](assembly/img/bb_stageB_B.png)


**Step 41.** **U1 TLC2272** — Board B, columns 10–13, pins in rows e and f. U1 TLC2272 (notch LEFT).

**Step 42.** **U2 TL072** — Board B, columns 30–33, pins in rows e and f. U2 TL072 (notch LEFT).

**Step 43.** **C12** 47u/25V — Board B: across the top rails, + leg in the red (+9V) rail, − leg in the blue (GND) rail, near column 26. analog +9 V rail bulk, near the TL072s.

**Step 44.** **C13** 100n — Board B: col 10a → col 8a. film, across U1 pins 8-4.

**Step 45.** **R1** 10kΩ (brown-black-black-red-brown) — Board B: col 21a → col 17a. VBIAS_IN divider top (with R26).

**Step 46.** **R26** 4.7kΩ (yellow-violet-black-brown-brown) — Board B: col 17b → col 13b. in series with R1.

**Step 47.** **R2** 22kΩ (red-red-black-red-brown) — Board B: col 13c → col 9c. VBIAS_IN divider bottom -> 5.15 V.

**Step 48.** **C15** 100u/25V — Board B: col 13a → col 14a — **+ leg (the longer one) in col 13**, − leg (stripe side) in col 14. VBIAS_IN filter.

**Step 49.** **C14** 100n — Board B: col 30a → col 28a. film, across U2 pins 8-4.

**Step 50.** **R14** 22kΩ (red-red-black-red-brown) — Board B: col 37a → col 33a. VBIAS_OUT divider top.

**Step 51.** **R15** 22kΩ (red-red-black-red-brown) — Board B: col 33b → col 29b. VBIAS_OUT divider bottom -> 4.3 V.

**Step 52.** **C26** 100u/25V — Board B: col 33c → col 34c — **+ leg (the longer one) in col 33**, − leg (stripe side) in col 34. VBIAS_OUT filter.

**Step 53.** Jumper (red): Board B col 10b (top half) → Board B top red rail (+9V).

**Step 54.** Jumper (black): Board B col 8b (top half) → Board B top blue rail (GND).

**Step 55.** Jumper (black): Board B col 13j (bottom half) → Board B bottom blue rail (GND).

**Step 56.** Jumper (blue): Board B col 11a (top half) → Board B col 12a (top half).

**Step 57.** Jumper (red): Board B col 21b (top half) → Board B top red rail (+9V).

**Step 58.** Jumper (black): Board B col 9a (top half) → Board B top blue rail (GND).

**Step 59.** Jumper (black): Board B col 14b (top half) → Board B top blue rail (GND).

**Step 60.** Jumper (red): Board B col 30b (top half) → Board B top red rail (+9V).

**Step 61.** Jumper (black): Board B col 28b (top half) → Board B top blue rail (GND).

**Step 62.** Jumper (black): Board B col 33j (bottom half) → Board B bottom blue rail (GND).

**Step 63.** Jumper (green): Board B col 32j (bottom half) → Board B col 33d (top half).

**Step 64.** Jumper (red): Board B col 37b (top half) → Board B top red rail (+9V).

**Step 65.** Jumper (black): Board B col 29a (top half) → Board B top blue rail (GND).

**Step 66.** Jumper (black): Board B col 34a (top half) → Board B top blue rail (GND).


**Step 67.** **Checkpoint B.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage B):

| Where | Expect | If not |
|---|---|---|
| B col 10 row e (U1 pin 8) | 8.6 V | red-rail jumper |
| B col 13 row f (U1 pin 4) | 0.00 V | blue-rail jumper |
| B col 13 top (VDIV_IN) | 5.15 V (4.9–5.4) | 4.3: R26 missing; 8.6: R2 missing |
| B col 11 top (VBIAS_IN) | = VDIV_IN ± 0.03 V | 1.5 or 7 V: jumper col 11↔12 missing or chip reversed |
| B col 33 top (VBIAS_OUT) | 4.30 V (4.1–4.6) | 8.6: R15; 0: R14 |
| B col 32 row f (U2 pin 3) | 4.30 V | jumper col 32 bottom ↔ col 33 top |
| 9 V current | 6–15 mA | > 40 mA: a chip is in backwards (hot) — unplug |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe B1](assembly/img/probe_B_1.png) **B1** · DC V 20 · 9 V on — B col 10 row e (U1 pin 8) | ![probe B2](assembly/img/probe_B_2.png) **B2** · DC V 20 · 9 V on — B col 13 row f (U1 pin 4) |
| ![probe B3](assembly/img/probe_B_3.png) **B3** · DC V 20 · 9 V on — B col 13 top (VDIV_IN) | ![probe B4](assembly/img/probe_B_4.png) **B4** · DC V 20 · 9 V on — B col 11 top (VBIAS_IN) |
| ![probe B5](assembly/img/probe_B_5.png) **B5** · DC V 20 · 9 V on — B col 33 top (VBIAS_OUT) | ![probe B6](assembly/img/probe_B_6.png) **B6** · DC V 20 · 9 V on — B col 32 row f (U2 pin 3) |
| ![probe B7](assembly/img/probe_B_7.png) **B7** · A 200 m — meter in series · 9 V on — 9 V current |  |



### Stage C — Input buffer and clamps (Board B)


This stage also wires the input jack: tip lug → white wire → B col 18 bottom half; sleeve lug → black → board B bottom GND rail. R31 (1 MΩ from the tip column to GND) is the plug-in-pop fix from the design review: it holds the unplugged tip at 0 V. Measure your phone's tone output first and call it V_in.


![stage C](assembly/img/bb_stageC_B.png)


**Step 68.** **C20** 100n — Board B: col 18j → col 16j. film, input coupling.

**Step 69.** **R31** 1MΩ (brown-black-black-yellow-brown) — Board B: col 18i → col 22i. tip bleed: keeps the unplugged tip at 0 V so plugging in does not pop (review 2026-12-31).

**Step 70.** **R3** 1MΩ (brown-black-black-yellow-brown) — Board B: col 16h → col 20h. input bias; Zin = R31 || R3 = 500k.

**Step 71.** **R4** 1kΩ (brown-black-black-brown-brown) — Board B: col 16i → col 12i. gate series.

**Step 72.** **R5** 4.7kΩ (yellow-violet-black-brown-brown) — Board B: col 10j → col 7j. feedback.

**Step 73.** **R6** 22kΩ (red-red-black-red-brown) — Board B: col 7i → col 3i. gain set: G = 1 + 4.7k/22k = 1.21; omit for unity.

**Step 74.** **C22** 10u/50V — Board B: col 10i → col 9i — **+ leg (the longer one) in col 10**, − leg (stripe side) in col 9. + at op-amp side.

**Step 75.** **R7** 1kΩ (brown-black-black-brown-brown) — Board B: col 9h → col 5h. series into the Seed3.

**Step 76.** **R8** 100kΩ (brown-black-black-orange-brown) — Board B: col 5j → col 1j. Seed pin DC reference (1.65 V).

**Step 77.** **D5** 1N4148 — Board B: col 5g → col 2g — **band (cathode) toward col 5**. clamp to GND.

**Step 78.** **D4** 1N4148 — Board B: col 8f → col 4f — **band (cathode) toward col 8**. clamp to 3V3A.

**Step 79.** **R16** 100kΩ (brown-black-black-orange-brown) — Board B: col 1a → col 4a. VMID divider.

**Step 80.** **R17** 100kΩ (brown-black-black-orange-brown) — Board B: col 4b → col 8b. VMID divider.

**Step 81.** **C27** 1u — Board B: col 4c → col 6c. film, VMID filter.

**Step 82.** Jumper (blue): Board B col 7h (bottom half) → Board B col 11j (bottom half).

**Step 83.** Jumper (green): Board B col 3j (bottom half) → Board B col 11b (top half).

**Step 84.** Jumper (green): Board B col 20j (bottom half) → Board B col 11c (top half).

**Step 85.** Jumper (black): Board B col 2j (bottom half) → Board B bottom blue rail (GND).

**Step 86.** Jumper (black): Board B col 22j (bottom half) → Board B bottom blue rail (GND).

**Step 87.** Jumper (orange): Board B col 8j (bottom half) → Board B bottom red rail (+3V3A).

**Step 88.** Jumper (yellow): Board B col 4j (bottom half) → Board B col 5i (bottom half).

**Step 89.** Jumper (orange): Board B col 1b (top half) → Board B bottom red rail (+3V3A).

**Step 90.** Jumper (black): Board B col 6a (top half) → Board B top blue rail (GND).

**Step 91.** Jumper (violet): Board B col 4d (top half) → Board B col 1i (bottom half).

**Step 92.** Wire (white): J1 1/4in TS IN **tip** → Board B col 18h (bottom half).

**Step 93.** Wire (black): J1 1/4in TS IN **sleeve** → Board B bottom blue rail (GND).


**Step 94.** **Checkpoint C.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage C):

| Where | Expect | If not |
|---|---|---|
| B col 12 row f (U1 pin 3), DC | 5.15 V ± 0.05 | 0: jumper from col 20 bottom to col 11 top |
| B col 10 row f (U1 pin 1), DC | = pin 3 ± 0.03 | volts off: feedback jumper col 11 ↔ col 7 |
| B col 10 row f, AC with the tone in | 1.21 × V_in (±6 %) | = V_in: R6 open; 0: C20/R4 |
| B col 5 bottom, AC | ≈ 0.96 × V_in now; 1.16 × V_in once the Seed3 is in (stage D) | much lower: D5 conducting because VMID is missing (R16/R17/C27) |
| power off, diode mode: red probe col 5 bottom, black on the 3V3A rail | 0.55–0.70 V (D4); swapped: OL | 0.0: short; OL both ways: wrong column |
| diode mode: red on GND rail, black col 5 bottom | 0.55–0.70 V (D5); swapped: OL | — |
| B col 18 bottom (jack tip), DC, nothing plugged in | 0.00 V (< 0.02) | drifts up toward 5 V: R31 missing or its GND jumper (col 22) — that drift is the plug-in pop R31 prevents |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe C1](assembly/img/probe_C_1.png) **C1** · DC V 20 · 9 V on — B col 12 row f (U1 pin 3), DC | ![probe C2](assembly/img/probe_C_2.png) **C2** · DC V 20 · 9 V on — B col 10 row f (U1 pin 1), DC |
| ![probe C3](assembly/img/probe_C_3.png) **C3** · AC V 2 · 9 V on — B col 10 row f, AC with the tone in | ![probe C4](assembly/img/probe_C_4.png) **C4** · AC V 2 · 9 V on — B col 5 bottom, AC |
| ![probe C5](assembly/img/probe_C_5.png) **C5** · diode · power off — power off, diode mode: red probe col 5 bottom, black on the 3V3A rail | ![probe C6](assembly/img/probe_C_6.png) **C6** · diode · power off — diode mode: red on GND rail, black col 5 bottom |
| ![probe C7](assembly/img/probe_C_7.png) **C7** · DC V 20 · 9 V on — B col 18 bottom (jack tip), DC, nothing plugged in |  |



### Stage D — Seed3 in — USB first, then 9 V (Boards A + B)


Adapter **unplugged**. Seat the Seed3 with its USB-C pointing **left**: pin 1 (the corner pin nearest the USB connector) goes to column 34 row h; pins 1–20 run along row h to column 53; pins 40–21 run along row d from column 34 to 53. Press it in evenly. Flash it per `firmware/HARDWARE-BRINGUP.md` step 0 (bootloader once, then the firmware) over USB **before** adding the 9 V.


![stage D](assembly/img/bb_stageD_A.png)


![stage D](assembly/img/bb_stageD_B.png)


**Step 95.** **A1 Daisy Seed3** — Board A, columns 34–53, pins in rows d and h. Daisy Seed3 (USB-C to the LEFT).

**Step 96.** **R13** 10kΩ (brown-black-black-red-brown) — Board A: col 50j → col 54j. mutes the unused Audio In R.

**Step 97.** Jumper (orange): Board A bottom red rail (+3V3A) → Board B bottom red rail (+3V3A).

**Step 98.** Jumper (orange): Board A bottom red rail (+3V3A) → Board C top red rail (+3V3A).

**Step 99.** Jumper (orange): Board C top red rail (+3V3A) → Board C bottom red rail (+3V3A).

**Step 100.** Jumper (black): Board A col 34a (top half) → Board A top blue rail (GND).

**Step 101.** Jumper (red): Board A col 24d (top half) → Board A col 35a (top half).

**Step 102.** Jumper (orange): Board A col 53a (top half) → Board A bottom red rail (+3V3A).

**Step 103.** Jumper (black): Board A col 53j (bottom half) → Board A bottom blue rail (GND).

**Step 104.** Jumper (black): Board A col 54i (bottom half) → Board A bottom blue rail (GND).

**Step 105.** Jumper (yellow): Board B col 4i (bottom half) → Board A col 49j (bottom half).

**Step 106.** Jumper (white): Board A col 51j (bottom half) → Board B col 26j (bottom half).

**Step 107.** Jumper (grey): Board A col 52j (bottom half) → Board B col 41a (top half).


**Step 108.** **Checkpoint D.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage D):

| Where | Expect | If not |
|---|---|---|
| USB only: A col 36 top (3V3D) | 3.30 V (3.20–3.40) | 0: Seed not seated / USB cable charge-only |
| USB only: A col 53 top and every bottom red rail (3V3A) | 3.30 V | 0 on the rails: jumper A col 53 → bottom red rail |
| USB only: B col 5 bottom (SEED_IN node) and B col 4 top (VMID) | 1.65 V (1.55–1.75) | 0: 3V3A not reaching board B |
| + 9 V plugged: A col 35 top (pin 39) | 8.5 V | jumper from A col 24 |
| 9 V current | 0.10–0.25 A | > 0.4 A: stop |
| pass-through, tone in, **bypass** (tap A col 34 bottom = Seed pin 1 to GND for a moment with a jumper — that is footswitch 1; a tap under ½ s toggles bypass, a 1 s hold opens the tuner page instead): AC at A col 51 bottom (Seed pin 18) | **≈ 0.91 × V_in** (Seed datasheet levels); 1.16× or 1.10× = other codec full-scale cases, both fine — write down which | 0: codec not running (serial log `cpu 0%`), see bring-up 1.2; wobbling: not in bypass |
| DC at A col 51 bottom, no tone | ≈ 0 V (< 0.1) | 1.6 V: Seed3 output not AC-coupled — harmless, C23 handles it |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe D1](assembly/img/probe_D_1.png) **D1** · DC V 20 · USB only — USB only: A col 36 top (3V3D) | ![probe D2](assembly/img/probe_D_2.png) **D2** · DC V 20 · USB only — USB only: A col 53 top and every bottom red rail (3V3A) |
| ![probe D3](assembly/img/probe_D_3.png) **D3** · DC V 20 · USB only — USB only: B col 5 bottom (SEED_IN node) and B col 4 top (VMID) | ![probe D4](assembly/img/probe_D_4.png) **D4** · DC V 20 · 9 V on — + 9 V plugged: A col 35 top (pin 39) |
| ![probe D5](assembly/img/probe_D_5.png) **D5** · A 200 m — meter in series · 9 V on — 9 V current | ![probe D6](assembly/img/probe_D_6.png) **D6** · AC V 2 · 9 V on — pass-through, tone in, **bypass** (tap A col 34 bottom = Seed pin 1 to GND for a moment with a jumper — that is footswitch 1; a tap under ½ s toggles bypass, a 1 s hold opens the tuner page instead): AC at A col 51 bottom (Seed pin 18) |
| ![probe D7](assembly/img/probe_D_7.png) **D7** · DC V 20 · 9 V on — DC at A col 51 bottom, no tone |  |



### Stage E — Output buffer(s) (Board B)


Output jack L: tip lug → white → B col 40 bottom; sleeve → black → bottom GND rail. The R channel (C32, R27–R30, C34, jack J3) is optional; its steps are marked and can be skipped for a mono pedal.


![stage E](assembly/img/bb_stageE_B.png)


**Step 109.** **C23** 10u/50V — Board B: col 27j → col 26j — **+ leg (the longer one) in col 27**, − leg (stripe side) in col 26. + at op-amp side.

**Step 110.** **R9** 10kΩ (brown-black-black-red-brown) — Board B: col 27i → col 31i. inverting input R.

**Step 111.** **R10** 10kΩ (brown-black-black-red-brown) — Board B: col 31j → col 35j. feedback, gain -1.

**Step 112.** **R11** 100 Ω (brown-black-black-black-brown) — Board B: col 35i → col 39i. output series (1k fallback).

**Step 113.** **C25** 10u/50V — Board B: col 39j → col 40j — **+ leg (the longer one) in col 39**, − leg (stripe side) in col 40. + at op-amp side.

**Step 114.** **R12** 10kΩ (brown-black-black-red-brown) — Board B: col 40i → col 44i. jack pull-down; 10k (was 100k) so the bias power-up ramp is differentiated away (review 2026-12-31).

**Step 115.** **C32** 10u/50V — Board B: col 42a → col 41a — **+ leg (the longer one) in col 42**, − leg (stripe side) in col 41. + at op-amp side (stereo option).

**Step 116.** **R27** 10kΩ (brown-black-black-red-brown) — Board B: col 42b → col 46b. .

**Step 117.** **R28** 10kΩ (brown-black-black-red-brown) — Board B: col 46a → col 50a. .

**Step 118.** **R29** 100 Ω (brown-black-black-black-brown) — Board B: col 50b → col 54b. output series (1k fallback).

**Step 119.** **C34** 10u/50V — Board B: col 54a → col 55a — **+ leg (the longer one) in col 54**, − leg (stripe side) in col 55. + at op-amp side.

**Step 120.** **R30** 10kΩ (brown-black-black-red-brown) — Board B: col 55b → col 59b. jack pull-down; 10k (was 100k), see R12.

**Step 121.** Jumper (blue): Board B col 30j (bottom half) → Board B col 35h (bottom half).

**Step 122.** Jumper (black): Board B col 44j (bottom half) → Board B bottom blue rail (GND).

**Step 123.** Jumper (blue): Board B col 31a (top half) → Board B col 50c (top half).

**Step 124.** Jumper (violet): Board B col 32a (top half) → Board B col 46c (top half).

**Step 125.** Jumper (black): Board B col 59a (top half) → Board B top blue rail (GND).

**Step 126.** Wire (white): J2 1/4in TS OUT L **tip** → Board B col 40h (bottom half).

**Step 127.** Wire (black): J2 1/4in TS OUT L **sleeve** → Board B bottom blue rail (GND).

**Step 128.** Wire (grey): J3 1/4in TS OUT R **tip** → Board B col 55c (top half).

**Step 129.** Wire (black): J3 1/4in TS OUT R **sleeve** → Board B top blue rail (GND).


**Step 130.** **Checkpoint E.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage E):

| Where | Expect | If not |
|---|---|---|
| B col 30 row f (U2 pin 1), DC | 4.30 V ± 0.1 | far off: jumper col 30 → col 35 (R10 feedback) |
| B col 40 bottom (jack tip), DC | 0.00 V (< 0.05 within a second of power-up) | 4.3 V: C25 in the wrong columns; slow to settle: R12 is 100 k instead of 10 k |
| jack tip, AC, tone in, bypass | 0.98 × the pin-18 reading (≈ 0.89 × V_in) | 0: C23/R9; half: R12 in the wrong column |
| B col 55 top (jack R tip), AC | ≈ same as L | — |
| amp on OUT L | dry guitar in bypass, echoes with Delay | hum: jack sleeve wire |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe E1](assembly/img/probe_E_1.png) **E1** · DC V 20 · 9 V on — B col 30 row f (U2 pin 1), DC | ![probe E2](assembly/img/probe_E_2.png) **E2** · DC V 20 · 9 V on — B col 40 bottom (jack tip), DC |
| ![probe E3](assembly/img/probe_E_3.png) **E3** · AC V 2 · 9 V on — jack tip, AC, tone in, bypass | ![probe E4](assembly/img/probe_E_4.png) **E4** · AC V 2 · 9 V on — B col 55 top (jack R tip), AC |

No picture for: E5 (amp on OUT L) — nothing to probe, just look/touch.




### Stage F — Pots, footswitches, encoder, LEDs, expression (Boards A + C)


All of this works on USB power alone. Pot lugs, looking at the back of the pot with the shaft toward you: 1 (left) → black → GND rail, 2 (middle, wiper) → green → the knob column, 3 (right) → orange → +3V3A rail. LED long leg = anode → the resistor; short leg → GND. Knob readings show on the OLED after stage G (or on the firmware's serial log).


![stage F](assembly/img/bb_stageF_C.png)


![stage F](assembly/img/bb_stageF_A.png)


**Step 131.** **C28** 100n — Board C: col 25a → col 27a. film, knob 1 wiper to GND.

**Step 132.** **C29** 100n — Board C: col 29a → col 31a. film, knob 2 wiper to GND.

**Step 133.** **C30** 100n — Board C: col 25j → col 27j. film, knob 3 wiper to GND.

**Step 134.** **C31** 100n — Board C: col 29j → col 31j. film, knob 4 wiper to GND.

**Step 135.** **R18** 680 Ω (blue-grey-black-black-brown) — Board C: col 12j → col 16j. red LED series, 1.9 mA (1k on hand = 1.3 mA).

**Step 136.** **R19** 220 Ω (red-red-black-black-brown) — Board C: col 18j → col 22j. blue LED series, 2.0 mA (1k on hand = 0.45 mA, dim).

**Step 137.** **R22** 10kΩ (brown-black-black-red-brown) — Board C: col 36a → col 40a. tip series.

**Step 138.** **R23** 1MΩ (brown-black-black-yellow-brown) — Board C: col 44b → col 40b. tip pull-up.

**Step 139.** **C16** 100n — Board C: col 40c → col 42c. ceramic, ADC reservoir.

**Step 140.** **R24** 1kΩ (brown-black-black-brown-brown) — Board C: col 40j → col 36j. ring supply, current limit.

**Step 141.** **R25** 10kΩ (brown-black-black-red-brown) — Board C: col 36i → col 32i. ring sense series.

**Step 142.** **C17** 100n — Board C: col 32j → col 34j. ceramic, ADC reservoir.

**Step 143.** Jumper (green): Board C col 25b (top half) → Board A col 52a (top half).

**Step 144.** Jumper (green): Board C col 29b (top half) → Board A col 51a (top half).

**Step 145.** Jumper (green): Board C col 25i (bottom half) → Board A col 50a (top half).

**Step 146.** Jumper (green): Board C col 29i (bottom half) → Board A col 49a (top half).

**Step 147.** Jumper (black): Board C col 27b (top half) → Board C top blue rail (GND).

**Step 148.** Jumper (black): Board C col 31b (top half) → Board C top blue rail (GND).

**Step 149.** Jumper (black): Board C col 27i (bottom half) → Board C bottom blue rail (GND).

**Step 150.** Jumper (black): Board C col 31i (bottom half) → Board C bottom blue rail (GND).

**Step 151.** Jumper (blue): Board C col 12i (bottom half) → Board A col 36j (bottom half).

**Step 152.** Jumper (blue): Board C col 18i (bottom half) → Board A col 37j (bottom half).

**Step 153.** Jumper (yellow): Board C col 40d (top half) → Board A col 48a (top half).

**Step 154.** Jumper (yellow): Board C col 32h (bottom half) → Board A col 47a (top half).

**Step 155.** Jumper (orange): Board C col 44a (top half) → Board C top red rail (+3V3A).

**Step 156.** Jumper (black): Board C col 42a (top half) → Board C top blue rail (GND).

**Step 157.** Jumper (orange): Board C col 40i (bottom half) → Board C bottom red rail (+3V3A).

**Step 158.** Jumper (black): Board C col 34i (bottom half) → Board C bottom blue rail (GND).

**Step 159.** Wire (green): RV1 B10K **lug 2** → Board C col 25c (top half).

**Step 160.** Wire (orange): RV1 B10K **lug 3** → Board C top red rail (+3V3A).

**Step 161.** Wire (black): RV1 B10K **lug 1** → Board C top blue rail (GND).

**Step 162.** Wire (green): RV2 B10K **lug 2** → Board C col 29c (top half).

**Step 163.** Wire (orange): RV2 B10K **lug 3** → Board C top red rail (+3V3A).

**Step 164.** Wire (black): RV2 B10K **lug 1** → Board C top blue rail (GND).

**Step 165.** Wire (green): RV3 B10K **lug 2** → Board C col 25h (bottom half).

**Step 166.** Wire (orange): RV3 B10K **lug 3** → Board C bottom red rail (+3V3A).

**Step 167.** Wire (black): RV3 B10K **lug 1** → Board C bottom blue rail (GND).

**Step 168.** Wire (green): RV4 B10K **lug 2** → Board C col 29h (bottom half).

**Step 169.** Wire (orange): RV4 B10K **lug 3** → Board C bottom red rail (+3V3A).

**Step 170.** Wire (black): RV4 B10K **lug 1** → Board C bottom blue rail (GND).

**Step 171.** Wire (blue): SW1 FOOTSW 1 **1** → Board A col 34j (bottom half).

**Step 172.** Wire (black): SW1 FOOTSW 1 **2** → Board A bottom blue rail (GND).

**Step 173.** Wire (blue): SW2 FOOTSW 2 **1** → Board A col 35j (bottom half).

**Step 174.** Wire (black): SW2 FOOTSW 2 **2** → Board A bottom blue rail (GND).

**Step 175.** Wire (green): ENC1 EC11 **A** → Board A col 38j (bottom half).

**Step 176.** Wire (green): ENC1 EC11 **B** → Board A col 39j (bottom half).

**Step 177.** Wire (black): ENC1 EC11 **C (common, middle of the 3)** → Board A bottom blue rail (GND).

**Step 178.** Wire (blue): ENC1 EC11 **switch 1** → Board A col 40j (bottom half).

**Step 179.** Wire (black): ENC1 EC11 **switch 2** → Board A bottom blue rail (GND).

**Step 180.** Wire (red): D6 RED 5mm **anode (long leg)** → Board C col 16i (bottom half).

**Step 181.** Wire (black): D6 RED 5mm **cathode (short leg)** → Board C bottom blue rail (GND).

**Step 182.** Wire (blue): D7 BLUE 5mm **anode (long leg)** → Board C col 22i (bottom half).

**Step 183.** Wire (black): D7 BLUE 5mm **cathode (short leg)** → Board C bottom blue rail (GND).

**Step 184.** Wire (yellow): J5 1/4in TRS EXP **tip** → Board C col 36b (top half).

**Step 185.** Wire (orange): J5 1/4in TRS EXP **ring** → Board C col 36h (bottom half).

**Step 186.** Wire (black): J5 1/4in TRS EXP **sleeve** → Board C top blue rail (GND).


**Step 187.** **Checkpoint F.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage F):

| Where | Expect | If not |
|---|---|---|
| knob column (C col 25 top / 29 top / 25 bottom / 29 bottom), knob anticlockwise → clockwise | 0.00 → 3.30 V | reversed: swap the pot's two end wires |
| A col 34 / 35 bottom (footswitch 1 / 2) | 3.3 V released, 0 V pressed | always 0: wrong lug pair |
| A cols 38, 39 bottom (encoder A, B) | 3.3 V, flickers while turning | stuck: common lug not on GND |
| A col 40 bottom (encoder push) | 3.3 V / 0 pressed | — |
| across R18 (C col 12 ↔ 16 bottom) with LED 1 lit | 1.3 V (680 Ω → 1.9 mA; 1 kΩ → 1.3 mA) | LED dark: legs swapped |
| across R19 with LED 2 lit | 0.45 V (220 Ω → 2.0 mA) | — |
| C col 40 top (EXP tip), nothing plugged | 3.30 V | 0: R23 |
| C col 32 bottom (EXP ring), nothing / TS plug / 10 k pedal | 3.30 / 0 / 3.00 V | 3.3 with a pedal: ring not wired |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe F1](assembly/img/probe_F_1.png) **F1** · DC V 20 · USB only — knob column (C col 25 top / 29 top / 25 bottom / 29 bottom), knob anticlockwise → clockwise | ![probe F2](assembly/img/probe_F_2.png) **F2** · DC V 20 · USB only — A col 34 / 35 bottom (footswitch 1 / 2) |
| ![probe F3](assembly/img/probe_F_3.png) **F3** · DC V 20 · USB only — A cols 38, 39 bottom (encoder A, B) | ![probe F4](assembly/img/probe_F_4.png) **F4** · DC V 20 · USB only — A col 40 bottom (encoder push) |
| ![probe F5](assembly/img/probe_F_5.png) **F5** · DC V 20 · USB only — across R18 (C col 12 ↔ 16 bottom) with LED 1 lit | ![probe F6](assembly/img/probe_F_6.png) **F6** · DC V 20 · USB only — across R19 with LED 2 lit |
| ![probe F7](assembly/img/probe_F_7.png) **F7** · DC V 20 · USB only — C col 40 top (EXP tip), nothing plugged | ![probe F8](assembly/img/probe_F_8.png) **F8** · DC V 20 · USB only — C col 32 bottom (EXP ring), nothing / TS plug / 10 k pedal |



### Stage G — OLED (Board A)


Wire the module **by the names printed on it** (GND, VCC, SCK or D0, SDA or D1, RES, DC, CS); the physical order differs between modules. Works on USB power alone.


![stage G](assembly/img/bb_stageG_A.png)


**Step 188.** **C10** 47u/25V — Board A: col 28a → col 29a — **+ leg (the longer one) in col 28**, − leg (stripe side) in col 29. OLED supply bulk, at the OLED header.

**Step 189.** **C11** 100n — Board A: col 28b → col 29b. ceramic at OLED header.

**Step 190.** Jumper (orange): Board A col 36a (top half) → Board A col 28c (top half).

**Step 191.** Jumper (black): Board A col 29c (top half) → Board A top blue rail (GND).

**Step 192.** Wire (black): J6 OLED 2.42in SSD1309 **GND** → Board A col 29d (top half).

**Step 193.** Wire (orange): J6 OLED 2.42in SSD1309 **VCC** → Board A col 28d (top half).

**Step 194.** Wire (yellow): J6 OLED 2.42in SSD1309 **SCK** → Board A col 42j (bottom half).

**Step 195.** Wire (blue): J6 OLED 2.42in SSD1309 **SDA** → Board A col 44j (bottom half).

**Step 196.** Wire (white): J6 OLED 2.42in SSD1309 **RES** → Board A col 45j (bottom half).

**Step 197.** Wire (green): J6 OLED 2.42in SSD1309 **DC** → Board A col 43j (bottom half).

**Step 198.** Wire (grey): J6 OLED 2.42in SSD1309 **CS** → Board A col 41j (bottom half).


**Step 199.** **Checkpoint G.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage G):

| Where | Expect | If not |
|---|---|---|
| OLED VCC pin | 3.30 V (3.20–3.40), also with the screen all-white | sagging: move VCC to the +5V rail (A col 11) and report it |
| screen | home screen within 1 s of reset (`HARDWARE-BRINGUP.md` 4.1) | blank: RES must be on pin 12 (A col 45 bottom), DC on pin 10 (A col 43 bottom); module strapped to I²C — check its solder jumpers |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe G1](assembly/img/probe_G_1.png) **G1** · DC V 20 · USB only — OLED VCC pin |  |

No picture for: G2 (screen) — nothing to probe, just look/touch.




### Stage H — ESP32-C3 and the UART cross-wiring (Boards A + C)


The ESP32-C3 Super Mini straddles board C columns 2–9 with its USB-C pointing **left** (it overhangs the board edge — fine). Pin names on the diagram assume the common Super Mini layout: check them against the silkscreen on yours before powering. **Do the resistance checks before powering.**


![stage H](assembly/img/bb_stageH_C.png)


![stage H](assembly/img/bb_stageH_A.png)


**Step 200.** **A2 ESP32-C3 Super Mini** — Board C, columns 2–9, pins in rows d and h. ESP32-C3 Super Mini (USB to the LEFT).

**Step 201.** **R20** 1kΩ (brown-black-black-brown-brown) — Board C: col 12a → col 16a. Seed3 TX -> ESP32 GPIO4 series.

**Step 202.** **R21** 1kΩ (brown-black-black-brown-brown) — Board C: col 18a → col 22a. ESP32 GPIO5 -> Seed3 RX series.

**Step 203.** Jumper (red): Board A col 18d (top half) → Board C col 2j (bottom half).

**Step 204.** Jumper (black): Board C col 3j (bottom half) → Board C bottom blue rail (GND).

**Step 205.** Jumper (blue): Board A col 47j (bottom half) → Board C col 12b (top half).

**Step 206.** Jumper (blue): Board C col 16b (top half) → Board C col 5j (bottom half).

**Step 207.** Jumper (white): Board C col 2a (top half) → Board C col 18b (top half).

**Step 208.** Jumper (white): Board C col 22b (top half) → Board A col 48j (bottom half).


**Step 209.** **Checkpoint H.** Measure (black probe on a GND rail unless stated; full tables and reasoning in BREADBOARD.md stage H):

| Probe pair / point | Expect | If not |
|---|---|---|
| power off: Seed pin 14 (A col 47 bottom) ↔ ESP GPIO4 (C col 5 bottom) | ≈ 1.0 kΩ | OL: jumper missing |
| power off: Seed pin 15 (A col 48 bottom) ↔ ESP GPIO5 (C col 2 top) | ≈ 1.0 kΩ | — |
| power off: Seed pin 14 ↔ ESP GPIO5 | OL | 1 kΩ: TX→TX — swap at the ESP end |
| power on: ESP 5V pin (C col 2 bottom) | 4.7 V (4.5–4.9) | — |
| ESP 3V3 pin (C col 4 bottom) | 3.30 V | 0: module dead |
| GPIO4 and GPIO5, both boards running, idle | ≈ 3.3 V each | 0 on one side: that firmware is not on UART1 pins 4/5 |
| phone, nRF Connect | `BTPedal-xxxx`, `PING` → `PONG` (`HARDWARE-BRINGUP.md` 5.x) | — |


Where the probes go, row by row (red = red probe, black = black probe; the badge is the meter mode and the power state; a probe drawn on a wire end means the flying lead to that panel part):

| | |
|---|---|
| ![probe H1](assembly/img/probe_H_1.png) **H1** · Ω 2M · power off — power off: Seed pin 14 (A col 47 bottom) ↔ ESP GPIO4 (C col 5 bottom) | ![probe H2](assembly/img/probe_H_2.png) **H2** · Ω 2M · power off — power off: Seed pin 15 (A col 48 bottom) ↔ ESP GPIO5 (C col 2 top) |
| ![probe H3](assembly/img/probe_H_3.png) **H3** · Ω 2M · power off — power off: Seed pin 14 ↔ ESP GPIO5 | ![probe H4](assembly/img/probe_H_4.png) **H4** · DC V 20 · 9 V on — power on: ESP 5V pin (C col 2 bottom) |
| ![probe H5](assembly/img/probe_H_5.png) **H5** · DC V 20 · 9 V on — ESP 3V3 pin (C col 4 bottom) | ![probe H6](assembly/img/probe_H_6.png) **H6** · DC V 20 · 9 V on — GPIO4 and GPIO5, both boards running, idle |

No picture for: H7 (phone, nRF Connect) — nothing to probe, just look/touch.




### Play test — the breadboard is the whole pedal


The three breadboards are the whole pedal: everything the boxed version does can be played and checked now, before any soldering. **Power-up order:** 9 V first (the first time on a bench supply at 9.0 V with the current limit at ~300 mA, then the wall adapter), wait for the OLED home screen, then switch the amp on with its volume low and bring it up. Guitar into J1, J2 into the amp, both jacks on **leads of 15 cm or less** to the breadboard. **Expect more hum and hiss than the finished pedal**: the breadboard has no metal box around it, the jumpers and the jack wires are unshielded antennas, and the ground is a chain of rail jumpers instead of a solid plane — the perfboard in the enclosure fixes all three. A steady low hum that drops when you touch the guitar strings is normal here; a loud buzz that changes when you move the jack leads means a sleeve wire is off. **Laptop plugged in while you play = extra hum**: its USB ground meets the pedal's audio ground (and the amp's mains earth) — a ground loop, not a fault. Flash, then unplug the USB before judging the sound.


| Do | Expect | If not → where to look |
|---|---|---|
| Red LED off (bypass) — play | Dry guitar, unchanged, no echo. | Stage D (pass-through) and stages C / E (buffers); bring-up 1.1 |
| Red LED on, slot A = Delay (factory default) — play a note | The note plus an echo about 350 ms later, fading over a few repeats. | Stage D / E; bring-up 1.2 (`cpu 0%` in the log = codec not running) |
| Encoder: push, turn to **Tremolo**, push — strum a chord | The volume pulses about five times a second. | List does not move: stage F (encoder); nothing on screen: stage G (OLED) |
| Same for **Reverb** — stop a chord dead | A room-sized tail hangs on for a second or two. | Stage D / E |
| Same for **Overdrive** — dig in | Louder and crunchy, sustains; cleans up when you roll the guitar volume back. | Stage C (input level, R6); if it is harsh even when clean: STATUS.md note on omitting R6 |
| Same for **Chorus** — hold a chord | A gentle shimmer / slight detune, like two guitars. | Stage D / E |
| Back to **Delay**; sweep knobs 1–4 one at a time | Knob 1 Time, 2 Feedback, 3 Mix, 4 Tone each change the sound and the OLED bar follows the knob, with no flicker when you let go. | Stage F (pots, 100 nF caps); bring-up 3.1–3.3; reversed knob: swap its two end wires |
| Left footswitch | Bypass toggles; the red LED is lit when the effect is in. | Stage F (SW1, D6, R18); bring-up 2.1 |
| Right footswitch: tap four times at a steady beat (Delay or Tremolo loaded) | The blue LED blinks at your tempo and the echo spacing / tremolo speed follows it. | Stage F (SW2, D7, R19); bring-up 2.2 |
| Hold the right footswitch for 1 s | Slot B toggles on/off (OLED B badge); nothing audible yet while B is empty. | bring-up 2.3 |
| Phone: connect in the app over BLE, open **Console**, send `PING` | `PONG`, the OLED shows the Bluetooth icon, the ESP32's own LED is on. | Stage H (ESP32 power, UART 1 kΩ cross-wiring); bring-up 5.1–5.2 |
| App: load **Reverb** into slot B; in Settings set the footswitch mode to **AB** | Delay into Reverb. Left switch now toggles A, right toggles B, each LED follows its slot. | `EV FX`/`EV SWMODE` missing in the Console: stage H link; protocol/PROTOCOL.md modes; bring-up 5.3 |
| Expression pedal into the TRS jack (skip if you have none); or a TS lead with a momentary switch tip–sleeve | App/Console `KNOBS?` 5th value sweeps 0 → 1000; the TS switch acts as tap tempo. | Stage F (J5, R22–R25, C16/C17); bring-up 3.4–3.5 |
| App Library: upload **WobbleVerb** to slot B (or the Console sequence in bring-up §6) | `OK COMMIT …`, B shows *WobbleVerb*, and you hear a slow-wobbling reverb. | bring-up §6; `ERR` lines = link or firmware, not wiring |
| Unplug the 9 V for 5 s, plug it back in | The same effects, footswitch mode and knob maps come back by themselves. | bring-up 5.4 (settings save 2 s after a change); if not, report it to the firmware agent — it is not a wiring fault |



### Finished breadboards

![A](assembly/img/bb_final_A.png)
![B](assembly/img/bb_final_B.png)
![C](assembly/img/bb_final_C.png)



## Part 2 — perfboard


Only start this after the breadboard passes stage H: the perfboard is the breadboard made permanent, part for part. Board orientation: row A = rear wall (DC jack side), row X = front (footswitches), column 1 = left wall (output jacks, Seed3 USB-C), column 30 = right wall (input jack). Coordinates are "column + row", e.g. 24C = column 24, row C. PERFBOARD.md has the zone reasoning and the full wire list.


![zones](assembly/img/pb_zones.png)
![top](assembly/img/pb_top.png)
![bottom](assembly/img/pb_bottom.png)


**Step 210.** **Prepare the board.** Decide which face is the top (component side) and mark row A / column 1 with a permanent marker on both faces (on the bottom face column 1 is on the *right*). Drill the four Ø3.2 mm standoff holes 4 mm in from each corner (the enclosure's printed Ø8 posts match that), unless your board already has mounting holes — then tell the enclosure agent their positions. The Ø8 post tops reach to 8 mm from each edge: the pads at 30A and 30X (ends of the GND bus) are 4.5 mm from the post centres, so keep their solder joints low, or trim the bus to end at column 29 if a joint touches a post. Clean the copper with isopropyl alcohol.

**Step 211.** **Sockets.** Cut the female header strip into two 1×20 pieces (score with a knife at the 21st position and snap; you lose one position per cut), two 1×8 pieces and, if the OLED needs it, one 1×7. Place the two 1×20 strips in holes 6R…25R and 6X…25X. Plug the Seed3 into them *before* soldering so they stay parallel, solder one end pin of each strip, check they sit flat, solder the rest, then unplug the Seed3. Same for the ESP32's two 1×8 strips in column 2 rows B…I and column 8 rows B…I (ESP plugged in while soldering), and for the two DIP-8 sockets: U1 pins in 26I 27I 28I 29I / 26L 27L 28L 29L, U2 in 10I…13I / 10L…13L, notch (the little cut-out at one short end) toward column 1 — the lower-numbered column end.

**Step 212.** **Buses.** On the bottom face, lay bare 0.6 mm wire along these runs and solder it to every pad it crosses: GND row A cols 9–30; GND row G cols 9–30; GND column 19 rows H–Q; GND column 30 rows H–P and U–X; GND column 5 rows S–X; GND row X cols 26–30; +9V row F cols 9–30; +3V3A row Q cols 25–26; +3V3A row E cols 9–16. Tack one end, pull the wire straight with pliers, solder along. Then with the meter: every GND run OL to the +9V run and to the 3V3A runs (they are joined only later by the link wires).

**Step 213.** **Flat resistors.** Insert each at its two holes (table below), bend the leads outward 30° on the bottom, solder, trim. Measure the value before inserting. (R31, the 1 MΩ tip bleed at 30R–30U, is new since the design review; R12/R30 are now 10 kΩ, not 100 kΩ.)

**Step 214.** **Diodes** D1 and D3 (1N5817, black body, white band) and D2, D4, D5 (1N4148, glass, black band): the band goes at the pin-1 hole of the table.

**Step 215.** **Standing resistors** (R3, R5, R10, R11, R12, R13, R23, R24, R28, R29, R30): body vertical in the first hole, the other lead bent over the top and down into the neighbouring hole. **Exception — R23 (15E–15D) sits under the DC jack body**, which leaves only 9 mm of headroom there (columns 13–18, rows A–G): fit R23 as a hairpin lying flat (body horizontal 2 mm above the board, lead folded back down into the neighbouring hole) and keep everything else in that patch under 9 mm tall (the ceramics and diodes there are).

**Step 216.** **Ceramic and film capacitors** (no polarity): C2, C3, C5, C7, C9, C11, C13, C14, C16, C17, C20, C27, C28–C31.

**Step 217.** **Electrolytics**: + leg (long) in the pin-1 hole, striped − leg in the pin-2 hole. C22, C23, C25, C32, C34 have their + toward the op-amp side; C1, C4, C6, C8, C10, C12, C15, C26 have − on a GND pad. Double-check each against the table — a reversed 10 µF across 5 V will not explode, but a reversed C1 on 9 V may.

**Step 218.** **Ferrite beads** FB1 (4O–4S) and FB2 (30E–30B): no polarity.

**Step 219.** **7805**: with the printed face toward you (toward the front, row X) and the metal tab at the back (toward row A), the legs are IN–GND–OUT left to right — they go into **24C (IN), 25C (GND), 26C (OUT)**. Body upright, heatsink clipped on, fins vertical. Solder, then **before plugging any IC in**, apply 9 V to the DC pads (sleeve wire 18E, centre wire 18A): expect 8.6 V on row F, 5.00 V at 28C, 4.7 V at 25B, 0 V on every GND bus.


Placement table (also in PERFBOARD.md):

| Ref | Value | Pin 1 hole | Pin 2 hole | Mount | Note |
|---|---|---|---|---|---|
| C1 | 100u/25V | 22B | 22A | flat | pin 1 = + (long leg); stripe = pin 2 9 V bulk |
| C2 | 100n | 17E | 17G | flat |  ceramic, across the DC jack |
| C3 | 100n | 22D | 20D | flat |  ceramic at 7805 IN |
| C4 | 100u/25V | 28C | 28D | flat | pin 1 = + (long leg); stripe = pin 2 5 V bulk |
| C5 | 100n | 28E | 28G | flat |  ceramic at 7805 OUT |
| C6 | 100u/25V | 9I | 9H | flat | pin 1 = + (long leg); stripe = pin 2 ESP32 TX-burst reservoir |
| C7 | 100n | 7J | 7L | flat |  ceramic at ESP32 5V pin |
| C8 | 47u/25V | 3S | 3T | flat | pin 1 = + (long leg); stripe = pin 2 Seed3 VIN bulk |
| C9 | 100n | 2S | 2U | flat |  ceramic at Seed3 VIN |
| C10 | 47u/25V | 1P | 1Q | flat | pin 1 = + (long leg); stripe = pin 2 OLED supply bulk, at the OLED header |
| C11 | 100n | 2P | 2R | flat |  ceramic at OLED header |
| C12 | 47u/25V | 20H | 20G | flat | pin 1 = + (long leg); stripe = pin 2 analog +9 V rail bulk, near the TL072s |
| C13 | 100n | 25H | 25J | flat |  film, across U1 pins 8-4 |
| C14 | 100n | 9J | 9L | flat |  film, across U2 pins 8-4 |
| C15 | 100u/25V | 24O | 23O | flat | pin 1 = + (long leg); stripe = pin 2 VBIAS_IN filter |
| C16 | 100n | 14C | 14A | flat |  ceramic, ADC reservoir |
| C17 | 100n | 16D | 18D | flat |  ceramic, ADC reservoir |
| C20 | 100n | 30Q | 28Q | flat |  film, input coupling |
| C22 | 10u/50V | 26N | 26O | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| C23 | 10u/50V | 14O | 14P | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| C25 | 10u/50V | 10P | 11P | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| C26 | 100u/25V | 17J | 17K | flat | pin 1 = + (long leg); stripe = pin 2 VBIAS_OUT filter |
| C27 | 1u | 20K | 20M | flat |  film, VMID filter |
| C28 | 100n | 16C | 16A | flat |  film, knob 1 wiper to GND |
| C29 | 100n | 17C | 17A | flat |  film, knob 2 wiper to GND |
| C30 | 100n | 18C | 18A | flat |  film, knob 3 wiper to GND |
| C31 | 100n | 10B | 12B | flat |  film, knob 4 wiper to GND |
| C32 | 10u/50V | 15N | 15O | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side (stereo option) |
| C34 | 10u/50V | 16H | 16I | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| D1 | 1N5817 | 22E | 18E | flat | band (cathode) at pin 1 hole reverse-polarity series diode |
| D2 | 1N4148 | 23E | 27E | flat | band (cathode) at pin 1 hole 7805 reverse-current protection (OUT->IN) |
| D3 | 1N5817 | 25B | 29B | flat | band (cathode) at pin 1 hole blocks USB back-feed into the 5 V rail |
| D4 | 1N4148 | 21M | 21P | flat | band (cathode) at pin 1 hole clamp to 3V3A |
| D5 | 1N4148 | 22Q | 19Q | flat | band (cathode) at pin 1 hole clamp to GND |
| FB1 | 76R@100MHz | 4O | 4S | flat |  bead to Seed3 VIN |
| FB2 | 76R@100MHz | 30E | 30B | flat |  bead to ESP32 branch |
| R1 | 10k (brown-black-black-red-brown) | 23F | 23J | flat |  VBIAS_IN divider top (with R26) |
| R2 | 22k (red-red-black-red-brown) | 25N | 25K | flat |  VBIAS_IN divider bottom -> 5.15 V |
| R3 | 1M (brown-black-black-yellow-brown) | 29P | 29O | standing (one lead folded over the top) |  input bias; Zin = R31 || R3 = 500k |
| R4 | 1k (brown-black-black-brown-brown) | 28P | 28M | flat |  gate series |
| R5 | 4.7k (yellow-violet-black-brown-brown) | 26M | 27M | standing (one lead folded over the top) |  feedback |
| R6 | 22k (red-red-black-red-brown) | 27N | 27Q | flat |  gain set: G = 1 + 4.7k/22k = 1.21; omit for unity |
| R7 | 1k (brown-black-black-brown-brown) | 26P | 22P | flat |  series into the Seed3 |
| R8 | 100k (brown-black-black-orange-brown) | 22O | 22K | flat |  Seed pin DC reference (1.65 V) |
| R9 | 10k (brown-black-black-red-brown) | 14N | 11N | flat |  inverting input R |
| R10 | 10k (brown-black-black-red-brown) | 10M | 11M | standing (one lead folded over the top) |  feedback, gain -1 |
| R11 | 100R (brown-black-black-black-brown) | 10N | 10O | standing (one lead folded over the top) |  output series (1k fallback) |
| R12 | 10k (brown-black-black-red-brown) | 12P | 13P | standing (one lead folded over the top) |  jack pull-down; 10k (was 100k) so the bias power-up ramp is differentiated away (review 2026-12-31) |
| R13 | 10k (brown-black-black-red-brown) | 20O | 20P | standing (one lead folded over the top) |  mutes the unused Audio In R |
| R14 | 22k (red-red-black-red-brown) | 18F | 18J | flat |  VBIAS_OUT divider top |
| R15 | 22k (red-red-black-red-brown) | 16J | 16N | flat |  VBIAS_OUT divider bottom -> 4.3 V |
| R16 | 100k (brown-black-black-orange-brown) | 21H | 21K | flat |  VMID divider |
| R17 | 100k (brown-black-black-orange-brown) | 23K | 23N | flat |  VMID divider |
| R18 | 680R (blue-grey-black-black-brown) | 1J | 1N | flat |  red LED series, 1.9 mA (1k on hand = 1.3 mA) |
| R19 | 220R (red-red-black-black-brown) | 2J | 2N | flat |  blue LED series, 2.0 mA (1k on hand = 0.45 mA, dim) |
| R20 | 1k (brown-black-black-brown-brown) | 3J | 3N | flat |  Seed3 TX -> ESP32 GPIO4 series |
| R21 | 1k (brown-black-black-brown-brown) | 4J | 4N | flat |  ESP32 GPIO5 -> Seed3 RX series |
| R22 | 10k (brown-black-black-red-brown) | 9C | 12C | flat |  tip series |
| R23 | 1M (brown-black-black-yellow-brown) | 15E | 15D | flat hairpin (body horizontal 2 mm above the board, lead folded back down) - under the DC-jack body |  tip pull-up |
| R24 | 1k (brown-black-black-brown-brown) | 9E | 9D | standing (one lead folded over the top) |  ring supply, current limit |
| R25 | 10k (brown-black-black-red-brown) | 10D | 13D | flat |  ring sense series |
| R26 | 4.7k (yellow-violet-black-brown-brown) | 24J | 24N | flat |  in series with R1 |
| R27 | 10k (brown-black-black-red-brown) | 15M | 15J | flat |   |
| R28 | 10k (brown-black-black-red-brown) | 11H | 12H | standing (one lead folded over the top) |   |
| R29 | 100R (brown-black-black-black-brown) | 14H | 15H | standing (one lead folded over the top) |  output series (1k fallback) |
| R30 | 10k (brown-black-black-red-brown) | 15I | 14I | standing (one lead folded over the top) |  jack pull-down; 10k (was 100k), see R12 |
| R31 | 1M (brown-black-black-yellow-brown) | 30R | 30U | flat |  tip bleed: keeps the unplugged tip at 0 V so plugging in does not pop (review 2026-12-31) |

Modules: Seed3 pins 40…21 in holes 6R…25R (rear row), pins 1…20 in 6X…25X (front row). ESP32-C3: col 8 rows B…I = GPIO0, GPIO1, GPIO2, GPIO3, GPIO4, 3V3, GND, 5V; col 2 rows B…I = GPIO21, GPIO20, GPIO10, GPIO9, GPIO8, GPIO7, GPIO6, GPIO5. U1: 26L 27L 28L 29L = pins 1 2 3 4, 26I 27I 28I 29I = pins 8 7 6 5. U2: 10L…13L = pins 1…4, 10I…13I = pins 8…5. U4 7805: 24C IN, 25C GND, 26C OUT.


**Step 220.** **Solder bridges and insulated wires** on the bottom face, in the order of the list below (GND first, then +9V, then 3V3A, then signal nets). A bridge = a blob of solder joining two neighbouring pads. A wire = 22 AWG solid, stripped 3 mm each end, soldered onto the pad (or onto the joint where a lead already is). Keep wires flat and short; route around the bus runs, never along them. Tick each row as you go.


| Net | From | To | How | Length (mm, straight) |
|---|---|---|---|---:|
| GND | 9A | 30A | bare bus wire | 53 |
| GND | 9G | 30G | bare bus wire | 53 |
| GND | 19H | 19Q | bare bus wire | 23 |
| GND | 30H | 30P | bare bus wire | 20 |
| GND | 30U | 30X | bare bus wire | 8 |
| GND | 5S | 5X | bare bus wire | 13 |
| GND | 26X | 30X | bare bus wire | 10 |
| GND | 21A | 21G | insulated wire | 15 |
| GND | 19G | 19H | solder bridge | 3 |
| GND | 30G | 30H | solder bridge | 3 |
| GND | 30P | 30U | insulated wire | 13 |
| GND | 9G | 5S | insulated wire | 32 |
| GND | 20D | 20G | insulated wire | 8 |
| GND | 25C | 25A | insulated wire | 5 |
| GND | 28D | 28G | insulated wire | 8 |
| GND | 9H | 9G | solder bridge | 3 |
| GND | 7L | 9G | insulated wire | 14 |
| GND | 3T | 5T | insulated wire | 5 |
| GND | 2U | 5U | insulated wire | 8 |
| GND | 1Q | 5S | insulated wire | 11 |
| GND | 2R | 5S | insulated wire | 8 |
| GND | 25J | 25G | insulated wire | 8 |
| GND | 9L | 9G | insulated wire | 13 |
| GND | 25X | 26X | solder bridge | 3 |
| GND | 6R | 5S | insulated wire | 4 |
| GND | 29L | 30L | solder bridge | 3 |
| GND | 13L | 13G | insulated wire | 13 |
| GND | 25K | 25G | insulated wire | 10 |
| GND | 23O | 19O | insulated wire | 10 |
| GND | 16N | 19N | insulated wire | 8 |
| GND | 17K | 19K | insulated wire | 5 |
| GND | 23N | 19N | insulated wire | 10 |
| GND | 20M | 19M | solder bridge | 3 |
| GND | 20P | 19P | solder bridge | 3 |
| GND | 13P | 19P | insulated wire | 15 |
| GND | 14I | 14G | insulated wire | 5 |
| GND | 12B | 12A | solder bridge | 3 |
| GND | 18D | 18G | insulated wire | 8 |
| GND | 8H | 9G | insulated wire | 4 |
| +9V | 9F | 30F | bare bus wire | 53 |
| +9V | 22E | 22F | solder bridge | 3 |
| +9V | 22B | 22F | insulated wire | 10 |
| +9V | 22D | 22F | insulated wire | 5 |
| +9V | 24C | 24F | insulated wire | 8 |
| +9V | 23E | 23F | solder bridge | 3 |
| +9V | 4O | 9F | insulated wire | 26 |
| +9V | 20H | 20F | insulated wire | 5 |
| +9V | 25H | 25F | insulated wire | 5 |
| +9V | 9J | 9F | insulated wire | 10 |
| +9V | 26I | 26F | insulated wire | 8 |
| +9V | 10I | 10F | insulated wire | 8 |
| +3V3A | 25Q | 26Q | bare bus wire | 3 |
| +3V3A | 9E | 16E | bare bus wire | 18 |
| +3V3A | 25Q | 16E | insulated wire | 38 |
| +3V3A | 25R | 25Q | solder bridge | 3 |
| +3V3A | 21H | 16E | insulated wire | 15 |
| +3V3A | 21M | 25Q | insulated wire | 14 |
| +3V3D | 1P | 2P | solder bridge | 3 |
| +3V3D | 2P | 8R | insulated wire | 16 |
| +5V | 26C | 28C | insulated wire | 5 |
| +5V | 28C | 28E | insulated wire | 5 |
| +5V | 28E | 27E | solder bridge | 3 |
| +5V | 28E | 30E | insulated wire | 5 |
| +9V_RAW | 18E | 17E | solder bridge | 3 |
| 5V_FB | 30B | 29B | solder bridge | 3 |
| CIN | 26O | 26P | solder bridge | 3 |
| ESP_5V | 25B | 9I | insulated wire | 44 |
| ESP_5V | 9I | 8I | solder bridge | 3 |
| ESP_5V | 8I | 7J | insulated wire | 4 |
| ESP_RX | 8F | 3N | insulated wire | 24 |
| ESP_TX | 2I | 4J | insulated wire | 6 |
| EXP_R | 9D | 10D | solder bridge | 3 |
| EXP_RING | 19R | 16D | insulated wire | 36 |
| EXP_RING | 16D | 13D | insulated wire | 8 |
| EXP_TIP | 20R | 15D | insulated wire | 38 |
| EXP_TIP | 15D | 14C | insulated wire | 4 |
| EXP_TIP | 14C | 12C | insulated wire | 5 |
| FB | 27L | 27M | solder bridge | 3 |
| FB | 27M | 27N | solder bridge | 3 |
| IN1 | 28Q | 28P | solder bridge | 3 |
| IN1 | 28P | 29P | solder bridge | 3 |
| INN | 11L | 10M | insulated wire | 4 |
| INN | 10M | 11N | insulated wire | 4 |
| INN_R | 12I | 11H | insulated wire | 4 |
| INN_R | 12I | 15J | insulated wire | 8 |
| INP | 28L | 28M | solder bridge | 3 |
| IN_TIP | 30Q | 30R | solder bridge | 3 |
| KNOB1 | 24R | 16C | insulated wire | 43 |
| KNOB2 | 23R | 17C | insulated wire | 41 |
| KNOB3 | 22R | 18C | insulated wire | 39 |
| KNOB4 | 21R | 10B | insulated wire | 49 |
| LED1 | 8X | 1J | insulated wire | 40 |
| LED2 | 9X | 2J | insulated wire | 40 |
| OC | 10O | 10P | solder bridge | 3 |
| OC_R | 15H | 16H | solder bridge | 3 |
| OIN | 14O | 14N | solder bridge | 3 |
| OIN_R | 15N | 15M | solder bridge | 3 |
| OUTA | 26L | 26M | solder bridge | 3 |
| OUTA | 26M | 26N | solder bridge | 3 |
| OUTB | 10L | 11M | insulated wire | 4 |
| OUTB | 11M | 10N | insulated wire | 4 |
| OUTB_R | 11I | 12H | insulated wire | 4 |
| OUTB_R | 12H | 14H | insulated wire | 5 |
| OUT_TIP_L | 11P | 12P | solder bridge | 3 |
| OUT_TIP_R | 16I | 15I | solder bridge | 3 |
| R1MID | 23J | 24J | solder bridge | 3 |
| SEED_IN_L | 21X | 22Q | insulated wire | 18 |
| SEED_IN_L | 22Q | 22P | solder bridge | 3 |
| SEED_IN_L | 22P | 22O | solder bridge | 3 |
| SEED_IN_L | 22P | 21P | solder bridge | 3 |
| SEED_IN_R | 22X | 20O | insulated wire | 23 |
| SEED_OUT_L | 23X | 14P | insulated wire | 31 |
| SEED_OUT_R | 24X | 15O | insulated wire | 32 |
| SEED_VIN | 4S | 3S | solder bridge | 3 |
| SEED_VIN | 3S | 2S | solder bridge | 3 |
| SEED_VIN | 4S | 7R | insulated wire | 8 |
| UART_RX | 20X | 4N | insulated wire | 48 |
| UART_TX | 19X | 3J | insulated wire | 54 |
| VBIAS_IN | 28I | 27I | solder bridge | 3 |
| VBIAS_IN | 28I | 29O | insulated wire | 15 |
| VBIAS_IN | 29O | 27Q | insulated wire | 7 |
| VBIAS_OUT | 12L | 13I | insulated wire | 8 |
| VBIAS_OUT | 13I | 16J | insulated wire | 8 |
| VBIAS_OUT | 16J | 17J | solder bridge | 3 |
| VBIAS_OUT | 17J | 18J | solder bridge | 3 |
| VDIV_IN | 29I | 25N | insulated wire | 16 |
| VDIV_IN | 25N | 24N | solder bridge | 3 |
| VDIV_IN | 24N | 24O | solder bridge | 3 |
| VMID | 22K | 23K | solder bridge | 3 |
| VMID | 22K | 21K | solder bridge | 3 |
| VMID | 21K | 20K | solder bridge | 3 |


**Step 221.** **Checkpoint P1 (continuity, power off, nothing plugged into the sockets).** Resistance between: +9V bus (row F) and GND bus (row A) = OL until the TL072s are in (then ≈ 20 kΩ+, falling as caps charge — no beep); 3V3A bus (25Q) to GND = OL; Seed socket pin 16 (21X) to 22P = 0 Ω, and 22P to 26P = 1.0 kΩ (R7); Seed socket pin 18 (23X) to 14P = 0 Ω; U2 socket pin 2 (11L) to 14N ≈ 10 kΩ (R9); Seed socket pin 14 (19X) to ESP socket GPIO4 (8F) ≈ 1.0 kΩ; Seed pin 15 (20X) to ESP GPIO5 (2I) ≈ 1.0 kΩ; Seed pin 14 to GPIO5 = OL; every pot pad on row E (10E 11E 12E 16E) = 0 Ω to 25Q; every GND pad on row A = 0 Ω to 5X.

**Step 222.** **Checkpoint P2 (voltages).** Plug in U1 (TLC2272, or a TL072 until it arrives) and U2 (TL072), notch toward column 1, then apply 9 V: VBIAS_IN at 27I (U1 pin 7, probe the socket pin from below) = 5.15 V (4.9–5.4); VBIAS_OUT at 18J = 4.30 V (4.1–4.6); U1 pin 1 (26L) = 5.15 V; U2 pin 1 (10L) = 4.3 V; current 10–20 mA; jack tip pads 30Q (input) and 11P (output L) = 0.00 V. Then unplug, insert the Seed3 (USB-C toward column 1) and the ESP32 (antenna toward row A), repeat the stage-D and stage-H checks of Part 1 on the corresponding pads (3V3D at 1P, 3V3A at 25Q, SEED_IN node at 22P = 1.65 V, ESP 5V pin 8I = 4.7 V).


## Part 3 — panel parts into lid and base, and the harness


Solder the wires to each panel part **before** mounting it (easier on the bench, heat-shrink on every lug), cut to the lengths in the table, and label each wire's free end with a flag of masking tape ("RV1 lug 2"). Mount the parts, route the bundles, then solder the wire ends to the board pads listed. Hole sizes and thread data (from the enclosure agent's DIMENSIONS.md — lid 4 mm with pockets, base walls 3 mm — and the parts' datasheets). Thread lengths marked TYP are typical for the part class: measure yours (enclosure MUST-MEASURE 3, 6, 8, 9, 10, 11) before trusting a tight row:


| Part | Hole | Thread / bushing | Panel it can clamp | Our panel | Mounting order (outside → inside) |
|---|---|---|---|---|---|
| Alpha 16 mm pot ×4 | 7 mm (+ Ø2.5 tab hole 8 mm from centre, or snap the tab off) | M7 × 0.75, 7 mm long | ≤ 4 mm | 2.5 mm (lid pocket) ✓ | nut, (washer), lid, lock washer, pot |
| EC11 encoder | 7 mm | M7 × 0.75, **5 mm** on most EC11s (7 mm on some) | ≤ 2.5 mm with the 5 mm bushing | 2.0–2.5 mm pocket — **measure first** | nut, lid, encoder |
| SPST footswitch ×2 | 12 mm | M12 × 1, 10–11 mm long | ≤ 6 mm | 4 mm ✓ | nut + flat washer, lid, lock washer/second nut, switch |
| 5 mm LED bezel ×2 | 8 mm | ≈ M8 × 0.75, ≈ 6 mm long | ≤ 3.5 mm | 3 mm (lid pocket) ✓ | bezel from outside, nut inside, then the LED pushed into the bezel from inside with its clip |
| 1/4" TS jack ×3, TRS ×1 | 9.5 mm (3/8") | 3/8"-32, 7–9.5 mm long depending on type | ≤ 4.5 mm (7 mm bushing) / ≤ 6 mm (Switchcraft 11) | 3 mm walls ✓ for every common bushing (≈ 4 mm of a 7 mm thread left for the nut; the enclosure's optional 1 mm inside pocket stays off — MUST-MEASURE 10) | nut, (washer), wall, jack |
| DC-099 | 12 mm (some are 11 mm — the gauge plate tells) | M12 × 0.75 or M11, ≈ 7.5 mm | ≤ 4.5 mm | 3 mm ✓ | nut, wall, jack |
| OLED 2.42" | window + 4 pilot holes | M2.5 self-tappers into the lid's pilots | — | — | glass down into the recess, screws from inside |
| USB-C panel extension J7 (flanged, SparkFun CAB-15455 / Amazon type) | rectangular cut-out + 2 holes on 18 mm centres (per DIMENSIONS.md) | 2 × M3 × 8–10 (or M2.5 self-tappers) | any — flange screws through the wall | 3 mm ✓ | flange on the wall, screws through, pigtail to the Seed3 with a loop + one zip tie |


**Step 223.** **J4, the DC jack** (rear wall, centre). Wires: red 80 mm on the SLEEVE lug, black 80 mm on the CENTRE-PIN lug, nothing on the third (switch) lug. Heat-shrink both. Before mounting, plug the adapter in and measure between the two wire ends: red probe on the red wire must read **+9 V**; if it reads −9 V, you have the lugs swapped (the lug diagram shows the usual arrangement, but jacks vary). Mount: nut outside the rear wall. Route the pair to board pads **18E** (red, +9V_RAW) and **18A** (black, GND).

![J4](assembly/img/lug_J4.png)

**Step 224.** **J1 input jack** (right wall). white 70 mm on the TIP lug, black 70 mm on the SLEEVE lug (the lug joined to the threaded bushing — confirm with the meter: bushing ↔ lug = 0 Ω). Twist the pair. Mount nut-outside with the lugs pointing toward the board. Pads: tip → **30Q**, sleeve → **30P**.

![J1](assembly/img/lug_J1.png)

**Step 225.** **J2 output L and J3 output R** (left wall; J3 optional). Same as J1 with 90 mm wires. J2: tip → **11P**, sleeve → **9G**. J3: tip → **16I**, sleeve → **13G**.

**Step 226.** **J5 expression/switch TRS jack** (rear wall, right of the vents). yellow 180 mm on TIP, brown 180 mm on RING, black 180 mm on SLEEVE. Identify tip/ring/sleeve with a TRS cable plugged in and the meter against the plug. Pads: tip → **9C**, ring → **9D**, sleeve → **9A**. Route: the jack sits at the right end of the rear wall and its pads are left of centre, so run the twisted triple along the inside of the rear wall just under the lip (Z ≈ 45 mm), which passes ≥ 10 mm above the 7805 heatsink, then drop to the board at column 9.

![J5](assembly/img/lug_J5.png)

**Step 227.** **RV1–RV4, the pots** (lid, top row, knob 1 on the left when you look at the pedal from the player's position). Looking at the **back** of the pot with the shaft toward you and the lugs at the bottom: lug 1 (left) black, lug 2 (middle, wiper) green, lug 3 (right) orange; 160 mm for RV1–RV3, 170 mm for RV4. Lug 3 to 3V3A makes clockwise = more. Mount with the lugs facing the rear wall. Pads (lug 1 / lug 2 / lug 3) — RV1: 10A / 16C / 16E; RV2: 11A / 17C / 12E; RV3: 13A / 18C / 11E; RV4: 15A / 10B / 10E.

![RV1](assembly/img/lug_RV1.png)

**Step 228.** **ENC1, the encoder** (lid, right of the OLED). Three lugs on one side: A, C (middle), B; two on the other: S1, S2. grey 170 mm on A, B, S1; black 170 mm on C and S2. Pads: A → **10X**, B → **11X**, C → **5U**, S1 → **12X**, S2 → **5T**. If turning later goes the wrong way, swap A and B at the board.

![ENC1](assembly/img/lug_ENC1.png)

**Step 229.** **D6 red and D7 blue LEDs** (lid, between pots and footswitches). Solder violet 150 mm to the **long leg (anode)** and black 150 mm to the **short leg (cathode)**, heat-shrink each leg separately (they are 2.5 mm apart). Bezels from the outside, nut inside, LED pushed in from inside with its retaining clip. Pads: D6 anode → **1N**, cathode → **5S**; D7 anode → **2N**, cathode → **5X**. The series resistors are already on the board.

![D6](assembly/img/lug_D6.png)

**Step 230.** **SW1 and SW2 footswitches** (lid, bottom row). grey 120 mm and black 120 mm on the two lugs that are **open until pressed** (meter: OL, beep while pressed). Mount with the big nut and washer outside, lock washer inside; tighten firmly — these take the stomp. Pads: SW1 grey → **6X**, black → **5W**; SW2 grey → **7X**, black → **5V**.

![SW1](assembly/img/lug_SW1.png)

**Step 231.** **J6, the OLED** (lid, centre). Solder a 7-wire lead to the module's header *by the names on its silkscreen*: GND black, VCC orange, SCK (D0) blue, SDA (D1) blue, RES blue, DC blue, CS blue — mark the five same-coloured ones with tape flags, 140 mm each. Mount the glass into the lid recess with the M2.5 screws. Pads: GND → **1Q**, VCC → **1P**, SCK → **14X**, SDA → **16X**, RES → **17X**, DC → **15X**, CS → **13X**.

![J6](assembly/img/lug_J6.png)

**Step 232.** **J7, the rear USB-C port** (base wall, position and hole per `enclosure/DIMENSIONS.md`). A flanged panel-mount USB-C extension: the female socket sits on the flange outside, the 20–30 cm pigtail ends in a USB-C plug. Offer the flange to the wall from the inside or outside as the enclosure drawing shows, fit the **two M3 screws** (supplied pan-heads, or the countersunk ones the enclosure agent specifies — M2.5 self-tappers if the wall has pilot holes instead), snug only, PETG strips. Nothing else connects to it: it is the Seed3's own USB brought to the wall.

**Step 233.** **J7 pigtail.** Plug the USB-C into the Seed3 (socket at the left wall) with a **gentle loop** — no tight bend at either plug — and fix the cable once with **one zip tie around the nearest board standoff**, so a tug on the outside socket pulls on the tie, not on the Seed3's connector. Keep the loop away from the 7805 heatsink and off the analog area around U1 (the cable is shielded, but the loop is a handy place for the 9 V wiring to rest against otherwise).

**Step 234.** **Route and relieve.** Bundle each part's wires with small zip ties every 50 mm; the pot/encoder/LED/OLED bundles run along the inside of the lid to the rear edge and drop to the board together, with a 60 mm service loop so the lid can lie face-down next to the base while open. Jack and DC bundles run along the walls. Anchor each bundle once near the board with a zip tie around a standoff (or a dab of hot glue on the base), never on a solder joint. Keep every wire ≥ 10 mm from the 7805 heatsink. Twist each audio tip wire with its own sleeve (GND) wire.

![harness](assembly/img/harness.png)


Harness table (generated; also `assembly/generated/harness.md`):

| Panel part | Lug | Wire colour | Cut length | Board hole | Net |
|---|---|---|---:|---|---|
| D6 RED 5mm | cathode (short leg) | black | 150 mm | 5S | GND |
| D6 RED 5mm | anode (long leg) | violet | 150 mm | 1N | LED1_A |
| D7 BLUE 5mm | cathode (short leg) | black | 150 mm | 5X | GND |
| D7 BLUE 5mm | anode (long leg) | violet | 150 mm | 2N | LED2_A |
| ENC1 EC11 | A | grey | 170 mm | 10X | ENC_A |
| ENC1 EC11 | B | grey | 170 mm | 11X | ENC_B |
| ENC1 EC11 | C | black | 170 mm | 5U | GND |
| ENC1 EC11 | S1 | grey | 170 mm | 12X | ENC_SW |
| ENC1 EC11 | S2 | black | 170 mm | 5T | GND |
| J1 1/4in TS IN | tip | white | 70 mm | 30Q | IN_TIP |
| J1 1/4in TS IN | sleeve | black | 70 mm | 30P | GND |
| J2 1/4in TS OUT L | tip | white | 90 mm | 11P | OUT_TIP_L |
| J2 1/4in TS OUT L | sleeve | black | 90 mm | 9G | GND |
| J3 1/4in TS OUT R | tip | white | 90 mm | 16I | OUT_TIP_R |
| J3 1/4in TS OUT R | sleeve | black | 90 mm | 13G | GND |
| J4 DC-099 2.1mm | centre pin | black | 80 mm | 18A | GND |
| J4 DC-099 2.1mm | sleeve | red | 80 mm | 18E | +9V_RAW |
| J5 1/4in TRS EXP | tip | yellow | 180 mm | 9C | EXP_T |
| J5 1/4in TRS EXP | ring | brown | 180 mm | 9D | EXP_R |
| J5 1/4in TRS EXP | sleeve | black | 180 mm | 9A | GND |
| J6 OLED 2.42in SSD1309 | GND | black | 140 mm | 1Q | GND |
| J6 OLED 2.42in SSD1309 | VCC | orange | 140 mm | 1P | +3V3D |
| J6 OLED 2.42in SSD1309 | SCK | blue | 140 mm | 14X | OLED_SCK |
| J6 OLED 2.42in SSD1309 | SDA | blue | 140 mm | 16X | OLED_MOSI |
| J6 OLED 2.42in SSD1309 | RES | blue | 140 mm | 17X | OLED_RES |
| J6 OLED 2.42in SSD1309 | DC | blue | 140 mm | 15X | OLED_DC |
| J6 OLED 2.42in SSD1309 | CS | blue | 140 mm | 13X | OLED_CS |
| RV1 B10K | lug 1 (CCW end) | black | 160 mm | 10A | GND |
| RV1 B10K | lug 2 (wiper) | green | 160 mm | 16C | KNOB1 |
| RV1 B10K | lug 3 (CW end) | orange | 160 mm | 16E | +3V3A |
| RV2 B10K | lug 1 (CCW end) | black | 160 mm | 11A | GND |
| RV2 B10K | lug 2 (wiper) | green | 160 mm | 17C | KNOB2 |
| RV2 B10K | lug 3 (CW end) | orange | 160 mm | 12E | +3V3A |
| RV3 B10K | lug 1 (CCW end) | black | 160 mm | 13A | GND |
| RV3 B10K | lug 2 (wiper) | green | 160 mm | 18C | KNOB3 |
| RV3 B10K | lug 3 (CW end) | orange | 160 mm | 11E | +3V3A |
| RV4 B10K | lug 1 (CCW end) | black | 170 mm | 15A | GND |
| RV4 B10K | lug 2 (wiper) | green | 170 mm | 10B | KNOB4 |
| RV4 B10K | lug 3 (CW end) | orange | 170 mm | 10E | +3V3A |
| SW1 FOOTSW 1 | 1 | grey | 120 mm | 6X | FSW1 |
| SW1 FOOTSW 1 | 2 | black | 120 mm | 5W | GND |
| SW2 FOOTSW 2 | 1 | grey | 120 mm | 7X | FSW2 |
| SW2 FOOTSW 2 | 2 | black | 120 mm | 5V | GND |



## Part 4 — closing up and first power-on


**Step 235.** **Board in.** The base has four printed Ø8 × 8 mm posts with heat-set M3 inserts (set them per `enclosure/PRINT.md`). Board on the posts, column 1 at the left wall, row A at the rear wall, four M3 × 6 screws. Checks: the Seed3's USB-C points at the left wall with ≥ 30 mm free in front of it; the 7805 at 24C–26C lands under the far-wall exhaust slots (enclosure global X ≈ +24, Y ≈ +35: inside the agreed X 12–40 / Y 28–46 window, ≈ 13 mm from the far wall) with its fins vertical and nothing above it; the DC jack body sits over columns 13–18 rows A–G where nothing stands taller than 9 mm (R23 hairpin, Part 2); the ESP32's antenna end faces the rear wall in the rear-left corner.

**Step 236.** **Last look before power.** With the meter: +9V bus to GND bus = no beep (a few kΩ reading that climbs is normal); every jack sleeve to a GND pad = 0 Ω; no wire touches the heatsink; every socketed part fully seated (Seed3: all 40 pins; op-amp notches toward column 1, TLC2272 in U1; ESP32 antenna to the rear). Pots turn freely, knobs not yet fitted.

**Step 237.** **First power-on (lid open, nothing in the jacks).** Plug in the 9 V adapter with the meter in series if you can: **0.15–0.35 A** settling after 2 s, OLED home screen, Seed3 power LED on, ESP32 LED off (no phone yet). Over 0.5 A or anything hot: unplug and go back to the P1/P2 checkpoints. Flashing is never done here — the firmware and bootloader were loaded in Part 1 stage D per `firmware/HARDWARE-BRINGUP.md` step 0; if the Seed3 is new or blank, do that step over USB now, lid open.

**Step 238.** **Function pass.** Run `firmware/HARDWARE-BRINGUP.md` sections 1–5 (audio path, footswitches and LEDs, knobs and expression, OLED, ESP32 link) exactly as written. They are the acceptance test for the whole pedal; the electrical expectations behind them are the Part 1 checkpoints.

**Step 239.** **Rear-port check (closed box).** Screw the lid on, plug a laptop into the rear USB-C port with the 9 V still connected: a serial terminal on the Seed3's port shows the one-line DIAG log every second (`in_peak … | adc … | cpu …`); on the pedal, encoder long-push three times to **Settings → Update firmware (USB)**, push twice — the OLED says *USB UPDATE MODE* and `dfu-util -l` on the laptop lists `0483:df11` (the bootloader then waits; `make program-dfu` flashes and restarts the pedal, or power-cycle to leave it without flashing). Both work with the box closed = the port is good. While the laptop is attached the amp may hum (ground loop) — normal; unplug the USB after flashing. If DFU does not enumerate: cable is charge-only, or the plug is not fully home in the Seed3.

**Step 240.** **Close.** Fit the knobs (grub screw on the D flat, 1 mm gap to the lid), screw the lid down with the four M3 countersunk screws into the corner-post inserts (10–12 mm long; do not overtighten PETG), add the rubber feet. Play. If the 7805 heatsink is uncomfortably hot after 30 minutes with the lid closed (> 60 °C, cannot hold a finger on it for 3 s through the vent), fit the TSR 1-2450 drop-in switching regulator listed in STATUS.md — same three holes.


---
Generated by `hardware/assembly/build_assembly_md.py`; step texts for the breadboard come from `layout_breadboard.py`, perfboard tables from `layout_perfboard.py`.
