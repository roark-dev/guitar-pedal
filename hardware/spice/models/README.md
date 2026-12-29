# SPICE models used

| File | Device | Source | Notes |
|---|---|---|---|
| `TL072.301` | TL072 dual JFET op-amp | Texas Instruments PSpice "Boyle" macromodel, Parts release 4.01, 1989. Copied verbatim from the ngspice repository's example set: https://github.com/imr/ngspice/blob/master/examples/optran/models/TL072.301 (identical text is also in https://github.com/kicad-spice-library/KiCad-Spice-Library `Models/Manufacturer/Texas Instruments/tl072.mod`). | Models GBW (3 MHz), slew (13 V/µs), output swing limits (≈1.6 V from each rail), input JFET pair, supply current. **Does not model**: the real common-mode input limit (phase reversal ~3–4 V above V−), distortion below clipping (real TL072 THD ≈ 0.003 %), noise. Those are taken from the TI datasheet (SLOS080) and stated separately in ANALOG.md. |
| `1N4148` (inline `.model` in each deck) | small-signal diode | Classic public parameter set (IS=4.352e-9, N=1.906, RS=0.6458, CJO=0.7 pF, TT=3.48 ns, BV=110) as shipped in many open libraries. | Used only for the codec input clamps. |
