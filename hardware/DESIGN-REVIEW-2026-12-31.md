# Design review of the analog chain — 2026-12-31 (record)

Read-only review of the analog front end as documented in ANALOG.md / btpedal_netlist.py, relayed by
the coordinator; kept here so the reasoning survives. Ben's decisions are at the end.

## Findings (in the reviewer's words, lightly condensed)

1. **Input-jack plug-in pop.** J1 tip → C20 → R3 → VBIAS with no DC path from IN_TIP to ground
   (btpedal_netlist.py lines 90–92), so the tip drifts toward ~5 V unplugged and plugging a guitar
   dumps a ~5 V step into U1's input. Fix: 1 MΩ (or 2.2 MΩ) from IN_TIP to GND, matching R12 on the
   output side; recompute Zin.
2. **Power-up thump.** Bias rails rise with τ ≈ 1 s and C25/R12 has τ = 1 s (ANALOG.md), so a slow
   multi-volt bump reaches the amp for 2–3 s. Fix: R12 and R30 100 kΩ → 10 kΩ (HPF ≈ 1.6 Hz with the
   existing caps); check the output level into 10 kΩ; update the power-up transient and quote the peak.
3. **U1 input common-mode margin.** U1 (+) biased at ~5.15 V; the TL072 guarantees linear CM only
   ≥ 4 V above V− → 1.15 V peak guaranteed, ~2.1 V typical; a worst-case unit phase-reverses on
   1.2–1.5 V peak humbucker peaks with no CLIP indication. Fix: TLC2272 (CM range includes V−, 9 V
   capable, DIP-8 drop-in) for U1 only; U2/U3 stay TL072; TL072 remains the fallback; keep the socket.
4. **Clean-boost headroom (deferred).** Output: DAC 1 Vrms SE, unity output stage → ≈ +2 dBu max; a
   TL072 on 8.6 V clips at ≈ 2.0 Vrms; clean boost headroom is 2–5 dB for humbuckers, ~14 dB for
   single coils. Proposed: ×2 output stage (R10/R28 10k → 20k) plus a digital −6 dB pad.
5. **Bypass (deferred).** Bypass is buffered/digital with a 5 ms crossfade and is silent on power loss.
   Proposed: latching DPDT relay on a free GPIO for true bypass.

## Effect table and hardware concerns (preserved)

| Item | Reviewer's statement |
|---|---|
| Input gain | ×1.21 before the ADC. The TAC5242 is a 1 Vrms single-ended full-scale, 5 kΩ input device ([TI datasheet](https://www.ti.com/lit/ds/symlink/tac5242.pdf)); ANALOG.md assumes a Seed3 input impedance of 30 kΩ — if the pin goes straight to the codec, the real chain gain is ≈ ×1.0 (R7 1 kΩ into 5 kΩ). **Record the measured value at bring-up 1.2a.** |
| Output | DAC 1 Vrms SE, unity output stage → ≈ +2 dBu maximum; TL072 on 8.6 V clips at ≈ 2.0 Vrms. Clean-boost headroom 2–5 dB (humbuckers), ~14 dB (single coils). Deferred fix: ×2 output stage (R10/R28 10k → 20k) + digital −6 dB pad. |
| Bypass | Buffered/digital, 5 ms crossfade, silent on power loss. Deferred fix: latching DPDT relay on a free GPIO. |
| Splitter | U2A/U2B both exist, J3 optional; ground-loop risk with two grounded amps → isolation transformer on output B if needed. |
| Expression jack | Unplugged is safe (tip 1 MΩ pull-up, ring 1 kΩ current limit). |
| Latency | Codec group delay ≈ 0.7 ms; total latency ≈ 2.7 ms. |
| Noise figure | The −86.8 dBFS bare-board figure is a floating-input peak, not a noise floor. |

## Decisions (Ben, via the coordinator, 2026-12-31)

- **Items 1–3 accepted and implemented** (electrical agent, same day): R31 1 MΩ tip bleed (Zin →
  500 kΩ; on-hand value; 2.2 MΩ pair listed as optional), R12/R30 → 10 kΩ (output HPF 1.6 Hz into a
  1 MΩ amp, 3.2 Hz into 10 kΩ; power-up energy at the jack ÷ 26, the remaining 1.5 V / 0.1 s first
  edge is the TL072 output floor), U1 → **TLC2272IP** in the existing socket with the TL072 as
  fallback. Details, simulations and numbers: ANALOG.md (revision note at the top, §1, §2, §3),
  `spice/05_powerup.cir`, `spice/06_plugin_pop.cir`.
- **Item 4 (×2 output stage for boost) deferred.**
- **Item 5 (relay true bypass) deferred.** Note for later: a relay would also cure the power-up edge
  that R12 cannot (ANALOG.md §3).
- Also recorded at the same time: Ben's Seed3 is the **65 MB SDRAM variant** (PINMAP.md, BOM.csv,
  STATUS.md); the firmware runs at libDaisy's default **400 MHz**, so POWER.md's 480 MHz-based
  current estimate is conservative (POWER.md updated).

## Electrical agent's notes on the review

- Agree with 1–3. On 1: the fix halves the input impedance to 500 kΩ with the on-hand 1 MΩ; the
  reviewer's "matching R12" parallel is apt. A 2.2 MΩ pair (R3 + R31) restores 1.1 MΩ for ~$0.20 if
  Ben wants it; not needed for passive pickups.
- On 2: with a 1 MΩ amp input the old design really did pass > 1 V for 5 s (simulated); with a
  10 kΩ amp input the difference was smaller because the amp itself set the time constant. The part
  R12 cannot fix is the first 1.5 V edge from the TL072's output floor (or, if a real TL072 parks at
  the top rail while its inputs are below range during the first ≈ 0.8 s, a +7 V edge) — 0.1 s long
  either way. Only a mute removes it; the deferred relay could.
- On 3: TLC2272CP (commercial grade) is on a 26-week backorder at DigiKey; the industrial
  **TLC2272IP** is in stock (≈ US$9). TLC2262CP (same input range, 0.7 MHz GBW) is a cheaper
  substitute that also meets this stage's needs if it is easier to get. No TLC2272 SPICE model was
  available offline, so the input-stage simulations still use the TL072 macromodel; the CM numbers
  are from the datasheet.
- On the codec input: the ×1.0 case is now in the results table; bring-up 1.2a decides which gain
  the pedal really has, and whether R6 stays (see STATUS.md, firmware answer (a)).
