#!/usr/bin/env python3
"""Render the perfboard plan: top view (component side), bottom view (solder side, mirrored) and tables.

Outputs: img/pb_top.svg/.png, img/pb_bottom.svg/.png, img/pb_zones.svg/.png,
         generated/pb_parts.md (placement table), generated/pb_wires.md (bottom-side wiring list, grouped by net)
"""
import os, sys, math, html, subprocess
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE); sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import layout_perfboard as P
from btpedal_netlist import C, ESP_PIN_NAMES, OLED_PIN_NAMES
from render_breadboard import png, bands5, BAND, HUMAN_BAND, WIRE_COLORS

IMG = os.path.join(HERE, "img"); GEN = os.path.join(HERE, "generated")
os.makedirs(IMG, exist_ok=True); os.makedirs(GEN, exist_ok=True)

S = 44                      # px per 2.54 mm
X0, Y0 = 90, 110


def hx(c, mirror=False):
    cc = (P.COLS + 1 - c) if mirror else c
    return X0 + (cc - 1) * S


def hy(r):
    return Y0 + P.ROWS.index(r) * S


NET_COLOR = {"GND": "#222", "+9V": "#d62728", "+5V": "#e05a00", "5V_FB": "#e05a00", "ESP_5V": "#e05a00", "+9V_RAW": "#d62728",
             "SEED_VIN": "#b5651d", "+3V3A": "#ff7f0e", "+3V3D": "#ff7f0e"}
PALETTE = ["#1f77b4", "#2ca02c", "#7b3fbf", "#17becf", "#bcbd22", "#e377c2", "#8c564b", "#3b7dd8", "#1b9e77", "#d95f02"]


def net_color(net, i):
    return NET_COLOR.get(net, PALETTE[i % len(PALETTE)])


def board_frame(o, title, mirror, W, H):
    o.append(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Helvetica, Arial, sans-serif">')
    o.append('<rect width="100%" height="100%" fill="#fff"/>')
    o.append(f'<text x="{X0}" y="40" font-size="26" font-weight="bold" fill="#191919">{html.escape(title)}</text>')
    sub = ("Seen from BELOW (solder side): columns run 30 → 1 left to right, so everything is mirrored. Bare buses = thick lines; solder bridges = short bars; insulated wires = thin coloured lines."
           if mirror else "Seen from ABOVE (component side). Column 1 = left wall side (output jacks, Seed3 USB-C); row A = rear wall (DC jack, vents); row X = front (footswitches).")
    o.append(f'<text x="{X0}" y="66" font-size="14" fill="#555">{html.escape(sub)}</text>')
    bx1, by1 = hx(1 if not mirror else 30, mirror) - 2.9 * S if not mirror else X0 - 2.9 * S, Y0 - 2.1 * S
    o.append(f'<rect x="{X0 - 3*S}" y="{Y0 - 2.1*S}" width="{(P.COLS - 1) * S + 6*S}" height="{23 * S + 4.2*S}" rx="10" fill="#c9b27c" stroke="#8a7a52" stroke-width="2"/>')
    # standoff holes 4 mm in from the edges
    for sx in (X0 - 3 * S + 4 / 2.54 * S, X0 + (P.COLS - 1) * S + 3 * S - 4 / 2.54 * S):
        for sy in (Y0 - 2.1 * S + 4 / 2.54 * S, Y0 + 23 * S + 2.1 * S - 4 / 2.54 * S):
            o.append(f'<circle cx="{sx}" cy="{sy}" r="{1.6/2.54*S}" fill="#fff" stroke="#555"/>')
    for c in range(1, P.COLS + 1):
        x = hx(c, mirror)
        o.append(f'<text x="{x}" y="{Y0 - 1.1*S}" font-size="13" text-anchor="middle" fill="#333">{c}</text>')
        o.append(f'<text x="{x}" y="{Y0 + 23*S + 1.3*S}" font-size="13" text-anchor="middle" fill="#333">{c}</text>')
    for r in P.ROWS:
        y = hy(r)
        o.append(f'<text x="{X0 - 1.6*S}" y="{y+5}" font-size="13" text-anchor="middle" fill="#333">{r}</text>')
        o.append(f'<text x="{X0 + (P.COLS-1)*S + 1.6*S}" y="{y+5}" font-size="13" text-anchor="middle" fill="#333">{r}</text>')
        for c in range(1, P.COLS + 1):
            o.append(f'<circle cx="{hx(c, mirror)}" cy="{y}" r="{S*0.17}" fill="#f4f1e8" stroke="#6b5f44"/>')
    # edge labels
    o.append(f'<text x="{X0 + (P.COLS-1)*S/2}" y="{Y0 - 1.75*S}" font-size="14" text-anchor="middle" fill="#555">REAR (far wall: DC jack, vents, expression jack)</text>')
    o.append(f'<text x="{X0 + (P.COLS-1)*S/2}" y="{Y0 + 23*S + 1.95*S}" font-size="14" text-anchor="middle" fill="#555">FRONT (footswitches)</text>')
    lx, rx = (X0 - 2.4 * S, X0 + (P.COLS - 1) * S + 2.4 * S)
    if mirror:
        lx, rx = rx, lx
    o.append(f'<text x="{lx}" y="{Y0 + 11.5*S}" font-size="13" text-anchor="middle" fill="#555" transform="rotate(-90 {lx} {Y0 + 11.5*S})">LEFT wall: output jacks</text>')
    o.append(f'<text x="{rx}" y="{Y0 + 11.5*S}" font-size="13" text-anchor="middle" fill="#555" transform="rotate(90 {rx} {Y0 + 11.5*S})">RIGHT wall: input jack</text>')


def draw_modules(o, mirror):
    # Seed3
    def box(c1, c2, r1, r2, fill, label, extra=""):
        x1, x2 = hx(min(c1, c2), mirror), hx(max(c1, c2), mirror)
        if mirror:
            x1, x2 = min(hx(c1, mirror), hx(c2, mirror)), max(hx(c1, mirror), hx(c2, mirror))
        y1, y2 = hy(r1), hy(r2)
        o.append(f'<rect x="{x1 - 0.6*S}" y="{y1 - 0.6*S}" width="{x2 - x1 + 1.2*S}" height="{y2 - y1 + 1.2*S}" rx="6" fill="{fill}" fill-opacity="0.85" stroke="#000"/>')
        o.append(f'<text x="{(x1+x2)/2}" y="{(y1+y2)/2 + 5}" font-size="15" font-weight="bold" text-anchor="middle" fill="#fff">{html.escape(label)}</text>')
        if extra:
            o.append(f'<text x="{(x1+x2)/2}" y="{(y1+y2)/2 + 24}" font-size="11" text-anchor="middle" fill="#fff">{html.escape(extra)}</text>')
    box(6, 25, "R", "X", "#2e7d32", "DAISY SEED3 in two 1x20 female sockets", "USB-C end at column 6 (left).  rear row R = pins 40…21,  front row X = pins 1…20" if not mirror else "mirrored: pin 1 is now on the right")
    for p, (c, r) in P.MOD["A1"].items():
        net = C["A1"]["pins"][p]
        o.append(f'<circle cx="{hx(c, mirror)}" cy="{hy(r)}" r="{S*0.2}" fill="#ffd54f" stroke="#000"/>')
        o.append(f'<text x="{hx(c, mirror)}" y="{hy(r) + (-S*0.35 if r == "R" else S*0.5)}" font-size="9" text-anchor="middle" fill="#fff">{p}</text>')
        if net != "NC" and not mirror:
            yy = hy(r) + (-S * 0.75 if r == "R" else S * 0.9)
            o.append(f'<text x="{hx(c, mirror)+3}" y="{yy}" font-size="9" fill="#111" transform="rotate(-60 {hx(c, mirror)+3} {yy})">{html.escape(net)}</text>')
    box(2, 8, "B", "I", "#1a1a2e", "ESP32-C3 Super Mini", "antenna → rear (row B), USB → front (row I); in two 1x8 female sockets")
    for p, (c, r) in P.MOD["A2"].items():
        o.append(f'<circle cx="{hx(c, mirror)}" cy="{hy(r)}" r="{S*0.2}" fill="#ffd54f" stroke="#000"/>')
        o.append(f'<text x="{hx(c, mirror) + (-S*0.45 if (c == 2) != mirror else S*0.45)}" y="{hy(r)+4}" font-size="9" text-anchor="{"end" if (c == 2) != mirror else "start"}" fill="#fff">{ESP_PIN_NAMES[p]}</text>')
    for ref in ("U1", "U2"):
        pins = P.MOD[ref]
        cs = [h[0] for h in pins.values()]; rs = [h[1] for h in pins.values()]
        box(min(cs), max(cs), min(rs, key=P.ROWS.index), max(rs, key=P.ROWS.index), "#222", f"{ref} {C[ref]['value']} in DIP-8 socket", "notch LEFT; pins 1-4 front row, 8-5 rear row" if not mirror else "")
        for p, (c, r) in pins.items():
            o.append(f'<circle cx="{hx(c, mirror)}" cy="{hy(r)}" r="{S*0.2}" fill="#ffd54f" stroke="#000"/>')
            o.append(f'<text x="{hx(c, mirror)}" y="{hy(r)+4}" font-size="9" text-anchor="middle" fill="#000">{p}</text>')
        # notch
        c0 = min(cs) if not mirror else max(cs)
        xx = hx(c0, mirror) - (0.6 * S if not mirror else -0.6 * S)
        yc = (hy("I") + hy("L")) / 2
        o.append(f'<circle cx="{xx}" cy="{yc}" r="7" fill="#c9b27c"/>')
    # 7805
    (c1, r1), (c2, r2), (c3, r3) = P.MOD["U4"]["1"], P.MOD["U4"]["2"], P.MOD["U4"]["3"]
    x1, x2 = sorted([hx(c1, mirror), hx(c3, mirror)])
    y = hy(r1)
    o.append(f'<rect x="{x1 - 0.5*S}" y="{y - 1.9*S}" width="{x2 - x1 + S}" height="{1.5*S}" fill="#444" stroke="#000"/>')
    o.append(f'<rect x="{x1 - 0.8*S}" y="{y - 2.4*S}" width="{x2 - x1 + 1.6*S}" height="{0.5*S}" fill="#9aa" stroke="#667"/>')
    o.append(f'<text x="{(x1+x2)/2}" y="{y - 1.1*S}" font-size="12" text-anchor="middle" fill="#fff">U4 7805 + heatsink (upright, tab → rear)</text>')
    for p, (c, r) in P.MOD["U4"].items():
        o.append(f'<circle cx="{hx(c, mirror)}" cy="{hy(r)}" r="{S*0.2}" fill="#ffd54f" stroke="#000"/>')
        o.append(f'<text x="{hx(c, mirror)}" y="{hy(r)+S*0.55}" font-size="10" text-anchor="middle" fill="#000">{["IN","GND","OUT"][int(p)-1]}</text>')


def draw_parts(o, mirror):
    for ref, (h1, h2) in P.TWO.items():
        k = P.kind_of(ref)
        (x1, y1), (x2, y2) = (hx(h1[0], mirror), hy(h1[1])), (hx(h2[0], mirror), hy(h2[1]))
        mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        ang = math.degrees(math.atan2(y2 - y1, x2 - x1))
        L = math.hypot(x2 - x1, y2 - y1)
        val = C[ref]["value"]
        o.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#555" stroke-width="2"/>')
        o.append(f'<g transform="translate({mx} {my}) rotate({ang})">')
        standing = (k == "R" and L < 1.5 * S)
        if k == "R":
            if standing:
                o.append(f'<circle cx="{-S*0.5 if not mirror else S*0.5}" cy="0" r="{S*0.3}" fill="#e8d3a2" stroke="#8a7a52"/>')
                o.append(f'<path d="M{-S*0.5 if not mirror else S*0.5} 0 Q 0 {-S*0.6} {S*0.5 if not mirror else -S*0.5} 0" fill="none" stroke="#555" stroke-width="2"/>')
                for i, b in enumerate(bands5(val)[:4]):
                    o.append(f'<rect x="{(-S*0.5 if not mirror else S*0.5) - S*0.3 + 4 + i*5}" y="-4" width="3" height="8" fill="{BAND[b]}"/>')
            else:
                bl = min(L - 14, 3 * S * 0.9)
                o.append(f'<rect x="{-bl/2}" y="{-S*0.22}" width="{bl}" height="{S*0.44}" rx="6" fill="#e8d3a2" stroke="#8a7a52"/>')
                for i, b in enumerate(bands5(val)):
                    bxp = -bl / 2 + 7 + i * (bl - 14) / 4
                    o.append(f'<rect x="{bxp-2.5}" y="{-S*0.22}" width="5" height="{S*0.44}" fill="{BAND[b]}"/>')
        elif k == "CE":
            o.append(f'<circle cx="0" cy="0" r="{S*0.42}" fill="#223a8c" stroke="#111"/>')
            o.append(f'<text x="{-L/2 - 9}" y="-9" font-size="14" font-weight="bold" fill="#d62728">+</text>')
            o.append(f'<rect x="{L/2 - 3}" y="{-S*0.3}" width="6" height="{S*0.6}" fill="#eee"/>')   # stripe at the - end
        elif k == "CF":
            o.append(f'<rect x="{-S*0.6}" y="{-S*0.25}" width="{S*1.2}" height="{S*0.5}" rx="3" fill="#c0392b" stroke="#6b1d14"/>')
        elif k == "CC":
            o.append(f'<ellipse cx="0" cy="0" rx="{S*0.34}" ry="{S*0.3}" fill="#e9a23b" stroke="#8a5a1a"/>')
        elif k in ("D35", "D41"):
            bl = min(L - 14, (2.2 if k == "D35" else 3) * S)
            o.append(f'<rect x="{-bl/2}" y="{-S*0.2}" width="{bl}" height="{S*0.4}" rx="4" fill="{"#f3f0e6" if k=="D35" else "#222"}" stroke="#333"/>')
            o.append(f'<rect x="{-bl/2+6}" y="{-S*0.2}" width="5" height="{S*0.4}" fill="{"#222" if k=="D35" else "#ddd"}"/>')   # band at pin 1 (K)
        elif k == "FB":
            o.append(f'<rect x="{-S*0.9}" y="{-S*0.22}" width="{S*1.8}" height="{S*0.44}" rx="9" fill="#6d6d6d" stroke="#333"/>')
        o.append('</g>')
        if not mirror:
            ly = my - S * 0.42 if k not in ("CE",) else my - S * 0.55
            o.append(f'<text x="{mx}" y="{ly}" font-size="11" text-anchor="middle" font-weight="bold" fill="#191919">{html.escape(ref)} <tspan font-weight="normal" fill="#333">{html.escape(val)}</tspan></text>')


def draw_pads(o, mirror):
    for (ref, pin), (c, r) in P.PAD.items():
        x, y = hx(c, mirror), hy(r)
        o.append(f'<rect x="{x - S*0.26}" y="{y - S*0.26}" width="{S*0.52}" height="{S*0.52}" fill="none" stroke="#d62728" stroke-width="2"/>')
        if not mirror:
            pname = {"T": "tip", "S": "slv", "R": "ring", "1": "", "2": "", "3": ""}.get(pin, pin)
            if ref.startswith("RV"):
                pname = f"lug{pin}"
            if ref in ("D6", "D7"):
                pname = {"1": "K", "2": "A"}[pin]
            if ref == "J4":
                pname = {"1": "ctr", "2": "slv"}[pin]
            if ref == "J6":
                pname = OLED_PIN_NAMES[pin]
            if ref in ("SW1", "SW2"):
                pname = pin
            o.append(f'<text x="{x + S*0.3}" y="{y - S*0.3}" font-size="9" fill="#a00">{html.escape(ref)} {html.escape(pname)}</text>')


def draw_wiring(o, mirror):
    R = P.route()
    i = 0
    for net, segs in sorted(R.items()):
        col = net_color(net, i); i += 1
        for a, b, kind in segs:
            (x1, y1), (x2, y2) = (hx(a[0], mirror), hy(a[1])), (hx(b[0], mirror), hy(b[1]))
            if kind == "bus":
                o.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{col}" stroke-width="7" stroke-linecap="round" opacity="0.85"/>')
            elif kind == "bridge":
                o.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{col}" stroke-width="9" stroke-linecap="round" opacity="0.9"/>')
            else:
                dx, dy = x2 - x1, y2 - y1
                nx, ny = -dy, dx
                n = math.hypot(nx, ny) or 1
                k = min(40, 0.12 * math.hypot(dx, dy))
                cx, cy = (x1 + x2) / 2 + nx / n * k, (y1 + y2) / 2 + ny / n * k
                o.append(f'<path d="M{x1} {y1} Q {cx} {cy} {x2} {y2}" fill="none" stroke="{col}" stroke-width="2.5" opacity="0.9"/>')
                o.append(f'<circle cx="{x1}" cy="{y1}" r="4" fill="{col}"/><circle cx="{x2}" cy="{y2}" r="4" fill="{col}"/>')
    # legend
    ly = Y0 + 23 * S + 2.6 * S
    o.append(f'<text x="{X0}" y="{ly}" font-size="13" fill="#333">Thick straight lines = bare bus wire;  short thick bars = solder bridge between neighbouring pads;  thin curved lines = insulated 22 AWG, point to point.  Colours: black GND, red +9V, orange-red +5V family, orange 3V3; other colours = one signal net each.</text>')


def render(mirror, title, fname, wiring):
    W = X0 + (P.COLS - 1) * S + 3 * S + 60
    H = Y0 + 23 * S + 3.2 * S + 40
    o = []
    board_frame(o, title, mirror, W, H)
    if wiring:
        draw_wiring(o, mirror)
    draw_modules(o, mirror)
    draw_parts(o, mirror)
    draw_pads(o, mirror)
    o.append('</svg>')
    path = os.path.join(IMG, fname)
    open(path, "w").write("\n".join(o))
    return png(path)


def zones_svg():
    W = X0 + (P.COLS - 1) * S + 3 * S + 60
    H = Y0 + 23 * S + 3.2 * S + 40
    o = []
    board_frame(o, "Perfboard zones (what goes where, and why)", False, W, H)
    zones = [
        (17, 30, "B", "E", "#d62728", "Z1 POWER: DC entry, D1, C1-C5, 7805+heatsink, D2, FB2/D3 (rear-right, under the vent slots)"),
        (2, 8, "B", "I", "#1a1a2e", "ESP32-C3 (rear-left, antenna to the far wall)"),
        (9, 16, "B", "E", "#ff7f0e", "Z3 CONTROLS: expression network, knob caps (only low parts under the DC jack: cols 13-18)"),
        (9, 18, "H", "P", "#1f77b4", "Z4 OUTPUT: U2 + output L/R + VBIAS_OUT"),
        (20, 30, "H", "Q", "#2ca02c", "Z5 INPUT: U1 + input buffer + clamps + VBIAS_IN + VMID (input jack on the right wall)"),
        (1, 4, "J", "X", "#7b3fbf", "LEFT STRIP: LED / UART series R, OLED caps, SEED_VIN filter"),
        (6, 25, "R", "X", "#2e7d32", "SEED3"),
    ]
    for c1, c2, r1, r2, col, label in zones:
        x1, x2 = hx(c1), hx(c2); y1, y2 = hy(r1), hy(r2)
        o.append(f'<rect x="{x1 - 0.5*S}" y="{y1 - 0.5*S}" width="{x2 - x1 + S}" height="{y2 - y1 + S}" rx="8" fill="{col}" fill-opacity="0.15" stroke="{col}" stroke-width="2"/>')
        o.append(f'<text x="{x1 - 0.4*S}" y="{y1 - 0.6*S}" font-size="12" font-weight="bold" fill="{col}">{html.escape(label)}</text>')
    for r, net in (("A", "GND bus"), ("F", "+9V bus"), ("G", "GND bus")):
        o.append(f'<text x="{hx(30) + 0.8*S}" y="{hy(r)+4}" font-size="11" fill="#333">← {net}</text>')
    o.append(f'<text x="{hx(19)}" y="{hy("H") - 0.5*S}" font-size="10" fill="#333" transform="rotate(-90 {hx(19)} {hy("H") - 0.5*S})">GND bus col 19</text>')
    o.append('</svg>')
    path = os.path.join(IMG, "pb_zones.svg")
    open(path, "w").write("\n".join(o))
    return png(path)


def tables():
    def refkey(r):
        import re
        m = re.match(r"([A-Za-z]+)(\d+)", r); return (m.group(1), int(m.group(2))) if m else (r, 0)
    lines = ["| Ref | Value | Pin 1 hole | Pin 2 hole | Mount | Note |", "|---|---|---|---|---|---|"]
    for ref in sorted(P.TWO, key=refkey):
        h1, h2 = P.TWO[ref]; k = P.kind_of(ref)
        d = P.dist(h1, h2)
        mount = "standing (one lead folded over the top)" if (k == "R" and d < 1.5) else "flat"
        if ref == "R23":   # under the DC-jack body (enclosure: <= 9 mm headroom over columns 13-18, rows A-G)
            mount = "flat hairpin (body horizontal 2 mm above the board, lead folded back down) - under the DC-jack body"
        val = C[ref]["value"]
        if k == "R":
            val += " (" + "-".join(HUMAN_BAND[b] for b in bands5(C[ref]["value"])[:4]) + "-brown)"
        note = {"CE": "pin 1 = + (long leg); stripe = pin 2", "D35": "band (cathode) at pin 1 hole", "D41": "band (cathode) at pin 1 hole"}.get(k, "")
        lines.append(f"| {ref} | {val} | {h1[0]}{h1[1]} | {h2[0]}{h2[1]} | {mount} | {note} {C[ref]['desc']} |")
    lines.append("")
    lines.append("Modules: Seed3 pins 40…21 in holes 6R…25R (rear row), pins 1…20 in 6X…25X (front row). "
                 "ESP32-C3: col 8 rows B…I = GPIO0, GPIO1, GPIO2, GPIO3, GPIO4, 3V3, GND, 5V; col 2 rows B…I = GPIO21, GPIO20, GPIO10, GPIO9, GPIO8, GPIO7, GPIO6, GPIO5. "
                 "U1: 26L 27L 28L 29L = pins 1 2 3 4, 26I 27I 28I 29I = pins 8 7 6 5. U2: 10L…13L = pins 1…4, 10I…13I = pins 8…5. U4 7805: 24C IN, 25C GND, 26C OUT.")
    open(os.path.join(GEN, "pb_parts.md"), "w").write("\n".join(lines) + "\n")
    # pads
    lines = ["| Panel part | Lug | Hole | Net |", "|---|---|---|---|"]
    for (ref, pin), (c, r) in sorted(P.PAD.items(), key=lambda kv: (refkey(kv[0][0]), kv[0][1])):
        lines.append(f"| {ref} {C[ref]['value']} | {pin} | {c}{r} | {C[ref]['pins'][pin]} |")
    open(os.path.join(GEN, "pb_pads.md"), "w").write("\n".join(lines) + "\n")
    # wires
    R = P.route()
    lines = ["| Net | From | To | How | Length (mm, straight) |", "|---|---|---|---|---:|"]
    order = ["GND", "+9V", "+3V3A"] + [n for n in sorted(R) if n not in ("GND", "+9V", "+3V3A")]
    nwire = 0
    for net in order:
        for a, b, kind in R[net]:
            L = P.dist(a, b) * 2.54
            how = {"bus": "bare bus wire", "bridge": "solder bridge", "wire": "insulated wire"}[kind]
            if kind == "wire":
                nwire += 1
            lines.append(f"| {net} | {a[0]}{a[1]} | {b[0]}{b[1]} | {how} | {L:.0f} |")
    open(os.path.join(GEN, "pb_wires.md"), "w").write("\n".join(lines) + "\n")
    return nwire


if __name__ == "__main__":
    if not P.validate(verbose=False):
        raise SystemExit("perfboard layout does not match the schematic")
    print(render(False, "Perfboard — TOP view (component side)", "pb_top.svg", wiring=False))
    print(render(True, "Perfboard — BOTTOM view (solder side, mirrored)", "pb_bottom.svg", wiring=True))
    print(render(False, "Perfboard — TOP view with the bottom wiring shown through", "pb_top_wiring.svg", wiring=True))
    print(zones_svg())
    print("insulated wires:", tables())
