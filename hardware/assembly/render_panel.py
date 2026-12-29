#!/usr/bin/env python3
"""Lug diagrams for every panel-mounted part and the board-to-panel harness, derived from
tools/btpedal_netlist.py (nets) + layout_perfboard.py (board landing holes).

Outputs: img/lug_<ref>.svg/.png, img/harness.svg/.png, generated/harness.md
"""
import os, sys, html, math
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import layout_perfboard as P
from btpedal_netlist import C, OLED_PIN_NAMES
from render_breadboard import png, WIRE_COLORS

IMG = os.path.join(HERE, "img"); GEN = os.path.join(HERE, "generated")

# wire colour per net class (same convention as the breadboard): hookup wire colours Ben should cut
def wire_color(net):
    if net == "GND":
        return "black"
    if net in ("+9V", "+9V_RAW", "+5V", "ESP_5V", "5V_FB", "SEED_VIN"):
        return "red"
    if net in ("+3V3A", "+3V3D"):
        return "orange"
    if net.startswith("KNOB"):
        return "green"
    if net.startswith("OLED"):
        return "blue"
    if net == "EXP_R":
        return "brown"
    if net.startswith("EXP"):
        return "yellow"
    if net.startswith("LED"):
        return "violet"
    if net.startswith("OUT_TIP") or net.startswith("IN_TIP"):
        return "white"
    return "grey"


# recommended cut lengths (mm) from the enclosure geometry (175 x 105 x 55 box, board centred at Y+11 on 8 mm standoffs,
# lid parts hang 15-25 mm below the lid): generous, trim at the panel end.
# J5 (TRS at far-wall X +60) runs along the far wall, above the 7805 heatsink, to pads at column 9: ~125 mm path -> 180 mm.
LENGTH = {"RV1": 160, "RV2": 160, "RV3": 160, "RV4": 170, "ENC1": 170, "D6": 150, "D7": 150, "J6": 140,
          "SW1": 120, "SW2": 120, "J1": 70, "J2": 90, "J3": 90, "J4": 80, "J5": 180}

# lug geometry per part: list of (lug label, pin, x, y) in a 300x200 box, plus a description
def lugs_for(ref):
    v = C[ref]["value"]
    if ref.startswith("RV"):
        return [("lug 1 (left, looking at the back, shaft toward you)", "1", 70, 150), ("lug 2 wiper (middle)", "2", 150, 150), ("lug 3 (right)", "3", 230, 150)], \
            "Alpha 16 mm pot, viewed from the BACK with the shaft pointing at you and the lugs at the bottom. Lug 3 = clockwise end → 3V3A so clockwise = more."
    if ref in ("J1", "J2", "J3"):
        return [("TIP lug (long spring arm reaching the tip)", "T", 90, 60), ("SLEEVE lug (ground, on the bushing body)", "S", 90, 150)], \
            "1/4 in mono (TS) jack, open-frame or enclosed. The tip contact is the long spring; the sleeve lug is the one connected to the threaded bushing (check with the meter: bushing ↔ sleeve lug = 0 Ω)."
    if ref == "J5":
        return [("TIP lug (longest spring)", "T", 90, 50), ("RING lug (shorter spring)", "R", 90, 110), ("SLEEVE lug (bushing)", "S", 90, 170)], \
            "1/4 in stereo (TRS) jack. Identify tip/ring/sleeve with the meter against a plugged-in TRS cable: tip = plug end, ring = middle band, sleeve = long body."
    if ref == "J4":
        return [("CENTRE PIN lug (usually the single lug in the middle)", "1", 90, 60), ("SLEEVE lug (outer barrel contact)", "2", 90, 120), ("SWITCH lug (normally closed to sleeve, NOT USED)", "3", 90, 180)], \
            "DC-099 2.1 mm jack. Centre-negative supply: the CENTRE pin is 0 V (GND) and the SLEEVE is +9 V. Verify with the meter on the plugged-in supply before wiring: red probe on the sleeve lug must read +9 V against the centre lug."
    if ref in ("SW1", "SW2"):
        return [("lug 1", "1", 90, 70), ("lug 2", "2", 90, 150)], \
            "SPST momentary footswitch (two lugs; either way round). If yours has more lugs (SPDT/3PDT), use the common + one normally-open contact: the meter shows 0 Ω only while pressed."
    if ref == "ENC1":
        return [("A (left of the 3)", "A", 330, 60), ("C common (middle of the 3)", "C", 330, 110), ("B (right of the 3)", "B", 330, 160), ("S1 (one of the 2 switch lugs)", "S1", 450, 85), ("S2 (other switch lug)", "S2", 450, 135)], \
            "EC11 encoder: three lugs on one side (A, C, B — C is the middle one), two switch lugs on the opposite side. If turning goes the wrong way, swap A and B."
    if ref in ("D6", "D7"):
        return [("ANODE + (longer leg, round rim)", "2", 90, 70), ("CATHODE − (shorter leg, flat spot on the rim)", "1", 90, 150)], \
            f"5 mm {v.split()[0].lower()} LED in a bezel. The series resistor is on the board, so both LED legs are plain wires. Long leg = anode (+)."
    if ref == "J6":
        return [(f"{OLED_PIN_NAMES[str(i)]}", str(i), 70 + (i - 1) * 95, 110) for i in range(1, 8)], \
            "7-pin OLED header. ORDER DIFFERS BETWEEN MODULES — read the silkscreen (GND VCC SCK/D0 SDA/D1 RES DC CS) and wire by NAME, not by position. 'SCL/D0' = SCK, 'SDA/D1' = MOSI."
    return [], ""


def lug_svg(ref):
    lugs, desc = lugs_for(ref)
    W, H = (760, 300) if not ref.startswith("RV") and ref != "J6" else (900, 340)
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Helvetica, Arial, sans-serif">', '<rect width="100%" height="100%" fill="#fff"/>']
    o.append(f'<text x="16" y="28" font-size="20" font-weight="bold" fill="#191919">{html.escape(ref)} — {html.escape(C[ref]["value"])}</text>')
    # body
    if ref.startswith("RV"):
        o.append('<circle cx="150" cy="80" r="52" fill="#8c8c8c" stroke="#333"/><circle cx="150" cy="80" r="10" fill="#ddd" stroke="#333"/>')
        o.append('<rect x="60" y="130" width="180" height="40" rx="4" fill="#bbb" stroke="#333"/>')
    elif ref in ("J1", "J2", "J3", "J5", "J4"):
        o.append('<rect x="40" y="30" width="60" height="160" rx="6" fill="#bbb" stroke="#333"/><rect x="20" y="90" width="20" height="40" fill="#999" stroke="#333"/>')
    elif ref in ("SW1", "SW2"):
        o.append('<circle cx="90" cy="110" r="60" fill="#999" stroke="#333"/><circle cx="90" cy="110" r="22" fill="#ccc" stroke="#333"/>')
    elif ref == "ENC1":
        o.append('<rect x="340" y="40" width="100" height="140" rx="6" fill="#bbb" stroke="#333"/><circle cx="390" cy="110" r="18" fill="#ddd" stroke="#333"/>')
    elif ref in ("D6", "D7"):
        col = "#d62728" if ref == "D6" else "#1f77b4"
        o.append(f'<path d="M60 110 a30 30 0 0 1 60 0 v40 h-60 z" fill="{col}" fill-opacity="0.8" stroke="#333"/>')
        o.append('<rect x="54" y="150" width="72" height="6" fill="#333"/>')
    elif ref == "J6":
        o.append('<rect x="30" y="40" width="680" height="50" rx="4" fill="#1a3d6d" stroke="#333"/>')
        o.append('<text x="370" y="70" font-size="13" text-anchor="middle" fill="#fff">OLED module, header edge (typical order shown — CHECK YOUR SILKSCREEN)</text>')
    for label, pin, x, y in lugs:
        net = C[ref]["pins"][pin]
        o.append(f'<circle cx="{x}" cy="{y}" r="9" fill="#e8d3a2" stroke="#333" stroke-width="2"/>')
        o.append(f'<text x="{x}" y="{y+4}" font-size="10" text-anchor="middle">{html.escape(pin)}</text>')
        if net == "NC":
            o.append(f'<text x="{x+60 if not ref=="J6" else x}" y="{y+5 if not ref=="J6" else y+40}" font-size="12" fill="#a00">{html.escape(label)} — leave unconnected</text>')
            continue
        col = wire_color(net)
        hole = P.PAD[(ref, pin)]
        stroke = WIRE_COLORS[col] if col != "white" else "#999"
        if ref == "J6":
            o.append(f'<line x1="{x}" y1="{y+9}" x2="{x}" y2="{y+60}" stroke="{stroke}" stroke-width="5"/>')
            o.append(f'<text x="{x}" y="{y+80}" font-size="11" text-anchor="middle" font-weight="bold">{html.escape(label)}</text>')
            o.append(f'<text x="{x}" y="{y+95}" font-size="10" text-anchor="middle">{col} wire</text>')
            o.append(f'<text x="{x}" y="{y+109}" font-size="10" text-anchor="middle">→ hole {hole[0]}{hole[1]}</text>')
            o.append(f'<text x="{x}" y="{y+123}" font-size="9" text-anchor="middle" fill="#555">{html.escape(net)}</text>')
        elif ref.startswith("RV"):
            yy = 190 + int(pin) * 26
            o.append(f'<line x1="{x}" y1="{y+9}" x2="{x}" y2="{yy}" stroke="{stroke}" stroke-width="5"/>')
            o.append(f'<line x1="{x}" y1="{yy}" x2="300" y2="{yy}" stroke="{stroke}" stroke-width="5"/>')
            o.append(f'<text x="308" y="{yy+4}" font-size="12" font-weight="bold">{html.escape(label)}: <tspan font-weight="normal">{col} wire → board hole {hole[0]}{hole[1]} ({html.escape(net)}), cut {LENGTH[ref]} mm</tspan></text>')
        elif ref == "ENC1" and x < 390:
            o.append(f'<line x1="{x-9}" y1="{y}" x2="{x-60}" y2="{y}" stroke="{stroke}" stroke-width="5"/>')
            o.append(f'<text x="{x-66}" y="{y+4}" font-size="12" font-weight="bold" text-anchor="end">{html.escape(label)}</text>')
            o.append(f'<text x="{x-66}" y="{y+18}" font-size="11" text-anchor="end">{col} wire → board hole {hole[0]}{hole[1]} ({html.escape(net)}), {LENGTH[ref]} mm</text>')
        elif ref == "ENC1":
            o.append(f'<line x1="{x+9}" y1="{y}" x2="{x+60}" y2="{y}" stroke="{stroke}" stroke-width="5"/>')
            o.append(f'<text x="{x+66}" y="{y+4}" font-size="12" font-weight="bold">{html.escape(label)}</text>')
            o.append(f'<text x="{x+66}" y="{y+18}" font-size="11">{col} wire → board hole {hole[0]}{hole[1]} ({html.escape(net)}), {LENGTH[ref]} mm</text>')
        else:
            x2 = x + 220
            o.append(f'<line x1="{x+9}" y1="{y}" x2="{x2}" y2="{y}" stroke="{stroke}" stroke-width="5"/>')
            o.append(f'<text x="{x2+8}" y="{y+4}" font-size="12" font-weight="bold">{html.escape(label)}</text>')
            o.append(f'<text x="{x2+8}" y="{y+18}" font-size="11">{col} wire → board hole {hole[0]}{hole[1]} ({html.escape(net)}), cut {LENGTH[ref]} mm</text>')
    # description, wrapped
    words = desc.split(); line = ""; yy = 225 if not ref.startswith("RV") and ref != "J6" else 285
    for w in words:
        if len(line) + len(w) > 120:
            o.append(f'<text x="16" y="{yy}" font-size="12" fill="#333">{html.escape(line)}</text>'); yy += 16; line = ""
        line += w + " "
    o.append(f'<text x="16" y="{yy}" font-size="12" fill="#333">{html.escape(line)}</text>')
    o.append('</svg>')
    path = os.path.join(IMG, f"lug_{ref}.svg")
    open(path, "w").write("\n".join(o))
    return png(path)


def harness():
    """One picture: the board (top view, pads only) in the middle, panel parts around it in their enclosure positions."""
    W, H = 1600, 1000
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Helvetica, Arial, sans-serif">', '<rect width="100%" height="100%" fill="#fff"/>']
    o.append('<text x="20" y="34" font-size="24" font-weight="bold">Harness: board pads → panel parts (plan view; lid parts drawn where they sit above the board)</text>')
    o.append('<text x="20" y="58" font-size="14" fill="#555">Board columns 1–30 left→right, rows A (rear) → X (front). Wire colour = net class. Lengths in generated/harness.md. Twist each part\'s wires together.</text>')
    # enclosure outline 175 x 105 -> scale 7 px/mm, centred
    sc = 7.0
    ex, ey = 180, 120
    o.append(f'<rect x="{ex}" y="{ey}" width="{175*sc}" height="{105*sc}" rx="20" fill="#e8f4f1" stroke="#2a7f7f" stroke-width="3"/>')
    o.append(f'<text x="{ex+8}" y="{ey+18}" font-size="12" fill="#2a7f7f">enclosure 175 × 105 (rear wall at the top)</text>')
    # board 90 x 70 centred at X 0, Y +11 (enclosure Y up = rear); enclosure centre:
    cx, cy = ex + 175 * sc / 2, ey + 105 * sc / 2
    bx, by = cx - 45 * sc, cy - 11 * sc - 35 * sc
    o.append(f'<rect x="{bx}" y="{by}" width="{90*sc}" height="{70*sc}" fill="#c9b27c" stroke="#8a7a52" stroke-width="2"/>')
    o.append(f'<text x="{bx+6}" y="{by+16}" font-size="12">perfboard (top view)</text>')

    def hole_px(c, r):
        x, y = P.xy(c, r)
        return bx + (45 + x) * sc, by + (35 - y) * sc
    # panel part positions (enclosure mm, X right, Y up/rear) — approximations of the enclosure layout
    pos = {"RV1": (-55, 32), "RV2": (-18, 32), "RV3": (18, 32), "RV4": (55, 32), "ENC1": (68, 4), "J6": (0, 2),
           "D6": (-22, -30), "D7": (22, -30), "SW1": (-55, -38), "SW2": (55, -38),
           "J1": (90, 20), "J2": (-90, 20), "J3": (-90, -8), "J4": (0, 56), "J5": (60, 56)}
    labels = {"RV1": "knob 1", "RV2": "knob 2", "RV3": "knob 3", "RV4": "knob 4", "ENC1": "encoder", "J6": "OLED", "D6": "LED red", "D7": "LED blue",
              "SW1": "footswitch L", "SW2": "footswitch R", "J1": "IN jack (right wall)", "J2": "OUT L (left wall)", "J3": "OUT R (left wall)", "J4": "DC jack (rear wall)", "J5": "EXP TRS (rear wall)"}
    for ref, (px, py) in pos.items():
        X, Y = cx + px * sc, cy - py * sc
        o.append(f'<circle cx="{X}" cy="{Y}" r="16" fill="#fff" stroke="#333" stroke-width="2"/>')
        o.append(f'<text x="{X}" y="{Y-22}" font-size="12" text-anchor="middle" font-weight="bold">{html.escape(ref)} {labels[ref]}</text>')
        pins = [(p, n) for p, n in C[ref]["pins"].items() if n != "NC"]
        for i, (p, net) in enumerate(pins):
            hc, hr = P.PAD[(ref, p)]
            hx_, hy_ = hole_px(hc, hr)
            col = wire_color(net)
            stroke = WIRE_COLORS[col] if col != "white" else "#999"
            ang = (i - (len(pins) - 1) / 2) * 0.25
            mx, my = (X + hx_) / 2 + 40 * math.sin(ang) * (1 if px >= 0 else -1), (Y + hy_) / 2 - 30 * math.cos(ang)
            o.append(f'<path d="M{X} {Y} Q {mx} {my} {hx_} {hy_}" fill="none" stroke="{stroke}" stroke-width="2.5" opacity="0.85"/>')
            o.append(f'<circle cx="{hx_}" cy="{hy_}" r="4" fill="{stroke}" stroke="#333"/>')
    # pad labels on the board
    for (ref, p), (c, r) in P.PAD.items():
        hx_, hy_ = hole_px(c, r)
        o.append(f'<text x="{hx_+5}" y="{hy_-5}" font-size="8" fill="#333">{c}{r}</text>')
    o.append(f'<text x="{ex}" y="{ey + 105*sc + 30}" font-size="13" fill="#333">Legend: black GND, red power, orange 3V3, green knobs, blue OLED, yellow expression, violet LEDs, white/grey audio tips, grey switches. Audio tip wires: twist with their own GND wire.</text>')
    o.append('</svg>')
    path = os.path.join(IMG, "harness.svg")
    open(path, "w").write("\n".join(o))
    return png(path)


def harness_table():
    import re
    def refkey(r):
        m = re.match(r"([A-Za-z]+)(\d+)", r); return (m.group(1), int(m.group(2))) if m else (r, 0)
    lines = ["| Panel part | Lug | Wire colour | Cut length | Board hole | Net |", "|---|---|---|---:|---|---|"]
    for ref in sorted({r for r, p in P.PAD}, key=refkey):
        for p, net in C[ref]["pins"].items():
            if net == "NC":
                continue
            c, r = P.PAD[(ref, p)]
            lug = {"T": "tip", "R": "ring", "S": "sleeve"}.get(p, p)
            if ref.startswith("RV"):
                lug = f"lug {p}" + {"1": " (CCW end)", "2": " (wiper)", "3": " (CW end)"}[p]
            if ref in ("D6", "D7"):
                lug = {"1": "cathode (short leg)", "2": "anode (long leg)"}[p]
            if ref == "J4":
                lug = {"1": "centre pin", "2": "sleeve"}[p]
            if ref == "J6":
                lug = OLED_PIN_NAMES[p]
            lines.append(f"| {ref} {C[ref]['value']} | {lug} | {wire_color(net)} | {LENGTH[ref]} mm | {c}{r} | {net} |")
    open(os.path.join(GEN, "harness.md"), "w").write("\n".join(lines) + "\n")


if __name__ == "__main__":
    for ref in ["RV1", "J1", "J5", "J4", "SW1", "ENC1", "D6", "J6"]:
        print(lug_svg(ref))
    print(harness())
    harness_table()
