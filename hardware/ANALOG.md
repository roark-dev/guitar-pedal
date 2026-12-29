# ANALOG — input buffer, output buffer, bias (Chunk 1)

Simulated with **ngspice 42** and the TI TL072 "Boyle" macromodel (provenance in
`spice/models/README.md`). Re-run everything with `bash hardware/spice/run_all.sh`
(≈ 30 s); netlists in `hardware/spice/*.cir`, plots in `hardware/spice/out/*.png`,
numbers in `spice/out/results.json` / `results.md`. Reference designators below are the
ones used in the KiCad schematic (Chunk 2) and in BREADBOARD.md.

## 0. What the Seed3 presents to us (and what is assumed)

| Item | Value used | Source / status |
|---|---|---|
| Audio input: AC coupled on board | yes | Seed datasheet v1.0.5 ("Audio inputs are AC coupled"); Electrosmith's Seed3 Pedal Dev Kit drives the Seed3 input pin from an op-amp sitting at 4.5 V DC with no series cap (`ref/es-seed3-pedal-devkit-rev4-audio-sheet.png`), which only works if the Seed3 is AC coupled on board. **Treated as confirmed.** |
| Audio input full scale | 3.6 Vpp = 1.8 V peak = 1.27 Vrms (0 dBFS) | Seed v1.0.5 datasheet. **Seed3 unverified**: a note on Electrosmith's Seed3 kit schematic says "2.64 Vpp" (0.93 Vrms) for an earlier codec. Every level below is given for both. Stage D of BREADBOARD.md measures it. |
| Audio input impedance | 30 kΩ | Seed v1.0.5 datasheet Fig 1.2. Seed3 unverified; the design is insensitive to it (1 kΩ series → 0.3 dB at 30 kΩ, 0.1 dB at 100 kΩ). |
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
 J1 tip ──C20 100n──┬── R4 1k ──(+) U1A (TL072 #1) ──┬── R5 4.7k ──┐        gain 1 + 4.7k/22k = 1.21
                    │              (−)──────────────┘             │
                 R3 1M                 │                         R6 22k → VBIAS_IN
                    │                  └──────────────────────────┘
                 VBIAS_IN
                         OUTA ──C22 10µ(+)── R7 1k ──┬── SEED_IN ──► Seed3 pin 16 (AUDIO IN L)
                                                     ├── R8 100k ── VMID (1.65 V = 3V3A·R17/(R16+R17), C27 1µ)
                                                     ├── D4 1N4148 ─►│─ 3V3A      (clamps +3.9 V)
                                                     └── D5 1N4148 ◄│── AGND      (clamps −0.6 V)

 Seed3 pin 18 (AUDIO OUT L) ──(+)C23 10µ── R9 10k ──(−) U2A (TL072 #2) ──┬── R11 100 Ω ──(+)C25 10µ──┬── J2 tip
                                               (+)=VBIAS_OUT   R10 10k ──────────┘                      R12 100k
                                                                                                        AGND
 Seed3 pin 19 (AUDIO OUT R) ── identical U2B stage (C32, R27, R28, C33, R29, C34, R30) ── J3 tip  [optional stereo]
 Seed3 pin 17 (AUDIO IN R)  ── R13 10k ── AGND   (unused input, muted)
 TL072 #3 (U3): spare, socket populated, no connections except power — keep for a future stage.
```

Design choices and why:

- **Input stage non-inverting, TL072 #1 A**, so that the 1 MΩ bias resistor R3 *is* the input
  impedance (an inverting stage would need a noisy 1 MΩ in the signal path). R4 = 1 kΩ limits
  ESD/RF current into the JFET gate; no capacitor there, because any capacitance at this node
  lowers |Zin| at 20 kHz (22 pF would already pull it to 0.36 MΩ).
- **Gain 1.21** (R5 4.7k / R6 22k, both on hand). A 1 V-peak hot humbucker lands at 1.16 V
  peak on the Seed pin: **−3.8 dBFS** for the Seed's 3.6 Vpp full scale, **−1.1 dBFS** if the
  Seed3 turns out to be 2.64 Vpp. If stage D shows the Seed3 full scale is the lower one and
  Ben plays active pickups, **omit R6** → unity gain, 1 V peak → 0.96 V peak = −2.8 dBFS. One
  resistor, nothing else changes.
- **R6 returns to the buffered VBIAS_IN, not to a cap to ground.** The gain-set current
  (up to 45 µA peak) must flow into a stiff node; this is why VBIAS_IN is buffered by U1B.
- **VBIAS_IN = 5.155 V, deliberately above mid-rail (4.3 V).** The TL072's input
  common-mode range does not reach the negative rail: TI guarantees operation only ≥ 4 V above
  V− (VICR min ±11 V at ±15 V), typically ≥ 3 V. With the + input biased at 5.155 V, a 1 V
  peak signal takes it to 4.15 V — inside even the guaranteed range; a 2.1 V peak stays inside
  the typical range. At mid-rail (4.3 V) the guaranteed margin would have been only 0.3 V.
  The price is 0.85 V less positive swing: the op-amp now clips at 7.08 V, i.e. 1.93 V above
  bias, which is still *above* the Seed's 1.8 V full scale (see clipping row below).
  Divider 14.7 kΩ (10k + 4.7k) / 22 kΩ, 100 µF → fc 0.18 Hz.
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
  the TL072 from cable capacitance: 0.8 % overshoot into 500 pF, no ringing. **R12 100 kΩ**
  keeps the jack at 0 V so plugging in does not pop (τ = 1 s after power-up).
- **Coupling caps**: C20 100 nF film (1 MΩ → 1.6 Hz); C22/C23/C25 10 µF electrolytics
  (10 kΩ or 100 kΩ∥30 kΩ loads → 0.7–2.6 Hz). Polarity marked in the schematic; the + end is
  always the op-amp/bias side (4.3–5.2 V), the − end the 0–1.65 V side.
- **Decoupling**: 100 nF film across pins 8–4 of each TL072, 47 µF on the analog +9 V rail.

## 2. Results (all from `spice/out/results.md`, regenerated by `run_all.sh`)

| Quantity | Target | Simulated | Pass? |
|---|---|---|---|
| Input stage gain, jack → Seed pin, 1 kHz | ×1.2 ± 0.1 (small gain) | +1.31 dB = ×1.163 (×1.214 op-amp × 0.958 R7/30k∥100k divider) | yes |
| Input stage −3 dB points | < 10 Hz, > 30 kHz | 2.0 Hz … 1.61 MHz | yes |
| Input impedance | ≥ 1 MΩ | 1.00 MΩ @20 Hz, 1.00 MΩ @1 kHz, 1.00 MΩ @20 kHz (1.9 MΩ at 1 Hz: coupling cap) | yes |
| Input stage THD at 1 V peak in, 1 kHz | < 0.1 % | 0.0006 % (macromodel floor; real TL072 ≈ 0.003 % per datasheet) | yes |
| Input stage clipping onset (THD > 1 %) | at/above codec full scale | op-amp: **1.59 V peak in** (output hits 7.08 V). Codec 0 dBFS: **1.55 V peak in** (3.6 Vpp FS) or 1.13 V peak (2.64 Vpp FS) | yes: the codec clips first (by 0.2 dB) |
| Hot humbucker 1 V peak → Seed pin | < full scale | 1.16 V peak = −3.8 dBFS (3.6 Vpp FS) / −1.1 dBFS (2.64 Vpp FS) | yes |
| TL072 common-mode margin at 1 V peak in | ≥ 4 V above V− (datasheet min) | V(+in) min = 4.15 V → 0.15 V margin to the guaranteed limit, 1.15 V to the typical limit | yes |
| Input stage at 20 kHz, 1 V peak | flat, no slew limit | ×1.163, THD 0.001 % (slew needed 0.15 V/µs ≪ 13 V/µs) | yes |
| Output stage gain, Seed out → jack, 1 kHz | ×1 | −0.18 dB into 10 kΩ ∥ 500 pF; −0.10 dB into 1 MΩ; −0.99 dB with the 1 kΩ fallback R11 | yes |
| Output stage −3 dB points (10 kΩ ∥ 500 pF) | < 10 Hz, > 30 kHz | 2.6 Hz … 1.8 MHz | yes |
| Output impedance | ≈ 100 Ω | 101 Ω @1 kHz, 100 Ω @10 kHz; 188 Ω @100 Hz, 801 Ω @20 Hz (that is the 10 µF coupling cap's reactance, not the amplifier) | yes |
| Output stage THD at 0 dBFS (1.41 V peak) | < 0.1 % | 0.001 % (model floor) | yes |
| Output stage clipping onset | > 1.41 V peak | 2.81 V peak at the codec = 1.99 Vrms (6 dB above codec max) | yes |
| Step into 10 kΩ ∥ 500 pF | no ringing | 10 % single overshoot, no oscillation (0.8 % with the optional 22 pF across R10) | yes |
| Bias PSRR, +9 V → VBIAS_IN | — | −39 dB @10 Hz, −59 dB @100 Hz, −79 dB @1 kHz (divider −6 dB, then −20 dB/dec above 0.18 Hz) | — |
| Bias PSRR, +9 V → VBIAS_OUT unbuffered / buffered with U3A | buffer only if it helps | −63/−63 dB @100 Hz, −83/−83 dB @1 kHz — **identical** | no buffer |
| +9 V ripple → output jack | — | −57 dB @100 Hz (output stage has a noise gain of 2 from VBIAS_OUT), −77 dB @1 kHz. A bad supply with 50 mVpp of 100 Hz ripple gives **78 µVpp** at the jack (−82 dB below a 1 Vrms signal) | fine |
| Whole chain, Seed3 = unity pass-through | ≈ unity | +1.13 dB = ×1.14 analog (in-stage ×1.163 × out-stage ×0.979); −3 dB 3.4 Hz … 0.6 MHz. **Real pedal:** the Seed's input full scale is 1.27 Vrms but its output full scale is 1.00 Vrms, so a digital unity pass-through adds ×0.787 → **overall ×0.90 (−0.95 dB)**; stage D/E of BREADBOARD.md measure exactly this | yes |
| Pass-through at phone level 0.30 Vrms 1 kHz | — | Seed pin 16: 0.349 Vrms; Seed pin 18: 0.349 Vrms if the codec's in/out full scales are equal, **0.275 Vrms** with the Seed datasheet figures; jack out = pin 18 × 0.98 | the stage-D/E numbers |
| Pass-through at 0.30 Vrms, 100 Hz | — | Seed pin 0.349 Vrms, jack out 0.341 Vrms (same: use 100 Hz if the DMM is slow) | — |

Plots: `spice/out/01_gain_zin.png`, `01_thd_vs_level.png`, `01_waveforms.png`,
`02_gain_zout.png`, `02_thd_step.png`, `03_psrr.png`, `04_passthrough.png`.

Clipping ladder (1 kHz, input stage), from `01_thd_vs_level.png`:

| Vin peak | Seed pin peak | THD | op-amp output max | + input min |
|---:|---:|---:|---:|---:|
| 0.30 V | 0.35 V | 0.0005 % | 5.52 V | 4.85 V |
| 1.00 V | 1.16 V | 0.0006 % | 6.37 V | 4.15 V |
| 1.50 V | 1.74 V | 0.13 % | 6.96 V | 3.65 V |
| 1.60 V | 1.85 V | 1.1 % | 7.02 V (clipping) | 3.55 V |
| 2.00 V | 2.16 V | 7.3 % | 7.07 V | 3.15 V |

## 3. What the simulation cannot show (taken from datasheets instead)

- **TL072 common-mode limit / phase reversal.** The Boyle macromodel lets the inputs go to
  ~1 V above V−; the real part does not. Design rule applied: + input never below 4 V
  (guaranteed) for signals ≤ 1 V peak; typical devices are fine to ≈ 2.1 V peak. Beyond
  that the real TL072 output can snap to the positive rail for the duration of the
  excursion — audible as a nasty crackle, not damaging. Active pickups (EMG, up to ~2–3 V
  peak) should be played with the guitar volume backed off or R6 omitted.
- **Output swing.** Model: 1.52 V from each rail. Datasheet typical at 10 kΩ: 1.5 V; worst
  case 3 V (±12 V min at ±15 V). The whole 9 V-pedal industry designs to the typical value;
  so does this board. If a particular TL072 clips early, the symptom is onset at ~1.0 V peak
  input instead of 1.6 V, and the fix is R6 omit (unity gain).
- **Noise.** TL072: 18 nV/√Hz → 2.5 µVrms (20 kHz) at the input, ×1.16 → 3 µVrms at the
  Seed pin = −110 dBFS (3.6 Vpp FS). R3 1 MΩ contributes 129 nV/√Hz but is shunted by the
  source (guitar ≈ 10 kΩ) so it is not seen. Irrelevant next to a 24-bit codec's own floor.
- **Power-up behaviour** (macromodel will not start from 0 V): VDIV_IN τ = 0.88 s,
  VBIAS_OUT τ = 1.1 s, output coupling τ = 1 s → the output jack carries a slow
  (≈ 2–3 s) thump of up to 4 V as the biases rise. Normal for an unmuted pedal; tell Ben to
  power the pedal **before** turning the amp up. A relay/JFET mute is out of scope for v1.
- **Seed3 full scale and input impedance** — see §0; measured in stage D.

## 4. Component list of this section (feeds BOM.csv)

| Ref | Value | On hand? | Notes |
|---|---|---|---|
| U1, U2 | TL072 DIP-8 + socket | yes (3) | U1A input, U1B bias buffer, U2A/U2B outputs; U3 spare (socket only) |
| R1 | 10 kΩ | yes | VBIAS_IN divider top (with R26) |
| R26 | 4.7 kΩ | yes | in series with R1 |
| R2 | 22 kΩ | yes | VBIAS_IN divider bottom |
| R3 | 1 MΩ | yes | input bias / Zin |
| R4 | 1 kΩ | yes | gate series |
| R5 | 4.7 kΩ | yes | feedback |
| R6 | 22 kΩ | yes | gain set (omit for unity) |
| R7 | 1 kΩ | yes | Seed series |
| R8, R16, R17 | 100 kΩ | yes | Seed node reference, VMID divider |
| R9, R10 (+ R27, R28) | 10 kΩ | yes | inverting output stage |
| R11 (+ R29) | **100 Ω** | **no** → delta (1 kΩ fallback) | output series |
| R12 (+ R30) | 100 kΩ | yes | jack pull-down |
| R13 | 10 kΩ | yes | mutes unused Audio In R |
| R14, R15 | 22 kΩ | yes | VBIAS_OUT divider |
| C20 | 100 nF film | yes | input coupling |
| C22, C23, C25 (+ C32, C34) | 10 µF/50 V electrolytic | yes (5 — all used) | coupling; + toward op-amp side |
| C27 | 1 µF film | yes | VMID filter |
| C15, C26 | 100 µF/25 V | yes (shared count with POWER.md) | bias filters |
| C13, C14 | 100 nF film | yes | op-amp decoupling |
| C12 | 47 µF/25 V | yes | analog rail |
| D4, D5 | 1N4148 | yes | clamps |
