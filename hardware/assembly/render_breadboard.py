#!/usr/bin/env python3
"""Render breadboard stage diagrams (SVG + PNG) and per-stage step tables from layout_breadboard.py.

Output: hardware/assembly/img/bb_<stage>_<board>.svg/.png   (one per board touched in the stage)
        hardware/assembly/img/bb_final_<board>.svg/.png
        hardware/assembly/generated/bb_stage_<stage>.md      (numbered placement lists)
"""
import os, sys, math, subprocess, html
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import layout_breadboard as L
from btpedal_netlist import C, ESP_PIN_NAMES, OLED_PIN_NAMES

IMG = os.path.join(HERE, "img")
GEN = os.path.join(HERE, "generated")
os.makedirs(IMG, exist_ok=True); os.makedirs(GEN, exist_ok=True)

PITCH = 24                      # px per 0.1 in (changed per drawing by set_window)
NCOL = 63
WIN = (1, 63)                   # visible column range
ROWS_T = ["a", "b", "c", "d", "e"]
ROWS_B = ["f", "g", "h", "i", "j"]
X0 = 70                         # left margin (room for row letters)
# vertical layout (in rows of PITCH): rail+ (0), rail- (1), gap, a..e (3..7), channel (8), f..j (9..13), gap, rail+ (15), rail- (16)
ROW_Y = {"rt+": 0, "rt-": 1, "a": 3, "b": 4, "c": 5, "d": 6, "e": 7, "f": 9, "g": 10, "h": 11, "i": 12, "j": 13, "rb+": 15, "rb-": 16}
Y0 = 90                         # top margin (title)
H_ROWS = 17
FADE = 0.28

WIRE_COLORS = {"red": "#d62728", "black": "#222222", "orange": "#ff7f0e", "blue": "#1f77b4", "green": "#2ca02c",
               "yellow": "#e3c000", "white": "#f0f0f0", "violet": "#7b3fbf", "grey": "#8c8c8c", "brown": "#8b5a2b"}
BAND = {"0": "#111", "1": "#8B4513", "2": "#d62728", "3": "#ff7f0e", "4": "#e3c000", "5": "#2ca02c", "6": "#1f77b4", "7": "#7b3fbf", "8": "#8c8c8c", "9": "#fff"}
HUMAN_BAND = {"0": "black", "1": "brown", "2": "red", "3": "orange", "4": "yellow", "5": "green", "6": "blue", "7": "violet", "8": "grey", "9": "white"}


def ohms(v):
    v = v.replace("R", "").replace("Ω", "")
    mult = 1
    if v.endswith("k"):
        mult, v = 1e3, v[:-1]
    elif v.endswith("M"):
        mult, v = 1e6, v[:-1]
    return float(v) * mult


def bands5(value):
    """5-band code for a 1 % resistor: 3 digits, multiplier, brown"""
    r = ohms(value)
    s = f"{r:.0f}" if r >= 100 else f"{r*10:.0f}"
    digits = f"{r:.3g}".replace(".", "")
    # normalise to three significant digits
    e = int(math.floor(math.log10(r)))
    sig = round(r / 10 ** (e - 2))
    d = f"{sig:03d}"
    mult = e - 2
    return [d[0], d[1], d[2], str(mult), "1"]


def human_value(ref):
    v = C[ref]["value"]
    k = L.kind_of(ref)
    if k == "R":
        b = bands5(v)
        return f"{v.replace('R', ' Ω') if v.endswith('R') else v + 'Ω'} ({'-'.join(HUMAN_BAND[x] for x in b[:4])}-brown)"
    return v


def hx(col):
    return X0 + (col - WIN[0]) * PITCH


def hy(row):
    return Y0 + ROW_Y[row] * PITCH


def set_window(c1, c2):
    global PITCH, WIN
    c1 = max(1, c1); c2 = min(NCOL, c2)
    n = c2 - c1 + 1
    PITCH = int(min(48, max(24, 1440 // n)))
    WIN = (c1, c2)


# ----------------------------------------------------------------------------- row assignment
def assign_rows(stage_limit):
    """For every item up to stage_limit, pick a hole row in its column. Returns dict item_key -> row letter per node."""
    order = {s: i for i, s in enumerate(L.STAGES)}
    occupied = {}   # node -> set(rows)
    pos = {}        # (kind, index, end) -> row
    # modules first
    for ref, d in L.MODULES.items():
        if order[d["stage"]] > order[stage_limit]:
            continue
        for i, p in enumerate(d["top_pins"]):
            occupied.setdefault((d["board"], "t", d["col0"] + i), set()).add(d["rows"][0])
        for i, p in enumerate(d["bot_pins"]):
            occupied.setdefault((d["board"], "b", d["col0"] + i), set()).add(d["rows"][1])

    def free_rows(node):
        if node[1] == "t":
            seq = ROWS_T
        elif node[1] == "b":
            seq = list(reversed(ROWS_B))
        else:
            return [node[1]]
        return [r for r in seq if r not in occupied.get(node, set())]

    # two-lead parts: prefer a common row whose span does not overlap another part in that row
    spans = {}
    for idx, (ref, st, n1, n2) in enumerate(L.P):
        if order[st] > order[stage_limit]:
            continue
        if n1[1].startswith("r"):
            pos[("P", idx, 0)] = n1[1]; pos[("P", idx, 1)] = n2[1]
            continue
        f1, f2 = free_rows(n1), free_rows(n2)
        common = [r for r in f1 if r in f2]
        lo, hi = min(n1[2], n2[2]), max(n1[2], n2[2])
        clear = [r for r in common if all(not (lo < h2 and l2 < hi) for (l2, h2) in spans.get((n1[0], n1[1], r), []))]
        if clear or common:
            r = (clear or common)[0]
            pos[("P", idx, 0)] = r; pos[("P", idx, 1)] = r
            occupied.setdefault(n1, set()).add(r); occupied.setdefault(n2, set()).add(r)
            spans.setdefault((n1[0], n1[1], r), []).append((lo, hi))
        else:
            if not f1 or not f2:
                raise SystemExit(f"no free hole for {ref} at {n1}/{n2}")
            pos[("P", idx, 0)] = f1[0]; pos[("P", idx, 1)] = f2[0]
            occupied.setdefault(n1, set()).add(f1[0]); occupied.setdefault(n2, set()).add(f2[0])
    for idx, (st, n1, n2, col) in enumerate(L.J):
        if order[st] > order[stage_limit]:
            continue
        for e, n in enumerate((n1, n2)):
            if n[1].startswith("r"):
                pos[("J", idx, e)] = n[1]
            else:
                f = free_rows(n)
                if not f:
                    raise SystemExit(f"no free hole for jumper {n}")
                pos[("J", idx, e)] = f[0]; occupied.setdefault(n, set()).add(f[0])
    for idx, (st, ref, pin, node, col) in enumerate(L.W):
        if order[st] > order[stage_limit]:
            continue
        if node[1].startswith("r"):
            pos[("W", idx)] = node[1]
        else:
            f = free_rows(node)
            if not f:
                raise SystemExit(f"no free hole for wire {ref}.{pin} at {node}")
            pos[("W", idx)] = f[0]; occupied.setdefault(node, set()).add(f[0])
    return pos


# rail hole x positions: 50 holes in groups of 5 across the 63 columns (MB-102 style); we simply use the column x
def rail_point(board, railname, near_col):
    return hx(near_col), hy(railname)


def svg_board(board, stage, pos, highlight_stage=None, title="", vis=None, tag=False, chrome=True, clip=False):
    """Draw one board.

    Default behaviour (stage renders): items of stages after `stage` are hidden; items of
    `highlight_stage` are full colour, everything else faded.
    vis(kind, key, item_stage) -> None (hide) or an opacity overrides that rule
    (kind: "M" module ref, "P"/"J"/"W" list index).  tag=True wraps every item in a <g> with
    id="<kind><key>" so a viewer can address it; chrome=False drops title, subtitle, page
    background and legend (board only); clip=True clips parts/wires to the board body so items
    just outside a narrow window do not float in the margin.
    """
    order = {s: i for i, s in enumerate(L.STAGES)}
    c1, c2 = WIN
    ncols = c2 - c1 + 1
    W_ = X0 + ncols * PITCH + 150
    H_ = Y0 + H_ROWS * PITCH + 70
    o = []
    o.append(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W_}" height="{H_}" viewBox="0 0 {W_} {H_}" font-family="Helvetica, Arial, sans-serif">')
    if chrome:
        o.append('<rect width="100%" height="100%" fill="#ffffff"/>')
        o.append(f'<text x="{X0}" y="34" font-size="26" font-weight="bold" fill="#191919">{html.escape(title)}</text>')
        o.append(f'<text x="{X0}" y="60" font-size="16" fill="#555">{html.escape(L.BOARDS[board])}. Columns 1–63 left→right; rows a–e above the centre channel, f–j below. Top rails: red = {L.RAIL_NETS[(board, "rt+")]}, blue = GND. Bottom rails: red = {L.RAIL_NETS[(board, "rb+")]}, blue = GND.</text>')

    def G(op, kind, key):
        """opening <g> for one item (byte-identical to the historical output unless tag=True)"""
        if tag:
            return f'<g opacity="{op}" id="{kind}{key}" class="it">'
        return f'<g opacity="{op}">'
    # board body
    bx, by = X0 - 30, Y0 - 18
    bw, bh = ncols * PITCH + 50, H_ROWS * PITCH + 20
    o.append(f'<rect x="{bx}" y="{by}" width="{bw}" height="{bh}" rx="8" fill="#f4f1e8" stroke="#bbb"/>')
    if c1 > 1:
        o.append(f'<text x="{bx+4}" y="{by+bh/2}" font-size="12" fill="#999" transform="rotate(-90 {bx+4} {by+bh/2})">… columns 1–{c1-1} not shown</text>')
    if c2 < NCOL:
        o.append(f'<text x="{bx+bw-4}" y="{by+bh/2}" font-size="12" fill="#999" transform="rotate(90 {bx+bw-4} {by+bh/2})">columns {c2+1}–63 not shown …</text>')
    # rails lines
    for r, colr in (("rt+", "#d62728"), ("rt-", "#1f77b4"), ("rb+", "#d62728"), ("rb-", "#1f77b4")):
        y = hy(r)
        off = -9 if r.endswith("+") else 9
        o.append(f'<line x1="{hx(c1)-14}" y1="{y+off}" x2="{hx(c2)+14}" y2="{y+off}" stroke="{colr}" stroke-width="2"/>')
        lab = L.RAIL_NETS[(board, r)]
        o.append(f'<text x="{hx(c2)+22}" y="{y+5}" font-size="12" fill="{colr}">{html.escape(lab)}</text>')
        o.append(f'<text x="{X0-52}" y="{y+5}" font-size="12" fill="{colr}">{html.escape(lab)}</text>')
    # channel
    o.append(f'<rect x="{hx(c1)-12}" y="{hy("e")+PITCH/2}" width="{(ncols-1)*PITCH+24}" height="{PITCH}" fill="#e6e2d6"/>')
    # holes
    hr = max(3.2, PITCH * 0.14)
    for r in ROWS_T + ROWS_B:
        o.append(f'<text x="{X0-24}" y="{hy(r)+5}" font-size="12" fill="#666">{r}</text>')
        o.append(f'<text x="{hx(c2)+16}" y="{hy(r)+5}" font-size="12" fill="#666">{r}</text>')
        for c in range(c1, c2 + 1):
            o.append(f'<circle cx="{hx(c)}" cy="{hy(r)}" r="{hr}" fill="#8a8578"/>')
    for r in ("rt+", "rt-", "rb+", "rb-"):
        for c in range(c1, c2 + 1):
            if (c - 1) % 6 == 5:
                continue      # the little gaps every 5 holes
            o.append(f'<circle cx="{hx(c)}" cy="{hy(r)}" r="{hr}" fill="#8a8578"/>')
    for c in range(c1, c2 + 1):
        if c == 1 or c % 5 == 0 or (PITCH >= 36):
            o.append(f'<text x="{hx(c)}" y="{hy("rt+")-16}" font-size="12" text-anchor="middle" fill="#666">{c}</text>')
            o.append(f'<text x="{hx(c)}" y="{hy("j")+22}" font-size="12" text-anchor="middle" fill="#666">{c}</text>')

    def opacity(st):
        if highlight_stage is None:
            return 1.0
        return 1.0 if st == highlight_stage else FADE

    def show(kind, key, st):
        """None = hidden, else opacity"""
        if vis is not None:
            return vis(kind, key, st)
        if order[st] > order[stage]:
            return None
        return opacity(st)

    def pt(node, row):
        if node[1].startswith("r"):
            return None
        return hx(node[2]), hy(row)

    if clip:   # parts, jumpers and wires are clipped to the board body (labels and rails above stay as they are)
        o.append(f'<defs><clipPath id="clipbody"><rect x="{bx}" y="{by}" width="{bw}" height="{bh}" rx="8"/></clipPath></defs><g clip-path="url(#clipbody)">')
    # modules
    for ref, d in L.MODULES.items():
        if d["board"] != board:
            continue
        op = show("M", ref, d["stage"])
        if op is None:
            continue
        n = max(len(d["top_pins"]), len(d["bot_pins"]))
        x1 = hx(d["col0"]) - PITCH * 0.6
        x2 = hx(d["col0"] + n - 1) + PITCH * 0.6
        if d["rows"][1] is None:   # 7805
            yr = hy(d["rows"][0])
            o.append(f'{G(op, "M", ref)}<rect x="{x1}" y="{yr-PITCH*0.5}" width="{x2-x1}" height="{PITCH}" fill="#222" fill-opacity="0.25" stroke="#000" stroke-dasharray="4 2"/>')
            for i, p in enumerate(d["top_pins"]):
                x = hx(d["col0"] + i)
                o.append(f'<circle cx="{x}" cy="{yr}" r="{PITCH*0.18}" fill="#222"/>')
                o.append(f'<text x="{x}" y="{yr+PITCH*0.95}" font-size="{max(9,PITCH*0.28)}" text-anchor="middle" fill="#111" font-weight="bold">{["IN","GND","OUT"][i]}</text>')
            o.append(f'<text x="{(x1+x2)/2}" y="{yr+PITCH*1.5}" font-size="12" text-anchor="middle" font-weight="bold">{html.escape(d["label"])}, legs in row {d["rows"][0]}</text></g>')
            continue
        y1 = hy(d["rows"][0]) - PITCH * 0.55
        y2 = hy(d["rows"][1]) + PITCH * 0.55
        fill = "#2e7d32" if ref == "A1" else "#1a1a2e" if ref == "A2" else "#222"
        o.append(f'{G(op, "M", ref)}<rect x="{x1}" y="{y1}" width="{x2-x1}" height="{y2-y1}" rx="4" fill="{fill}" stroke="#000" fill-opacity="0.92"/>')
        if ref in ("U1", "U2"):
            o.append(f'<circle cx="{x1+8}" cy="{(y1+y2)/2+PITCH*0.6}" r="3" fill="#ddd"/>')
            o.append(f'<path d="M{x1} {(y1+y2)/2-6} a6 6 0 0 0 0 12" fill="#f4f1e8"/>')
        if ref == "A1":
            o.append(f'<rect x="{x1-14}" y="{(y1+y2)/2-10}" width="16" height="20" fill="#999" stroke="#555"/>')
            o.append(f'<text x="{x1-6}" y="{(y1+y2)/2+30}" font-size="10" text-anchor="middle" fill="#333">USB-C</text>')
        if ref == "A2":
            o.append(f'<rect x="{x1-14}" y="{(y1+y2)/2-10}" width="16" height="20" fill="#999" stroke="#555"/>')
            o.append(f'<text x="{x1-6}" y="{(y1+y2)/2+30}" font-size="10" text-anchor="middle" fill="#333">USB-C</text>')
        o.append(f'<text x="{(x1+x2)/2}" y="{(y1+y2)/2+5}" font-size="14" text-anchor="middle" fill="#fff" font-weight="bold">{html.escape(d["label"])}</text>')
        for i, p in enumerate(d["top_pins"]):
            x = hx(d["col0"] + i)
            net = C[ref]["pins"].get(p, "")
            name = ESP_PIN_NAMES.get(p, p) if ref == "A2" else p
            o.append(f'<text x="{x}" y="{hy(d["rows"][0])-6}" font-size="9" text-anchor="middle" fill="#fff">{html.escape(name)}</text>')
            if net and net != "NC":
                o.append(f'<text x="{x+3}" y="{hy("a")-2}" font-size="9" fill="#333" transform="rotate(-60 {x+3} {hy("a")-2})">{html.escape(net)}</text>')
        for i, p in enumerate(d["bot_pins"]):
            x = hx(d["col0"] + i)
            net = C[ref]["pins"].get(p, "")
            name = ESP_PIN_NAMES.get(p, p) if ref == "A2" else p
            o.append(f'<text x="{x}" y="{hy(d["rows"][1])+13}" font-size="9" text-anchor="middle" fill="#fff">{html.escape(name)}</text>')
            if net and net != "NC":
                o.append(f'<text x="{x+3}" y="{hy("j")+34}" font-size="9" fill="#333" transform="rotate(60 {x+3} {hy("j")+34})">{html.escape(net)}</text>')
        o.append('</g>')

    # two-lead parts
    for idx, (ref, st, n1, n2) in enumerate(L.P):
        if n1[0] != board:
            continue
        op = show("P", idx, st)
        if op is None:
            continue
        r1, r2 = pos[("P", idx, 0)], pos[("P", idx, 1)]
        p1 = pt(n1, r1) or rail_point(board, n1[1], 20)
        p2 = pt(n2, r2) or rail_point(board, n2[1], 20)
        if n1[1].startswith("r"):
            p1 = (hx(26), hy(n1[1])); p2 = (hx(26), hy(n2[1]))
        k = L.kind_of(ref)
        val = C[ref]["value"]
        (x1, y1), (x2, y2) = p1, p2
        mx, my = (x1 + x2) / 2, (y1 + y2) / 2
        ang = math.degrees(math.atan2(y2 - y1, x2 - x1))
        length = math.hypot(x2 - x1, y2 - y1)
        o.append(G(op, "P", idx))
        o.append(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#555" stroke-width="2"/>')
        o.append(f'<g transform="translate({mx} {my}) rotate({ang})">')
        if k == "R":
            bl = min(length - 14, 40)
            o.append(f'<rect x="{-bl/2}" y="-7" width="{bl}" height="14" rx="5" fill="#e8d3a2" stroke="#8a7a52"/>')
            for i, b in enumerate(bands5(val)):
                bxp = -bl / 2 + 6 + i * (bl - 12) / 4
                o.append(f'<rect x="{bxp-2}" y="-7" width="4" height="14" fill="{BAND[b]}"/>')
        elif k == "CE":
            o.append(f'<circle cx="0" cy="-14" r="11" fill="#223a8c" stroke="#111"/>')
            o.append(f'<line x1="{-length/2}" y1="0" x2="{-length/2}" y2="-14" stroke="#555" stroke-width="2"/><line x1="{length/2}" y1="0" x2="{length/2}" y2="-14" stroke="#555" stroke-width="2"/>')
            o.append(f'<text x="{-length/2-8}" y="-10" font-size="12" font-weight="bold" fill="#d62728">+</text>')
        elif k == "CF":
            o.append(f'<rect x="-13" y="-16" width="26" height="14" rx="2" fill="#c0392b" stroke="#6b1d14"/>')
            o.append(f'<line x1="{-length/2}" y1="0" x2="{-length/2}" y2="-9" stroke="#555" stroke-width="2"/><line x1="{length/2}" y1="0" x2="{length/2}" y2="-9" stroke="#555" stroke-width="2"/>')
        elif k == "CC":
            o.append(f'<ellipse cx="0" cy="-13" rx="10" ry="9" fill="#e9a23b" stroke="#8a5a1a"/>')
            o.append(f'<line x1="{-length/2}" y1="0" x2="{-length/2}" y2="-9" stroke="#555" stroke-width="2"/><line x1="{length/2}" y1="0" x2="{length/2}" y2="-9" stroke="#555" stroke-width="2"/>')
        elif k in ("D35", "D41"):
            bl = min(length - 14, 32 if k == "D35" else 44)
            o.append(f'<rect x="{-bl/2}" y="-6" width="{bl}" height="12" rx="3" fill="{"#f3f0e6" if k=="D35" else "#222"}" stroke="#333"/>')
            # band at the cathode end: pin 1 (K) is at p1 -> local x negative
            o.append(f'<rect x="{-bl/2+5}" y="-6" width="4" height="12" fill="{"#222" if k=="D35" else "#ddd"}"/>')
        elif k == "FB":
            bl = min(length - 14, 30)
            o.append(f'<rect x="{-bl/2}" y="-6" width="{bl}" height="12" rx="6" fill="#6d6d6d" stroke="#333"/>')
        o.append('</g>')
        lab_y = my - 13 if k in ("R", "D35", "D41", "FB") else my - 28
        fs = max(10, PITCH * 0.3)
        o.append(f'<text x="{mx}" y="{lab_y}" font-size="{fs}" text-anchor="middle" fill="#191919" font-weight="bold">{html.escape(ref)} <tspan fill="#444" font-weight="normal">{html.escape(val)}</tspan></text>')
        o.append('</g>')

    # jumpers
    for idx, (st, n1, n2, col) in enumerate(L.J):
        if n1[0] != board and n2[0] != board:
            continue
        op = show("J", idx, st)
        if op is None:
            continue
        colr = WIRE_COLORS[col]
        stroke = colr if col != "white" else "#999"
        ends = []
        for e, n in enumerate((n1, n2)):
            if n[0] != board:
                ends.append(None)
            else:
                r = pos[("J", idx, e)]
                if n[1].startswith("r"):
                    near = n2[2] if (n2[0] == board and len(n2) == 3) else (n1[2] if (n1[0] == board and len(n1) == 3) else 20)
                    # choose a rail hole that is not a gap column
                    cc = near
                    while (cc - 1) % 6 == 5:
                        cc += 1
                    ends.append((hx(cc), hy(n[1])))
                else:
                    ends.append((hx(n[2]), hy(r)))
        if None in ends:
            (x, y) = [e for e in ends if e][0]
            other = n2 if ends[0] else n1
            order_b = "BAC"
            side = 1 if order_b.index(other[0]) > order_b.index(board) else -1
            dirn = -1 if y < hy("e") + 10 else 1
            yy = y + dirn * (38 + 14 * (idx % 3))
            xx = x + side * 34
            o.append(f'{G(op, "J", idx)}<path d="M{x} {y} C {x} {y+dirn*20}, {xx-side*6} {yy-dirn*6}, {xx} {yy}" fill="none" stroke="{stroke}" stroke-width="3"/>')
            o.append(f'<circle cx="{x}" cy="{y}" r="4" fill="{stroke}"/>')
            lab = f"Board {other[0]} " + ("rail " + L.RAIL_NETS[other] if other[1].startswith("r") else "col " + str(other[2]) + (" top" if other[1] == "t" else " bottom"))
            anchor = "start" if side > 0 else "end"
            o.append(f'<text x="{xx+side*4}" y="{yy+4}" font-size="10" fill="#191919" text-anchor="{anchor}">{"→ " if side>0 else ""}{html.escape(lab)}{" ←" if side<0 else ""}</text></g>')
        else:
            (x1, y1), (x2, y2) = ends
            d = math.hypot(x2 - x1, y2 - y1)
            lift = -min(28, 10 + d * 0.12) if (y1 + y2) / 2 < hy("e") + 10 else min(28, 10 + d * 0.12)
            if abs(y1 - y2) > PITCH * 3:
                lift = 0
            cx, cy = (x1 + x2) / 2, (y1 + y2) / 2 + lift
            o.append(f'{G(op, "J", idx)}<path d="M{x1} {y1} Q {cx} {cy} {x2} {y2}" fill="none" stroke="{stroke}" stroke-width="3"/>')
            o.append(f'<circle cx="{x1}" cy="{y1}" r="4" fill="{stroke}"/><circle cx="{x2}" cy="{y2}" r="4" fill="{stroke}"/></g>')

    # panel wires
    for idx, (st, ref, pin, node, col) in enumerate(L.W):
        if node[0] != board:
            continue
        op = show("W", idx, st)
        if op is None:
            continue
        colr = WIRE_COLORS[col]
        stroke = colr if col != "white" else "#999"
        r = pos[("W", idx)]
        if node[1].startswith("r"):
            cc = 1
            x, y = hx(cc), hy(node[1])
            # spread rail wires out so labels don't pile up
            x = hx(1 + (idx % 10) * 2)
            while (x - X0) // PITCH % 6 == 5:
                x += PITCH
        else:
            x, y = hx(node[2]), hy(r)
        up = y < hy("e") + 10
        yy = y - 46 if up else y + 46
        pname = {"T": "tip", "S": "sleeve", "R": "ring"}.get(pin, pin)
        if ref == "J6":
            pname = OLED_PIN_NAMES[pin]
        if ref.startswith("RV"):
            pname = f"lug {pin}"
        if ref in ("D6", "D7"):
            pname = {"1": "cathode (−, short leg)", "2": "anode (+, long leg)"}[pin]
        if ref == "J4":
            pname = {"1": "centre pin", "2": "sleeve"}[pin]
        o.append(f'{G(op, "W", idx)}<path d="M{x} {y} L {x} {yy}" stroke="{stroke}" stroke-width="3" stroke-dasharray="6 3"/>')
        o.append(f'<circle cx="{x}" cy="{y}" r="4" fill="{stroke}"/>')
        o.append(f'<text x="{x+4}" y="{yy + (-4 if up else 12)}" font-size="10" fill="#191919" transform="rotate({-35 if up else 35} {x+4} {yy})">{html.escape(ref)} {html.escape(pname)}</text></g>')
    if clip:
        o.append('</g>')
    # legend
    if chrome:
        ly = Y0 + H_ROWS * PITCH + 40
        o.append(f'<text x="{X0}" y="{ly}" font-size="12" fill="#555">Full colour = placed in this stage; faded = already there from earlier stages. Dashed lines = flying wires to panel parts (any length). Jumper colours: red +9V/+5V, orange 3V3, black GND, others = signals.</text>')
    o.append('</svg>')
    return "\n".join(o)


def png(svg_path, target_w=1600, force=False):
    """Rasterise the SVG; vector sources narrower than target_w are rendered at target_w px (sharp either way).
    force=True renders at exactly target_w wide even when the SVG is wider (used for the small probe diagrams)."""
    png_path = svg_path[:-4] + ".png"
    import re
    m = re.search(r'<svg[^>]*\swidth="([\d.]+)', open(svg_path).read(4000))
    w = float(m.group(1)) if m else target_w
    args = ["-w", str(target_w)] if (force or w < target_w) else ["-z", "1"]
    try:
        subprocess.run(["rsvg-convert", *args, "-o", png_path, svg_path], check=True)
    except Exception:
        import cairosvg
        cairosvg.svg2png(url=svg_path, write_to=png_path, output_width=target_w if (force or w < target_w) else None)
    return png_path


def stage_boards(stage):
    order = {s: i for i, s in enumerate(L.STAGES)}
    bs = set()
    for (ref, st, n1, n2) in L.P:
        if st == stage:
            bs.add(n1[0])
    for ref, d in L.MODULES.items():
        if d["stage"] == stage:
            bs.add(d["board"])
    for (st, n1, n2, col) in L.J:
        if st == stage:
            bs.add(n1[0]); bs.add(n2[0])
    for (st, ref, pin, node, col) in L.W:
        if st == stage:
            bs.add(node[0])
    return sorted(bs)


def node_text(node, row=None):
    if node[1].startswith("r"):
        return f"Board {node[0]} {'top' if node[1][1]=='t' else 'bottom'} {'red' if node[1].endswith('+') else 'blue'} rail ({L.RAIL_NETS[node]})"
    return f"Board {node[0]} col {node[2]}{row or ''} ({'top' if node[1]=='t' else 'bottom'} half)"


def stage_items(stage):
    """The placement items of one stage, in the order ASSEMBLY.md numbers them:
    modules, then two-lead parts, then jumpers, then panel wires (each in layout-file order).
    Items are ("M", ref) | ("P", idx) | ("J", idx) | ("W", idx)."""
    items = []
    for ref, d in L.MODULES.items():
        if d["stage"] == stage:
            items.append(("M", ref))
    for idx, (ref, st, n1, n2) in enumerate(L.P):
        if st == stage:
            items.append(("P", idx))
    for idx, (st, n1, n2, col) in enumerate(L.J):
        if st == stage:
            items.append(("J", idx))
    for idx, (st, ref, pin, node, col) in enumerate(L.W):
        if st == stage:
            items.append(("W", idx))
    return items


def wire_pin_name(ref, pin):
    """lug / pin name of a panel part as the step text calls it"""
    pname = {"T": "tip", "S": "sleeve", "R": "ring"}.get(pin, pin)
    if ref == "J6":
        pname = OLED_PIN_NAMES[pin]
    if ref.startswith("RV"):
        pname = f"lug {pin}"
    if ref in ("D6", "D7"):
        pname = {"1": "cathode (short leg)", "2": "anode (long leg)"}[pin]
    if ref == "J4":
        pname = {"1": "centre pin", "2": "sleeve"}[pin]
    if ref == "ENC1":
        pname = {"A": "A", "B": "B", "C": "C (common, middle of the 3)", "S1": "switch 1", "S2": "switch 2"}[pin]
    return pname


def item_line(item, pos):
    """One placement step as Markdown (the text ASSEMBLY.md prints)."""
    kind, key = item
    if kind == "M":
        ref, d = key, L.MODULES[key]
        n = max(len(d["top_pins"]), len(d["bot_pins"]))
        return f"**{ref} {C[ref]['value']}** — Board {d['board']}, columns {d['col0']}–{d['col0']+n-1}, pins in rows {d['rows'][0]}" + (f" and {d['rows'][1]}" if d['rows'][1] else "") + f". {d['label']}."
    if kind == "P":
        idx = key
        ref, st, n1, n2 = L.P[idx]
        r1, r2 = pos[("P", idx, 0)], pos[("P", idx, 1)]
        k = L.kind_of(ref)
        pol = ""
        if n1[1].startswith("r"):
            return f"**{ref}** {human_value(ref)} — Board {n1[0]}: across the top rails, + leg in the red (+9V) rail, − leg in the blue (GND) rail, near column 26. {C[ref]["desc"]}."
        if k == "CE":
            pol = f" — **+ leg (the longer one) in col {n1[2]}**, − leg (stripe side) in col {n2[2]}"
        if k in ("D35", "D41"):
            pol = f" — **band (cathode) toward col {n1[2]}**"
        return f"**{ref}** {human_value(ref)} — Board {n1[0]}: col {n1[2]}{r1} → col {n2[2]}{r2}{pol}. {C[ref]['desc']}."
    if kind == "J":
        idx = key
        st, n1, n2, col = L.J[idx]
        r1, r2 = pos[("J", idx, 0)], pos[("J", idx, 1)]
        a = node_text(n1, "" if n1[1].startswith("r") else r1)
        b = node_text(n2, "" if n2[1].startswith("r") else r2)
        return f"Jumper ({col}): {a} → {b}."
    idx = key
    st, ref, pin, node, col = L.W[idx]
    r = pos[("W", idx)]
    return f"Wire ({col}): {ref} {C[ref]['value']} **{wire_pin_name(ref, pin)}** → {node_text(node, '' if node[1].startswith('r') else r)}."


def steps_md(stage, pos):
    return [item_line(it, pos) for it in stage_items(stage)]


def stage_cols(stage, board):
    cols = []
    for (ref, st, n1, n2) in L.P:
        if st == stage and n1[0] == board:
            cols += [n[2] for n in (n1, n2) if len(n) == 3]
    for ref, d in L.MODULES.items():
        if d["stage"] == stage and d["board"] == board:
            cols += [d["col0"], d["col0"] + max(len(d["top_pins"]), len(d["bot_pins"])) - 1]
    for (st, n1, n2, col) in L.J:
        if st == stage:
            cols += [n[2] for n in (n1, n2) if n[0] == board and len(n) == 3]
    for (st, ref, pin, node, col) in L.W:
        if st == stage and node[0] == board and len(node) == 3:
            cols.append(node[2])
    if not cols:
        return (1, 63)
    return (min(cols) - 2, max(cols) + 3)


def main():
    if not L.validate(verbose=False):
        raise SystemExit("layout does not match the schematic")
    written = []
    for stage in L.STAGES:
        pos = assign_rows(stage)
        for board in stage_boards(stage):
            set_window(*stage_cols(stage, board))
            svg = svg_board(board, stage, pos, highlight_stage=stage, title=f"Stage {stage}: {L.STAGE_TITLES[stage]}")
            path = os.path.join(IMG, f"bb_stage{stage}_{board}.svg")
            open(path, "w").write(svg)
            written.append(png(path))
        with open(os.path.join(GEN, f"bb_stage_{stage}.md"), "w") as f:
            for i, line in enumerate(steps_md(stage, pos), 1):
                f.write(f"{i}. {line}\n")
    pos = assign_rows("H")
    for board in "BAC":
        set_window(1, 63)
        svg = svg_board(board, "H", pos, highlight_stage=None, title=f"Finished breadboard — {L.BOARDS[board]}")
        path = os.path.join(IMG, f"bb_final_{board}.svg")
        open(path, "w").write(svg)
        written.append(png(path))
    print("\n".join(written))


if __name__ == "__main__":
    main()
