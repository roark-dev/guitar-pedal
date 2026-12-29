# Hardware workstream — STATUS

Owner: electrical agent. Workspace: `hardware/`. Last update: 2026-12-28 (session restarted once during chunk 1; resumed. Chunks 0–2 done, chunk 3/5 (breadboard + assembly guide) in progress).

## ⚠️ PIN CHANGES vs PINMAP v0 — firmware agent please read

| Signal | v0 | **v1** | Why |
|---|---|---|---|
| OLED DC | D11 | **D9** (pin 10) | libDaisy `SSD130x4WireSpiTransport` default; D9/MISO unused by a write-only OLED |
| OLED RES | D12 | **D11** (pin 12) | harness on 5 adjacent pins (8–12); override default D30 with one config line |
| Expression tip | A3/D18 (pin 25) | **A4/D19 (pin 26)** | A3 is a 3.3 V-only pin; external jack gets a 5 V-tolerant pin |
| Knob 4 (optional) | A4/D19 | **A3/D18 (pin 25)** | swapped with the above |
| Expression ring sense | — | **A5/D20 (pin 27)** NEW | ratiometric reading + plug-type detection (PINMAP.md table) |
| ESP32-C3 UART | GPIO20 RX / GPIO21 TX (UART0) | **GPIO4 RX / GPIO5 TX (UART1)** | keeps the ROM boot log (115200 on GPIO21) off the protocol link |

Also: Audio In R (pin 17) is tied to AGND via 10 kΩ; output stage is **inverting** (ANALOG.md) — if absolute polarity matters, negate samples in firmware.

Coordinator notes received after the restart and applied:
- (a) footswitch mode is firmware-only; **both LEDs now sized for equal ≈2 mA** (red 680 Ω, blue 220 Ω; PINMAP/POWER/BOM) so either LED can show a slot state.
- (c) **Four knobs are standard** (Ben, 2026-12-28): knob 4 on A3/D18 (pin 25) is a regular part in schematic, BOM, breadboard stage F and perfboard.
- (b) TRS jack as two-button external footswitch: detection table + recommended box wiring (tip–sleeve / ring–sleeve switches, or 470 kΩ ladder on the tip for TS cables) written in PINMAP.md.

## Chunk table

| Chunk | Deliverable | Status | Test result | How to re-run |
|---|---|---|---|---|
| 0 | PINMAP.md v1 | **done** | every pin cross-checked against `daisy_seed.h` + datasheet v1.0.5 Table 2 + libDaisy peripheral pin tables | `grep -n "constexpr Pin" libDaisy/src/daisy_seed.h` |
| 0 | POWER.md | **done** | worst-case 9 V draw 638 mA (< 1 A); 7805 Tj 64 °C worst with heatsink; dropout margin 1.6 V | `python3 hardware/tools/power_budget.py` |
| 1 | Analog front end, SPICE (ANALOG.md) | **done** | all targets met: Zin 1.00 MΩ, gain ×1.16, 2 Hz–1.6 MHz, THD 0.0006 % @1 Vpk, op-amp clips at 1.59 Vpk in vs codec FS 1.55 Vpk; out stage unity −0.18 dB, Zout 101 Ω, clips at 2.0 Vrms; bias PSRR −59 dB @100 Hz. One design bug found and fixed by the sim (codec-node bias → 1.65 V so the clamps don't clip). | `bash hardware/spice/run_all.sh` (ngspice 42 + numpy/matplotlib, ~30 s) |
| 2 | KiCad 8 schematic + ERC + BOM + shopping delta | **done** | ERC 0 errors / 0 warnings (`schematic/erc.txt`); KiCad netlist == Python netlist (60 nets, 88 parts, `tools/check_netlist.py` → NETLIST MATCH); `schematic/btpedal.pdf`, `svg/`; `BOM.csv`; `SHOPPING-DELTA.md` (buy: 2×100R, 680R, 220R, 1 pot, 1×100µF, 1 female header strip) | see `schematic/README.md` |
| 3 | BREADBOARD.md | pending | — | — |
| 4 | PERFBOARD.md | pending | — | — |
| 5 | **ASSEMBLY.md** + `assembly/img/*.svg,png` — illustrated step-by-step build guide (new, from Ben via coordinator; priority right after chunk 2) | pending | — | `python3 hardware/assembly/render_diagrams.py` |

## Tooling found/installed in this container

- ngspice 42 (apt), KiCad **8.0.8** (`kicad-cli sch erc` works; installed from the Ubuntu 25.04
  pocket because the KiCad PPA is blocked here), Python 3.13, schemdraw/skidl not needed.
- Seed3 datasheet page (docs.daisy.audio) is **blocked** from this container. Used instead:
  Daisy Seed datasheet v1.0.5 (electrokit mirror) and Electrosmith's open-source
  **Seed3 Pedal Dev Kit** KiCad project (github.com/daisyaudio/Seed3-DevKit-Pedal, CERN-OHL-P),
  renders in `hardware/ref/`. Seed3-specific numbers that remain **unverified**: codec
  full-scale input/output level (Seed v1: 3.6 Vpp in, 1 Vrms out), input impedance (Seed v1:
  30 kΩ), 3V3 regulator current. Each has a multimeter check in BREADBOARD.md.

## Answers to the enclosure agent (enclosure/STATUS.md questions 1–5)

1. **Jack count: five holes.** J1 input (right wall), J2 output L (left wall), **J3 output R — keep the hole** (it is in the schematic as the optional stereo output; a printed hole can be blanked with a plug, a missing one cannot be added), J5 TRS expression/ext-switch on the far wall at X +40 is fine, DC-099 centred on the far wall is fine. Keep ≥ 20 mm between the DC jack and the TRS jack bodies (the TRS has a 1 kΩ 3V3A feed; no electrical conflict, just wrench room).
2. **Panel thickness — confirmed, with the measure points:** pots Alpha 16 mm: M7×0.75 bushing, 7 mm long (nut 2.3 + washer 0.5) → **≤ 4 mm panel, 2.5 mm pocket is comfortable** (needs a 7 mm hole; anti-rotation tab Ø2.5 at 8 mm centre if used). Encoder EC11: M7×0.75, bushing **5 mm on most EC11 variants** (7 mm on some) → at 2.5 mm the nut barely engages: **make the encoder pocket 2.0 mm** or measure first. Footswitch SPST M12×1: thread 10–11 mm, nut 3 mm + star washer 1 mm → ≥ 6 mm engagement at a 4 mm panel ✓ (12 mm hole). LED bezels 8 mm: thread ≈ 6 mm, nut 2.5 mm → ≤ 3.5 mm panel ✓ at 3 mm. 1/4" jacks (Neutrik NMJ/Rean NYS229/Switchcraft 11 class): 9.5 mm hole, bushing ≈ 7 mm → ≤ 4 mm panel ✓ at 3 mm. DC-099: 12 mm hole (some are 11 mm — the gauge plate decides), bushing ≈ 7.5 mm, nut 2.5 mm → ≤ 4.5 mm ✓ at 3 mm.
3. **7805 heat: keep the 7805 + clip-on heatsink for v1, add vents, do NOT bolt the heatsink to a PETG post.** Numbers for the closed box: total heat inside ≈ 1.4 W typ / 2.5 W worst (7805 0.35/1.25 W + Seed3 ≈ 0.6 W + ESP32 0.3 W + OLED 0.15 W). A 175×105×55 box has 0.068 m² of skin; at ≈ 9 W/m²K (natural convection + radiation) the inside air sits only ≈ 2.5 °C (typ) to 4 °C (worst) above the room, so inside ambient ≈ 30 °C in a 25 °C room, 40 °C in a hot room. Derating the clip-on heatsink 30 % for still air (θSA 25 → 33 °C/W, θJA ≈ 39 °C/W): **Tj = 44 °C typ, 89 °C worst-case-sustained** (1.25 W continuous Wi-Fi TX, which BLE never does) — inside the 125 °C limit with margin; heatsink surface ≈ 80 °C in that worst case, 40 °C typ. PETG softens at ≈ 75–80 °C, so: **≥ 10 mm air gap from the heatsink to any wall, fins vertical, nothing above it within 10 mm.** A post would conduct 80 °C straight into the plastic — no. Vents: yes, cheap insurance: **6 slots 20 × 2.5 mm on the far wall above the regulator position, and 6 matching slots low on the nearest side wall** (chimney). Fallback if the heatsink measures > 60 °C in the closed box (IR thermometer or a finger for 3 s): drop in a **Traco TSR 1-2450** (5 V, 1 A, 7805-pin-compatible switching regulator, ≈ 0.15 W loss, no heatsink) — the perfboard footprint is identical, so this is a part swap, not a redesign. The 9 V analog rail is not fed from the 5 V rail, so a switcher there cannot reach the audio path except through C1/the bias RC (−60 dB at its ≈ 500 kHz).
4. **USB-C: plan for lid-off programming in v1; add a parametric (default off) hole for a panel-mount USB-C extension on the far wall.** Reason: entering DFU on the Seed3 needs its BOOT+RESET buttons unless firmware offers "enter bootloader" in the menu (libDaisy `System::ResetToBootloader()` — asked of the firmware agent below). If they add it, the extension hole (Ø ≈ 22 mm for the common panel-mount USB-C female; 25 cm cable to the Seed3) makes reflashing lid-on possible. Either way, **orient the Seed3 on the perfboard with its USB-C end toward the left wall with ≥ 30 mm free for a plug** (PERFBOARD.md does this). The OLED header needs no outside access. The ESP32's USB is lid-off only (its firmware is a stable bridge).
5. **Perfboard corner holes: yes, hand-drilled Ø3.2 at 4 mm in from the edges is fine;** PERFBOARD.md keeps the outer two rows/columns at every corner empty for that. Many 7×9 cm boards already have four Ø2–3 mm holes — if Ben's does, use those and set the standoff pattern from the measured positions (your MUST-MEASURE 14).

## Open questions

- for firmware: see the "Questions for the firmware agent" section at the bottom.
- for enclosure: answered above; panel-part thread data also in ASSEMBLY.md Part 3.
