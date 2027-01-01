# Enclosure — print plan (PETG, Bambu Lab)

> **BEFORE SLICING — the 3MF files carry NO printer or filament preset.** They hold the geometry, orientation and per-object overrides only, so Bambu Studio applies whatever your wizard defaults are (Ben's Mac defaulted to A1 + PLA). In Bambu Studio: **Printer → Bambu Lab X1 Carbon, P1S or H2D (0.4 nozzle)** and **Filament → Generic PETG** (or the PETG you loaded), *then* slice. The Noisebridge fleet is H2D, 2× X1C, P1S, A1 Mini — there is no plain A1. Check the Objects list: base = 4 walls / 25 % / 0.2 mm, lid = 4 walls / 100 % zig-zag / 0.16 mm.


Files: `exports/base.stl`, `exports/lid.stl`, `exports/gauge.stl` (plus `.step` of each, `pedal_assembly.step` for Fusion). Bambu Studio projects: `pedal_prints_bambu-plate-1.3mf` (base + lid), `-plate-2.3mf` (gauge), and single-part `lid_only_bambu.3mf` / `base_only_bambu.3mf` for printing the lid first. All carry the per-object walls/infill/layer-height overrides (as a full-height layer range plus object settings).

Note on the 3MF internals (checked against the real file): `layer_config_ranges.xml` numbers objects 1,2 while `model_settings.config` and the 3D model use 2,3. That is the PrusaSlicer/Bambu convention this file follows — ranges are keyed by 1-based object index, settings by object id — and it matches the "Layers" item Ben saw under each object. One-glance check: the lid's Layers item must read 0.16 mm / 100 %, the base's 0.2 mm / 25 %; if they are swapped, tell me and I will change the exporter path.
The same files are under **Build it** in the model page: https://claude.ai/artifact/3popbcx96Bp5JgBc7n8J2v

## Order of printing

1. **Gauge plate first** (~20–25 min, ~9 g). Test-fit a pot, LED bezel, jack and footswitch bushing, an M3 screw, and melt two inserts into its bosses. Adjust `clr` (default +0.3 mm) in `main.asm` if holes are tight or sloppy, and `insert_d` if the inserts are loose or split the boss. Re-export before printing the box.
2. **Lid** (2.5–4 h, ~89 g). Check the knob-row pockets come out 2.5 mm thick and the OLED recess floor 1.9 mm.
3. **Base** (4–6 h, ~177 g). Fit inserts while the lid prints.

Time estimates are for 0.2 mm layers at Bambu "standard" PETG speeds on an X1C/P1S; H2D similar; the A1 Mini is slower.

## Printer choice

The box is now **175 mm wide**. That is inside the A1 Mini's 180 mm bed only by 2.5 mm a side: no room for a brim, skirt must be off, and PETG likes a brim. **Prefer the X1C / P1S / H2D (256 mm beds).** The lid (171.6 mm) and gauge fit the A1 Mini comfortably. If the A1 Mini is the only option for the base, print it diagonally with a 3 mm brim, or set `layout = 0` (150 mm, three pots).

## Settings (per part)

| | Base | Lid | Gauge |
|---|---|---|---|
| Material | PETG (any brand; matte PETG hides layer lines) | PETG | PETG |
| Layer height | 0.20 mm | **0.16 mm** (better countersinks and window chamfer) | 0.20 mm |
| Walls | **4** (makes the 3 mm wall fully solid; the vent test wanted it) | 4 | 3 |
| Infill | 25 % gyroid | **100 %** (the switch zone takes the stomp; 25 % failed the stress test badly) | 25 % |
| Top/bottom layers | 5 / 4 | n/a (solid) | 4 / 4 |
| Orientation | **open side up**, as exported | **top face down**, as exported | flat, bosses up |
| Supports | **none** (checked: 0 mm² needs support) | **none** | none |
| Plate | textured PEI | **textured PEI** — this becomes the visible top skin; smooth PEI gives a gloss top if preferred | textured PEI |
| Brim | 3 mm brim recommended (long PETG part) | none needed; add mouse-ear brims at the corners if lifting | none |
| Bed / nozzle | 70–75 °C / 240–250 °C | same | same |
| Cooling | 30–50 % after layer 3 | same | same |
| Elephant's foot | the model has a 0.6 mm chamfer on the base bottom and 1.5 mm on the lid top; set 0.1 mm elephant-foot compensation too | | |

The 3MF carries these walls/infill/layer values as a height-range modifier per object (Process › Objects). Bambu Studio applies them over the global preset; check them there rather than in the global tab. STL files take whatever your preset says, so set the lid to 100 % infill by hand if you slice the STL.

USB-C port: a 14 × 9 mm rectangular hole in the far wall with two Ø3.4 screw holes; its 14 mm top edge is a short bridge and prints without support (checked, longest bridge 13 mm). Fit the port from outside with the kit's M3 × 10 screws and M3 nuts (or nylocs) on the inside.

Vents: the six exhaust slots are vertical stadium slots in the far wall; their arched tops are 2 mm bridges and print without support. The six intake slots are holes in the first layers of the floor; the first-layer squish can narrow them by ~0.2 mm (the 0.3 mm chamfer and the 2.4 mm width allow for it). After printing, hold the base up to the light and poke a 2 mm drill or a cable tie through any intake slot that skinned over.

Hole quality: all through-holes in the walls are horizontal cylinders (Ø9.8–12.3). Bambu bridges them fine; leave "bridge over infill" default. If the top of a wall hole droops, the +0.3 mm clearance covers it, but a quick pass with a 10 mm / 12 mm drill or a round file cleans it up.

## Bambu Studio notes

- Open `pedal_prints_bambu-plate-1.3mf` (base + lid) and `-plate-2.3mf` (gauge). They are laid out for a 256 mm bed; choose your printer profile when prompted.
- Seam: paint the lid's seam onto the back (far) edge or use "aligned, rear" so no seam scar lands on the front/knob area. For the base choose "aligned" on a rear corner.
- Arachne wall generator on (default) keeps the 1.3 mm lip and 1.5 mm ledge clean.
- "Only one wall on top surfaces" on, "ironing" **off** (the visible lid face is on the plate, not the top).
- Z-hop 0.4 mm helps the nozzle clear the 48 mm corner posts and stomp posts.
- The lid's countersinks print as 45° cones against the bed: no support, no sag.

## Heat-set inserts (M3 × 5.7, brass, 12 places)

Where: 4 corner posts (lid screws), 4 board standoffs, 2 gauge bosses (practice), and 2 spare in the gauge if you want to test pull-out.

1. Soldering iron at **230–250 °C** with a flat or conical tip (an M3 insert tip is ideal; a plain conical tip works).
2. Sit the insert in the Ø4.0 hole, tapered end down. Hold the iron vertical, let the insert's own weight plus light pressure sink it — **do not push the iron**; PETG melts fast.
3. Stop when the top is **0.2–0.5 mm proud**, lift straight up, then immediately press a flat cold surface (a steel ruler or the gauge plate's back) onto it to seat it flush and square. Square matters more than depth: a tilted insert makes the lid screw bind.
4. Let it cool 30 s before loading. Clean the tip on brass wool; PETG strings.
5. Corner posts: the hole is 6.5 deep for a 5.7 insert, so a little melt can flow under it. If an insert goes in crooked, reheat and lift it out with the iron, clear the hole with a 4 mm drill by hand, retry.
6. Burn hazard: the iron and the brass insert stay hot for minutes; park the lid/base on something you don't mind marking.

## Assembly order

1. Inserts into the base (8) while the lid is printing.
2. Rubber feet on the dimples under the base.
3. Jacks and DC into the walls (nuts outside). Dress the input jack's ground lead away from the ESP32 corner (rear-left). The 7805 goes on the board's rear-right corner under the exhaust slots, heatsink up (see DIMENSIONS.md).
4. Perfboard onto the standoffs with M3 × 6 screws; plug in the Seed3 (centre-front) and ESP32 (rear-left, antenna toward the far wall).
5. Lid hardware from underneath: OLED (M2.5 × 5 self-tapping into the pilot holes — go gently, PETG strips if over-torqued), pots and encoder (nut + washer on top, lockwasher below if supplied), LED bezels, footswitches last (their bodies drop into the cradles only when the lid closes).
6. Wire, then close with 4 × M3 × 10 countersunk screws. Hand-tight only.

## Vent wall test (base, as printed, PETG 4 walls / 25 %)

Tab "Kick at the vents": 100 N boot push on the slot zone plus 30 kg on the ledge above it, base held by its four feet with the lid bracing the lip, target ×2. Result with vents: **factor 1.68, deflection 0.33 mm** (finished solve). The same load on a no-vent copy of the base gave ≈ 2.5. So the slots cost about a third of the wall's reserve against a kick, most of it recovered by the inner pad; the weakest spot is the bottom end of the first slot on the inside. Fine for the loads a back wall sees; don't stand on the back edge of an open base.

## What the stress test says (lid, as printed, PETG solid)

Two tests are saved in the model page (tabs "100 kg stomp on a switch" and "40 kg normal stomp"), both to a ×2 safety-factor target I set before solving:

- 40 kg on one switch: factor **1.49** (target 2 → its tab says Too weak), deflection 0.37 mm (limit 0.5 → pass).
- 100 kg on one switch: factor **0.60**, deflection 0.92 mm (limit 1.0, estimate).

The weakest place is the front corner of the switch-zone pad. In plain terms: a normal stomp should be fine; standing full-weight on one switch may yield the lid around that switch over time. What is meant to limit that: the lid is solid PETG, 4 mm with a 5 mm pad, three posts under the switch row, and a cradle under each switch body that takes over once the lid has flexed 0.3 mm (a single-part test cannot credit the cradle). If Ben stomps hard, the cheapest upgrades are a 22–25 mm OD × 1.5 mm steel washer under each footswitch nut, or printing the lid in PETG-CF / PC (roughly double the strength). These are estimates from a solver on a typical print; a poorly bonded print would be far weaker (the tool's "poor print factor" is 0.2–0.5). Have someone qualified check the design before it is used.
