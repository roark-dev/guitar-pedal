# ANALOG — input buffer, output buffer, bias (Chunk 1)

Simulated with **ngspice 42** and the TI TL072 "Boyle" macromodel (provenance in
`spice/models/README.md`). Re-run everything with `bash hardware/spice/run_all.sh`
(≈ 40 s); netlists in `hardware/spice/*.cir`, plots in `hardware/spice/out/*.png`,
numbers in `spice/out/results.json` / `results.md`. Reference designators below are the
ones used in the KiCad schematic (Chunk 2) and in BREADBOARD.md.

**Revision 2026-12-31 (design review, `DESIGN-REVIEW-2026-12-31.md`, items 1–3 accepted by Ben):**
(1) **R31 1 MΩ** from the input tip to ground — the unplugged tip no longer floats to the bias, so
plugging a guitar in no longer pops (§3, `06_plugin_pop.png`); input impedance becomes **500 kΩ**.
(2) **R12/R30 100 kΩ → 10 kΩ** — the output coupling time constant drops from 1 s to 0.1 s, so the
slow bias-ramp thump at power-up is differentiated away (§3, `05_powerup.png`).
(3) **U1 = TLC2272** (CMOS, input common-mode range down to V−) instead of a TL072, so 1.5 V peaks
on the 5.15 V bias can no longer phase-reverse a worst-case unit; U2 (and the spare U3) stay TL072.
The simulations still use the TL072 macromodel for U1 (no TLC2272 model offline); gain, THD and
bandwidth are the same to within the model's accuracy, the common-mode statements are datasheet
numbers (§3).

## 0. What the Seed3 presents to us (and what is assumed)

| Item | Value used | Source / status |
|---|---|---|
| Audio input: AC coupled on board | yes | Seed datasheet v1.0.5 ("Audio inputs are AC coupled"); Electrosmith's Seed3 Pedal Dev Kit drives the Seed3 input pin from an op-amp sitting at 4.5 V DC with no series cap (`ref/es-seed3-pedal-devkit-rev4-audio-sheet.png`), which only works if the Seed3 is AC coupled on board. **Treated as confirmed.** |
| Audio input full scale | 3.6 Vpp = 1.8 V peak = 1.27 Vrms (0 dBFS) | Seed v1.0.5 datasheet. **Seed3 unverified**: a note on Electrosmith's Seed3 kit schematic says "2.64 Vpp" (0.93 Vrms) for an earlier codec. Every level below is given for both. Stage D of BREADBOARD.md measures it. |
| Audio input impedance | 30 kΩ (alt. 5 kΩ) | Seed v1.0.5 datasheet Fig 1.2. Seed3 unverified. The review notes the TAC5242 itself is a 1 Vrms single-ended, **5 kΩ** input ([TI datasheet](https://www.ti.com/lit/ds/symlink/tac5242.pdf)): if the Seed3 pin goes straight to the codec, R7's 1 kΩ makes a 5/6 divider and the chain gain is **≈ ×1.00** instead of ×1.16 (simulated both: results table). Bring-up 1.2a measures it. |
| Audio output | 1 Vrms at 0 dBFS (1.41 V peak), 100 Ω source | Seed v1.0.5 datasheet. Seed3 unverified. |
| Audio output DC | ≈ 0 V (AC coupled on board) | Seed v1 practice; our stage is AC coupled anyway, so a DC offset up to ±2 V would not matter (C23 polarity chosen for 0 … +1.65 V on the Seed side). |

## 1. Circuit

```
                       +9V rail (8.6 V)
                         │
   R1 10k + R26 4.7k ────┤          ┌──── R14 22k ───┐
   R2 22k, C15 100µ      │          │  +9V            │
   = 5.155 V ──►[U1B]──► VBIAS_IN   │  R15 22k, C26 100µ = 4.30 V = VBIAS_OUT
                 follower           │
                                    │
 J1 tip ──┬──C20 100n──┬── R4 1k ──(+) U1A (TLC2272) ───┬── R5 4.7k ──┐        gain 1 + 4.7k/22k = 1.21
          │            │              (−)──────────────┘             │
       R31 1M       R3 1M                 │                         R6 22k → VBIAS_IN
          │            │                  └──────────────────────────┘
        AGND        VBIAS_IN              (R31: tip bleed — unplugged tip stays at 0 V; Zin = R31 || R3 = 500 kΩ)
                         OUTA ──C22 10µ(+)── R7 1k ──┬── SEED_IN ──► Seed3 pin 16 (AUDIO IN L)
                                                     ├── R8 100k ── VMID (1.65 V = 3V3A·R17/(R16+R17), C27 1µ)
                                                     ├── D4 1N4148 ─►│─ 3V3A      (clamps +3.9 V)
                                                     └── D5 1N4148 ◄│── AGND      (clamps −0.6 V)

 Seed3 pin 18 (AUDIO OUT L) ──(+)C23 10µ── R9 10k ──(−) U2A (TL072 #2) ──┬── R11 100 Ω ──(+)C25 10µ──┬── J2 tip
                                               (+)=VBIAS_OUT   R10 10k ──────────┘                      R12 10k
                                                                                                        AGND
 Seed3 pin 19 (AUDIO OUT R) ── identical U2B stage (C32, R27, R28, C33, R29, C34, R30) ── J3 tip  [optional stereo]
 Seed3 pin 17 (AUDIO IN R)  ── R13 10k ── AGND   (unused input, muted)
 U2 = TL072; U1 = TLC2272 (TL072 is the fallback in the same socket); TL072 #3 (U3): spare, socket populated, no connections except power.
```

Design choices and why:

- **Input stage non-inverting, U1A**, so that the bias resistor R3 sets the input impedance
  together with R31 (an inverting stage would need a noisy 1 MΩ in the signal path). **R31 1 MΩ
  from the tip to ground** (review item 1): without it the only DC path from the tip is C20 → R3 →
  VBIAS_IN, so an unplugged tip drifts to ≈ 5 V and plugging a guitar in slams a −5 V step into
  U1's input — simulated: the codec pin is driven to the D5 clamp (−0.6 V) for a full second.
  With R31 the tip sits at 0 V, C20 is pre-charged to the bias, and plugging in moves the codec
  pin by 6 mV. Cost: **Zin = R31 ∥ R3 = 500 kΩ** (was 1 MΩ). 1 MΩ is the on-hand value (10 in the
  kit, 3 used); with R3 = R31 = 2.2 MΩ (not in the kit, 2 × 2.2 MΩ on the "nice to have" list) it
  is back to 1.1 MΩ. For a passive pickup 500 kΩ costs a fraction of a dB at the pickup's
  resonance — the guitar's own 250–500 kΩ volume pot already loads it harder than we do. R4 = 1 kΩ
  limits ESD/RF current into the input; no capacitor there, because any capacitance at this node
  lowers |Zin| at 20 kHz (22 pF would already pull it to 0.36 MΩ).
- **Gain 1.21** (R5 4.7k / R6 22k, both on hand). A 1 V-peak hot humbucker lands at 1.16 V
  peak on the Seed pin: **−3.8 dBFS** for the Seed's 3.6 Vpp full scale, **−1.1 dBFS** if the
  Seed3 turns out to be 2.64 Vpp. If stage D shows the Seed3 full scale is the lower one and
  Ben plays active pickups, **omit R6** → unity gain, 1 V peak → 0.96 V peak = −2.8 dBFS. One
  resistor, nothing else changes.
- **R6 returns to the buffered VBIAS_IN, not to a cap to ground.** The gain-set current
  (up to 45 µA peak) must flow into a stiff node; this is why VBIAS_IN is buffered by U1B.
- **VBIAS_IN = 5.155 V, above mid-rail (4.3 V), and U1 = TLC2272 (review item 3).** The bias
  was raised for the TL072, whose input common-mode range does not reach the negative rail: TI
  guarantees linear operation only ≥ 4 V above V− (typically ≥ 3 V), so at 5.155 V a TL072 is
  guaranteed only to **1.15 V peak** (typ. 2.1 V) — a worst-case unit can phase-reverse on a
  1.2–1.5 V humbucker peak with nothing to show for it on the CLIP indicator. The **TLC2272**
  (TI CMOS dual, DIP-8, pin-for-pin with the TL072: 1 OUT A · 2 −IN A · 3 +IN A · 4 V− · 5 +IN B ·
  6 −IN B · 7 OUT B · 8 V+) has an input range from **V− to V+ − 1.5 V** (datasheet recommended
  range) and a rail-to-rail output: at our 8.6 V rail the input is fine from 0 V to 7.1 V, i.e.
  **+1.95 V / −5.15 V around the bias — beyond the codec's own 1.55 V peak full scale on both
  sides**, so no excursion inside the usable range can reverse. Other numbers for our stage
  (datasheet): supply 4.4–16 V single ✓; GBW 2.2 MHz → closed-loop ≈ 1.8 MHz at ×1.21 ✓; slew
  3.6 V/µs vs 0.23 V/µs needed for 1.8 V peak at 20 kHz ✓; noise 9 nV/√Hz (better than the
  TL072's 18); input bias 1 pA (offset across R3: nil); supply current 2.2 mA for the dual
  (TL072: 2.8) — the power budget does not move; output swings to within 10 mV of the rails at
  light load, so the input stage's own clipping moves from 7.1 V up to ≈ 8.5 V (+2.9 V above
  bias → the codec clips first by a wider margin). The bias stays at 5.155 V: nothing else
  depends on it and it keeps the TL072 usable as the fallback in the same socket. Divider
  14.7 kΩ (10k + 4.7k) / 22 kΩ, 100 µF → fc 0.18 Hz. Part: **TLC2272IP** (BOM, shopping delta).
- **Seed-side node biased at 1.65 V (VMID = 3V3A/2) via R8 100 kΩ** so that the two clamp
  diodes sit symmetrically ±2.25 V around the signal — exactly the codec's 0 … 3.3 V window.
  (First simulation pass had this node at 0 V and D5 clipped every negative half-cycle at
  −0.6 V: 12 % THD at 1 V peak. Fixed; the lesson is recorded here on purpose.) R16/R17 100k
  + C27 1 µF filter the 3V3A rail (fc 3.2 Hz) so nothing on that rail reaches the pin. The
  DC on the Seed3 pin is harmless: Electrosmith's own kit puts 4.5 V DC on it.
- **R7 = 1 kΩ in series with the Seed pin**: with the op-amp swinging at most ±3.6 V and
  the clamps at ±2.25 V, the current the codec's own protection can ever see is
  (3.6 − 2.25)/1 kΩ ≈ 1.4 mA; at power-up the +5 V step through C22 is absorbed by D4 into
  3V3A (≤ 1.3 mA for ≈ 0.2 s). Loss into 30 kΩ ∥ 100 kΩ: −0.36 dB (included in the gain).
- **Output stage inverting, gain −1 (R9 = R10 = 10 kΩ)**, + input on VBIAS_OUT = 4.3 V.
  Inverting pins the op-amp's common-mode voltage at 4.3 V, so the TL072 CM limit is never an
  issue at the codec's full 1.41 V peak (a follower would dip to 2.9 V, below the guaranteed
  range). Symmetric swing ±2.8 V → clips at 2.0 Vrms, 2× the codec maximum. (A 22 pF across
  R10 was in the first draft; removed because it is awkward to place on a breadboard and the
  stage is stable without it — step overshoot into 500 pF goes from 0.8 % to 10 %, no ringing.
  If an output ever oscillates, 22 pF across R10 is the fix.) **Polarity is inverted**; the input stage is
  non-inverting, so the pedal as a whole inverts. Inaudible on its own; firmware can
  negate `out[]` if absolute polarity matters when blending with a dry signal elsewhere.
- **VBIAS_OUT is an unbuffered 22k/22k/100 µF divider**: the inverting stages' + inputs draw
  picoamps, so buffering changes nothing (simulated: identical PSRR, see table). The spare
  TL072 #3 stays spare.
- **R11 = 100 Ω** series (shopping delta; 1 kΩ on hand works at −0.8 dB into 10 kΩ) isolates
  the TL072 from cable capacitance: 10 % single overshoot into 500 pF, no ringing. **R12 10 kΩ**
  (review item 2; was 100 kΩ) keeps the jack at 0 V and, more importantly, sets the output
  coupling time constant: C25 · (R12 ∥ R_amp) = 0.1 s into a 1 MΩ amp input (HPF corner
  **1.6 Hz**; 3.2 Hz into a 10 kΩ input). With 100 kΩ the time constant was ≈ 1 s — the same
  as the bias rails' rise time — so the 4.3 V bias ramp at power-up passed almost whole to the
  amp for several seconds (§3). Level cost of 10 kΩ: −0.09 dB into a 1 MΩ amp, −0.26 dB into
  10 kΩ ∥ 500 pF; Zout is still R11 (100 Ω).
- **Coupling caps**: C20 100 nF film (into R3 1 MΩ → 1.6 Hz; R31 sits on the source side and
  does not change that); C22/C23/C25 10 µF electrolytics (10 kΩ loads → 1.6–3.7 Hz). Polarity marked in the schematic; the + end is
  always the op-amp/bias side (4.3–5.2 V), the − end the 0–1.65 V side.
- **Decoupling**: 100 nF film across pins 8–4 of each op-amp, 47 µF on the analog +9 V rail.

## 2. Results (all from `spice/out/results.md`, regenerated by `run_all.sh`)

| Quantity | Target | Simulated | Pass? |
|---|---|---|---|
| Input stage gain, jack → Seed pin, 1 kHz | ×1.2 ± 0.1 (small gain) | +1.31 dB = ×1.163 (×1.214 op-amp × 0.958 R7/30k∥100k divider); **×1.00 (+0.03 dB) if the pin is the codec's own 5 kΩ** — bring-up 1.2a decides | yes |
| Input stage −3 dB points | < 10 Hz, > 30 kHz | 2.0 Hz … 1.61 MHz | yes |
| Input impedance | 500 kΩ (R31 ∥ R3; was ≥ 1 MΩ before the tip bleed) | 501 kΩ @20 Hz, 500 kΩ @1 kHz, 500 kΩ @20 kHz | yes (1.1 MΩ with the optional 2.2 MΩ pair) |
| Input stage THD at 1 V peak in, 1 kHz | < 0.1 % | 0.0006 % (macromodel floor; real TL072 ≈ 0.003 %, TLC2272 similar per datasheet) | yes |
| Input stage clipping onset (THD > 1 %) | at/above codec full scale | op-amp: **1.59 V peak in** (output hits 7.08 V). Codec 0 dBFS: **1.55 V peak in** (3.6 Vpp FS) or 1.13 V peak (2.64 Vpp FS) | yes: the codec clips first (by 0.2 dB) |
| Hot humbucker 1 V peak → Seed pin | < full scale | 1.16 V peak = −3.8 dBFS (3.6 Vpp FS) / −1.1 dBFS (2.64 Vpp FS) | yes |
| U1 input common-mode margin | no phase reversal inside the codec's range (±1.55 V peak at the jack) | **TLC2272:** range 0 … 7.1 V → +1.95 V / −5.15 V around the 5.15 V bias — covers the codec range on both sides. TL072 fallback: guaranteed to 1.15 V peak (V(+in) min 4.15 V at 1 V peak = 0.15 V margin), typically 2.1 V | yes with the TLC2272; fallback marginal above 1.15 V peak |
| Input stage at 20 kHz, 1 V peak | flat, no slew limit | ×1.163, THD 0.001 % (slew needed 0.15 V/µs ≪ 13 V/µs) | yes |
| Output stage gain, Seed out → jack, 1 kHz | ×1 | −0.26 dB into 10 kΩ ∥ 500 pF; −0.17 dB into 1 MΩ; −1.67 dB with the 1 kΩ fallback R11 (R12 = 10 kΩ now loads it) | yes |
| Output stage −3 dB points (10 kΩ ∥ 500 pF) | < 10 Hz, > 30 kHz | 3.7 Hz … 1.8 MHz (1.6 Hz corner into a 1 MΩ amp: C25 10 µF × R12 10 kΩ) | yes |
| Output impedance | ≈ 100 Ω | 100 Ω @1 kHz, 99 Ω @10 kHz; 186 Ω @100 Hz, 792 Ω @20 Hz (that is the 10 µF coupling cap's reactance, not the amplifier) | yes |
| Output stage THD at 0 dBFS (1.41 V peak) | < 0.1 % | 0.001 % (model floor) | yes |
| Output stage clipping onset | > 1.41 V peak | 2.81 V peak at the codec = 1.99 Vrms (6 dB above codec max) | yes |
| Step into 10 kΩ ∥ 500 pF | no ringing | 10 % single overshoot, no oscillation (0.8 % with the optional 22 pF across R10) | yes |
| **Power-up thump at the jack** (1 MΩ amp input; behavioural op-amp, supply 0 → 8.6 V in 5 ms) | short and small | **R12 = 10 kΩ: 1.47 V first edge, > 0.1 V for 1.5 s, 0.16 V at 1 s, energy ÷ 26** vs R12 = 100 kΩ: 1.50 V, > 0.1 V for 5.2 s, 1.38 V at 1 s. Into a 10 kΩ amp: 0.8 s vs 1.4 s. The 1.5 V first edge is the TL072's output floor (its output sits 1.5 V above V− until VBIAS_OUT passes it) and lasts the 0.1 s coupling time constant; R12 cannot remove it, only a mute could | yes (review item 2) |
| **Plug-in pop at the codec pin** (guitar 10 kΩ plugged in, tip previously floating) | none | with R31: **−6 mV**; without R31: codec pin driven to −0.62 V (D5 clamp), U1 input to 0.3 V, > 50 mV off for 1.0 s | yes (review item 1) |
| Bias PSRR, +9 V → VBIAS_IN | — | −39 dB @10 Hz, −59 dB @100 Hz, −79 dB @1 kHz (divider −6 dB, then −20 dB/dec above 0.18 Hz) | — |
| Bias PSRR, +9 V → VBIAS_OUT unbuffered / buffered with U3A | buffer only if it helps | −63/−63 dB @100 Hz, −83/−83 dB @1 kHz — **identical** | no buffer |
| +9 V ripple → output jack | — | −57 dB @100 Hz (output stage has a noise gain of 2 from VBIAS_OUT), −77 dB @1 kHz. A bad supply with 50 mVpp of 100 Hz ripple gives **78 µVpp** at the jack (−82 dB below a 1 Vrms signal) | fine |
| Whole chain, Seed3 = unity pass-through | ≈ unity | +1.05 dB = ×1.13 analog (in-stage ×1.163 × out-stage ×0.970); −3 dB 4.5 Hz … 1.4 MHz. **Real pedal:** the Seed's input full scale is 1.27 Vrms but its output full scale is 1.00 Vrms, so a digital unity pass-through adds ×0.787 → **overall ×0.90 (−0.95 dB)**; stage D/E of BREADBOARD.md measure exactly this | yes |
| Pass-through at phone level 0.30 Vrms 1 kHz | — | Seed pin 16: 0.349 Vrms; Seed pin 18: 0.349 Vrms if the codec's in/out full scales are equal, **0.275 Vrms** with the Seed datasheet figures; jack out = pin 18 × 0.98 | the stage-D/E numbers |
| Pass-through at 0.30 Vrms, 100 Hz | — | Seed pin 0.349 Vrms, jack out 0.338 Vrms (same: use 100 Hz if the DMM is slow) | — |

Plots: `spice/out/01_gain_zin.png`, `01_thd_vs_level.png`, `01_waveforms.png`,
`02_gain_zout.png`, `02_thd_step.png`, `03_psrr.png`, `04_passthrough.png`, `05_powerup.png`,
`06_plugin_pop.png`.

Clipping ladder (1 kHz, input stage), from `01_thd_vs_level.png`:

| Vin peak | Seed pin peak | THD | op-amp output max | + input min |
|---:|---:|---:|---:|---:|
| 0.30 V | 0.35 V | 0.0005 % | 5.52 V | 4.85 V |
| 1.00 V | 1.16 V | 0.0006 % | 6.37 V | 4.15 V |
| 1.50 V | 1.74 V | 0.13 % | 6.96 V | 3.65 V |
| 1.60 V | 1.85 V | 1.1 % | 7.02 V (clipping) | 3.55 V |
| 2.00 V | 2.16 V | 7.3 % | 7.07 V | 3.15 V |

## 3. What the simulation cannot show (taken from datasheets instead)

- **U1 common-mode limit / phase reversal.** The Boyle macromodel lets a TL072's inputs go to
  ~1 V above V−; the real part does not (guaranteed only ≥ 4 V above V−, typ. ≥ 3 V), and
  beyond that its output can snap to the positive rail for the duration of the excursion —
  a crackle with no CLIP indication. That is why **U1 is a TLC2272** (input range V− to
  V+ − 1.5 V, datasheet): 0 … 7.1 V on our rail, i.e. −5.15 / +1.95 V around the bias, wider
  than the codec's ±1.55 V peak full scale, so the codec clips first on both sides and nothing
  reverses. With the TL072 fallback the old rule holds: fine to 1.15 V peak guaranteed, ≈ 2.1 V
  typical; active pickups (EMG, up to ~2–3 V peak) should be played with the guitar volume
  backed off or R6 omitted. (U2's inputs sit at the fixed 4.3 V bias — inverting stage — so
  the TL072 is fine there; at power-up they are briefly below range, see the thump note.)
- **Output swing.** Model: 1.52 V from each rail. Datasheet typical at 10 kΩ: 1.5 V; worst
  case 3 V (±12 V min at ±15 V). The whole 9 V-pedal industry designs to the typical value;
  so does this board. If a particular TL072 clips early, the symptom is onset at ~1.0 V peak
  input instead of 1.6 V, and the fix is R6 omit (unity gain).
- **Noise.** TLC2272: 9 nV/√Hz (TL072 fallback 18) → 1.3 (2.5) µVrms over 20 kHz at the
  input, ×1.16 → −116 (−110) dBFS at the Seed pin (3.6 Vpp FS). R3 ∥ R31 = 500 kΩ contributes
  91 nV/√Hz but is shunted by the source (guitar ≈ 10 kΩ) so it is not seen. Irrelevant next to
  a 24-bit codec's own floor. The −86.8 dBFS "bare board" figure in the review is a
  floating-input peak, not a noise floor.
- **Power-up behaviour** — now simulated (`05_powerup.cir`, behavioural dominant-pole
  op-amp clamped 1.5 V from the rails, because the Boyle model will not start from 0 V).
  VBIAS_OUT rises with τ = 1.1 s; the output coupling is C25 × (R12 ∥ R_amp). With the old
  R12 = 100 kΩ and a 1 MΩ amp (τ ≈ 0.9 s) the jack followed the ramp: > 1 V for 5 s. With
  **R12 = 10 kΩ** (τ ≈ 0.1 s) it is differentiated away: 0.16 V at 1 s, 0.06 V at 2 s. What
  remains in both cases is a **1.5 V edge in the first 2 ms**, decaying in 0.1 s: the TL072's
  output cannot go below V− + 1.5 V, so U2A's output jumps there as soon as the rail is up,
  long before VBIAS_OUT arrives. Caveat: during that first ≈ 0.8 s U2's inputs are below the
  TL072's common-mode range and a real unit may park its output at the *top* rail instead —
  a +7 V edge rather than +1.5 V, same 0.1 s duration. Either way: normal for an unmuted
  pedal; the play test says 9 V first, amp volume up afterwards. A relay/JFET mute (the
  review's deferred item 5 could double as one) or a TLC2272 in U2 as well would remove the
  edge; out of scope for v1. Measure at bring-up with the meter's max-hold on the jack.
- **Seed3 full scale and input impedance** — see §0; measured in stage D.

## 4. Component list of this section (feeds BOM.csv)

| Ref | Value | On hand? | Notes |
|---|---|---|---|
| U1 | **TLC2272IP** DIP-8 + socket | **no** → delta (TL072 on hand is the fallback) | U1A input buffer, U1B bias buffer; CMOS input range to V− |
| U2 | TL072 DIP-8 + socket | yes (3) | U2A/U2B outputs; U3 spare (socket only) |
| R1 | 10 kΩ | yes | VBIAS_IN divider top (with R26) |
| R26 | 4.7 kΩ | yes | in series with R1 |
| R2 | 22 kΩ | yes | VBIAS_IN divider bottom |
| R3 | 1 MΩ | yes | input bias; Zin = R3 ∥ R31 = 500 kΩ |
| R31 | 1 MΩ | yes (3 of 10 used) | tip bleed — plug-in pop fix (review 2026-12-31); 2.2 MΩ pair optional |
| R4 | 1 kΩ | yes | gate series |
| R5 | 4.7 kΩ | yes | feedback |
| R6 | 22 kΩ | yes | gain set (omit for unity) |
| R7 | 1 kΩ | yes | Seed series |
| R8, R16, R17 | 100 kΩ | yes | Seed node reference, VMID divider |
| R9, R10 (+ R27, R28) | 10 kΩ | yes | inverting output stage |
| R11 (+ R29) | **100 Ω** | **no** → delta (1 kΩ fallback) | output series |
| R12 (+ R30) | **10 kΩ** (was 100 kΩ) | yes (all ten 10 kΩ now used) | jack pull-down / output HPF 1.6 Hz — power-up thump fix (review 2026-12-31) |
| R13 | 10 kΩ | yes | mutes unused Audio In R |
| R14, R15 | 22 kΩ | yes | VBIAS_OUT divider |
| C20 | 100 nF film | yes | input coupling |
| C22, C23, C25 (+ C32, C34) | 10 µF/50 V electrolytic | yes (5 — all used) | coupling; + toward op-amp side |
| C27 | 1 µF film | yes | VMID filter |
| C15, C26 | 100 µF/25 V | yes (shared count with POWER.md) | bias filters |
| C13, C14 | 100 nF film | yes | op-amp decoupling |
| C12 | 47 µF/25 V | yes | analog rail |
| D4, D5 | 1N4148 | yes | clamps |
