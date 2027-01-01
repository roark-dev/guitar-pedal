# Hardware workstream — STATUS

Owner: electrical agent. Workspace: `hardware/`. Last update: 2026-12-30 — all chunks (0–5) delivered; **step viewer, probe diagrams, part pictures and play test added (changelog at the bottom).**

## Deliverables at a glance

| File | What it is |
|---|---|
| `PINMAP.md` (v1) | every Seed3 / ESP32 pin, verified against libDaisy `daisy_seed.h` + Seed datasheet; TRS detection table; changelog |
| `POWER.md` | topology, budget (300 mA typ / 638 mA worst at 9 V), 7805 thermal, OLED on 3V3D, reverse polarity, ferrites, decoupling table, test criteria |
| `ANALOG.md` + `spice/` | input buffer (U1 TLC2272) / output buffer / bias PSRR / pass-through / power-up thump / plug-in pop simulated in ngspice; plots in `spice/out/` |
| `DESIGN-REVIEW-2026-12-31.md` | the analog-chain review: findings, effect table, decisions (1–3 done, 4–5 deferred) |
| `schematic/` | KiCad 8 project, `btpedal.pdf`, `svg/btpedal.svg`, ERC 0/0, netlist XML; generated from `tools/btpedal_netlist.py` |
| `BOM.csv`, `SHOPPING-DELTA.md` | one row per part (+ J7 rear USB-C extension, a non-schematic panel item); what Ben must buy vs the on-hand list |
| `BREADBOARD.md` | staged build A–H with expected readings, tolerances, "if X check Y" |
| `PERFBOARD.md` | 30 × 24 placement on the 70 × 90 board, zones, ground strategy, hole tables, soldering order |
| **`ASSEMBLY.md`** | the 235-step illustrated guide (Parts 0–4) that the orchestrator lifts into Ben's plan; pictures in `assembly/img/` (SVG + PNG); 47 probe-placement pictures under the checkpoint tables; play test after Checkpoint H |
| **`assembly/breadboard-steps.html`** | one-part-per-screen viewer of Part 1 (597 KB, self-contained): same step numbers, auto-zoomed board, part picture, check screens with tap-to-see probe placement, play test; progress kept in localStorage |
| `assembly/*.py` | layout data + validators + renderers; `build_assembly_md.py` assembles ASSEMBLY.md |

## ⚠️ PIN CHANGES vs PINMAP v0 — firmware agent please read

| Signal | v0 | **v1** | Why |
|---|---|---|---|
| OLED DC | D11 | **D9** (pin 10) | libDaisy `SSD130x4WireSpiTransport` default (`Pin(PORTB,4)`); SPI1 runs TX-only so MISO is free |
| OLED RES | D12 | **D11** (pin 12) | harness on 5 adjacent pins (8–12); override the default D30 with one config line |
| Expression tip | A3/D18 (pin 25) | **A4/D19 (pin 26)** | A3 is a 3.3 V-only pin; the external jack gets a 5 V-tolerant pin |
| Knob 4 | A4/D19 | **A3/D18 (pin 25)** | swapped with the above; knob 4 is standard (Ben) |
| Expression ring sense | — | **A5/D20 (pin 27)** NEW | ratiometric reading + plug-type detection (PINMAP.md table) |
| ESP32-C3 UART | GPIO20 RX / GPIO21 TX (UART0) | **GPIO4 RX / GPIO5 TX (UART1)** | keeps the ROM boot log (115200 on GPIO21) off the protocol link |

Also: Audio In R (pin 17) is tied to AGND via 10 kΩ; the output stage is **inverting** — firmware's `kInvertOutput = true` is correct for this hardware (bring-up 1.3).

Coordinator notes received and applied:
- (a) footswitch mode is firmware-only; **both LEDs sized for equal ≈ 2 mA** (red 680 Ω, blue 220 Ω) so either LED can show a slot state.
- (b) TRS jack as two-button external footswitch: detection table + recommended box wiring (tip–sleeve / ring–sleeve switches, or 470 kΩ ladder on the tip for TS cables) in PINMAP.md; matches bring-up 3.4/3.5.
- (c) **Four knobs are standard**: knob 4 on A3/D18 (pin 25) is a regular part in schematic, BOM, breadboard stage F, perfboard and ASSEMBLY.
- (d) enclosure questions 1–5 answered below.
- (e) enclosure final (vents, 7805 window, TRS at X +60, 4 mm walls) and firmware questions a/b/c answered below; ASSEMBLY first-power-up points at `firmware/HARDWARE-BRINGUP.md` step 0 and never describes flashing.

## Chunk table

| Chunk | Deliverable | Status | Test result | How to re-run |
|---|---|---|---|---|
| 0 | PINMAP.md v1 | **done** | every pin cross-checked against `daisy_seed.h` + datasheet v1.0.5 Table 2 + libDaisy peripheral pin tables | `grep -n "constexpr Pin" libDaisy/src/daisy_seed.h` |
| 0 | POWER.md | **done** | worst-case 9 V draw 638 mA (< 1 A); 7805 Tj 64 °C worst free-air, 89 °C worst in the closed box; dropout margin 1.6 V | `python3 hardware/tools/power_budget.py` |
| 1 | Analog front end, SPICE (ANALOG.md) | **done, revised 2026-12-31** | Zin 500 kΩ (R31 tip bleed ∥ R3), gain ×1.163 (+1.31 dB; ×1.00 if the Seed3 pin is the codec's own 5 kΩ), 2 Hz–1.6 MHz, THD 0.0006 % @ 1 Vpk, op-amp clips at 1.59 Vpk in vs codec FS 1.55 Vpk; out stage −0.26 dB, Zout 100 Ω, clips at 2.0 Vrms, HPF 1.6 Hz (R12 10 k); power-up thump energy ÷ 26, plug-in pop 6 mV; bias PSRR −59 dB @ 100 Hz. U1 = TLC2272 (CM to V−). | `bash hardware/spice/run_all.sh` (ngspice 42 + numpy/matplotlib, ~40 s) |
| 2 | KiCad 8 schematic + ERC + BOM + shopping delta | **done, regenerated 2026-12-31** (R31, R12/R30 10 k, U1 TLC2272) | ERC 0 errors / 0 warnings; KiCad netlist == Python netlist (87 components, 60 nets → NETLIST MATCH); PDF + SVG; `BOM.csv`; `SHOPPING-DELTA.md` | `schematic/README.md` |
| 3 | BREADBOARD.md | **done** | three-board layout proven equal to the schematic netlist (union-find over every hole; lead spans checked) → `BREADBOARD MATCHES SCHEMATIC`; 8 stage images × 3 boards | `python3 hardware/assembly/layout_breadboard.py && python3 hardware/assembly/render_breadboard.py` |
| 4 | PERFBOARD.md | **done** | placement validated (no hole conflicts, no body over a lead, keep-outs) and the routed board's connectivity == netlist → `PERFBOARD MATCHES SCHEMATIC`; 75 wires + 45 bridges + 9 bus runs; 7805 lands in the enclosure's window (see below) | `python3 hardware/assembly/layout_perfboard.py && python3 hardware/assembly/render_perfboard.py` |
| 5 | **ASSEMBLY.md** + `assembly/img/*.svg,png` | **done** | 235 numbered steps; every breadboard step list and every perfboard/harness table is generated from the validated layout files; every probe point quoted in a checkpoint was re-resolved against the layout connectivity (script in this session, all 46 matched); all 40 image references exist | `cd hardware/assembly && python3 render_breadboard.py && python3 render_perfboard.py && python3 render_panel.py && python3 build_assembly_md.py` |

## Answers to the firmware agent (questions a–c) and requests

**(a) Input gain ×1.16 vs a hot humbucker.** Confirmed as is; no trim pot. (Review 2026-12-31: if the Seed3 pin is the TAC5242's own 5 kΩ input the chain gain is ×1.00 — bring-up 1.2a measures it; U1 is now a TLC2272 so a 1.5 V peak cannot phase-reverse the input stage either way.) Numbers (ANALOG.md): input-referred codec full scale = 1.55 Vpk (using the Seed datasheet's 3.6 Vpp figure — Seed3 value still to be measured, BREADBOARD stage D writes it down); the TL072 stage clips at 1.59 Vpk input, i.e. analog and digital clipping coincide, and the clamps (D4/D5 around a 1.65 V bias) sit at ±2.25 V, outside the range. A hot passive humbucker peaks ≈ 1 Vpk → −3.8 dBFS; a typical single-coil ≈ 0.3 Vpk → −14 dBFS. Only active pickups / line sources (> 1.5 Vpk) clip, and for those the documented option is to **omit R6** (gain → ×1.00, FS → 1.8 Vpk at the jack); on the breadboard that is pulling one resistor, on the perfboard one unsoldered part. A digital pad cannot help (clipping happens before the ADC), so instead please add a **clip indicator** in the DIAG build (|sample| > 0.95 FS for > 2 ms → flash the red LED / log `clip`) so Ben can decide on R6 with his own guitar.

**(b) SPI1 hardware NSS, single device.** Confirmed: the OLED is the **only** SPI1 device. Used: NSS D7/PG10, SCK D8/PG11, MOSI D10/PB5. **D9/PB4 (SPI1 MISO) is the OLED DC line**, which is exactly libDaisy's `SSD130x4WireSpiTransport` default (`TWO_LINES_TX_ONLY`, `miso = Pin(PORTX,0)`, `dc = Pin(PORTB,4)`), so keep the transport TX-only and do not assign MISO. Nothing else on the board touches PG10/PG11/PB4/PB5; RES is D11/PB15-replacement (see PINMAP: RES = D11, not the default D30).

**(c) ESP32 5 V burst decoupling.** On the perfboard **C6 100 µF + C7 100 nF sit at the module's 5V pin** (ESP pin 8I; C6 at 9I–9H, C7 at 7J–7L, i.e. one hole away), fed through FB2 + D3 (1N5817) from the 7805 output, which has its own C4 100 µF + C5 100 nF. A 335 mA / 2 ms TX burst is carried by the 7805 (1 A part); the 100 µF only bridges the regulator's ≈ 10 µs response (ΔV ≈ 35 mV). The bigger effect is D3's drop rising from ≈ 0.2 V to ≈ 0.35 V at 335 mA, so the module's 5V pin dips from ≈ 4.7 V to ≈ 4.55 V during a burst — still ≥ 1 V above what its on-board 3.3 V LDO needs. On the breadboard the same caps are on board A, ≈ 20 cm of jumper away from the module on board C: acceptable for bring-up; if the ESP32 resets while a phone connects, move C6/C7 to board C next to the module (BREADBOARD stage H notes this).

**Requests to firmware (nice-to-have, not blocking):**
1. DIAG serial line every 500 ms with raw ADC codes for A0–A5 and the switch/encoder states — it turns BREADBOARD stage F into a one-glance test.
2. `System::ResetToBootloader()` as a Settings-page item, so the pedal can be reflashed lid-on through the optional panel USB-C extension the enclosure agent parametrised.
3. In bring-up 1.2 add a line-level test: 1 kHz at a known level in, read the peak dBFS from the log, so the Seed3 codec's real full-scale voltage gets written down once (it decides whether R6 stays).
4. ADC: the Electrosmith pedal kit uses `SPEED_810CYCLES_5` with 16× oversampling; with our 100 nF on each wiper anything ≥ 64 cycles is fine.
5. Boot state: nothing wired on the footswitch pins reads "released" (internal pull-ups), so the bring-up order in ASSEMBLY (Seed3 before switches) is safe; confirm the pedal does not boot into the tuner page if pin 1 is low at reset (a breadboard jumper could be).

## Answers to the enclosure agent

### Final-geometry check (relay (e))

- **7805 position:** on the perfboard at holes 24C/25C/26C (columns from the left wall, rows from the rear). With the 90 × 70 board centred at Y +11 and hole margins 8.2 / 5.8 mm, the regulator body is at **board-local X +24, Y +24 → global X ≈ +24, Y ≈ +35**: inside your window (X 12–40, Y 28–46), ≈ 13 mm from the far-wall inner face (≥ 5 ✓), under the exhaust slots (X 17.5–42.5) and above the floor intake (X 8–33, Y 30–42) ✓. Clip-on heatsink fins vertical, tab toward the rear. Nothing above it. Not under the DC jack: the jack body (X ±7, Y 29.5–49.5) covers board columns 13–18, rows A–G; the only tall part there was R23 (standing 1 MΩ) — ASSEMBLY now fits it as a flat hairpin, everything else in that patch is ≤ 5 mm.
- **ESP32:** rear-left corner (columns 2–8, rows B–I), antenna toward the rear wall, ≈ 45 mm from the 7805 ✓.
- **TRS jack at X +60: acceptable.** It clears the board's rear-right corner by 7 mm and the heatsink by > 20 mm. Its three wires run along the far wall just under the lip, above the heatsink, to pads at column 9; cut length raised to 180 mm.
- **Perfboard holes:** 4 mm in from the corners, Ø3.2; your Ø8 posts reach 8 mm in from the edges and the nearest pads (30A, 30X) are 4.5 mm from the post centres — fine with low joints; ASSEMBLY tells Ben to end the bus at column 29 if a joint touches a post.
- **Seed3 USB-C:** points at the left wall, 30 mm free (board column 1 at the left wall, row A at the rear).

### Base walls — 3 mm (corrected 2026-12-30)

The relay said "4 mm"; the enclosure agent clarified that the "4 walls" in PRINT.md is the slicer perimeter count and the base wall is **3 mm** everywhere at the jack holes. With 3 mm: a 7 mm NYS229-class thread leaves ≈ 4 mm for the nut → **no pocket needed for any common bushing**; the enclosure's parametric Ø16 × 1 mm inside pockets (`jack_pocket`) stay **off** by default and are the one-line fix if a measured thread is < 6.5 mm (MUST-MEASURE 10). DC-099 (≈ 7.5 mm thread) fine at 3 mm. ASSEMBLY.md Part 3 and its generator now say exactly that. Lid unchanged: pots 2.5 mm ✓, encoder **2.0 mm** (done by the enclosure agent, `enc_panel_t`), LED bezels 3 mm ✓, footswitches 4 mm ✓.

### Earlier questions 1–5 (kept for the record)

1. **Jack count: five holes.** J1 input (right wall), J2 output L (left wall), J3 output R — keep the hole (optional stereo; a printed hole can be plugged, a missing one cannot be added), J5 TRS expression/ext-switch on the far wall (now X +60), DC-099 centred on the far wall.
2. **Panel thickness:** pots Alpha 16 mm M7 × 0.75, 7 mm bushing → 2.5 mm pocket comfortable (7 mm hole; anti-rotation tab Ø2.5 at 8 mm if used). Encoder EC11: 5 mm bushing on most → 2.0 mm pocket or measure. Footswitch M12 × 1, 10–11 mm thread → 4 mm ✓. LED bezels 8 mm: ≈ 6 mm thread → ≤ 3.5 mm ✓ at 3 mm. 1/4" jacks and DC-099: see the 4 mm table above.
3. **7805 heat: keep 7805 + clip-on heatsink for v1, with your vents; do not bolt the heatsink to a PETG post.** Closed-box estimate: inside air +2.5 °C typ / +4 °C worst; θJA ≈ 39 °C/W still-air → **Tj 44 °C typ, 89 °C worst-case-sustained** (continuous Wi-Fi TX, which BLE never does); heatsink surface 40 °C typ / 80 °C worst → ≥ 10 mm air to any wall, fins vertical. Fallback if the heatsink measures > 60 °C in the closed box: Traco **TSR 1-2450** drop-in (same three holes, ≈ 0.15 W loss, no heatsink). Your floor intake + far-wall exhaust is exactly the chimney I asked for.
4. **USB-C:** lid-off programming in v1; keep the parametric (default off) far-wall hole for a panel-mount USB-C extension; Seed3 oriented with its USB-C toward the left wall with ≥ 30 mm free. The OLED header needs no outside access; the ESP32's USB is lid-off only.
5. **Perfboard corner holes:** hand-drilled Ø3.2 at 4 mm in from the edges is fine; the layout keeps the corners clear. If Ben's board already has holes, use those and set the post pattern from the measured positions (MUST-MEASURE 14).

## Tooling found/installed in this container

- ngspice 42 (apt), KiCad **8.0.8** (`kicad-cli sch erc` works; installed from the Ubuntu 25.04 pocket because the KiCad PPA is blocked here), librsvg (`rsvg-convert`) / cairosvg for PNG, Python 3.13 with numpy/matplotlib.
- Seed3 datasheet page (docs.daisy.audio) is **blocked** from this container. Used instead: Daisy Seed datasheet v1.0.5 (electrokit mirror) and Electrosmith's open-source **Seed3 Pedal Dev Kit** KiCad project (github.com/daisyaudio/Seed3-DevKit-Pedal, CERN-OHL-P), renders in `hardware/ref/`. Seed3-specific numbers that remain **unverified**: codec full-scale input/output level (Seed v1: 3.6 Vpp in, 1 Vrms out), input impedance (Seed v1: 30 kΩ), 3V3 regulator current. Each has a multimeter check in BREADBOARD.md / ASSEMBLY stage D.

## Open items (none blocking)

- Enclosure: nothing open — 3 mm walls without jack pockets agreed; encoder pocket 2.0 mm done.
- Firmware: the five requests above; none change hardware.
- Ben: SHOPPING-DELTA.md (2 × 100 Ω, 680 Ω, 220 Ω, fourth B10K pot, one more 100 µF, one more female header strip); measure the Seed3 codec level at ASSEMBLY stage D and write it in BREADBOARD.md.

## Changelog 2026-12-30 — breadboard step viewer round

- **`assembly/breadboard-steps.html`** (new, 597 KB, one file, no network): 193 placement screens + 8 check screens + intro + play test, steps **7–207** numbered exactly as ASSEMBLY.md Part 1 (the build script re-reads ASSEMBLY.md and fails if any step text/number disagrees). Prev/Next, ← →, single-finger swipe (pinch zoom untouched), stage picker A–H + ▶ play test, progress bar, done boxes and check boxes in localStorage (try/catch), "Parts for this stage" drawer, part picture per step with a "how to recognise it" line, probe placement per check row (tap a row). Replaying the step sequence rebuilds all 60 schematic nets exactly; every layout item appears in exactly one step.
- **Renderer refactor** (`render_breadboard.py`): `svg_board()` gained `vis/tag/chrome/clip` options and `stage_items()/item_line()` are shared with the viewer; **all 17 stage SVGs, 17 PNGs and 8 step lists are byte-identical** to the pre-refactor render (checked outside the outputs folder — files written under `/mnt/user-data/outputs` get a C2PA manifest injected after writing, so their on-disk checksums change on every write regardless of content).
- **`checks_breadboard.py`** (new): the 51 checkpoint rows as data (where / expect / tol / if_not / mode / power / probes). `bb_stage_text.py` now derives the Markdown tables from it; wording identical to the published tables (asserted). **`render_probes.py`** (new): 47 probe-placement pictures `assembly/img/probe_<stage>_<n>.png` (600 px), parts faded, red/black probe glyphs, mode + power badge; cross-board rows (A8, D24, H45–H47) are vertical two/three-board strips. 4 rows have no location by design (A9 heatsink touch, E5 amp listen, G2 screen look, H7 phone). ASSEMBLY.md shows them in a 2-column grid under each checkpoint table. **Checkpoint P1/P2 (perfboard) not done this round** — they are prose steps, not tables; same treatment possible later with the perfboard renderer.
- **`render_parts.py`** (new): 22 part-picture templates (resistor with the real 5 bands, ceramic/film with the 3-digit code, electrolytic with print and long + leg, 1N5817 vs 1N4148, ferrite, 7805, TL072, jumper/lead by colour, Seed3, ESP32-C3, OLED, pot, EC11, footswitch, LED, TS/TRS/DC jacks with the step's lug highlighted). Viewer only (ASSEMBLY.md has no per-stage parts list).
- **Play test** section added to ASSEMBLY.md between Checkpoint H and "Finished breadboards" and as the viewer's last screen (power-up order incl. bench supply, ≤ 15 cm jack leads, why more hum, 15-row checklist with "if not → stage").
- **Bench-supply note** (BK Precision 1621A / Thandor TS1542S, 9.0 V, ~300 mA limit) on the viewer's Checkpoint A screen; *not* added to ASSEMBLY.md (kept byte-identical apart from the requested additions) — say if it should go there too.
- ASSEMBLY.md changes this round, all intended: viewer link at the top of Part 1, play-test section, probe grids under the 8 checkpoints, Part 3 "3 mm walls ✓ for every common bushing" / DC "3 mm ✓". Step numbering unchanged (235).
- `hardware/README.md` (new) indexes the folder and links the viewer. (The repo-level README is outside my folder — coordinator to link `hardware/assembly/breadboard-steps.html` there.)

### Things the one-part-at-a-time rendering exposed (nothing electrical; all documented, none fixed silently)

1. **Three jumpers sit one row off between the stage pictures and the finished board** — steps 54 (B col 8: row b in the stage-B picture, row c in the final/viewer), 104 (B col 26 row j → i), 105 (B col 41 row a → b). Cause: rows were assigned per stage, and a later part in the same column takes the earlier row in the composite. Same column, same net, so the text is still correct; the viewer uses the global assignment so a part never moves. One-line fix if wanted: use `assign_rows("H")` for every stage in `render_breadboard.main()` — changes two stage pictures and three ASSEMBLY lines; not applied because this round required the pictures unchanged.
2. **Rail-link jumpers have no column.** The nine rail-to-rail links (6 in stage A, 3 in stage D) are drawn at column 20 and the text says only "top red rail → Board B top red rail". Any hole works electrically, but on boards whose rails are split in the middle the chosen end matters — Checkpoint A row 4 catches that. Suggest naming the end ("the rail holes nearest the neighbouring board") in the layout data next round.
3. **Flying-lead colours differ between breadboard and perfboard harness** for the same lug (e.g. J5 ring: orange on the breadboard, brown in the harness table; D6 anode red vs violet). Harmless, but if Ben re-uses the breadboard leads on the perfboard the colours will not match the harness table.
4. **"9 V current" rows** (B16, D27) assumed a specific method for the diagram: meter in series at the DC jack — red probe on the red (sleeve) wire end, black probe in A col 2 with the wire lifted. The text only said "9 V current".
5. **ESP32-C3 Super Mini pin order** is an assumption (clones differ); the step says to check the silkscreen first.
6. The white jumper/lead is drawn light grey on the cream board — low contrast in both the pictures and the viewer; cosmetic.

## Changelog 2026-12-31 — J7 rear USB-C port (Ben approved; enclosure agent cutting the hole)

- **J7 spec chosen:** flanged panel-mount USB-C extension, female socket on a **2-screw flange with 18 mm hole centres / Ø3 mm holes**, 20–30 cm pigtail to a **male USB-C plug**, USB 2.0 (480 Mbit, data + VBUS) is all the Seed3's DFU/CDC needs. References: SparkFun CAB-15455 (15 cm, M3 × 10 screws supplied, $15), Amazon "USB C panel mount extension cable female to male 0.3 m with screws" (≈ $5–9, same 18 mm flange), Adafruit 4218 is the *round* nut-mounted variant (Ø21.5 mm hole, $10) if the enclosure agent prefers a round hole. Screws: 2 × **M3 × 8–10** pan-head (supplied) — countersunk M3 or M2.5 self-tappers only if the enclosure agent's flange recess/pilots call for it; BOM note says to align with `enclosure/DIMENSIONS.md`. Added to `BOM.csv` (J7, Category Cable, panel part, not on the schematic) and to SHOPPING-DELTA "must buy" (Amazon ≈ $5).
- **Electrical:** the Seed3 header has **no 5 V pin** (36/37 = USB HS data, unused), so a laptop on J7 can only feed the Seed3's own VBUS; USB + VIN together is Electrosmith's rated case. D3 is unaffected — it guards the *ESP32's* USB socket against back-feeding the 7805 rail, a different path. Worst-case path and the ground-loop expectation written in POWER.md (decisions table + grounding paragraph), PINMAP.md v1.1 changelog, and the play-test intro (ASSEMBLY.md + viewer): hum with a laptop attached is a ground loop, unplug after flashing.
- **ASSEMBLY.md:** Part 3 gets two steps (mount the flange with two screws; pigtail to the Seed3 with a gentle loop + one zip tie on a standoff) and a J7 row in the panel-parts table; Part 4 gets the closed-box check (serial DIAG lines through the rear port; Settings → Update firmware (USB) enumerates `0483:df11`). Now 238 steps; **Part 1 numbering (7–207) unchanged**, viewer rebuilt and still passes its ASSEMBLY.md cross-check.
- Open for the enclosure agent: hole position/cut-out and screw type in DIMENSIONS.md (BOM/ASSEMBLY say "per DIMENSIONS.md"); pigtail length 20–30 cm assumes the port is on the rear or left wall within ~20 cm of the Seed3's USB-C at the left wall.

## Changelog 2026-12-31 (later) — analog design review, items 1–3 implemented

Record: `DESIGN-REVIEW-2026-12-31.md` (findings, effect table, decisions: 1–3 accepted, 4 ×2 output stage and 5 relay bypass deferred).

- **R31 1 MΩ** IN_TIP → GND (tip bleed). On-hand value (1 MΩ ×10 in the kit, now 3 used). **Zin = R31 ∥ R3 = 500 kΩ** (was 1 MΩ); 2 × 2.2 MΩ on the nice-to-have list restore 1.1 MΩ. Simulated (`spice/06_plugin_pop.cir`): without R31 a plug-in drives the codec pin to the −0.6 V clamp for 1 s; with it, 6 mV.
- **R12, R30 100 kΩ → 10 kΩ.** Output HPF 1.6 Hz into a 1 MΩ amp (3.2 Hz into 10 kΩ); level −0.26 dB into 10 kΩ ∥ 500 pF (was −0.18), Zout still 100 Ω. New `spice/05_powerup.cir` (behavioural op-amp, supply from 0 V): into a 1 MΩ amp the jack bump goes from > 1 V for 5 s (1.38 V at 1 s) to 0.16 V at 1 s, energy ÷ 26; the remaining 1.5 V / 0.1 s first edge is the TL072 output floor (possibly +7 V on a unit that parks high while its inputs are below range) — only a mute removes it. All ten on-hand 10 kΩ are now used (zero spare, noted in SHOPPING-DELTA).
- **U1 → TLC2272** (input CM range V− … V+ − 1.5 V = 0 … 7.1 V here → +1.95 / −5.15 V around the 5.15 V bias, wider than the codec's ±1.55 V; rail-to-rail output; GBW 2.2 MHz, slew 3.6 V/µs, 9 nV/√Hz, 2.2 mA; DIP-8 pin-for-pin). **Buy: TLC2272IP, DigiKey 296-7117-5-ND (≈ US$9, in stock; TLC2272CP is on 26-week backorder; Mouser 595-TLC2272IP); cheaper substitute if stocked: TLC2262CP.** TL072 stays the fallback in the same socket. U2/U3 TL072. Power budget unchanged.
- Propagated: netlist → schematic (ERC 0/0, NETLIST MATCH, PDF/SVG), BOM.csv (U1 value, R31, R12/R30, Seed3 65 MB), SHOPPING-DELTA.md (TLC2272IP must-buy, 10 kΩ zero-spare, 2.2 MΩ optional), `spice/afe_common.inc` + decks 01/05/06 + `plot_results.py` (+ `05_powerup.png`, `06_plugin_pop.png`), ANALOG.md (revision note, §1, §2, §3, §4), POWER.md (op-amp rows, **400 MHz** instead of 480 MHz — estimate now conservative), PINMAP.md + BOM + this file (**Seed3 65 MB SDRAM variant**), breadboard layout (R31 at B col 18→22 bottom + GND jumper, U1 label) and perfboard layout (R31 flat 30R–30U, GND bus col 30 extended U–X; 46 bridges, 75 wires, 10 bus runs; both validators MATCH), checkpoint tables (new stage-C row: tip at 0.00 V unplugged; stage-E settle wording; probe pictures now 48), BREADBOARD.md, PERFBOARD.md tables, ASSEMBLY.md (240 steps), viewer rebuilt (203 screens, cross-check passes).
- **Part 1 step numbers moved:** R31 is the new **step 69** (old 69–84 → 70–85); its GND jumper is the new **step 86** (old 85 onward → +2). Checkpoints: C 92→94, D 106→108, E 128→130, F 185→187, G 197→199, H 207→209. Parts 2–4: old 208–238 → 210–240.
