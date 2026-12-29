# Schematic (KiCad 8.0.8)

| File | What |
|---|---|
| `btpedal.kicad_pro`, `btpedal.kicad_sch` | the project — open `btpedal.kicad_pro` in KiCad 8 or 9 on the Mac (9 will offer to migrate; accept) |
| `btpedal.kicad_sym`, `sym-lib-table` | the two custom symbols (ESP32-C3 Super Mini, OLED 7-pin header); all other symbols are the KiCad 8 standard library, embedded in the schematic as usual |
| `btpedal.pdf`, `svg/btpedal.svg` | exports, single A2 sheet, regions: POWER / ANALOG IN / BIAS / ANALOG OUT L / ANALOG OUT R / SEED3 / CONTROLS / OLED / ESP32 |
| `erc.txt` | ERC report: **0 errors, 0 warnings** (`--severity-all`) |
| `net.xml` | KiCad's own netlist export, used by `tools/check_netlist.py` |

The schematic is *generated* from `hardware/tools/btpedal_netlist.py` by `hardware/tools/gen_schematic.py`
(every wire/label placed by code). To change the circuit, edit the netlist file and regenerate — or
edit in KiCad and re-run `check_netlist.py`; the netlist file is the source of truth for BOM, breadboard and
assembly diagrams.

Re-run everything:
```
python3 hardware/tools/gen_schematic.py
cd hardware/schematic
kicad-cli sch erc --severity-all --format report -o erc.txt btpedal.kicad_sch
kicad-cli sch export netlist --format kicadxml -o net.xml btpedal.kicad_sch
python3 ../tools/check_netlist.py          # must print NETLIST MATCH
kicad-cli sch export pdf -o btpedal.pdf btpedal.kicad_sch
kicad-cli sch export svg -o svg btpedal.kicad_sch
python3 ../tools/gen_bom.py                 # BOM.csv + SHOPPING-DELTA.md
```

ERC notes: no warnings had to be excluded. Design choices that keep it clean: one ground net (GND; Seed3 AGND
and DGND both on it, per the Seed datasheet), PWR_FLAGs on +9V_RAW/+9V/SEED_VIN/ESP_5V/GND (nets fed
through diodes/beads/connectors), no-connect flags on every unused Seed3 and ESP32 pin, both TL072s' power
units placed.
