# POWER — budget, regulators, protection, decoupling (Chunk 0)

All arithmetic is reproduced by `python3 hardware/tools/power_budget.py` (its output is pasted
below). Numbers marked **(est.)** have no vendor figure and must be measured in BREADBOARD.md
stage D (Seed3 current) and stage G (OLED current).

## 1. Topology

```
DC-099 (9 V, centre −)                         +9V rail
 sleeve (+9 V) ──► D1 1N5817 ──┬── C1 100 µF ──┬────────────────► U1 TLC2272 + U2 TL072 V+   (C: 47 µF + 100 nF ×2)
 centre (0 V)  ──► GND         │   C2 100 nF   │
                               │               ├── FB1 ──► C 47 µF + 100 nF ──► Seed3 VIN (pin 39)
                               │               │             Seed3 3V3D (pin 38) ──► OLED VCC (47 µF + 100 nF)
                               │               │             Seed3 3V3A (pin 21) ──► pots, EXP ring (1 kΩ), clamps
                               │               └── 7805 (heatsink) ──► +5V rail (100 µF + 100 nF)
                               │                     │  1N4148 OUT→IN protection
                               │                     └── FB2 ──► D3 1N5817 ──► ESP32-C3 "5V" pin (100 µF + 100 nF)
                               └── bias dividers: 14.7k/22k + 100 µF → U1B buffer → VBIAS_IN 5.15 V; 22k/22k + 100 µF → VBIAS_OUT 4.3 V (ANALOG.md)
```

Decisions, each with the reason:

| Decision | Choice | Why |
|---|---|---|
| Seed3 VIN source | +9 V rail (after D1, through FB1) | Datasheet allows 4–17 V. Electrosmith's own Seed3 Pedal Dev Kit feeds `DSY_VIN` from 9 V through a 2×3.3 Ω/2×100 µF filter (`ref/es-seed3-pedal-devkit-rev4-power-sheet.png`), so this is the vendor-proven path. Keeps the Seed3 load off the 7805. |
| OLED supply | Seed3 **3V3D** (pin 38) | (1) The module is a 3.3 V device; at 3.3 V its logic is referenced to the same rail as the Seed3's SPI, so there is no level-translator ambiguity (Waveshare's 2.42" SSD1309 module has an "onboard voltage translator" whose reference is VCC). (2) It then also works in USB-only bench sessions. (3) The Seed3's 3V3 regulator rating is not published, but Electrosmith's Daisy Patch/Field power their OLEDs from the Seed's 3V3 and the Seed3 pedal kit hangs a microSD (100 mA-class) on it. Budget 50 mA typ / 80 mA peak ([Adafruit 2.42" SSD1309 kit: "about 50 mA average from 3.3 V"](https://www.adafruit.com/products/2719)). **Verify:** 3V3D must stay ≥ 3.20 V with the display all-white (stage G). If it sags, move OLED VCC to the +5 V rail (the module is rated 3.3/5 V) — a one-wire change on the header. |
| ESP32-C3 supply | +5 V from 7805 → FB2 → D3 → "5V" pin | The Super Mini's 5V pin is the USB VBUS node; D3 lets the USB cable be plugged in for flashing while the pedal is on 9 V without back-feeding the 5 V rail. Its on-board ME6211 LDO drops 4.7 V → 3.3 V (0.47 W at 335 mA peak, pulses only). |
| LEDs | GPIO direct, series R, **equal current ≈2 mA** (red 680 Ω, blue 220 Ω) | Electrosmith's pedal kit drives its red LED with 1 kΩ and the RGB LED with 2 kΩ straight from GPIO, so direct drive is vendor practice. Equal current because firmware may assign either LED to a slot state. STM32H750 (DS12556) absolute max is ±20 mA per I/O, so 2 mA is a 10× margin. Currents: red (3.2 − 1.9)/680 = 1.9 mA; blue (3.2 − 2.75)/220 = 2.0 mA; with the on-hand 1 kΩ: 1.3 mA / 0.45 mA. |
| 7805 heatsink | **fit it** | Worst case 1.25 W → Tj 106 °C bare, 121 °C in a 40 °C box; 64/79 °C with the heatsink. |
| Rear USB-C port (J7) for closed-box firmware updates | panel-mount extension straight into the Seed3's own USB-C; **no other connection** | The laptop's 5 V only ever reaches the Seed3's on-board VBUS node: the Seed3 header has **no 5 V pin** (pins 36/37 are USB HS data, unused; 38 = 3V3D, 39 = VIN, 40 = GND), so USB + 9 V together is exactly the case Electrosmith rates as safe (the Seed's on-board power path ORs USB and VIN; nothing can flow from USB back into the 9 V rail or the 7805 rail). D3 is not in this path at all — it covers the other case, the ESP32's own USB socket being plugged while the 7805 rail is up. **Worst-case current path with a laptop on the rear port and 9 V on:** laptop 5 V → Seed3 VBUS → Seed3 regulators → the Seed3's 3V3 loads (pots, bias divider, OLED ≈ 150 mA) and back to the laptop over the USB ground, which is tied to the pedal ground at the Seed3 (AGND = DGND) — the TL072s and the ESP32 keep drawing from 9 V / 7805 untouched. The only new effect is a **ground loop** (laptop earth ↔ amp earth through the pedal): expect hum while the laptop is connected during play; normal — unplug after flashing. |

## 2. Power budget

Sources: ESP32-C3 — [ESP32-C3 Series Datasheet v2.5](https://documentation.espressif.com/esp32-c3_datasheet_en.html),
Table 5-7 (TX 802.11b 1 Mbps @21 dBm **335 mA**, RX **84 mA**) and Table 5-8 (modem-sleep 160 MHz
**23 mA**). The datasheet gives no BLE-mode current; BLE TX is lower than Wi-Fi TX, so 335 mA is a
safe ceiling even if a future firmware turns Wi-Fi on for OTA. OLED — Adafruit #2719, ≈50 mA
average. TL072 — TI datasheet, 1.4 mA typ / 2.5 mA max per amplifier; TLC2272 (U1 since the 2026-12-31 review) 2.2 mA typ / 3 mA max for the dual — no change to the budget. 7805 — IQ 5 mA typ / 8 mA max,
dropout 2 V typ at 1 A, Vin(min) 7 V. 1N5817 — VF 0.45 V max at 1 A (≈0.4 V at 0.3–0.6 A).
Seed3 — **(est.)** no vendor figure; STM32H750 at 480 MHz is ~100–130 mA alone (the firmware runs libDaisy's default **400 MHz**, so this estimate is conservative), plus codec +
SDRAM → 150 mA typ / 200 mA peak at 3.3 V assumed.

| Load | Rail | Typ (mA) | Peak (mA) |
|---|---|---:|---:|
| Seed3 (MCU at 400 MHz + codec + 65 MB SDRAM — Ben's variant) **(est., budgeted at 480 MHz)** | 3V3 (on-board reg from VIN) | 150 | 200 |
| OLED 2.42" SSD1309 | 3V3D | 50 | 80 |
| ESP32-C3 Super Mini | 5 V | 85 (BLE connected, RX-ish) | 335 (RF TX burst) |
| U1 TLC2272 + U2 TL072 (4 amplifiers) | 9 V | 5.0 | 8 |
| LEDs (2), ≈2 mA each | GPIO (3V3) | 3.9 | 3.9 |
| Pots ×4 (10 k) + expression ring | 3V3A | 1.3 | 4.6 (ring shorted by a TS plug) |
| 7805 quiescent | 9 V | 5 | 8 |

Rail after D1: 9.0 − 0.40 = **8.60 V** (8.10 V if a cheap supply sags to 8.5 V).

9 V input current (Seed3 regulator topology unknown, so both cases):

| Case | Seed3+OLED+pots at 3V3 | …seen at 9 V | Total 9 V draw | Margin vs 1 A supply |
|---|---:|---:|---:|---:|
| LDO on Seed3, typ | 201 mA | 201 mA | **300 mA** | 70 % |
| LDO on Seed3, peak | 285 mA | 285 mA | **638 mA** | 36 % |
| Buck (85 %) on Seed3, typ | 201 mA | 91 mA | 190 mA | 81 % |
| Buck on Seed3, peak | 285 mA | 128 mA | 482 mA | 52 % |

Worst case 0.64 A < 1 A: OK. A 500 mA supply would be marginal — use ≥ 1 A.

USB-only operation (stages D, F, G of BREADBOARD.md): Seed3 + OLED + pots ≈ 200 mA at 3.3 V →
well inside a 500 mA USB port. The ESP32 and the analog section are **off** in USB-only mode
(they hang on the 9 V rail), which is intended.

## 3. 7805 dissipation (9 V in)

Pd = (Vin − 5 V)·Iout + Vin·IQ, Vin = 8.60 V.

| Load | Pd | Bare TO-220 (θJA 65 °C/W): ΔT / Tj @25 °C / Tj @40 °C box | With heatsink (θJC 5 + θCS 1 + θSA 25 = 31 °C/W) |
|---|---:|---|---|
| typ 85 mA | 0.35 W | 23 °C / 48 °C / 63 °C | 11 °C / 36 °C / 51 °C |
| sustained worst 335 mA | 1.25 W | 81 °C / 106 °C / 121 °C | 39 °C / 64 °C / 79 °C |

Design limit Tj ≤ 125 °C (abs max 150 °C). Bare it passes at 25 °C but has ≤ 4 °C margin in a hot
box; with the heatsink the margin is > 45 °C. θSA = 25 °C/W assumes the small clip-on heatsink in
the parts list (typical 20–30 °C/W); even a 40 °C/W sink gives Tj = 97 °C worst case.
Reality check: BLE-only average is ~50–100 mA, so the regulator will normally run at
≈ 0.3 W, barely warm. **Multimeter check (stage A):** 7805 output 4.90–5.10 V (datasheet ±2 %
→ 4.90–5.10 V); tab warm, not painful, after 10 min with the ESP32 running.

Dropout margin: 7805 needs ≥ 7.0 V in. 8.60 − 7.0 = **1.6 V** nominal, 1.1 V with a sagging supply.
Below ~7.5 V at the jack the 5 V rail starts to follow the input (ESP32 still works down to
~3.6 V at its LDO input, so the pedal degrades gracefully).

Seed3 VIN = 8.60 V minus FB1 DC resistance (≈ 0.1–0.3 Ω × 0.2 A ≈ 0.05 V) → **≈ 8.5 V**, inside
4–17 V.

## 4. OLED: 5 V vs 3V3 — the full argument

Seed3 3V3 current limit: not published. What is known: (a) datasheet lists 3V3D/3V3A as
"output"; (b) Electrosmith's own boards load the Seed's 3V3 with OLEDs (Patch, Field) and a
microSD socket (Seed3 Pedal Dev Kit, `ref/…peripherals-sheet.png`: `U7 TF-01A` on `+3V3`),
i.e. ≥ 100 mA external load is vendor practice; (c) a regulator that is specified for 17 V in
while feeding a 400 MHz H7 cannot be a tiny LDO, so its headroom for +50–80 mA is plausible.
Against 5 V: a "3.3 V/5 V" module powered at 5 V translates logic relative to 5 V on some
boards, where 3.3 V highs are marginal (VIH = 0.7·VCC = 3.5 V for a CMOS translator); and the
display would be dead in USB-only sessions, with 3.3 V SPI lines driving an unpowered chip
(back-powering through its ESD diodes). Decision: **3V3D**, with the stage-G voltage check and
the documented fallback to 5 V.

## 5. Reverse-polarity protection

Series Schottky **D1 = 1N5817** in the +9 V line right at the DC-099 (sleeve = +9 V for a
centre-negative supply; centre pin = GND). Reversed plug → D1 blocks (VRRM 20 V ≫ 9 V), nothing
conducts. Cost: 0.3–0.45 V drop, included in every number above. Electrosmith uses the same
series-diode scheme (NSR1020 on their power sheet). Not chosen: shunt diode + fuse (no voltage
loss, but needs a fuse and a supply that current-limits cleanly).

Also: **1N4148 across the 7805, cathode to IN, anode to OUT** — protects the regulator when the
input collapses faster than the 100 µF output cap discharges (datasheet recommendation for
Cout ≥ 100 µF). **D3 = 1N5817** in series to the ESP32 5V pin (back-feed block from USB).

## 6. Ferrite beads (2 on hand, axial 76 Ω @ 100 MHz)

| Bead | Between | Reason |
|---|---|---|
| FB1 | +9 V rail → Seed3 VIN, with 47 µF ∥ 100 nF on the Seed3 side | The Seed3's regulator and the 400 MHz MCU are the noisiest 9 V load; the bead + caps form a π filter so their switching/clock noise does not ride on the analog 9 V rail feeding the TL072s. Same intent as Electrosmith's "Seed VIN RLC filter" sheet. |
| FB2 | +5 V rail → ESP32 (then D3), with 100 µF ∥ 100 nF on the ESP32 side | RF transmitter + its own LDO; the local 100 µF supplies the 335 mA TX bursts so the 7805 sees a smoothed load. |

DC resistance of these beads is ≈ 0.1–0.3 Ω → ≤ 0.1 V drop; negligible. Beads do nothing
below ~1 MHz; low-frequency isolation is the job of the capacitors and (for the bias) the RC.

## 7. Decoupling plan (what, where, why)

| Cap | Value / type | Location | Role |
|---|---|---|---|
| C1 | 100 µF/25 V elec. | +9 V rail, right after D1 | bulk, absorbs cable inductance and supply ripple |
| C2 | 100 nF ceramic | across the DC jack pins | RF/ESD at the entry point |
| C3 | 100 nF ceramic | 7805 IN pin | regulator stability (datasheet: ≥ 0.33 µF if far from bulk; C1 is < 3 cm away) |
| C4 | 100 µF/25 V elec. + C5 100 nF ceramic | 7805 OUT | 5 V rail bulk + HF |
| C6 | 100 µF/25 V elec. + C7 100 nF ceramic | ESP32 5V pin (after D3) | TX-burst reservoir |
| C8 | 47 µF/25 V elec. + C9 100 nF ceramic | Seed3 VIN pin (after FB1) | π filter with FB1 |
| C10 | 47 µF/25 V elec. + C11 100 nF ceramic | OLED header VCC/GND | OLED charge-pump/boost current pulses stay local |
| C12 | 47 µF/25 V elec. | op-amp V+ rail (shared by U1 and U2) | analog rail bulk |
| C13, C14 | 100 nF film (ceramic also fine) | each op-amp (U1 TLC2272, U2 TL072), pin 8 to pin 4, as close as possible | op-amp HF decoupling |
| C15 | 100 µF/25 V elec. | VBIAS_IN divider node (14.7k ∥ 22k = 8.8 kΩ → fc = 0.18 Hz) | makes VBIAS_IN quiet (ANALOG.md PSRR) |
| C26 | 100 µF/25 V elec. | VBIAS_OUT divider node (22k ∥ 22k = 11 kΩ → fc = 0.14 Hz) | makes VBIAS_OUT quiet |
| C16, C17 | 100 nF ceramic | expression tip and ring ADC nodes | ADC charge reservoir + RF |
| C28–C31 | 100 nF film | pot wipers (4) | ADC reservoir / knob noise |

Count against the parts list: electrolytic 100 µF: C1, C4, C6, C15 **and C26 (VBIAS_OUT filter,
ANALOG.md)** = 5 needed vs 4 on hand → one on the shopping delta (or C26 = 47 µF and drop C12);
47 µF ×3 (C8, C10, C12 — all used), 10 µF ×5 (all used in the audio path, see ANALOG.md),
ceramic 100 nF: C2, C3, C5, C7, C9, C11, C16, C17 = 8 of 10; film 100 nF: C13, C14, pot
wipers C28–C31, input coupling C20 = 7 of 10. Zero spare electrolytics → SHOPPING-DELTA.md asks
for a few more.

Grounding: one ground. AGND (pin 20) and DGND (pin 40) are both connected to the pedal's ground
plane; the Seed datasheet (Fig. 1.1) requires AGND tied to DGND. Lay out so that the ESP32's and
7805's return currents do not flow through the op-amp ground run (PERFBOARD.md). Audio jack
sleeves connect to the analog end of the ground. A laptop on the rear USB-C port (J7) or on the
ESP32's socket ties its USB ground to this ground: with the amp plugged in at the same time that is
a mains ground loop → hum. Harmless; it is a flashing connection, not a playing one.

## 8. Test criteria (multimeter, stage A/B of BREADBOARD.md)

| Point | Expected | Tolerance |
|---|---|---|
| Jack sleeve to GND (supply unloaded) | 9.0 V | 8.5–9.8 V (pedal supplies run high unloaded) |
| +9 V rail (after D1) | 8.6 V | 8.2–9.5 V; must be 0.2–0.5 V below the jack |
| 7805 OUT | 5.00 V | 4.90–5.10 V |
| ESP32 5V pin | 4.7 V | 4.5–4.9 V (one Schottky below the rail) |
| Seed3 3V3D (pin 38) | 3.30 V | 3.20–3.40 V, also with OLED all-white |
| Seed3 3V3A (pin 21) | 3.30 V | 3.20–3.40 V |
| VBIAS_OUT (R14/R15 node) | 4.30 V | 4.0–4.6 V (= rail/2; tracks the rail) |
| VBIAS_IN (U1 pin 7) | 5.15 V | 4.9–5.4 V (= rail × 0.6; ANALOG.md) |
| 9 V input current, idle, OLED on, BLE advertising | 0.2–0.35 A | > 0.5 A idle = fault |
