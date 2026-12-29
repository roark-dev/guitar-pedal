# PERFBOARD — placement, grounding, soldering order (Chunk 4)

Board: the double-sided 70 × 90 mm perfboard from the parts list, assumed **30 × 24 holes on a
2.54 mm grid** (columns 1–30 along the 90 mm side, rows A–X along the 70 mm side). If yours has a
different count, keep every position relative to the board centre (hole 15/16, row L/M). Ben drills
the four Ø3.2 mm standoff holes 4 mm in from each corner (enclosure agent's spec); the plan keeps
the corner 2 × 2 hole groups empty. Orientation in the pedal (from `enclosure/DIMENSIONS.md`):
**row A = rear wall** (DC jack, vent slots, expression jack), **row X = front** (footswitches),
**column 1 = left wall** (output jacks, Seed3 USB-C), **column 30 = right wall** (input jack).

Everything here is generated from the same netlist as the schematic:
`python3 hardware/assembly/layout_perfboard.py` prints **PERFBOARD MATCHES SCHEMATIC** (every hole
carries one net, no part body lies over another part's lead, lead spans fit the parts, the routed
wiring reproduces all 60 nets), and `python3 hardware/assembly/render_perfboard.py` draws the
pictures and writes the tables embedded below.

## 1. Zones and why

![zones](assembly/img/pb_zones.png)

| Zone | Where | What | Why there |
|---|---|---|---|
| Z1 power | cols 17–30, rows B–E | DC entry pads, D1, C1–C5, **U4 7805 + clip-on heatsink** (legs 24C/25C/26C, body upright, tab toward the rear), D2, FB2, D3 | Enclosure constraint: regulator in the rear-right quadrant (board X +12…+40, Y +17…+35 → our legs at X +22…+27, Y +27), under the exhaust slots, ≥ 5 mm from the rear wall, away from the DC-jack body (X −7…+7). Rows B and D next to the legs are kept clear for the heatsink. |
| ESP32-C3 | cols 2–8, rows B–I (pins in cols 2 and 8) | two 1 × 8 female sockets; **antenna end toward the rear (row B), USB toward the front (row I)** | Enclosure: rear-left, antenna toward the plastic far wall, 20 mm from the nearest jack metal. C6/C7 sit right at its 5V/GND pins (9I/9H). |
| Z3 controls | cols 9–18, rows B–D (+ 3V3A bus in row E) | expression network R22–R25, C16, C17; knob caps C28–C31; pads for the pot and TRS wires | Rear of the board, nearest the lid parts' wires; only flat/short parts under the DC-jack body (cols 13–18, rows A–D, ≤ 9 mm tall). |
| Z4 output | cols 9–18, rows H–P | U2, output L and R networks, VBIAS_OUT divider | Left half → short wires to the output jacks on the left wall; away from the input. |
| Z5 input | cols 20–30, rows H–Q | U1, input buffer, clamps, VBIAS_IN, VMID | Right half → the input jack wire enters at 30Q, 10 mm from the wall. Highest-impedance node (1 MΩ) is 30Q/28Q/29P: keep it short. |
| Seed3 | cols 6–25, rows R (pins 40…21) and X (pins 1…20) | two 1 × 20 female sockets, **USB-C toward column 1** | Enclosure: centre-front under the knob row (board Y ≈ −19). Audio pins 16–19 (21X–24X) face Z4/Z5. |
| left strip | cols 1–4, rows J–X | R18/R19 (LEDs), R20/R21 (UART), C10/C11 (OLED supply), FB1/C8/C9 (SEED_VIN filter, next to VIN pin 7R) | Free real estate next to the Seed's power pins and the ESP32. |

**Ground strategy.** One ground, as in the schematic, but routed so that the ESP32's and the
regulator's return currents never run through the audio ground:
- bare-wire **GND buses**: row A (cols 9–30, the power/entry return), row G (cols 9–30, between
  power and analog), columns 19 and 30 (rows H–Q, the analog returns), column 5 (rows S–X, panel
  switches/LEDs/encoder) and row X (cols 26–30, the Seed's AGND pin 20 at 25X);
- **+9V bus** row F (cols 9–30) — the only +9 V distribution; the TL072s and the two bias
  dividers tap it with short hops;
- **+3V3A** short buses: row Q cols 25–26 (right next to the Seed's pin 21 at 25R) and row E
  cols 9–16 (pot and expression supply);
- the Seed's DGND (6R) and AGND (25X), the jack sleeves and the pots' lug 1 all land on these
  buses, never on each other.
Buses are 0.6 mm tinned copper (or a stripped length of the 22 AWG solid core) soldered along the
bottom; cut the strand to length, tack one end, pull straight, solder every pad it crosses.

## 2. Top view (component side)

![top](assembly/img/pb_top.png)

## 3. Bottom view (solder side, mirrored — this is what you see while soldering)

![bottom](assembly/img/pb_bottom.png)

Top view with the bottom wiring shown through (useful for checking a single net):

![top+wiring](assembly/img/pb_top_wiring.png)

## 4. Placement table (grid coordinates = column number + row letter)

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
| R3 | 1M (brown-black-black-yellow-brown) | 29P | 29O | standing (one lead folded over the top) |  input impedance / bias |
| R4 | 1k (brown-black-black-brown-brown) | 28P | 28M | flat |  gate series |
| R5 | 4.7k (yellow-violet-black-brown-brown) | 26M | 27M | standing (one lead folded over the top) |  feedback |
| R6 | 22k (red-red-black-red-brown) | 27N | 27Q | flat |  gain set: G = 1 + 4.7k/22k = 1.21; omit for unity |
| R7 | 1k (brown-black-black-brown-brown) | 26P | 22P | flat |  series into the Seed3 |
| R8 | 100k (brown-black-black-orange-brown) | 22O | 22K | flat |  Seed pin DC reference (1.65 V) |
| R9 | 10k (brown-black-black-red-brown) | 14N | 11N | flat |  inverting input R |
| R10 | 10k (brown-black-black-red-brown) | 10M | 11M | standing (one lead folded over the top) |  feedback, gain -1 |
| R11 | 100R (brown-black-black-black-brown) | 10N | 10O | standing (one lead folded over the top) |  output series (1k fallback) |
| R12 | 100k (brown-black-black-orange-brown) | 12P | 13P | standing (one lead folded over the top) |  jack pull-down |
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
| R23 | 1M (brown-black-black-yellow-brown) | 15E | 15D | **flat hairpin** (body horizontal 2 mm above the board, lead folded back down) — this hole is under the DC-jack body, ≤ 9 mm headroom |  tip pull-up |
| R24 | 1k (brown-black-black-brown-brown) | 9E | 9D | standing (one lead folded over the top) |  ring supply, current limit |
| R25 | 10k (brown-black-black-red-brown) | 10D | 13D | flat |  ring sense series |
| R26 | 4.7k (yellow-violet-black-brown-brown) | 24J | 24N | flat |  in series with R1 |
| R27 | 10k (brown-black-black-red-brown) | 15M | 15J | flat |   |
| R28 | 10k (brown-black-black-red-brown) | 11H | 12H | standing (one lead folded over the top) |   |
| R29 | 100R (brown-black-black-black-brown) | 14H | 15H | standing (one lead folded over the top) |  output series (1k fallback) |
| R30 | 100k (brown-black-black-orange-brown) | 15I | 14I | standing (one lead folded over the top) |  jack pull-down |

Modules: Seed3 pins 40…21 in holes 6R…25R (rear row), pins 1…20 in 6X…25X (front row). ESP32-C3: col 8 rows B…I = GPIO0, GPIO1, GPIO2, GPIO3, GPIO4, 3V3, GND, 5V; col 2 rows B…I = GPIO21, GPIO20, GPIO10, GPIO9, GPIO8, GPIO7, GPIO6, GPIO5. U1: 26L 27L 28L 29L = pins 1 2 3 4, 26I 27I 28I 29I = pins 8 7 6 5. U2: 10L…13L = pins 1…4, 10I…13I = pins 8…5. U4 7805: 24C IN, 25C GND, 26C OUT.


Panel-part wire landing pads (red squares in the drawings; a pad may also hold a component lead or a
module pin — then the wire is soldered onto that same joint):

| Panel part | Lug | Hole | Net |
|---|---|---|---|
| D6 RED 5mm | 1 | 5S | GND |
| D6 RED 5mm | 2 | 1N | LED1_A |
| D7 BLUE 5mm | 1 | 5X | GND |
| D7 BLUE 5mm | 2 | 2N | LED2_A |
| ENC1 EC11 | A | 10X | ENC_A |
| ENC1 EC11 | B | 11X | ENC_B |
| ENC1 EC11 | C | 5U | GND |
| ENC1 EC11 | S1 | 12X | ENC_SW |
| ENC1 EC11 | S2 | 5T | GND |
| J1 1/4in TS IN | S | 30P | GND |
| J1 1/4in TS IN | T | 30Q | IN_TIP |
| J2 1/4in TS OUT L | S | 9G | GND |
| J2 1/4in TS OUT L | T | 11P | OUT_TIP_L |
| J3 1/4in TS OUT R | S | 13G | GND |
| J3 1/4in TS OUT R | T | 16I | OUT_TIP_R |
| J4 DC-099 2.1mm | 1 | 18A | GND |
| J4 DC-099 2.1mm | 2 | 18E | +9V_RAW |
| J5 1/4in TRS EXP | R | 9D | EXP_R |
| J5 1/4in TRS EXP | S | 9A | GND |
| J5 1/4in TRS EXP | T | 9C | EXP_T |
| J6 OLED 2.42in SSD1309 | 1 | 1Q | GND |
| J6 OLED 2.42in SSD1309 | 2 | 1P | +3V3D |
| J6 OLED 2.42in SSD1309 | 3 | 14X | OLED_SCK |
| J6 OLED 2.42in SSD1309 | 4 | 16X | OLED_MOSI |
| J6 OLED 2.42in SSD1309 | 5 | 17X | OLED_RES |
| J6 OLED 2.42in SSD1309 | 6 | 15X | OLED_DC |
| J6 OLED 2.42in SSD1309 | 7 | 13X | OLED_CS |
| RV1 B10K | 1 | 10A | GND |
| RV1 B10K | 2 | 16C | KNOB1 |
| RV1 B10K | 3 | 16E | +3V3A |
| RV2 B10K | 1 | 11A | GND |
| RV2 B10K | 2 | 17C | KNOB2 |
| RV2 B10K | 3 | 12E | +3V3A |
| RV3 B10K | 1 | 13A | GND |
| RV3 B10K | 2 | 18C | KNOB3 |
| RV3 B10K | 3 | 11E | +3V3A |
| RV4 B10K | 1 | 15A | GND |
| RV4 B10K | 2 | 10B | KNOB4 |
| RV4 B10K | 3 | 10E | +3V3A |
| SW1 FOOTSW 1 | 1 | 6X | FSW1 |
| SW1 FOOTSW 1 | 2 | 5W | GND |
| SW2 FOOTSW 2 | 1 | 7X | FSW2 |
| SW2 FOOTSW 2 | 2 | 5V | GND |


## 5. Soldering order

Sockets and buses first, lowest parts next, tallest last, wires after everything that could be hidden
by them. Check each group with the meter before the next.

| # | Group | Parts | Check before moving on |
|---|---|---|---|
| 1 | Sockets | two 1×20 female headers in rows R and X (cols 6–25), two 1×8 in cols 2 and 8 (rows B–I), two DIP-8 sockets (U1 at 26–29 I/L, U2 at 10–13 I/L, notch left). Solder one pin, check the socket is flat and square, then the rest. | continuity between every socket pin and its pad; no bridge between neighbours (OL on resistance) |
| 2 | Bare buses | row A, row F, row G, col 19, col 30, col 5, row X (cols 26–30), row Q (25–26), row E (9–16) as listed in the wire table | GND buses all 0 Ω to each other **after** their link wires in step 8; +9V bus OL to every GND bus; 3V3A buses OL to both |
| 3 | Resistors (flat) | R1, R2, R4, R6, R7, R8, R9, R14, R15, R16, R17, R18, R19, R20, R21, R22, R25, R26, R27 | values with the meter before inserting (the colour bands are in the table) |
| 4 | Diodes | D1, D3 (1N5817, band = pin 1 hole), D2, D4, D5 (1N4148) | diode mode: 0.2–0.3 V for 1N5817, 0.55–0.7 V for 1N4148, forward only |
| 5 | Standing resistors (one lead folded over the top, body vertical) — except **R23**, which goes in as a flat hairpin because it sits under the DC-jack body | R3, R5, R10, R11, R12, R13, R24, R28, R29, R30 (+ R23 hairpin) | — |
| 6 | Ceramic and film caps | C2, C3, C5, C7, C9, C11, C13, C14, C16, C17, C20, C27, C28–C31 | — |
| 7 | Electrolytics | + leg (long) in the pin-1 hole of the table, stripe (−) in the pin-2 hole: C1, C4, C6, C8, C10, C12, C15, C22, C23, C25, C26, C32, C34 | polarity! C22/C23/C25/C32/C34 have + toward the op-amp side (4.3–5.2 V), − toward the Seed/jack side |
| 8 | Bottom wiring | all solder bridges, then all insulated wires from the table below (bridges: a blob of solder across two neighbouring pads; wires: 22 AWG, stripped 3 mm, hooked through the hole from the bottom when a lead is already there is not needed — solder onto the joint) | re-run the continuity list in ASSEMBLY.md Part 2 checkpoint |
| 9 | Ferrite beads | FB1 (4O–4S), FB2 (30E–30B) | — |
| 10 | 7805 | legs in 24C (IN), 25C (GND), 26C (OUT), body upright, heatsink clipped on, metal tab toward row A | with the Seed3/ESP32/TL072s **not** plugged in: 9 V in → 5.0 V at 28C, 8.6 V on row F, 4.7 V at 25B |
| 11 | ICs | TL072s into their sockets (notch left), then the Seed3, then the ESP32 | stage-B/D voltages from BREADBOARD.md |
| 12 | Harness | panel-part wires per ASSEMBLY.md Part 3, longest first | — |

## 6. Bottom-side wiring list

9 bus runs, 45 solder bridges, 75 insulated wires. Lengths are straight-line; cut
10 mm longer. Colour by net class: black GND, red +9V/+5V family, orange 3V3, others per net (any
colours you like, one per net while routing).

| Net | From | To | How | Length (mm, straight) |
|---|---|---|---|---:|
| GND | 9A | 30A | bare bus wire | 53 |
| GND | 9G | 30G | bare bus wire | 53 |
| GND | 19H | 19Q | bare bus wire | 23 |
| GND | 30H | 30P | bare bus wire | 20 |
| GND | 5S | 5X | bare bus wire | 13 |
| GND | 26X | 30X | bare bus wire | 10 |
| GND | 9A | 9G | insulated wire | 15 |
| GND | 19G | 19H | solder bridge | 3 |
| GND | 30G | 30H | solder bridge | 3 |
| GND | 30P | 30X | insulated wire | 20 |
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


## 6b. Fit to the printed enclosure (enclosure/DIMENSIONS.md)

- Board 90 × 70 centred at global Y +11, column 1 at the left wall, row A at the rear wall. Hole margins: columns 8.2 mm from the short edges, rows 5.8 mm from the long edges. Corner mounting holes Ø3.2 at 4 mm in from each corner; the printed Ø8 posts reach 8 mm in, so keep the joints at 30A / 30X low.
- **7805 at 24C–26C** = board-local X +24 / Y +24 = global X ≈ +24, Y ≈ +35: inside the enclosure agent's window (X 12–40, Y 28–46), ≈ 13 mm from the far wall, under the exhaust slots, above the floor intake. Fins vertical, tab to the rear, nothing above.
- **DC-jack body** (global X ±7, Y 29.5–49.5, 9 mm above the board) covers columns 13–18, rows A–G: only flat parts there (R23 is a flat hairpin for this reason).
- ESP32 rear-left (columns 2–8, rows B–I), antenna to the rear; Seed3 USB-C toward the left wall with 30 mm free.
- TRS expression jack is at the far wall's right end (X +60); its three wires run along the far wall under the lip, over the heatsink, to column 9 (harness length 180 mm).

## 7. Things the plan deliberately does not do

- No ground plane, no shielding: the box is plastic. Hum, if any, comes in through the jacks' cable
  shields; keep the input wire (30Q) twisted with its own ground (30P) and only 15 mm long.
- No mounting of the OLED or panel parts on this board: they hang on the harness.
- Jack J3 and the R-channel parts (C32, R27–R30, C34) may be left out for a mono build; the holes stay empty.
