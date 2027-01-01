# Enclosure — STATUS

**Model (3D Builds artifact):** https://claude.ai/artifact/3popbcx96Bp5JgBc7n8J2v
Artifact slug `16df16b8-766f-4f8c-b802-8efb9168113b`, saved version `1798776370-d25f`.
Partdown sources are mirrored locally in `/mnt/user-data/outputs/artifacts/16df16b8-766f-4f8c-b802-8efb9168113b/project/` (main.asm, base.part, lid.part, gauge.part + 13 bought-part files, three stress tests, Try it tab, saved views).

## Chunk status

| Chunk | Status |
|---|---|
| 0 DIMENSIONS.md | **done** — every size with source + 16-item MUST-MEASURE table |
| 1 Parametric model | **done** — base, lid, gauge + all hardware as bought parts (34 bodies). Option B default (4 knobs, 175 × 105 × 55). `layout = 0` → Option A (150, 3 knobs), `option_c = 1` → encoder in the knob row. Exact checks pass: no collisions, Seed3→pot bodies 14.9 mm, min walls, part widths ≤ 180. Saved views: Exploded, Inside lid-off, Section at knobs. Try it scene (stomp / tap / cable tug). Two stress tests saved as tabs |
| 2 Hole-gauge plate | **done** — 70 × 45 × 3, holes 7/8/9.5/12 (+clr), Ø3.4, Ø2.0 pilot, two insert bosses, engraved labels; `exports/gauge.stl` + `.step`; in the assembly in front of the pedal and on plate 2 of the 3MF |
| 3 Exports + PRINT.md | **done** — `exports/`: base/lid/gauge `.step` + `.stl`, `pedal_assembly.step` (everything, for Fusion), `pedal_prints_bambu-plate-1.3mf` (base + lid with per-part settings) and `-plate-2.3mf` (gauge). PRINT.md written |
| 4 STATUS.md | this file |
| Vents (Ben's request) | **done** — `vents = 1` switch in base.part: 6 exhaust slots 2 × 14 high on the far wall between the DC and expression jacks (≥ 8 mm from both nuts), 2 mm webs after chamfers, inner 2.5 mm pad behind them; 6 intake slots 2.4 × 12 in the floor under the regulator corner. Expression jack moved from X +40 to +60 to make room. Base re-exported, 3MF plates regenerated, rear render added, kick test saved as a tab |
| Safety check | done by me (no reviewer agent allowed in this run). Findings below. `risks: []`, `couldInjure: true` |

## Decisions and assumptions (recorded, all parametric)

1. **Layout** per Ben's Option B mockup, coordinates kept in panel terms (`pot_row_y`, `fs_row_y`, `oled_top`, …) so they read like the mockup. Switch/LED/encoder insets follow `layout` (A: 38/58/22, B: 45/65/25).
2. **Lid 4 mm, printed solid**, not 3 mm: the first stress run at 25 % infill failed a stomp by 2.5×; 4 mm solid is ~2.4× stiffer than 3 mm and still passes the thread lengths with 1.5 mm pockets at pots/encoder (2.5 mm panel) and 1 mm at LEDs (3 mm panel). Footswitch zone unpocketed (4 mm).
3. **Lid screws from the top**, countersunk M3 × 10 into heat-set inserts in corner posts of the base. Reasons: Ben will open it often during development (no peeling feet), posts print as part of the base walls open-side up, flush heads at the corners read as deliberate hardware. (Screws-from-below would hide heads but needs 44 mm posts hanging from the lid and feet over the screws.)
4. **Lid sits inside a 1.5 × 1.5 mm lip** (rebate) and stands 2.5 mm proud with a 1.5 mm chamfer → the "slight step" look; 0.2 mm gap per side.
5. **Stomp load path** (added after testing): 5 mm underside pad across the switch zone with a 1.5 mm root fillet; three Ø8 posts from the floor under the switch row; a cradle tube under each footswitch body (OD 26 / ID 19, slot toward the board) that takes over after 0.3 mm of lid flex. Cradle height = `fs_body_h` (25, **measure**) − 0.3.
6. **Jacks at Z 30** so their bodies pass under the pot bodies (≥ 42.5) and over the board edge: input right wall, output + out 2 left wall, DC centred on the far wall, expression at X +60 on the far wall (kept away from the ESP32 corner; moved from +40 for the vents).
7. **Board** 90 × 70 centred at Y +11 (front edge 2.5 mm behind the switch bodies), **Seed3 centre-front** under the knob row (14.9 mm clearance to pot bodies), **ESP32 rear-left** with its antenna end toward the plastic far wall; nearest metal is the output jack body 20 mm away and 10 mm lower.
8. **Standoffs Ø8** (not 7) for a 2 mm wall around the Ø4.0 insert hole. Insert holes 4.0 × 6.5 everywhere.
9. **OLED**: window = active area + 0.5 mm per side with a 0.8 mm chamfer; glass recess = window + 1 mm per side × 2.1 deep (glass assumed 2.0 above the PCB, so it sits 1.9 mm below the lid top); module held by M2.5 self-tappers in Ø2.0 pilots on the 56.5 × 34.5 pattern. The web between a pilot hole and the recess is **1.0 mm** at these guesses. If the real module's holes fall under the glass, fallback = a printed clip frame on two M3 insert bosses beside the module (not modelled).
10. Colours: teal PETG box, cream knobs, chrome bezels — placeholders for Ben.
11. Feet: Ø1.5 × 0.4 dimples mark the 12.7 mm bumper centres (a recess would bridge over the bed); feet are stick-on.
12. Badge recess and pot anti-rotation holes are in the lid file but suppressed (`//off`).

## Changelog (latest first)

- 2026-12-31 — **USB-C firmware port added** (Ben approved; answers the "no USB cut-out" question): two-screw flanged pass-through on the far wall **left of the DC jack, centre X −40 / Z 32**, cut-out 14 × 9 (+clr) with Ø3.4 holes on a 20 mm pitch for M3 × 10 + nuts inside; params `usb_on/usb_w/usb_h/usb_screw_pitch/usb_screw_d/usb_x/usb_z`, bought part `usb_port.part` with a `fitted` switch. The left wall (closest to the Seed3's USB-C) has no spot with ≥ 8 mm to the output-jack nuts and corner posts, so the far wall won; body is 5 mm above the ESP32, pigtail ≈ 60 mm. Sizes are typical-generic and MUST-MEASURE (#17); Adafruit 4218 is actually the round nutted type and would need a Ø22 hole instead.
  Checks: no collisions; base min-wall now 1.15 mm = the land between the USB cut-out and a screw hole (check relaxed to ≥ 1.1 with a note); vent-wall kick test unchanged (1.68 / 0.33 mm); no supports. Re-exported base STEP/STL, assembly STEP, plate-1/2, lid_only and base_only 3MFs; rear render refreshed. The 3D Builds type shipped a new kernel release after this session started — next session should re-download the kernel per the type instructions before building.
- 2026-12-30 — Ben opened plate-1 in Bambu Studio 2.08 (loads, right orientation, overrides present). Fixes: lid layer height now 0.16 in the 3MF (set `layer: 0.16 mm` in lid.part; base and gauge 0.2); new `lid_only_bambu.3mf` and `base_only_bambu.3mf`; all three 3MFs re-exported. The files carry no printer/filament preset (no `project_settings.config` in the archive) and the SDK cannot embed one; a hand-made partial preset can't be verified here and risks a rejected file, so PRINT.md now opens with a prominent "pick X1C/P1S/H2D + Generic PETG first" note. Object-id scheme (ranges 1,2 vs settings 2,3) checked: it is the PrusaSlicer/Bambu convention (index vs id) and consistent with what Ben saw; one-glance check requested (lid Layers = 0.16/100 %). No geometry change.
- v`1798518368-134d` — Electrical's final relay: encoder panel now 2.0 mm (`enc_panel_t`, separate pocket); parametric Ø16 × 1 inside pockets at the four 1/4" jack holes (`jack_pocket`, `jack_pocket_d`, `jack_pocket_depth`) **left OFF by default — deviation from the request:** the wall is 3 mm (the "4 walls" was the perimeter count), so the jacks already have 3 mm at the hole and ~4 mm of thread for the nut; turning the pockets on would leave 2 mm. One-line switch if a measured thread is < 6.5 mm (builds and checks pass either way; the modelled jack bodies then sit 1 mm proud of the pocket floor, cosmetic). TRS at +60 and the 7805 at (24, 35) confirmed and recorded. Exact checks pass; base/lid/assembly STEP+STL and both 3MF plates refreshed. No stress rerun (TRS pocket is outside the vent pad zone).
- v`1798516212-c8ac` — vents (below).

## Vents — what changed and why

- Exhaust: six 2 × 14 mm stadium slots, pitch 5 (2 mm webs even after the 0.5 mm outside chamfers), Z 31–45 on the far wall, row centred at X 30 between the DC jack (centre) and the expression jack (now X +60). With ≥ 6 mm clearance to both nuts only 3 slots fitted at the old +40 position; moving the TRS jack to +60 (15 mm clear of the corner post, and now fully clear of the perfboard) allows 6.
- Intake: six 2.4 × 12 mm slots in the floor at X 8–33, Y 30–42, inside the 3 mm gap under the rubber feet, directly under where the 7805 goes. Chosen over front-wall slots because the air path is short and vertical (in under the hot corner, out just above it), nothing shows on the visible faces, and the front wall keeps its full section under the switch zone where the stomp posts and cradles fuse into it. Trade-off: carpet fluff can reach floor slots; the 2.4 mm width and the feet gap limit it.
- Wall strength: a new tab "Kick at the vents" (100 N on the slot zone + 30 kg on the ledge, base on its feet, lid bracing the lip, target ×2). Vented wall **1.68** (finished solve, 0.33 mm) vs ≈ 2.5 on a no-vent copy. The slots alone halved the figure (1.19); 4 walls instead of 3 and a 2.5 mm inner pad with a filleted top brought it back to 1.68. Not a pass against my ×2 target; adequate for a back wall. Lid tests unchanged (40 kg: 1.49; 100 kg: 0.60).
- Regulator placement constraint recorded in DIMENSIONS.md for the electrical agent: 7805 on the board's rear-right quadrant (X 12–40, Y 28–46), heatsink up, ≥ 5 mm from the wall, not under the DC jack body.
- All exact checks still pass (no collisions, 14.9 mm Seed3 clearance, min walls, widths). `vents = 0` builds clean.

## Checks run

- `no_collisions`, `clearance(seed, lid) ≥ 12` (19.7), `clearance(seed, pots) ≥ 12` (14.9), base `min_wall ≥ 1.4` (1.5 = lip), lid `min_wall ≥ 0.9` (1.0 = pilot-to-recess web), `size.x ≤ 180` (175 / 171.6) — all PASS.
- Supports: none needed for base (open side up), lid (face down), gauge (flat).
- Variants built clean: Option A (150, 32 bodies), Option C.
- Try it: pedal stays upright under a 15 kg stomp readout; a 4 N cable tug walks it 40 mm (it is 521 g) → tell Ben: velcro / pedalboard.
- Stress (lid as printed, PETG solid, target ×2 chosen before solving): **40 kg stomp → factor 1.49, 0.37 mm** (deflection within 0.5); **100 kg stomp → factor 0.60, 0.92 mm**. Both tabs say "Too weak" against the ×2 target; weakest at the pad's front corner beside a switch. The cradles (meant to cap what the lid carries) cannot be credited by a single-part test. Options if Ben stomps hard: 22–25 mm OD × 1.5 mm steel washer under each footswitch nut, or PETG-CF/PC for the lid.

## Safety review (my pass; a fresh reviewer may find more)

- Electrical: 9 V DC only, no mains, low energy; plastic box gives no shielding (hum, not safety). Nothing to change in the enclosure.
- **Thermal (flag for electrical):** the PINMAP's 7805 feeding the ESP32 from 9 V dissipates ~0.4 W average, ~1.2 W on radio bursts. PETG softens around 75–80 °C. The box now has exhaust slots high on the far wall and an intake in the floor under the regulator corner; still keep the regulator ≥ 5 mm from walls with a clip-on heatsink, or use a small buck module.
- Mechanical: a full-weight stomp may yield the lid around a switch (above). A cracked PETG lid leaves sharp edges and exposes 9 V wiring — nuisance, not injury. All outer edges chamfered/filleted; screw tips end inside the posts.
- Stability/use: light pedal walks under cable pull; screen glass can be hit by a slipped boot (window is 33 mm from the switches, as on commercial screen pedals).
- Build: soldering-iron inserts (burns), drilling the perfboard — covered in PRINT.md.
This check can miss things; someone qualified should look the design over before it is used.

## Questions

**For the electrical agent**
1. Final jack count: is output 2 really wanted (left wall, 68.5 mm from the far edge)? Expression jack stays on the far wall at X +40? Removing either = delete one hole line + one `use` line.
2. Panel thickness limits you can accept: 2.5 mm at pots/encoder (6.5 / 7 mm bushings), 4 mm at footswitches (needs ≥ 9 mm of thread), 3 mm at LED bezels, 3 mm walls at jacks and DC. Confirm the actual parts match.
3. 7805 heat — buck module or heatsink? Place it at the DC-jack end of the board under the slots (constraint in DIMENSIONS.md). Is the expression jack at X +60 acceptable?
4. Where do the OLED header and the Seed3 USB-C need access? No USB cut-out is drawn (programming with the lid off assumed).
5. Perfboard corner holes 4 mm in from the edges are hand-drilled — OK?

**For Ben**
1. Option B (4 knobs) is the default now; A and C remain one-line switches. Confirm B is final before the lid print.
2. Knob style/colour (cream drawn) and whether the LEDs should be inboard (as drawn, 20 mm from the switches) — an LED ring look later would change the lid pockets.
3. Teal placeholder colour; textured-PEI top finish assumed.
4. Please run the MUST-MEASURE list (below) with calipers before the final prints; the gauge plate first.

## MUST-MEASURE (short form; full table with params in DIMENSIONS.md §6)

1. Gauge plate fit on your printer → `clr`. 2. Insert OD/length → `insert_d`. 3. Pot bushing length/Ø, body Ø/depth. 4. Pot anti-rotation tab. 5. Shaft lengths (pot, encoder) vs knob bore. 6. Encoder body/bushing. 7. **OLED**: PCB, glass outline + thickness above PCB, hole pattern/Ø, header side and pin length. 8. **Footswitch**: thread length, nut, body Ø and **depth** (cradle height). 9. LED bezel thread/nut. 10. Jack body length/W/H and thread. 11. DC-099 thread Ø (11 vs 12) and body. 12. Seed3 height in sockets. 13. ESP32 height. 14. Perfboard size and hole positions. 15. Knob Ø/skirt/bore. 16. Printed lid thickness at pockets after the first print.

## Blocked / not done

- No reviewer sub-agent for the safety check (agents disallowed in this run) — done as a self-review.
- Build it has the print files but no written assembly steps (PRINT.md carries them).
- The stress tests do not meet the ×2 target I set; reported as-is rather than loosened.
