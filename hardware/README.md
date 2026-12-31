# hardware/ — what is where

| Start here | |
|---|---|
| **`assembly/breadboard-steps.html`** | the breadboard build one part per screen, for a phone or laptop (open the file; no network needed). Same step numbers as ASSEMBLY.md Part 1, check screens with probe pictures after every stage, play test at the end. |
| **`ASSEMBLY.md`** | the complete illustrated build: Part 0 tools, Part 1 breadboard (stages A–H + play test), Part 2 perfboard, Part 3 panel parts and harness, Part 4 first power-on. |
| `STATUS.md` | what is done, verified how, and the open points for the firmware / enclosure agents. |

| Design documents | |
|---|---|
| `PINMAP.md` | every Seed3 and ESP32 pin, the expression-jack detection scheme, changelog v0 → v1 |
| `POWER.md` | power tree, current budget, 7805 thermal, decoupling, test criteria |
| `ANALOG.md` + `spice/` | the TL072 input/output buffers and bias, simulated in ngspice (`bash spice/run_all.sh`) |
| `schematic/` | KiCad 8 project, `btpedal.pdf`, `svg/btpedal.svg`, ERC report (0/0) |
| `BOM.csv`, `SHOPPING-DELTA.md` | one row per part; what to buy beyond the parts on hand |
| `BREADBOARD.md`, `PERFBOARD.md` | the two layouts with their reasoning and full tables |

| Generators (all from the single netlist `tools/btpedal_netlist.py`) | |
|---|---|
| `tools/gen_schematic.py`, `tools/check_netlist.py`, `tools/gen_bom.py` | schematic, its proof against the netlist, BOM + shopping delta |
| `assembly/layout_breadboard.py`, `assembly/layout_perfboard.py` | the layouts as data, each with a validator that proves it equals the netlist |
| `assembly/render_breadboard.py`, `render_perfboard.py`, `render_panel.py`, `render_probes.py`, `render_parts.py` | pictures (SVG + PNG in `assembly/img/`) |
| `assembly/checks_breadboard.py`, `assembly/bb_stage_text.py` | checkpoint tables (with probe points) and stage prose, shared by ASSEMBLY.md and the viewer |
| `assembly/build_assembly_md.py`, `assembly/build_breadboard_steps.py` | ASSEMBLY.md and the HTML viewer |

Regenerate everything:

```
cd hardware/assembly
python3 layout_breadboard.py && python3 layout_perfboard.py        # must both print "... MATCHES SCHEMATIC"
python3 render_breadboard.py && python3 render_perfboard.py && python3 render_panel.py && python3 render_probes.py
python3 build_assembly_md.py && python3 build_breadboard_steps.py  # the viewer build re-checks its numbering against ASSEMBLY.md
```
