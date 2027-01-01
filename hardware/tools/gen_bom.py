#!/usr/bin/env python3
"""BOM.csv and SHOPPING-DELTA.md from btpedal_netlist.py + the on-hand inventory.

Run: python3 hardware/tools/gen_bom.py
"""
import os, sys, csv, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from btpedal_netlist import C

HW = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")

# ---- inventory as given in the brief (quantity on hand) -------------------------
INV = {
    ("R", "1k"): 10, ("R", "4.7k"): 10, ("R", "10k"): 10, ("R", "22k"): 10, ("R", "100k"): 10, ("R", "470k"): 10, ("R", "1M"): 10,
    ("C_film", "100n"): 10, ("C_film", "10n"): 5, ("C_film", "1u"): 3,
    ("C_cer", "100n"): 10, ("C_cer", "22p"): 10,
    ("C_el", "10u/50V"): 5, ("C_el", "47u/25V"): 3, ("C_el", "100u/25V"): 4,
    ("IC", "TL072"): 3, ("Socket", "DIP-8"): 3, ("IC", "7805"): 2, ("Heatsink", "TO-220"): 1,
    ("D", "1N5817"): 2, ("D", "1N4148"): 10, ("FB", "76R@100MHz"): 2,
    ("Pot", "B10K"): 3, ("Enc", "EC11"): 1, ("FootSW", "SPST"): 2, ("LED", "RED 5mm"): 1, ("LED", "BLUE 5mm"): 1,
    ("Jack", "TS"): 3, ("Jack", "TRS"): 1, ("Jack", "DC-099"): 1,
    ("Module", "Daisy Seed3"): 1, ("Module", "ESP32-C3 Super Mini"): 1, ("Module", "OLED 2.42in SSD1309"): 1,
    ("Header", "female 40-pin strip"): 1, ("Header", "male 40-pin strip"): 1,
}


def category(c):
    lib = c["lib"]; v = c["value"]
    if lib == "Device:R":
        return ("R", v)
    if lib == "Device:C":
        return ("C_film", v) if "FKS" in c["fp"] or "Rect" in c["fp"] else ("C_cer", v)
    if lib == "Device:C_Polarized":
        return ("C_el", v)
    if lib.startswith("Amplifier"):
        return ("IC", v)                      # TL072 (U2) or TLC2272 (U1, review 2026-12-31)
    if lib.startswith("Regulator"):
        return ("IC", "7805")
    if lib in ("Device:D", "Device:D_Schottky"):
        return ("D", v)
    if lib == "Device:FerriteBead":
        return ("FB", v)
    if lib == "Device:R_Potentiometer":
        return ("Pot", v)
    if lib == "Device:RotaryEncoder_Switch":
        return ("Enc", "EC11")
    if lib == "Switch:SW_Push":
        return ("FootSW", "SPST")
    if lib == "Device:LED":
        return ("LED", v)
    if lib == "Connector_Audio:AudioJack2":
        return ("Jack", "TS")
    if lib == "Connector_Audio:AudioJack3":
        return ("Jack", "TRS")
    if lib == "Connector:Barrel_Jack_Switch":
        return ("Jack", "DC-099")
    if lib.startswith("MCU_Module"):
        return ("Module", "Daisy Seed3")
    if lib == "btpedal:ESP32-C3_SuperMini":
        return ("Module", "ESP32-C3 Super Mini")
    if lib == "btpedal:OLED_SSD1309_SPI":
        return ("Module", "OLED 2.42in SSD1309")
    return ("?", v)


def refkey(r):
    m = re.match(r"([A-Za-z]+)(\d+)", r)
    return (m.group(1), int(m.group(2))) if m else (r, 0)


# ---- BOM rows (one per ref) and grouped -----------------------------------------
rows = []
for ref in sorted(C, key=refkey):
    c = C[ref]
    cat = category(c)
    rows.append(dict(Ref=ref, Value=c["value"], Category=cat[0], Description=c["desc"], Symbol=c["lib"], Footprint=c["fp"],
                     Panel="yes" if c["panel"] else "", Group=c["group"], Optional="yes" if c["group"] == "analog_r" else "",
                     OnHandType="yes" if cat in INV else "no", Notes=c["note"]))
# ---- mechanical / cable items that are not on the schematic ---------------------
J7_DESC = ("USB-C panel-mount extension for closed-box firmware updates: female USB-C on a 2-screw flange "
           "(18 mm hole centres, 3 mm holes) → 20–30 cm pigtail → male USB-C plug into the Seed3. USB 2.0 is enough.")
J7_NOTE = ("Flange screws: 2 × M3 (x 8–10 mm pan-head, usually supplied; countersunk if the enclosure agent countersinks the flange — "
           "align with enclosure/DIMENSIONS.md; M2.5 self-tappers into pilot holes are the alternative). "
           "Reference parts: SparkFun CAB-15455 (15 cm, 18 mm centres, M3); Amazon \"USB C panel mount extension cable female to male 0.3 m with screws\" ≈ $5–9; "
           "Adafruit 4218 is the ROUND nut-mounted version (Ø21.5 mm hole) — fine too if the enclosure agent prefers a round hole.")
MECH = [dict(Ref="J7", Value="USB-C panel-mount extension 0.2–0.3 m", Category="Cable", Description=J7_DESC, Symbol="(not on the schematic: plugs into the Seed3's own USB-C)",
             Footprint="flange 2 x M3 @ 18 mm", Panel="yes", Group="digital", Optional="", OnHandType="no", Notes=J7_NOTE)]
rows += MECH
with open(os.path.join(HW, "BOM.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
    w.writeheader()
    w.writerows(rows)

# grouped by category/value
use = {}
for ref, c in C.items():
    cat = category(c)
    use.setdefault(cat, []).append(ref)
# non-schematic consumables
extra = {
    ("Socket", "DIP-8"): ["U1", "U2"],
    ("Heatsink", "TO-220"): ["U4"],
    ("Header", "female 40-pin strip"): ["A1 (2x20)", "A2 (2x8)", "J6 (1x7)"],
}
use.update(extra)

lines = ["# SHOPPING DELTA — what the schematic needs beyond the parts on hand", "",
         "Generated by `hardware/tools/gen_bom.py` from the same netlist as the schematic (`BOM.csv` has one row per reference).",
         "Inventory = the parts list in the brief. Quantities below are **for the full stereo build**; the mono build needs 2 fewer 10 µF, 1 fewer 100 Ω, and no third jack.", "",
         "## Must buy (not on hand, or wrong value)", "",
         "| Part | Qty needed | On hand | Buy | Used for | Why this value / acceptable substitute |", "|---|---:|---:|---:|---|---|"]
must = [
    (("R", "100R"), "R11, R29 output series resistors", "Isolates the TL072 from cable capacitance; **1 kΩ (on hand) works** at −0.8 dB into a 10 kΩ amp input, so this is optional for first light."),
    (("R", "680R"), "R18 red LED series", "≈1.9 mA. **1 kΩ on hand works** (1.3 mA, dimmer). Any 560–820 Ω is fine."),
    (("R", "220R"), "R19 blue LED series", "≈2.0 mA; blue LEDs need the lower value because Vf ≈ 2.75 V. 1 kΩ on hand gives 0.45 mA (visible but dim). 150–330 Ω fine."),
    (("Pot", "B10K"), "RV4 knob 4", "Ben decided on four knobs; the brief lists three. Alpha 16 mm B10K, same as the others."),
    (("C_el", "100u/25V"), "C1, C4, C6, C15, C26", "Design uses 5, brief lists 4. Alternative without buying: make C26 a 47 µF **and** drop C12 (bias PSRR at 100 Hz goes from −63 to −56 dB — still fine)."),
    (("IC", "TLC2272"), "U1 input buffer + bias follower (design review 2026-12-31, item 3)", "**TLC2272IP** (TI, DIP-8, industrial grade; DigiKey 296-7117-5-ND ≈ US$9, in stock — the cheaper TLC2272CP is on 26-week backorder; Mouser 595-TLC2272IP). CMOS input works down to 0 V so 1.5 V peaks on the 5.15 V bias cannot phase-reverse; same pinout and socket as the TL072. **TL072 (on hand) stays an acceptable fallback** until it arrives. Cheaper substitute if stocked: TLC2262CP (same input range, 0.7 MHz GBW — enough for ×1.2 at 20 kHz)."),
]
for cat, used_for, why in must:
    need = len(use.get(cat, []))
    have = INV.get(cat, 0)
    if cat == ("Pot", "B10K"):
        need = 4
    lines.append(f"| {cat[1]} ({'resistor 1/4 W' if cat[0]=='R' else 'electrolytic' if cat[0]=='C_el' else cat[0]}) | {need} | {have} | **{max(0, need-have)}** | {used_for} | {why} |")
lines.append("| USB-C panel-mount extension, female flange → male plug, 0.2–0.3 m (J7) | 1 | 0 | **1** | rear-port firmware updates with the box closed "
             "| Amazon ≈ $5–9 (\"USB C panel mount extension cable female to male 0.3 m with screws\"), SparkFun CAB-15455 ($15) or Adafruit 4218 (round, $10). USB 2.0 is enough; "
             "flange with 2 × M3 on 18 mm centres; screws usually included. |")

lines += ["", "## Zero spares — buy a few extra (cheap insurance for a first build)", "",
          "| Part | Qty needed | On hand | Comment |", "|---|---:|---:|---|"]
for cat in [("C_el", "10u/50V"), ("C_el", "47u/25V"), ("D", "1N5817"), ("FB", "76R@100MHz"), ("R", "10k")]:
    lines.append(f"| {cat[1]} | {len(use.get(cat, []))} | {INV.get(cat, 0)} | used: {', '.join(sorted(use.get(cat, []), key=refkey))} |")
lines += ["| female 2.54 mm header positions | 40 (Seed3) + 16 (ESP32) + 7 (OLED) = 63 | 40 (one strip) | **buy one more 40-pin female strip** (or two 1×8 + one 1×7). The male strip (40) is enough for the OLED/ESP32 pins if the modules come without headers. |",
          "", "## Nice to have (not needed to pass any test)", "",
          "- 4 knobs for the 6 mm D-shaft pots (enclosure agent's list).",
          "- 2 × 2.2 MΩ if Ben wants the input impedance back above 1 MΩ: R3 and R31 both 2.2 MΩ give 1.1 MΩ (with the on-hand 1 MΩ pair it is 500 kΩ — fine for passive pickups, a shade less sparkle than 1 MΩ). Not needed to pass any test.",
          "- 2 × 2N3904 + 2 × 470 Ω if a *much* brighter LED is wanted later (transistor low-side switch from +5 V); not in the schematic.",
          "- 1 × 470 kΩ (on hand, 10) if Ben builds the single-cable (TS) two-button switch box — see PINMAP.md.",
          "- Thermal pad or mica + M3 screw for the 7805 heatsink if the heatsink is not the clip-on type.",
          "", "## Everything else: covered by the parts on hand", "",
          "| Part | Needed | On hand | Used for |", "|---|---:|---:|---|"]
for cat in sorted(use, key=lambda k: (k[0], k[1])):
    if cat in [m[0] for m in must] or cat in [("C_el", "10u/50V"), ("C_el", "47u/25V"), ("D", "1N5817"), ("FB", "76R@100MHz"), ("R", "10k")]:
        continue
    need = len(use[cat]); have = INV.get(cat, "?")
    lines.append(f"| {cat[0]} {cat[1]} | {need} | {have} | {', '.join(sorted(use[cat], key=refkey))} |")
lines += ["", "Spare after the build: TL072 ×2 (U3 spare + the U1 fallback once the TLC2272 is in), 7805 ×1, 1N4148 ×7, 22 pF ×8, 10 nF ×5, 1 µF ×2, 470 kΩ ×10, 1k ×5, 10k ×0 (all ten used since R12/R30 became 10k — buy a few), 22k ×6, 100k ×7, 1M ×7, 4.7k ×8."]
with open(os.path.join(HW, "SHOPPING-DELTA.md"), "w") as f:
    f.write("\n".join(lines) + "\n")
print("wrote BOM.csv and SHOPPING-DELTA.md")
for cat in sorted(use, key=lambda k: (k[0], k[1])):
    print(f"{cat[0]:8s} {cat[1]:22s} need {len(use[cat]):2d}  have {INV.get(cat, 0)}")
