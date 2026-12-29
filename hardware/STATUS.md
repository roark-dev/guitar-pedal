# Hardware workstream — STATUS

Owner: electrical agent. Workspace: `hardware/`. Last update: 2026-12-28 (chunk 0 done, chunk 1 in progress).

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

## Chunk table

| Chunk | Deliverable | Status | Test result | How to re-run |
|---|---|---|---|---|
| 0 | PINMAP.md v1 | **done** | every pin cross-checked against `daisy_seed.h` + datasheet v1.0.5 Table 2 + libDaisy peripheral pin tables | `grep -n "constexpr Pin" libDaisy/src/daisy_seed.h` |
| 0 | POWER.md | **done** | worst-case 9 V draw 638 mA (< 1 A); 7805 Tj 64 °C worst with heatsink; dropout margin 1.6 V | `python3 hardware/tools/power_budget.py` |
| 1 | Analog front end, SPICE | in progress | — | `cd hardware/spice && ./run_all.sh` |
| 2 | KiCad 8 schematic + ERC + BOM + shopping delta | pending | — | `kicad-cli sch erc …` |
| 3 | BREADBOARD.md | pending | — | — |
| 4 | PERFBOARD.md | pending | — | — |

## Tooling found/installed in this container

- ngspice 42 (apt), KiCad **8.0.8** (`kicad-cli sch erc` works; installed from the Ubuntu 25.04
  pocket because the KiCad PPA is blocked here), Python 3.13, schemdraw/skidl not needed.
- Seed3 datasheet page (docs.daisy.audio) is **blocked** from this container. Used instead:
  Daisy Seed datasheet v1.0.5 (electrokit mirror) and Electrosmith's open-source
  **Seed3 Pedal Dev Kit** KiCad project (github.com/daisyaudio/Seed3-DevKit-Pedal, CERN-OHL-P),
  renders in `hardware/ref/`. Seed3-specific numbers that remain **unverified**: codec
  full-scale input/output level (Seed v1: 3.6 Vpp in, 1 Vrms out), input impedance (Seed v1:
  30 kΩ), 3V3 regulator current. Each has a multimeter check in BREADBOARD.md.

## Open questions

- for firmware: see "Questions" section in the final report / ANALOG.md.
- for enclosure: panel parts list in the final report.
