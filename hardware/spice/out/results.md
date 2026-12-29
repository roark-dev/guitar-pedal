| Quantity | Target | Simulated | Pass? |
|---|---|---|---|
| Input stage gain, jack → Seed pin, 1 kHz | ×1.2 ± 0.1 (small gain) | +1.31 dB = ×1.163 | yes |
| Input stage −3 dB points | < 10 Hz, > 30 kHz | 2.00 Hz … 1.61 MHz | yes |
| Input impedance | ≥ 1 MΩ | 1.00 MΩ @20 Hz, 1.00 MΩ @1 kHz, 1.00 MΩ @20 kHz | yes |
| Input stage THD at 1 V peak in, 1 kHz (macromodel) | < 0.1 % | 0.0006 % | yes (model; real TL072 ≈ 0.003 %) |
| Input stage clipping onset (THD > 1 %) | above codec full scale | 1.59 V peak in (op-amp); codec 0 dBFS at 1.55 V peak (3.6 Vpp FS) or 1.13 V peak (if FS = 2.64 Vpp) | yes: codec clips first |
| Hot humbucker 1 V peak → level at Seed pin | < 1.8 V peak (3.6 Vpp FS) | 1.16 V peak = -3.8 dBFS | yes |
| Input stage at 20 kHz, 1 V peak | gain flat, no slew limiting | ×1.163, THD 0.001 % | yes |
| Output stage gain, Seed out → jack, 1 kHz | ×1 (unity) | -0.18 dB into 10 kΩ ∥ 500 pF; -0.10 dB into 1 MΩ; -0.99 dB with the 1 kΩ fallback series R | yes |
| Output stage −3 dB points (10 kΩ ∥ 500 pF) | < 10 Hz, > 30 kHz | 2.58 Hz … 1.79 MHz | yes |
| Output impedance | ≈ 100 Ω | 101 Ω @1 kHz, 100 Ω @10 kHz; 188 Ω @100 Hz and 801 Ω @20 Hz (10 µF coupling cap reactance) | yes |
| Output stage THD at 0 dBFS (1.41 V peak) into 10 kΩ ∥ 500 pF | < 0.1 % | 0.0010 % | yes (model) |
| Output stage clipping onset | > 1.41 V peak | 2.81 V peak at the codec (= 1.99 Vrms) | yes |
| Step into 500 pF — ringing | no sustained ringing | overshoot 10.2 % | yes |
| Bias PSRR, +9 V rail → VBIAS_IN | as good as practical | -39 dB @10 Hz, -59 dB @100 Hz, -79 dB @1 kHz | — |
| Bias PSRR, +9 V rail → VBIAS_OUT (unbuffered / buffered) | buffer only if it helps | -63 / -63 dB @100 Hz; -83 / -83 dB @1 kHz | identical → no buffer for VBIAS_OUT |
| Rail ripple → output jack | — | -57 dB @100 Hz, -77 dB @1 kHz; a 50 mVpp 100 Hz ripple gives 78 µVpp at the jack | — |
| Whole pass-through gain, 1 kHz | ≈ unity | +1.13 dB = ×1.14; −3 dB 3.44 Hz … 1.41 MHz | yes |
| Pass-through at phone level 0.30 Vrms, 1 kHz | — | Seed pin 0.349 Vrms, jack out 0.341 Vrms, THD 0.0022 % | — |
| Pass-through at 0.30 Vrms, 100 Hz (DMM-friendly) | — | Seed pin 0.349 Vrms, jack out 0.341 Vrms | — |
