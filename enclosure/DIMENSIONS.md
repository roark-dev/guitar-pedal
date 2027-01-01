# Enclosure — dimensions used (v1, Option B default)

Model: https://claude.ai/artifact/3popbcx96Bp5JgBc7n8J2v (3D Builds, parametric Partdown).
Sources: **DS** = datasheet / standard, **TYP** = typical value for this class of part, **ASM** = my assumption, **BEN** = Ben's 2D mockup (Option B), **ORCH** = orchestrator brief.
Every hole below is modelled as nominal + `clr` (print clearance, default **+0.3 mm**). The gauge plate uses the same `clr`.

## 1. Panel coordinates (lid, player's view)

x from the **left** edge, y from the **far** (top) edge. Panel outer = 175 × 105 mm. Assembly axes: X = x − 87.5, Y = 52.5 − y, Z up from the base underside.

| Item | Position (x, y) | Hole / feature | Source |
|---|---|---|---|
| OLED window | centred, x 87.5; window top y 10 (9.5 with margin) | 56 × 28.5 through (55 × 27.5 active + 0.5 mm margin per side), r1 corners, 0.8 mm × 45° chamfer on top | BEN size, ASM margin |
| OLED glass recess (underside) | centred on window (x 87.5, y 23.75) | 58 × 30.5, **2.1 deep** (= glass 2.0 + 0.1) | ORCH "2 mm larger all round" → param `recess_margin` 1 mm beyond window; glass thickness TYP |
| OLED module screws | 56.5 × 34.5 pattern about (87.5, 23.75) → x 59.25 / 115.75, y 6.5 / 41 | Ø2.0 pilot × 3 deep (M2.5 self-tapping) | ORCH "~56 × 34", ASM pilot |
| Encoder EC11 | (150, 23.75) | Ø7 (+clr); underside pocket Ø20 × 2.0 → **panel 2.0 mm** at the bushing (`enc_panel_t`; EC11 bushings are often 5 mm — set 2.5 if Ben's measures 7 mm) | BEN; thickness per electrical |
| Pots ×4 (Alpha 16 mm) | y 57; x 35 / 70 / 105 / 140 (pitch 35 = 175/5) | Ø7 (+clr); underside pocket Ø18 × 1.5 → panel 2.5 mm at bushing | BEN; pocket ASM |
| Anti-rotation tab holes | 8.5 mm toward far edge from each pot | Ø1.5 (+clr), **suppressed** (`//off`) until measured | TYP |
| Footswitches ×2 | y 90; x 45 / 130 (85 apart) | Ø12 (+clr); panel 4 mm thick there | BEN |
| LED bezels ×2 | y 90; x 65 / 110 (inboard of switches) | Ø8 (+clr); underside pocket Ø12 → panel 3 mm at bezel | BEN; pocket ASM |
| Lid screws ×4 | x 8 / 167, y 8 / 97 (5 mm in from inner walls) | Ø3.4 + 90° countersink Ø6.5 | ASM |
| Placeholder badge recess | x 25, y 23.75 | 20 × 8 × 0.6, **suppressed** (prints as a small bridge) | ORCH |

Option A (`layout = 0`): 150 wide, pots 37.5/75/112.5, encoder (128, 23.75), switches 38/112, LEDs 58/92. Option C (`option_c = 1`): encoder joins the knob row at pitch 32 (x 27/59/91/123 on the 150 panel). All one-line switches in `main.asm`.

## 2. Box and printed parts

| Part / feature | Value | Source |
|---|---|---|
| Overall | 175 W × 105 D × 55 H (lid top) | BEN / ORCH |
| Base | 175 × 105 × 52.5 to lip top; wall 3, floor 3; outer vertical edge radius 2; 0.6 mm bottom chamfer, 0.5 mm lip chamfer | ORCH wall/floor; radii ASM |
| Rebate | inner half of wall top dropped 1.5 (lip 1.5 wide × 1.5 tall); lid sits inside, 0.2 mm gap per side; lid top stands 2.5 mm proud → stepped look | ORCH 1.5 mm |
| Lid | 171.6 × 101.6 × **4.0** thick, corner r 2, 1.5 mm × 45° top chamfer; printed **solid** (100 % infill) | ORCH said 3 nominal; 4 chosen for stomp stiffness (see §4) |
| Lid pad | 5 mm thick underside pad across the switch zone (panel y 72.5–100, x 23–152), 1.5 mm root fillet, Ø26 clearance (Ø23 at the plate) around each switch opening to the front edge | ASM, from stress test |
| Corner posts | Ø9 pin + 6.5 mm block fused into each inner corner, screw centre (±79.5, ±44.5), full height to ledge (Z 51) | ASM |
| Heat-set inserts (all) | hole Ø4.0 × 6.5 deep, for M3 × 5.7 brass inserts (OD 4.2–4.6) | TYP (Ruthex/CNC Kitchen M3) |
| Board standoffs ×4 | Ø8 × 8 tall, at board holes (±41, +42) and (±41, −20) i.e. 4 mm in from a 90 × 70 board centred at Y +11 | ORCH (7 OD → 8 for a 2 mm insert wall) |
| Stomp posts ×3 | Ø8 at (0, −37.5) and (±58.5, −37.5), top 0.15 mm under the lid pad | ASM |
| Switch cradles ×2 | tube OD 26 / ID 19, 12 mm slot toward the board, top at Z 25.7 = 0.3 mm under a 25 mm deep switch body | ASM — depends on measured body depth |
| Feet marks | Ø1.5 × 0.4 dimples at (±74.5, ±39.5) for 12.7 mm bumpers | ORCH |
| Gauge plate | 70 × 45 × 3; holes Ø7, 8, 9.5, 12 (+clr), Ø3.4, Ø2.0; two Ø7 × 8 insert bosses; engraved labels 0.5 deep | ORCH |

## 3. Wall hardware (centre height Z 30 above the underside)

| Jack | Wall | Position | Hole | Source |
|---|---|---|---|---|
| Input 1/4" TS | right (+X) | 40.5 mm from far edge (Y +12) | Ø9.5 (+clr), 4 mm deep cut | ORCH |
| Output 1/4" TS | left (−X) | 40.5 mm from far edge (Y +12) | Ø9.5 (+clr) | ORCH |
| Output 2 (optional) | left | 68.5 mm from far edge (Y −16) | Ø9.5 (+clr) | ORCH/PINMAP |
| DC-099 | far (+Y) | centred (X 0) | Ø12 (+clr) | ORCH |
| **USB-C firmware port** (`usb_on`) | far | centre **X −40** (left of the DC jack, player's right when facing the back), **Z 32**; flange spans X −53…−27, Z 25…39 | body cut-out **14 × 9** (+clr, r1 corners) = `usb_w × usb_h`; two **Ø3.4** screw holes (`usb_screw_d`) on a **20 mm** pitch (`usb_screw_pitch`) at X −50 / −30 for **M3 × 10 screws with M3 nuts inside** (inserts will not fit in the 3 mm land between cut-out and screw; set 2.0 for M2.5 self-tap) | two-screw flanged extension, SparkFun CAB-15455 style / Amazon generic; sizes are the typical generic — **MUST-MEASURE** |
| Expression TRS | far | X +60 (toward input side, away from the ESP32; moved from +40 to make room for the vents, 15 mm clear of the corner post, clear of the board) | Ø9.5 (+clr) | ORCH; position ASM |

### Vents (`vents = 1`, all sizes params in base.part)

| Feature | Value | Notes |
|---|---|---|
| Exhaust slots | 6 × (2 wide × 14 tall, round ends), pitch 5 → **2.0 mm webs after the 0.5 mm outside chamfers**; centres X 17.5…42.5 (row centre `vent_cx` 30), Z 31–45 (top 6 mm under the ledge) | far wall, between the DC jack (nut edge X 8 → 8.5 mm clear) and the expression jack (nut corner X 51.9 → 8.4 mm clear). Arched tops print without support |
| Inner vent pad | wall thickened to 5.5 mm on the inside behind the slot zone (X 12.5–47.5), floor to Z 48 with a 1.5 mm fillet on its top edge | restores most of the wall's kick stiffness lost to the slots; stays 1 mm clear of the board's rear edge and 1.4 mm under the OLED PCB |
| Intake slots | 6 × (2.4 wide × 12 long along Y, round ends), pitch 5 → 2.0 mm webs after 0.3 mm chamfers; centres X 8…33, Y 30–42 | in the floor under the regulator corner, inside the 3 mm gap the rubber feet leave; 2.8 mm clear of the rear-right standoff. Chosen over front-wall slots: shortest, vertical air path (in under the hot corner, out just above it), nothing on the visible faces, front wall keeps full strength under the switch zone |
| Open area | exhaust ≈ 160 mm², intake ≈ 165 mm² | |
| `vents = 0` | both patterns become 0.05 mm marks and the pad a 0.05 mm film (no through cut, no errors) | |

**Placement constraint for the electrical agent — 7805 regulator:** put it at the DC-jack end of the perfboard, rear-right quadrant, board X +12…+40 (global X 12–40), board Y +17…+35 (global Y 28–46), tab or clip-on heatsink standing up toward the slots, ≥ 5 mm from the far wall. Not at X ±7: the DC jack body occupies X −7…+7, Y 29.5–49.5, Z 23–37, so parts there must stay under 9 mm tall. The ESP32 stays rear-left, away from the heat.

**Jack pockets (`jack_pocket`, default 0):** the base wall is 3 mm thick everywhere at the jack holes ("4 walls" in PRINT.md is the slicer perimeter count, not the thickness), so a 7 mm NYS229-class thread leaves ~4 mm for the nut and no pocket is needed. If a measured thread is under 6.5 mm, set `jack_pocket = 1`: Ø16 × 1 mm inside pockets at J1 (right), J2/J3 (left) and J5 TRS (far wall, X +60, outside the vent pad zone) leave 2 mm of wall at the hole; checks still pass with it on. The DC-099 (~7.5 mm thread) needs none.

**7805 placement (confirmed by electrical):** X ≈ +24, Y ≈ +35 on the board, ≈ 13 mm from the far wall, fins vertical, directly under the exhaust slots.

**USB port placement — why here.** The Seed3's USB-C faces the left wall (PERFBOARD.md), but the left wall has no legal spot: with ≥ 8 mm to the two output-jack nuts (Y 3.9–20.1 and −24.1…−7.9, Z 21.9–38.1) and to the corner posts (|Y| ≥ 40), no 26 mm flange fits in any segment, nor above or below the nut band (ledge at Z 51, floor at 3). The far wall left of the DC jack is the only flat stretch: flange 19 mm from the DC nut, 22 mm from the corner post, vents and TRS on the other side of the DC jack. Z 32 puts the molded body (Z 27.5–36.5, reaching in to Y ≈ 29.5) 5 mm above the ESP32 (checked) and 14 mm above the board; the rear-left standoff is below it. Pigtail to the Seed3's USB-C ≈ 60 mm in a straight line — a 15 cm (6 in) cable is enough. Note Adafruit **4218** is the *round, nutted* style (Ø21.5–27 hole, ~Ø29.5 nut) and does not match this cut-out; if Ben buys that one, change the far-wall cut to a Ø22 hole (`usb_on = 0` and add a hole) and tell me.

Why Z 30: jack bodies (modelled 16 × 12 × 25) then sit at Z 22–38, below every pot/encoder body (≥ 42.5) and above the perfboard edge (≤ 12.6), so jack Y positions can move freely without clashes.

## 4. Vertical stack (Z from base underside)

| Level | Z |
|---|---|
| Floor top | 3 |
| Board (1.6) on 8 mm standoffs | 11 – 12.6 |
| Seed3 top (15 mm in sockets) | 27.6 |
| Jack bodies | 22 – 38 |
| Pot bodies (10 deep below a 2.5 mm panel) | 42.5 – 52.5 |
| Lid underside / ledge | 51 |
| Lip top | 52.5 |
| Lid top | 55 |
| Knob tops | 73.4 |

Clearance Seed3 → pot bodies = **14.9 mm** (≥ 12 required, checked). Seed3 → lid underside 19.7 mm.

## 5. Bought parts as modelled (all TYP unless noted)

| Part | Modelled size | Notes |
|---|---|---|
| Alpha 16 mm pot | body Ø16 × 10 deep; bushing Ø7 × 6.5; shaft Ø6 × 15 from body; nut 10 A/F × 2.4 | 6.5 bushing per ORCH; shaft length chosen 15 |
| EC11 encoder | body 12.4 × 13.2 × 7; bushing Ø7 × 7; shaft Ø6 × 15 | 15 mm shaft version; a 20 mm shaft needs the knob bore deepened |
| Knob | Ø20 × 15, bore Ø6.2 × 12 with Ø8 × 3 counterbore for the bushing end, skirt 3.4 mm above panel | ASM look (cream) |
| Footswitch | body Ø22 × 25 deep; bushing Ø12 × 10; nut 18 A/F × 3; cap Ø9 × 3 | body per ORCH; thread ~10 |
| LED bezel | flange Ø10 × 1.5; thread Ø8 × 7; nut 10 A/F × 2 at 3 mm below panel top; holder Ø7 × 5 | |
| 1/4" jack | body 16 W × 12 H × 25 long (28 for TRS); bushing Ø9.5 × 8; nut 14 A/F × 2.5 | enclosed-type size; open-frame is smaller |
| DC-099 | body Ø14 × 20; thread Ø12 × 10; round nut Ø16 × 2.5 | |
| OLED 2.42" | PCB 61.5 × 39.5 × 1.6; glass 57 × 29.5 × 2.0 (centred); 7-pin straight header along the **left** short edge, 11 mm below PCB | glass size is a guess; see must-measure |
| Perfboard | 90 × 70 × 1.6; Ø3.2 holes 4 mm in from edges (Ben drills these) | ORCH |
| Seed3 | 51 × 18, 8.5 mm sockets + 1.6 PCB + 4.9 parts = 15 tall; centred at board (0, −18) → global Y −7 | ORCH ~15 |
| ESP32-C3 Super Mini | 22.5 × 18, 8.5 sockets + 1 PCB + 2.5 module = 12 tall; at board (−26, +20) → global (−26, +31), antenna end toward the far wall | ORCH |
| Screws | ISO 10642 M3 × 10 countersunk ×4 | |
| Feet | Ø12.7 × 3 rubber bumpers ×4 | ORCH |

## 6. MUST-MEASURE before the final print (calipers)

| # | Measure | Why it matters | Param to update |
|---|---|---|---|
| 1 | **Hole fit on your printer**: print `gauge.stl` (≈20 min). Each hardware item should push in with light hand pressure; if all are tight, raise `clr`; if sloppy, lower it | Sets every panel/wall hole | `main.asm › clr` (0.3) |
| 2 | Heat-set insert OD and length (bag label) | Insert hole must be ~0.2–0.4 smaller than OD | `insert_d` (4.0), `insert_depth` (6.5) in base + gauge |
| 3 | Pot bushing length and thread Ø; body Ø and depth | Panel is 2.5 mm at the pot; pocket must clear the body | `pocket_depth` (1.5), `pot_pocket_d` (18) |
| 4 | Pot anti-rotation tab: present? offset from shaft centre? | Un-suppress `pot_tabs` and set the 8.5 mm offset | lid `pot_tabs` line |
| 5 | Pot/encoder shaft length above the bushing | Knob bore is 12 deep + 3 counterbore; a 20 mm shaft bottoms out | `shaft_l` in pot/encoder, knob `lift` |
| 6 | Encoder body and bushing (M7 × 0.75, length) | Pocket Ø20 × 1.5 | `enc_pocket_d`, `pocket_depth` |
| 7 | **OLED module**: PCB outline, glass outline and **glass thickness above the PCB**, hole pattern and hole Ø, header position/side and pin length below the PCB | Window/recess/pilot holes all hang on this. If the holes fall inside the glass footprint, switch to the clip-retainer fallback (see STATUS) | `oled_glass_t`, `recess_margin`, `oled_hole_dx/dy`, `oled_pilot_d`; oled.part `glass_w/h`, header edge |
| 8 | Footswitch: bushing Ø and **thread length**, nut thickness, body Ø and **body depth below the panel face**, lug orientation | 4 mm panel + 3 mm nut must fit in the thread; the cradle top sits 0.3 under the body | `fs_hole`, base `fs_body_d`, `fs_body_h`, `cradle_gap` |
| 9 | LED bezel thread Ø and length, nut A/F | Panel 3 mm at the bezel; pocket Ø12 must clear the nut corners | `led_hole`, `led_pocket_d`, `led_pocket_depth` |
| 10 | Jack bushing Ø and thread length; **body length into the box**, body W × H | Wall is 3 mm; bodies must stay below the pots (Z ≤ 42) and clear the board edge | jack.part `length`, `body_w/h`; base `jack_z` |
| 11 | DC-099 thread Ø (some are 11 mm, some 12) and body length | 12.3 hole as drawn | `dc_hole`, dc_jack.part |
| 12 | Seed3 height in the sockets you use (socket + PCB + tallest part, often the USB-C) | 12 mm rule above it | seed3.part `socket_h`, `parts_h`; `height` if needed |
| 13 | ESP32 Super Mini height in sockets, antenna end | Keep antenna toward the plastic far wall | perfboard `esp_x/esp_y` |
| 14 | Perfboard actual size and where you drill the 4 holes | Standoff positions | base `board_w/d`, `board_hole_in`, `board_pos` |
| 15 | Knob Ø and skirt height, bore type (D or round) | 35 mm pitch leaves 15 mm between Ø20 knobs | knob.part |
| 16 | Printed lid thickness and pocket floors after printing (first layers squish) | Confirms 2.5 mm at pots and 3 mm at LEDs | `lid_t`, pocket depths |
| 17 | **USB-C panel port**, part in hand: flange W × H, body cut-out W × H, screw pitch and screw size (M3 or M2.5), body depth behind the flange, cable length | Cut-out and screw holes are modelled from typical generic numbers (14 × 9, 20 mm, M3); SparkFun's is 18 mm pitch | base `usb_w`, `usb_h`, `usb_screw_pitch`, `usb_screw_d`; usb_port.part `flange_w/h`, `body_l` |
