| Quantity | Target | Simulated | Pass? |
|---|---|---|---|
| Input stage gain, jack → Seed pin, 1 kHz | ×1.2 ± 0.1 (small gain) | +1.31 dB = ×1.163 | yes |
| Input stage −3 dB points | < 10 Hz, > 30 kHz | 2.00 Hz … 1.61 MHz | yes |
| Input impedance (R31 1 MΩ tip bleed ∥ R3 1 MΩ) | 500 kΩ (was ≥ 1 MΩ before the tip bleed) | 501 kΩ @20 Hz, 500 kΩ @1 kHz, 500 kΩ @20 kHz | yes (1.1 MΩ again with R3 = R31 = 2.2 MΩ, see ANALOG.md) |
| Input stage gain if the Seed3 pin is the TAC5242's own 5 kΩ input | — | +0.03 dB = ×1.003 (R7 1 kΩ + 5 kΩ divider) — measure at bring-up 1.2a | — |
| Input stage THD at 1 V peak in, 1 kHz (macromodel) | < 0.1 % | 0.0006 % | yes (model; real TL072 ≈ 0.003 %) |
| Input stage clipping onset (THD > 1 %) | above codec full scale | 1.59 V peak in (op-amp); codec 0 dBFS at 1.55 V peak (3.6 Vpp FS) or 1.13 V peak (if FS = 2.64 Vpp) | yes: codec clips first |
| Hot humbucker 1 V peak → level at Seed pin | < 1.8 V peak (3.6 Vpp FS) | 1.16 V peak = -3.8 dBFS | yes |
| Input stage at 20 kHz, 1 V peak | gain flat, no slew limiting | ×1.163, THD 0.001 % | yes |
| Output stage gain, Seed out → jack, 1 kHz | ×1 (unity) | -0.26 dB into 10 kΩ ∥ 500 pF; -0.17 dB into 1 MΩ; -1.67 dB with the 1 kΩ fallback series R | yes |
| Output stage −3 dB points (10 kΩ ∥ 500 pF) | < 10 Hz, > 30 kHz | 3.74 Hz … 1.78 MHz | yes |
| Output impedance | ≈ 100 Ω | 100 Ω @1 kHz, 99 Ω @10 kHz; 186 Ω @100 Hz and 792 Ω @20 Hz (10 µF coupling cap reactance) | yes |
| Output stage THD at 0 dBFS (1.41 V peak) into 10 kΩ ∥ 500 pF | < 0.1 % | 0.0018 % | yes (model) |
| Output stage clipping onset | > 1.41 V peak | 2.81 V peak at the codec (= 1.99 Vrms) | yes |
| Step into 500 pF — ringing | no sustained ringing | overshoot 10.3 % | yes |
| Power-up thump at the jack, 1 MΩ amp input (R12 10 kΩ vs the old 100 kΩ) | short and small | peak 1.47 V for 1.5 s, 0.16 V at 1 s (was 1.50 V for 5.2 s, 1.38 V at 1 s); energy ÷ 26 | yes — the remaining 1.5 V first edge is the TL072 output floor, 0.1 s long |
| Power-up thump, 10 kΩ amp input | — | peak 1.44 V for 0.8 s (was 1.4 s) | — |
| Plug-in pop at the codec pin (R31 tip bleed) | none | with R31: -6 mV; without: codec pin driven to -0.62 V (D5 clamp) and off by >50 mV for 1.0 s | yes |
| Bias PSRR, +9 V rail → VBIAS_IN | as good as practical | -39 dB @10 Hz, -59 dB @100 Hz, -79 dB @1 kHz | — |
| Bias PSRR, +9 V rail → VBIAS_OUT (unbuffered / buffered) | buffer only if it helps | -63 / -63 dB @100 Hz; -83 / -83 dB @1 kHz | identical → no buffer for VBIAS_OUT |
| Rail ripple → output jack | — | -57 dB @100 Hz, -77 dB @1 kHz; a 50 mVpp 100 Hz ripple gives 78 µVpp at the jack | — |
| Whole pass-through gain, 1 kHz | ≈ unity | +1.05 dB = ×1.13; −3 dB 4.45 Hz … 1.40 MHz | yes |
| Pass-through at phone level 0.30 Vrms, 1 kHz | — | Seed pin 0.349 Vrms, jack out 0.338 Vrms, THD 0.0031 % | — |
| Pass-through at 0.30 Vrms, 100 Hz (DMM-friendly) | — | Seed pin 0.349 Vrms, jack out 0.338 Vrms | — |
