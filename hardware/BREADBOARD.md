# BREADBOARD — staged build and test plan (Chunk 3)

Written for someone who has never used a breadboard. Every stage ends with a multimeter
reading, its tolerance, and what to check if you see something else. The numbered,
step-by-step version with one diagram per step is **ASSEMBLY.md Part 1**; this file is the
plan and the measurement tables behind it. Diagrams: `assembly/img/bb_stage<X>_<board>.png`
(regenerate with `python3 hardware/assembly/render_breadboard.py`; the layout is proven equal to
the schematic netlist by `python3 hardware/assembly/layout_breadboard.py` → `BREADBOARD MATCHES SCHEMATIC`).

> **One part at a time:** `assembly/breadboard-steps.html` walks this build placement by placement (same step numbers as ASSEMBLY.md Part 1) and shows where the meter probes go for every row of the checkpoint tables below (also as pictures in ASSEMBLY.md, `assembly/img/probe_<stage>_<n>.png`).

## 0. Before you start

**Breadboard basics (read once).** An 830-point breadboard has 63 numbered columns. In each
column the five holes **a–e** are joined together underneath, and the five holes **f–j** are joined
together — but a–e and f–j are *not* joined (the centre channel separates them). Anything you push
into two holes of the same column-half is connected. Along the top and bottom run two **rails**
(a red + line and a blue − line); all the holes along one rail line are joined end to end — except
that on many boards the rail is split in the middle (columns ~30/31): **check it with the meter in
stage A and bridge it with a jumper if open.** Parts go in with the leads bent 90°, pushed fully
in. Jumper wires: use the pre-cut kit for short hops and 22 AWG solid hookup wire for anything longer.

**Three boards, side by side, in this order (left → right): B (analog) · A (power + Seed3) ·
C (ESP32 + controls).** Snap their edges together. Rails are named on every diagram:

| Board | Top red rail | Top blue rail | Bottom red rail | Bottom blue rail |
|---|---|---|---|---|
| A | +9V | GND | +3V3A | GND |
| B | +9V | GND | +3V3A | GND |
| C | +3V3A | GND | +3V3A | GND |

**Meter settings.** DC volts (20 V range), AC volts (2 V or 20 V range), continuity/diode, and
if your meter has it, DC amps in series with the 9 V supply (set to 10 A range first, then 200 mA).
Black probe always on a GND rail unless told otherwise. "Vrms" = what the meter shows on the AC
range for a sine tone; most hand-held meters are only accurate for AC between 40 Hz and ~1 kHz,
so use a **1 kHz or 400 Hz tone, never 10 kHz**, for these checks.

**Tone source.** Phone headphone output playing a 1 kHz sine (any "test tone" video or app), volume
at maximum, through a 3.5 mm-to-1/4" adapter or a bare cable: tip and sleeve of the plug. Before
using it, **measure the phone's own output** with the meter on AC: write down `V_in` (typically
0.2–0.9 Vrms depending on the phone). Every expected signal value below is written as a multiple of
`V_in`. Guitar signals are too small and spiky for a meter; the phone is the instrument here.

**What can be done on USB power only (no 9 V supply yet):** stage D's digital half (Seed3 powers
itself from USB; 3V3A/3V3D rails come alive), stage F (pots, switches, LEDs, expression — all on
3V3A/GPIO), stage G (OLED, on 3V3D), and stage H if the ESP32 is powered from its own USB cable
(then only GND and the two UART wires join the boards). Stages A, B, C, E (anything with an op-amp)
need the 9 V supply. If the 9 V adapter arrives late, do D-digital → F → G → H first.

**Order of stages:** A → B → C → D → E → F → G → H. Each stage assumes the previous one passed.

## Stage A — power rails from the 9 V supply (Board A, columns 2–30)

What you build: DC jack wires → D1 (reverse-polarity Schottky) → +9 V rail with C1/C2 → 7805
regulator with heatsink (C3, C4, C5, D2) → +5 V → FB2 → D3 → ESP_5V node (C6, C7); and
+9 V → FB1 → SEED_VIN node (C8, C9). Plus the rail links to boards B and C.

![stage A](assembly/img/bb_stageA_A.png)

Polarity rules that matter here: **D1 and D3 bands (cathode) point toward the higher-numbered
column** as drawn; **D2's band points toward the 7805 IN side** (column 9); electrolytic **+ leg
(longer) toward the voltage, − leg (stripe) toward GND**. The 7805's metal tab is its GND and faces
away from the parts; clip the heatsink on before pushing it in.

**Wiring the DC jack.** Centre-negative means the plug's **centre pin is 0 V (GND)** and the **sleeve
is +9 V**. Solder two 150 mm wires to the jack: red to the sleeve lug, black to the centre lug (see
the J4 lug diagram in ASSEMBLY.md Part 3). With the adapter plugged into the jack and nothing else
connected, the meter between the red and black wire ends must read **+9.0 V (8.5–9.8)** with the red
probe on the red wire. If it reads −9 V the lugs are swapped — fix it now; D1 would block it anyway,
but the pedal would be dead.

Check with power **off**: continuity from the +9V rail to the GND rail must be **OL / open**
(> 1 MΩ). A beep means a short — usually a jumper in the wrong rail or an electrolytic leg touching.

Then plug in the 9 V adapter and measure (black probe on the top GND rail of board A):

| Point | Where | Expect | Tolerance | If not |
|---|---|---|---|---|
| raw input | A col 2 (row a–e) | 9.0 V | 8.5–9.8 | 0 V: jack wire or adapter; −9 V: jack lugs swapped |
| +9V rail | top red rail, any hole | 8.6 V | 8.2–9.5, and 0.2–0.5 V below the raw input | equal to raw: D1 bypassed/shorted; 0 V: D1 reversed (band toward col 2) |
| rail continuity | top red rail col 5 vs col 60 | same voltage | — | lower/0 at one end: the rail is split in the middle — add a jumper across the gap (both red and blue rails) |
| +5V | A col 11 | 5.00 V | 4.90–5.10 | 0 V: 7805 pins IN/GND/OUT swapped (IN = col 9); ~8.6 V: OUT and IN swapped — **unplug, it will get hot** |
| ESP_5V | A col 18 | 4.7 V | 4.5–4.9 | 5.0 V: D3 shorted/bypassed; 0 V: D3 reversed (band toward col 18) |
| SEED_VIN | A col 24 | 8.5 V | 8.1–9.4, within 0.1 V of the +9V rail | 0 V: FB1 open or jumper missing at col 21 |
| board B +9V rail | B top red rail | = A's +9V | — | missing link jumper |
| board C GND | C rails | 0.00 V | — | — |
| current (optional) | meter in series with the red jack wire | < 15 mA | — | > 50 mA with nothing else: short on a rail |
| 7805 temperature | finger on the heatsink after 5 min | barely warm | — | hot with 15 mA draw = wrong pinout |

## Stage B — bias voltages (Board B)

What you build: U1 (TLC2272 — a TL072 until it arrives, same pinout) and U2 (TL072) with power, C13/C14 decoupling, C12 across the rails, the
VBIAS_IN divider R1 + R26 / R2 with C15 buffered by U1B (jumper from pin 7 to pin 6 makes the
follower), and the VBIAS_OUT divider R14/R15 with C26.

![stage B](assembly/img/bb_stageB_B.png)

**DIP orientation.** Each op-amp straddles the channel with four pins in row e and four in row f.
The **notch (or dot) points LEFT** (toward column 1). Then the row **below** the channel (row f)
holds pins **1-2-3-4** left→right and the row above (row e) holds **8-7-6-5** left→right. Push
evenly with a thumb on each end; a pin folded under the chip is the classic failure — look from the
side before powering.

Power on, black probe on GND:

| Point | Where | Expect | Tolerance | If not |
|---|---|---|---|---|
| U1 V+ | B col 10 row e (pin 8) | 8.6 V | = +9V rail | jumper to the red rail missing |
| U1 GND | B col 13 row f (pin 4) | 0.00 V | — | jumper to the blue rail missing |
| VDIV_IN | B col 13 top (pin 5 node) | 5.15 V | 4.9–5.4 (= rail × 0.60) | 4.3 V: R26 bypassed (10k/22k instead of 14.7k/22k); 8.6 V: R2 missing; 0 V: R1 open |
| VBIAS_IN | B col 11 top (pin 7) | within 0.03 V of VDIV_IN | — | 1.5 V or 7 V: follower jumper (col 11↔12) missing or chip in backwards |
| VBIAS_OUT | B col 33 top (U2 pin 5 node) | 4.30 V | 4.1–4.6 (= rail / 2) | 8.6 V: R15 missing; 0 V: R14 open |
| U2 pin 3 | B col 32 row f | = VBIAS_OUT | — | jumper col 32 (bottom) ↔ col 33 (top) missing |
| U2 pin 1, U2 pin 7 | B cols 30/31 row f / e | ≈ 4.3 V (no feedback yet: may sit anywhere 1.5–7 V, fine) | — | — |
| current | series with the jack wire | 6–15 mA | — | > 40 mA: an op-amp in backwards (it gets hot — unplug) |

## Stage C — input buffer and clamps (Board B)

What you build: C20 input coupling, R3 (1 M, sets the input impedance and biases U1A), R4,
feedback R5/R6 (gain 1.21), C22, R7, the Seed-side node with R8 to VMID, clamps D4 (to 3V3A) and
D5 (to GND), the VMID divider R16/R17 with C27, R31 (1 MΩ tip bleed, col 18 → col 22 → GND: keeps the unplugged tip at 0 V so plugging a guitar in does not pop — design review 2026-12-31), and the input jack wires. 3V3A does not exist yet
(it comes from the Seed3 in stage D) — that is fine: D4's cathode just floats; nothing conducts.

![stage C](assembly/img/bb_stageC_B.png)

**Wiring the input jack.** Tip lug → white wire → B col 18 (bottom half); sleeve lug → black →
board B bottom GND rail. Lug identification is in the lug diagram (ASSEMBLY.md Part 3).

DC checks first (no tone, nothing in the jack):

| Point | Where | Expect | Tolerance | If not |
|---|---|---|---|---|
| U1 pin 3 (+in) | B col 12 row f | = VBIAS_IN (5.15 V) | ±0.05 | 0 V: R3 not reaching VBIAS_IN (jumper col 20 bottom → col 11 top) |
| U1 pin 1 (out) | B col 10 row f | = pin 3 | ±0.03 V | several volts off: R5/R6 feedback path open — check the jumper col 11 (pin 2) ↔ col 7 |
| SEED_IN node | B col 5 bottom | 1.65 V | **only after stage D** (needs 3V3A); now: ≈ 0 V | — |
| VMID | B col 4 top | 1.65 V (after stage D); now ≈ 0 V | — | — |
| jack tip DC, nothing plugged | B col 18 bottom | 0.00 V | < 0.02 | drifting up toward 5 V: R31 or its GND jumper (col 22) missing |

AC checks with the 1 kHz phone tone into the jack (meter on AC, black probe on GND):

| Point | Where | Expect | Tolerance | If not |
|---|---|---|---|---|
| jack tip | B col 18 bottom | V_in | — | 0: cable/adapter; lower than the phone alone by > 10 %: the phone cannot drive it (shouldn't happen: our load is 500 kΩ) |
| U1 pin 1 | B col 10 row f | **1.21 × V_in** | ±6 % | = V_in: R6 open (unity gain, acceptable but note it); ≈ 0: C20 or R4 open |
| SEED_IN node | B col 5 bottom | **1.16 × V_in** | ±8 % | ≈ 0.96× : R7/R8 fine but Seed input load missing — expected until stage D (then 1.16×) ; much lower: D5 conducting → node bias missing (R16/R17/C27 / VMID) |

Clamp check (power **off**, meter in diode mode): D4 red probe on col 5 bottom, black on the 3V3A rail
→ **0.55–0.70 V**; swapped → OL. D5 red on the GND rail, black on col 5 bottom → 0.55–0.70 V;
swapped → OL. If either reads 0.0 → shorted diode or jumper; if both ways OL → open or wrong
column.

## Stage D — Seed3 in (USB first, then 9 V), pass-through firmware (Boards A + B)

What you build: the Seed3 into board A (USB-C to the **left**, pins 1–20 along row h,
pins 40–21 along row d), its GND/VIN/3V3A/AGND jumpers, R13 on the unused input, the three
audio links to board B, and the 3V3A links to boards B and C.

![stage D](assembly/img/bb_stageD_A.png)
![stage D board B](assembly/img/bb_stageD_B.png)

**Do this with the 9 V adapter unplugged.** Seat the Seed3 (all 40 pins must be in their holes;
pin 1 is the corner pin on the USB side, row h, column 34). Then:

1. **USB only.** Plug the Seed3's USB-C into the computer. Its power LED lights. Follow
   `firmware/HARDWARE-BRINGUP.md` step 0 (flash the bootloader once, then the firmware) — do not
   improvise the flashing procedure; that file is the authority.
2. Measure (black probe on a GND rail): **3V3D** (A col 36 top) = **3.30 V** (3.20–3.40);
   **3V3A** (A col 53 top, and the bottom red rails of all three boards) = 3.30 V (3.20–3.40);
   SEED_IN node on board B (col 5 bottom) = **1.65 V** (1.55–1.75) — this is the VMID bias and
   proves the clamp node is centred; VMID (B col 4 top) = 1.65 V.
   If 3V3A is 0 V but 3V3D is fine: the jumper from A col 53 to the bottom red rail. If the
   USB serial log never appears: bring-up 0.x.
3. **Now plug in 9 V too** (the datasheet says USB and VIN together are safe). SEED_VIN at
   the Seed's pin 39 (A col 35 top) = 8.5 V (8.1–9.4). Current from the 9 V supply (meter in
   series): **0.10–0.25 A** (Seed3 running + regulators). Above 0.4 A: stop, something is wrong
   on the rails.
4. **Pass-through level test.** Phone tone into the input jack. The firmware boots with the
   Delay effect in slot A, which adds echoes; for a steady meter reading put it in **bypass**: touch
   a wire from the Seed's pin 1 (A col 34, bottom half) to GND for half a second (that is what the
   footswitch does; the red-LED state is not visible yet). Then measure AC at the Seed's **pin 18**
   (A col 51 bottom = SEED_OUT_L, also present at B col 26 bottom):

| Reading at pin 18 (bypass, 1 kHz) | Meaning |
|---|---|
| **≈ 0.91 × V_in** | Seed datasheet figures hold: input full scale 1.27 Vrms, output 1.00 Vrms. Everything below is calibrated for this case. |
| ≈ 1.16 × V_in | the Seed3's input and output full scales are equal — fine, just note it |
| ≈ 1.10 × V_in | in = 2.64 Vpp, out = 2.5 Vpp (the figures on Electrosmith's own kit schematic) — fine |
| 0 | codec not running: the firmware log shows `cpu 0%`, or USB-only power and the firmware expects VIN — check bring-up 1.2 |
| clipped/wobbling | not in bypass (Delay running) — repeat the pin-1 touch |

Record which row matched: it tells the firmware agent the real codec full scale. Also note the DC
at pin 18 with no tone: **≈ 0 V** (< 0.1 V) — the Seed3 output is AC coupled on board. If it sits
at 1.6 V the Seed3 output is *not* AC-coupled; the design still works (C23 blocks it; its + end is
on the op-amp side, which is still the more positive one at 4.3 V).

## Stage E — output buffer(s) (Board B)

What you build: C23, R9, R10 (inverting unity around U2A), R11 (100 Ω, or 1 kΩ on hand),
C25, R12 (10 kΩ — was 100 kΩ; it now also drains the power-up bias ramp in 0.1 s instead of 1 s) and the output jack L. Optionally the identical R channel on U2B with C32/R27/R28/R29/C34/R30
and jack J3.

![stage E](assembly/img/bb_stageE_B.png)

| Point | Where | Expect | Tolerance | If not |
|---|---|---|---|---|
| U2 pin 1 DC | B col 30 row f | 4.30 V | ±0.1 (= VBIAS_OUT) | far off: R10 feedback (jumper col 30 → col 35) missing |
| U2 pin 2 DC | B col 31 row f | = pin 3 (4.3 V) | ±0.03 | — |
| jack tip DC | B col 40 bottom | 0.00 V | < 0.05 within a second of power-up | 4.3 V: C25 shorted or in the wrong columns; slow to settle: R12 is 100 k instead of 10 k |
| jack tip AC, bypass, tone in | B col 40 bottom | **0.98 × (pin 18 reading)** → ≈ 0.89 × V_in | ±8 % | 0: C23/R9 open; half: R11 = 1 kΩ into a 10 kΩ meter? (no — a meter is 10 MΩ; half means R12 in the wrong column) |
| same with the R channel | B col 55 top | ≈ the L value | — | — |
| amp test | plug an amp into OUT L, play | dry guitar (bypass) / echoes (Delay) | — | hum: the jack sleeve wire to GND; loud buzz when touching the tip: normal (open input) |

Polarity of the overall path is inverted; the firmware already negates samples (`kInvertOutput`).

## Stage F — pots, footswitches, encoder, LEDs, expression (Boards A + C)

What you build: on board C the knob caps C28–C31 with wires to the four pots and jumpers to the
Seed's A0–A3 (pins 22–25); the LED series resistors R18/R19 with the LED wires; the expression
network R22–R25/C16/C17 with the TRS jack wires; on board A the footswitch and encoder wires straight
to the Seed's pins 1, 2, 5, 6, 7 (other side to GND).

![stage F board C](assembly/img/bb_stageF_C.png)
![stage F board A](assembly/img/bb_stageF_A.png)

Pots: lug 3 (clockwise end) → orange → +3V3A rail; lug 1 → black → GND rail; lug 2 (wiper) →
green → the knob's column on board C (knob 1: col 25 top, knob 2: col 29 top, knob 3: col 25
bottom, knob 4: col 29 bottom). All of this works on USB power alone.

| Point | Where | Expect | Tolerance | If not |
|---|---|---|---|---|
| knob n wiper, knob fully anticlockwise | C col 25/29 top or bottom | 0.00 V | < 0.02 | 3.3 V: lugs 1 and 3 swapped (knob works backwards) — swap the two end wires |
| knob fully clockwise | same | 3.30 V | 3.2–3.4 | — |
| knob mid | same | ≈ 1.65 V | ±0.2 | — |
| firmware | OLED (after stage G) or serial `cpu …` log | knob values follow (`HARDWARE-BRINGUP.md` 3.1–3.3) | — | flicker: wiper cap missing |
| footswitch 1 | A col 34 bottom (Seed pin 1) | 3.3 V released, 0 V pressed | — | always 0: switch wired to the wrong lugs (use the pair that is open until pressed) |
| footswitch 2 | A col 35 bottom | same | — | — |
| encoder A, B | A cols 38, 39 bottom | 3.3 V at rest; flicker to 0 while turning | — | both stuck: common lug not on GND |
| encoder push | A col 40 bottom | 3.3 V / 0 V pressed | — | — |
| LED 1 on (firmware bypass toggles it) | across R18 (C col 12 ↔ col 16 bottom) | 1.3 V with 680 Ω (≈ 1.9 mA); 1.3 V with 1 kΩ (1.3 mA) | ±0.3 | LED never lights: anode (long leg) must be on the resistor side; cathode to GND |
| LED 2 on | across R19 | 0.45 V with 220 Ω (2.0 mA); 0.45 V with 1 kΩ (0.45 mA) | ±0.15 | — |
| EXP tip, nothing plugged | C col 40 top | 3.30 V | 3.2–3.4 | 0 V: R23 pull-up to 3V3A missing |
| EXP ring, nothing plugged | C col 32 bottom | 3.30 V | 3.2–3.4 | 0 V: R24 missing or a TS plug is inserted (that is correct for a TS plug) |
| EXP ring, 10 kΩ expression pedal plugged | C col 32 bottom | 3.00 V | 2.8–3.25 | 3.3: ring not wired; 0: short in the pedal cable |
| EXP tip, pedal swept | C col 40 top | 0 → 3.0 V | — | — |

## Stage G — OLED (Board A)

What you build: the 3V3D node (A col 28) with C10/C11 and the seven OLED wires: GND → col 29,
VCC → col 28, SCK → Seed pin 9 (col 42 bottom), SDA/MOSI → pin 11 (col 44), RES → pin 12 (col 45),
DC → pin 10 (col 43), CS → pin 8 (col 41). **Wire by the names on the module's silkscreen, not by
position — the pin order differs between modules.**

![stage G](assembly/img/bb_stageG_A.png)

| Point | Expect | If not |
|---|---|---|
| OLED VCC pin | 3.30 V (3.20–3.40) **also while the display is all-white** (Settings page) | sags below 3.2 V: move OLED VCC to the +5 V rail (A col 11) — the module accepts 5 V; tell the orchestrator |
| display | home screen within 1 s of reset (`HARDWARE-BRINGUP.md` 4.1) | blank: RES on pin 12 / DC on pin 10 (v1 pins, not v0); module strapped for I²C instead of SPI (solder jumpers on its back) |
| USB current (if a USB meter is available) | +30–50 mA when the display turns on | — |

## Stage H — ESP32-C3 and the UART cross-wiring (Boards A + C)

What you build: the ESP32-C3 Super Mini straddling board C columns 2–9 (USB-C to the **left**,
hanging over the board edge), its 5 V wire from A col 18 and GND jumper, and the two 1 kΩ UART
resistors with their jumpers: Seed pin 14 (TX) → R20 → ESP GPIO4; ESP GPIO5 → R21 → Seed pin 15 (RX).

![stage H](assembly/img/bb_stageH_C.png)
![stage H board A](assembly/img/bb_stageH_A.png)

**Before powering: the cross-wiring check (power off, meter on resistance).**

| Probe pair | Expect | If not |
|---|---|---|
| Seed pin 14 (A col 47 bottom) ↔ ESP GPIO4 (C col 5 bottom) | **≈ 1.0 kΩ** | OL: a jumper missing; 0 Ω: resistor bypassed |
| Seed pin 15 (A col 48 bottom) ↔ ESP GPIO5 (C col 2 top) | ≈ 1.0 kΩ | — |
| Seed pin 14 ↔ ESP GPIO5 | **OL** | 1 kΩ: TX→TX straight-through — swap at the ESP end |
| Seed pin 15 ↔ ESP GPIO4 | OL | — |
| ESP 5V pin (C col 2 bottom) ↔ A col 18 | 0 Ω | — |

Power on (9 V; or the ESP32 on its own USB for a USB-only session):

| Point | Expect | If not |
|---|---|---|
| ESP 5V pin | 4.7 V (4.5–4.9) from the pedal, or 5.0 V from its USB | — |
| ESP 3V3 pin (C col 4 bottom) | 3.30 V | 0: module dead or 5 V not arriving |
| GPIO4 and GPIO5 at idle, both boards running | ≈ 3.3 V each (UART idle is high) | 0 V on one: that side's firmware not configured for UART1 on 4/5 |
| ESP on-board LED | on when a phone is connected (`HARDWARE-BRINGUP.md` 5.x) | — |
| phone (nRF Connect) | sees `BTPedal-xxxx`, `PING` → `PONG` | the two tables above |
| 9 V current | +0.05–0.10 A average when BLE is connected | — |

The 100 µF ESP reservoir (C6) sits on board A, 20 cm of wire from the module in this breadboard
layout — acceptable for testing (the module has its own input capacitors); on the perfboard it is
soldered right at the module's pins. If the ESP32 reboots the moment a phone connects (its LED
blinks off, the log shows a new boot banner), move C6 and C7 to board C, straddling the module's
5V and GND pins, before suspecting anything else.

## Finished boards (overview)

![final A](assembly/img/bb_final_A.png)
![final B](assembly/img/bb_final_B.png)
![final C](assembly/img/bb_final_C.png)

## Numbers behind the expectations

All from ANALOG.md (SPICE) and POWER.md: input-stage gain ×1.163 jack→Seed pin (×1.214 op-amp,
×0.958 R7 into the Seed's 30 kΩ ∥ 100 kΩ); output stage ×0.979; Seed datasheet full scales
1.27 Vrms in / 1.00 Vrms out → digital unity pass-through ×0.787; VBIAS_IN = 8.6 × 22/36.7 = 5.15 V;
VBIAS_OUT = 8.6/2 = 4.3 V; VMID = 3.3/2 = 1.65 V; LED currents (3.2 − Vf)/R.
