#!/usr/bin/env python3
"""Probe-placement diagrams for every checkpoint row (checks_breadboard.CHECKS).

For each row with probe points: the board(s) involved, windowed to the probe columns ± 6, every
part placed up to that stage drawn faded, a RED and a BLACK probe marker on the points, and a badge
with the meter mode and the power state.  Written as
    hardware/assembly/img/probe_<stage>_<n>.svg / .png   (n = 1-based row number within the stage, PNG 600 px wide)
and reused by build_breadboard_steps.py (same geometry, markers as SVG fragments) for the viewer.

    python3 hardware/assembly/render_probes.py
"""
import os, sys, re, html
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import layout_breadboard as L
import render_breadboard as R
from checks_breadboard import CHECKS, MODE_BADGE
from btpedal_netlist import C

IMG = os.path.join(HERE, "img")
MARGIN = 6
FADE_PARTS = 0.5
order = {s: i for i, s in enumerate(L.STAGES)}
POS = R.assign_rows("H")

# ----------------------------------------------------------------------------- occupancy (to pick a free hole for a probe)
_occ = {}
for ref, d in L.MODULES.items():
    for i, p in enumerate(d["top_pins"]):
        _occ.setdefault((d["board"], "t", d["col0"] + i), set()).add(d["rows"][0])
    for i, p in enumerate(d["bot_pins"]):
        _occ.setdefault((d["board"], "b", d["col0"] + i), set()).add(d["rows"][1])
for idx, (ref, st, n1, n2) in enumerate(L.P):
    if len(n1) == 3:
        _occ.setdefault(n1, set()).add(POS[("P", idx, 0)]); _occ.setdefault(n2, set()).add(POS[("P", idx, 1)])
for idx, (st, n1, n2, col) in enumerate(L.J):
    for e, nd in enumerate((n1, n2)):
        if len(nd) == 3:
            _occ.setdefault(nd, set()).add(POS[("J", idx, e)])
for idx, (st, ref, pin, node, col) in enumerate(L.W):
    if len(node) == 3:
        _occ.setdefault(node, set()).add(POS[("W", idx)])


def free_row(node):
    seq = R.ROWS_T if node[1] == "t" else list(reversed(R.ROWS_B))
    for r in seq:
        if r not in _occ.get(node, set()):
            return r
    return seq[0]


def rail_col(cc):
    while (cc - 1) % 6 == 5:
        cc += 1
    return cc


def resolve(pt):
    """point spec -> dict(board, col, x, y, text) in full-board coordinates (window 1..63)"""
    R.set_window(1, 63)
    kind = pt[0]
    if kind == "col":
        _, board, half, col = pt
        r = free_row((board, half, col))
        return dict(board=board, col=col, x=R.hx(col), y=R.hy(r), text=f"col {col} row {r}")
    if kind == "rail":
        _, board, rail, near = pt
        cc = rail_col(near)
        return dict(board=board, col=cc, x=R.hx(cc), y=R.hy(rail), text=f"{'top' if rail[1]=='t' else 'bottom'} {'red' if rail.endswith('+') else 'blue'} rail near col {cc}")
    if kind == "lug":
        _, ref, pin = pt
        for idx, (st, wref, wpin, node, col) in enumerate(L.W):
            if wref == ref and wpin == pin:
                break
        else:
            raise KeyError(pt)
        r = POS[("W", idx)]
        if node[1].startswith("r"):
            x = R.hx(1 + (idx % 10) * 2)
            while (x - R.X0) // R.PITCH % 6 == 5:
                x += R.PITCH
            y = R.hy(node[1])
            cc = int((x - R.X0) // R.PITCH) + 1
        else:
            x, y, cc = R.hx(node[2]), R.hy(r), node[2]
        up = y < R.hy("e") + 10
        yy = y - 46 if up else y + 46
        return dict(board=node[0], col=cc, x=x, y=yy, text=f"the {ref} {R.wire_pin_name(ref, pin)} wire end")
    if kind == "part":
        _, ref = pt
        d = L.MODULES[ref]
        n = max(len(d["top_pins"]), len(d["bot_pins"]))
        cc = d["col0"] + n // 2
        return dict(board=d["board"], col=cc, x=R.hx(cc), y=R.hy(d["rows"][0]) - R.PITCH, text=f"{ref} body")
    raise KeyError(pt)


def default_black(red_pt, red_res):
    """nearest GND rail of the red point's board and half"""
    board = red_res["board"]
    if red_pt[0] == "col":
        rail = "rt-" if red_pt[2] == "t" else "rb-"
    elif red_pt[0] == "rail":
        rail = "rt-" if red_pt[2][1] == "t" else "rb-"
    else:
        rail = "rt-" if red_res["y"] < R.hy("e") + 10 else "rb-"
    return ("rail", board, rail, red_res["col"])


def row_geometry(stage, i):
    """-> None for non-locational rows, else dict(boards, win{b:[c1,c2]}, marks{b:[(colour,x,y,label)]}, badge, power)"""
    r = CHECKS[stage][i]
    if not r["probes"]:
        return None
    marks, cols = {}, {}
    for pair in r["probes"]:
        red = resolve(pair["red"])
        blk_pt = pair["black"] or default_black(pair["red"], red)
        blk = resolve(blk_pt)
        # handles point away from each other when the two probes are close on the same board
        rdir, bdir = 1, -1
        if red["board"] == blk["board"] and abs(red["x"] - blk["x"]) < 4 * R.PITCH:
            rdir = -1 if red["x"] <= blk["x"] else 1
            bdir = -rdir
        for colour, res, dr in (("red", red, rdir), ("black", blk, bdir)):
            marks.setdefault(res["board"], []).append((colour, res["x"], res["y"], res["text"], dr))
            cols.setdefault(res["board"], []).append(res["col"])
    boards = [b for b in "BAC" if b in marks]
    win = {b: [max(1, min(cols[b]) - MARGIN), min(63, max(cols[b]) + MARGIN)] for b in boards}
    power = {"on": "9 V ON", "off": "power OFF", "usb": "USB power only"}[r["power"]]
    return dict(boards=boards, win=win, marks=marks, badge=MODE_BADGE[r["mode"]], power=power, mode=r["mode"])


def probe_glyph(colour, x, y, dx=1):
    """a probe tip at (x, y) with the handle going up and to the side dx (+1 right, -1 left)"""
    c = "#d62728" if colour == "red" else "#111111"
    hx_, hy_ = x + dx * 30, y - 40
    lab = "RED" if colour == "red" else "BLACK"
    o = [f'<g class="probe">',
         f'<line x1="{x}" y1="{y}" x2="{hx_}" y2="{hy_}" stroke="#ffffff" stroke-width="9" stroke-linecap="round"/>',
         f'<line x1="{x}" y1="{y}" x2="{hx_}" y2="{hy_}" stroke="{c}" stroke-width="5" stroke-linecap="round"/>',
         f'<circle cx="{x}" cy="{y}" r="7" fill="none" stroke="#ffffff" stroke-width="5"/>',
         f'<circle cx="{x}" cy="{y}" r="7" fill="none" stroke="{c}" stroke-width="2.5"/>',
         f'<rect x="{hx_ + (4 if dx > 0 else -4 - 44)}" y="{hy_ - 11}" width="44" height="18" rx="4" fill="{c}"/>',
         f'<text x="{hx_ + (26 if dx > 0 else -26)}" y="{hy_ + 2}" font-size="11" font-weight="bold" fill="#fff" text-anchor="middle">{lab}</text>',
         '</g>']
    return "\n".join(o)


def marks_svg(geom, board, x_off=0, y_off=0, scale=1.0):
    """markers (+ badge) for one board, in that board's full-board coordinates"""
    o = [f'<g class="probes" transform="translate({x_off} {y_off}) scale({scale})">']
    for (colour, x, y, label, dr) in geom["marks"][board]:
        o.append(probe_glyph(colour, x, y, dr))
    o.append('</g>')
    return "\n".join(o)


def badge_svg(geom, x, y):
    txt = f"{geom['badge']}  ·  {geom['power']}"
    w = 9 * len(txt) + 20
    return (f'<g class="badge"><rect x="{x}" y="{y}" width="{w}" height="26" rx="6" fill="#111" fill-opacity="0.85"/>'
            f'<text x="{x + 10}" y="{y + 18}" font-size="14" font-weight="bold" fill="#ffd166" font-family="Helvetica, Arial, sans-serif">{html.escape(txt)}</text></g>')


def board_svg(stage, board, win, geom):
    """one windowed board with the faded parts up to `stage` and the markers; returns (svg, w, h)"""
    R.set_window(*win)
    svg = R.svg_board(board, stage, POS, highlight_stage=None, title="",
                      vis=lambda k, key, st: (None if order[st] > order[stage] else FADE_PARTS), chrome=False, clip=True)
    m = re.match(r'<svg[^>]*width="(\d+)" height="(\d+)"', svg)
    w, h = int(m.group(1)), int(m.group(2))
    # markers were computed in full-board coordinates (window 1..63, PITCH 24): map into this window's coordinates
    R.set_window(1, 63)
    p_full, x0_full = R.PITCH, R.X0
    R.set_window(*win)
    p_win, c1 = R.PITCH, R.WIN[0]
    def mapx(x):
        col_f = (x - x0_full) / p_full + 1          # fractional column
        return R.X0 + (col_f - c1) * p_win
    def mapy(y):
        return R.Y0 + (y - R.Y0) / p_full * p_win
    local = dict(geom); local["marks"] = {board: [(c, mapx(x), mapy(y), t, dr) for (c, x, y, t, dr) in geom["marks"][board]]}
    body = marks_svg(local, board) + badge_svg(geom, R.X0 - 30, 8)
    body += f'<text x="{w - 12}" y="26" font-size="16" font-weight="bold" fill="#333" text-anchor="end" font-family="Helvetica, Arial, sans-serif">Board {board}</text>'
    svg = svg.replace("</svg>", body + "\n</svg>")
    svg = re.sub(r'^(<svg[^>]*>)', r'\1<rect width="100%" height="100%" fill="#ffffff"/>', svg, count=1)
    return svg, w, h


def render_row(stage, i):
    geom = row_geometry(stage, i)
    if geom is None:
        return None
    parts = [board_svg(stage, b, geom["win"][b], geom) for b in geom["boards"]]
    if len(parts) == 1:
        svg = parts[0][0]
    else:                                   # vertical strip, one board under the other
        W = max(p[1] for p in parts); H = sum(p[2] for p in parts)
        o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}"><rect width="100%" height="100%" fill="#ffffff"/>']
        y = 0
        for (s, w, h), b in zip(parts, geom["boards"]):
            inner = re.sub(r'^<svg[^>]*>', f'<svg x="0" y="{y}" width="{w}" height="{h}" viewBox="0 0 {w} {h}" font-family="Helvetica, Arial, sans-serif">', s, count=1)
            o.append(inner)
            y += h
        o.append('</svg>')
        svg = "\n".join(o)
    path = os.path.join(IMG, f"probe_{stage}_{i + 1}.svg")
    open(path, "w").write(svg)
    return R.png(path, target_w=600, force=True)


def main():
    os.makedirs(IMG, exist_ok=True)
    done, skipped = [], []
    for stage in L.STAGES:
        for i, r in enumerate(CHECKS[stage]):
            out = render_row(stage, i)
            (done if out else skipped).append(f"{stage}{i + 1}")
    print(f"{len(done)} probe diagrams written to {IMG}/probe_<stage>_<n>.png; {len(skipped)} rows without a location: {', '.join(skipped)}")


if __name__ == "__main__":
    main()
