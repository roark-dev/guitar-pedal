#!/usr/bin/env python3
"""Build hardware/assembly/breadboard-steps.html — a one-placement-per-screen viewer of the
breadboard build, generated from layout_breadboard.py through render_breadboard.py so it can
never drift from the stage pictures or from ASSEMBLY.md Part 1.

    python3 hardware/assembly/build_breadboard_steps.py

What it checks before writing:
  * every placement step's text, numbered exactly as ASSEMBLY.md numbers it, is present in
    ASSEMBLY.md (so "Step 41" means the same thing in both);
  * replaying the steps one by one, in viewer order, reproduces the schematic netlist exactly
    (same union-find proof as layout_breadboard.validate, but driven by the step sequence);
  * every module, part, jumper and panel wire of the layout appears in exactly one step.
Output is a single self-contained HTML file (inline CSS/JS/JSON/SVG, no network).
"""
import os, sys, re, json, html
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import layout_breadboard as L
import render_breadboard as R
from bb_stage_text import BB_STAGE, PART0, PLAY_TEST_INTRO, PLAY_TEST_ROWS
from checks_breadboard import CHECKS, MODE_BADGE, expect_md
import render_probes as PR
import render_parts as PARTS
from btpedal_netlist import C, nets, ESP_PIN_NAMES, OLED_PIN_NAMES

OUT = os.path.join(HERE, "breadboard-steps.html")
ASSEMBLY = os.path.join(HERE, "..", "ASSEMBLY.md")
MARGIN_COLS = 6          # auto-window margin either side of the touched columns

# ----------------------------------------------------------------------------- helpers
NET_HUMAN = {
    "+9V": "the 9 V rail (after D1)", "+9V_RAW": "9 V straight from the DC jack", "+5V": "7805 output, 5 V",
    "5V_FB": "5 V after the ferrite, before D3", "ESP_5V": "ESP32 5 V pin (≈ 4.7 V)", "SEED_VIN": "Seed3 VIN (≈ 8.5 V)",
    "+3V3A": "Seed3 3.3 V analog (pots, bias)", "+3V3D": "Seed3 3.3 V digital (OLED)", "GND": "ground",
    "VDIV_IN": "5.15 V divider node", "VBIAS_IN": "5.15 V buffered input bias", "VBIAS_OUT": "4.3 V output bias",
    "VMID": "1.65 V codec-side bias", "R1MID": "divider mid node (R1/R26)", "IN_TIP": "guitar jack tip (held at 0 V by R31)",
    "IN1": "guitar signal after C20 (bias side)", "INP": "U1A + input", "FB": "U1A feedback node", "OUTA": "U1A output",
    "CIN": "after C22 (AC-coupled)", "SEED_IN_L": "codec input L (Seed3 pin 16)", "SEED_IN_R": "codec input R (muted)",
    "SEED_OUT_L": "codec output L (Seed3 pin 18)", "SEED_OUT_R": "codec output R (Seed3 pin 19)",
    "OIN": "U2A input side of C23", "INN": "U2A − input", "OUTB": "U2A output", "OC": "after R11", "OUT_TIP_L": "output jack L tip",
    "OIN_R": "U2B input side of C32", "INN_R": "U2B − input", "OUTB_R": "U2B output", "OC_R": "after R29", "OUT_TIP_R": "output jack R tip",
    "KNOB1": "knob 1 wiper → Seed3 A0", "KNOB2": "knob 2 wiper → A1", "KNOB3": "knob 3 wiper → A2", "KNOB4": "knob 4 wiper → A3",
    "FSW1": "footswitch 1 → D0", "FSW2": "footswitch 2 → D1", "ENC_A": "encoder A → D4", "ENC_B": "encoder B → D5", "ENC_SW": "encoder push → D6",
    "LED1": "red LED drive from D2", "LED1_A": "red LED anode", "LED2": "blue LED drive from D3", "LED2_A": "blue LED anode",
    "EXP_T": "expression tip at the jack", "EXP_TIP": "expression tip sense → A4", "EXP_R": "expression ring at the jack", "EXP_RING": "ring sense → A5",
    "OLED_CS": "OLED CS ← D7", "OLED_SCK": "OLED clock ← D8", "OLED_DC": "OLED D/C ← D9", "OLED_MOSI": "OLED data ← D10", "OLED_RES": "OLED reset ← D11",
    "UART_TX": "Seed3 TX (D13) → ESP32", "UART_RX": "Seed3 RX (D14) ← ESP32", "ESP_RX": "ESP32 GPIO4 (RX)", "ESP_TX": "ESP32 GPIO5 (TX)",
}
TL072_PIN = {"1": "OUT A", "2": "−IN A", "3": "+IN A", "4": "V−", "5": "+IN B", "6": "−IN B", "7": "OUT B", "8": "V+"}   # TLC2272 identical
MODULE_WHY = {
    "U1": "TLC2272 (CMOS op-amp, inputs work down to 0 V — the TL072 fallback is fine until it arrives): U1A is the guitar input buffer, U1B buffers the 5.15 V input bias.",
    "U2": "TL072 #2: U2A/U2B are the inverting output buffers that drive the amp.",
    "A1": "Daisy Seed3: the audio codec and the processor — all the DSP, the knobs, switches and OLED hang off it.",
    "A2": "ESP32-C3 Super Mini: the Bluetooth bridge; talks to the Seed3 over two UART wires.",
    "U4": "7805: makes the 5 V that feeds the ESP32 branch (the Seed3 takes 9 V directly).",
}
KIND_NAME = {"R": "resistor", "CE": "electrolytic capacitor", "CF": "film capacitor", "CC": "ceramic capacitor",
             "D35": "signal diode (1N4148)", "D41": "Schottky diode (1N5817)", "FB": "ferrite bead"}
ROW_T, ROW_B = R.ROWS_T, R.ROWS_B

order = {s: i for i, s in enumerate(L.STAGES)}
pos = R.assign_rows("H")          # one global, non-colliding row assignment (see report: 3 jumpers differ from the stage pictures)
R.set_window(1, 63)
PITCH, X0, Y0 = R.PITCH, R.X0, R.Y0


def md_inline(s):
    """tiny Markdown → HTML: **bold**, *em*, `code`; escapes the rest"""
    s = html.escape(s, quote=False)
    s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"(?<![\w*])\*([^*\n]+?)\*(?![\w*])", r"<i>\1</i>", s)
    return s


def rail_name(rail):
    return ("top" if rail[1] == "t" else "bottom") + " " + ("red" if rail.endswith("+") else "blue") + " rail"


def node_label(node, row=None):
    if node[1].startswith("r"):
        return f"Board {node[0]}: {rail_name(node[1])} ({L.RAIL_NETS[node]})"
    return f"Board {node[0]}: col {node[2]} row {row}" if row else f"Board {node[0]}: col {node[2]} ({'top' if node[1]=='t' else 'bottom'} half)"


def rail_col_for(rail_node, other_node, board):
    """column at which svg_board draws a rail endpoint (mirrors the renderer's rule)"""
    near = other_node[2] if (other_node[0] == board and len(other_node) == 3) else 20
    cc = near
    while (cc - 1) % 6 == 5:
        cc += 1
    return cc


def hx(col):
    return X0 + (col - 1) * PITCH


def hy(row):
    return Y0 + R.ROW_Y[row] * PITCH


# ----------------------------------------------------------------------------- connectivity, net names, occupants
uf_all, pin_node_all = L.connectivity("H")
root_net = {}
for name, pins in nets().items():
    for pn in pins:
        if pn in pin_node_all:
            root_net.setdefault(uf_all.f(pin_node_all[pn]), name)


def net_of(node):
    try:
        return root_net.get(uf_all.f(node))
    except Exception:
        return None


def net_text(n):
    if not n:
        return "no net"
    return f"{n} ({NET_HUMAN[n]})" if n in NET_HUMAN else n


def pin_desc(ref, pin):
    if ref in ("U1", "U2"):
        return f"{ref} pin {pin} ({TL072_PIN[pin]})"
    if ref == "A1":
        n = C[ref]["pins"].get(pin, "")
        return f"Seed3 pin {pin}" + (f" ({n})" if n and n != "NC" else "")
    if ref == "A2":
        return f"ESP32 {ESP_PIN_NAMES.get(pin, pin)}"
    if ref == "U4":
        return f"7805 {['IN', 'GND', 'OUT'][int(pin) - 1]} leg"
    if ref in L.MODULES:
        return f"{ref} pin {pin}"
    return f"{ref} pin {pin}"


# ----------------------------------------------------------------------------- part pictures (deduplicated)
PICS = {}                      # pic id -> dict(svg, cap, rec)


def pic(kind, **kw):
    key = kind + ":" + ",".join(f"{k}={v}" for k, v in sorted(kw.items()))
    if key not in PICS:
        svg, cap, rec = PARTS.picture(kind, **kw)
        PICS[key] = dict(svg=svg, cap=cap, rec=rec)
    return key


PANEL_PIC = {"J4": "DC", "J1": "TS", "J2": "TS", "J3": "TS", "J5": "TRS", "J6": "J6", "SW1": "SW", "SW2": "SW", "ENC1": "ENC1"}


def pic_for_wire(ref, pin):
    if ref.startswith("RV"):
        return pic("RV", highlight=pin)
    if ref in ("D6", "D7"):
        return pic("LED", colour=("red" if ref == "D6" else "blue"), highlight=pin)
    if ref == "J6":
        return pic("J6", highlight=OLED_PIN_NAMES[pin])
    return pic(PANEL_PIC[ref], highlight=pin)


# ----------------------------------------------------------------------------- the step list
steps = []                     # dicts in screen order
item_step = {}                 # "P12" -> step number
n = len(PART0)                 # ASSEMBLY.md Part 0 uses steps 1..6
first_step_of_stage = {}
occupants = {}                 # node -> [(step, text)] as the build progresses

def add_occ(node, text, stepno):
    occupants.setdefault(node, []).append((stepno, text))


def occ_text(node, upto):
    """what already sits in that column-half / rail when this step is done"""
    items = [t for (s, t) in occupants.get(node, []) if s < upto]
    if not items:
        later = [s for (s, t) in occupants.get(node, []) if s > upto]
        return "is the first thing in its column" + (f" (step {min(later)} joins it)" if later else "")
    return "meets " + ", ".join(items)


for stage in L.STAGES:
    first_step_of_stage[stage] = n + 1
    for item in R.stage_items(stage):
        n += 1
        kind, key = item
        sid = f"{kind}{key}"
        item_step[sid] = n
        d = dict(n=n, type="place", stage=stage, id=sid, kind=kind, md=R.item_line(item, pos))
        if kind == "M":
            ref, m = key, L.MODULES[key]
            cols = list(range(m["col0"], m["col0"] + max(len(m["top_pins"]), len(m["bot_pins"]))))
            d.update(ref=ref, title=f"{ref} — {C[ref]['value']}", value=C[ref]["value"], board=m["board"],
                     where=f"Board {m['board']}: columns {cols[0]}–{cols[-1]}, pins in row {m['rows'][0]}" + (f" (top) and row {m['rows'][1]} (bottom)" if m['rows'][1] else " (top half)"),
                     why=MODULE_WHY[ref], colour=None)
            if ref in ("U1", "U2"):
                d["orient"] = f"Notch / dot to the LEFT (toward column 1). Then row {m['rows'][1]} holds pins 1-2-3-4 left→right (cols {cols[0]}–{cols[-1]}) and row {m['rows'][0]} holds pins 8-7-6-5. Look from the side: every pin in a hole, none folded under. Power off."
                d["connects"] = "; ".join(f"pin {p} {TL072_PIN[p]} → {C[ref]['pins'][p]}" for p in "12345678")
            elif ref == "A1":
                d["orient"] = f"USB-C pointing LEFT. Pin 1 (the corner pin nearest the USB-C) goes to column {cols[0]} row {m['rows'][1]}; pins 1–20 run along row {m['rows'][1]} to column {cols[-1]}; pins 40–21 run along row {m['rows'][0]} from column {cols[0]} to {cols[-1]}. Press in evenly, adapter unplugged. Flash it over USB per firmware/HARDWARE-BRINGUP.md step 0 before the 9 V goes on."
                used = [(p, C[ref]["pins"][p]) for p in C[ref]["pins"] if C[ref]["pins"][p] != "NC"]
                d["connects"] = f"{len(used)} pins used; the jumpers and wires of stages D–H pick them up one by one (names on the drawing)."
            elif ref == "A2":
                d["orient"] = f"USB-C pointing LEFT, overhanging the board edge (fine). Bottom row {m['rows'][1]} cols {cols[0]}–{cols[-1]} = 5V · GND · 3V3 · GPIO4 · GPIO3 · GPIO2 · GPIO1 · GPIO0; top row {m['rows'][0]} = GPIO5 · 6 · 7 · 8 · 9 · 10 · 20 · 21. Check the silkscreen on YOUR module first — pin order varies between Super Mini clones."
                d["connects"] = "5V ← ESP_5V, GND, GPIO4 ← Seed3 TX via R20, GPIO5 → Seed3 RX via R21; the rest unused."
            else:  # U4
                d["orient"] = f"Standing upright, printed face toward you (toward the bottom rails), metal tab and clip-on heatsink toward the top rails. Legs left→right IN · GND · OUT into columns {cols[0]} · {cols[1]} · {cols[2]}, row {m['rows'][0]}."
                d["connects"] = "IN ← +9V (col 9, via the jumper from the red rail), GND (col 10), OUT → +5V (col 11)."
            d["win"] = {m["board"]: [cols[0], cols[-1]]}
            d["pic"] = pic({"U1": C["U1"]["value"], "U2": C["U2"]["value"], "A1": "A1", "A2": "A2", "U4": "U4"}[ref])
            holes = []
            for i, p in enumerate(m["top_pins"]):
                holes.append([hx(m["col0"] + i), hy(m["rows"][0])])
                add_occ((m["board"], "t", m["col0"] + i), pin_desc(ref, p), n)
            for i, p in enumerate(m["bot_pins"]):
                holes.append([hx(m["col0"] + i), hy(m["rows"][1])])
                add_occ((m["board"], "b", m["col0"] + i), pin_desc(ref, p), n)
            d["holes"] = {m["board"]: holes}
            d["boards"] = [m["board"]]
        elif kind == "P":
            idx = key
            ref, st, n1, n2 = L.P[idx]
            k = L.kind_of(ref)
            r1, r2 = pos[("P", idx, 0)], pos[("P", idx, 1)]
            board = n1[0]
            d.update(ref=ref, title=f"{ref} — {R.human_value(ref)}", value=R.human_value(ref), kindname=KIND_NAME[k], board=board, why=C[ref]["desc"], colour=None,
                     pic=pic(k, value=C[ref]["value"]) if k in ("R", "CC", "CF", "CE") else pic(k))
            if n1[1].startswith("r"):
                d["where"] = f"Board {board}: across the two top rails, near column 26 — + leg in the red (+9V) rail, − leg in the blue (GND) rail"
                d["orient"] = "Electrolytic: the LONG leg is +, the stripe marks −. + into the red rail, stripe into the blue rail."
                x = hx(26)
                holes = [[x, hy(n1[1])], [x, hy(n2[1])]]
                d["win"] = {board: [20, 32]}
            else:
                d["where"] = f"Board {board}: col {n1[2]} row {r1} → col {n2[2]} row {r2} ({'top' if n1[1]=='t' else 'bottom'} half)"
                if k == "CE":
                    d["orient"] = f"Electrolytic: + leg (the LONGER one) in col {n1[2]}, − leg (stripe side) in col {n2[2]}."
                elif k in ("D35", "D41"):
                    d["orient"] = f"Diode: the BAND (cathode) end toward col {n1[2]}; the plain end in col {n2[2]}. Wrong way round = the circuit does something else, not smoke."
                elif k == "R":
                    d["orient"] = "Resistor: no polarity. Measure it with the meter before inserting (faster than reading bands)."
                else:
                    d["orient"] = f"{KIND_NAME[k].capitalize()}: no polarity."
                holes = [[hx(n1[2]), hy(r1)], [hx(n2[2]), hy(r2)]]
                lo, hi = sorted([n1[2], n2[2]])
                d["win"] = {board: [lo, hi]}
            net1, net2 = C[ref]["pins"]["1"], C[ref]["pins"]["2"]
            pinword = {"CE": ("+ leg", "− leg"), "D35": ("band end", "plain end"), "D41": ("band end", "plain end")}.get(k, ("one end", "other end"))
            d["connects"] = (f"{pinword[0]} (col {n1[2] if len(n1)==3 else 'rail'}) → {net_text(net1)} — {occ_text(n1, n)}. "
                             f"{pinword[1]} (col {n2[2] if len(n2)==3 else 'rail'}) → {net_text(net2)} — {occ_text(n2, n)}.")
            add_occ(n1, f"{ref} {pinword[0]}", n); add_occ(n2, f"{ref} {pinword[1]}", n)
            d["holes"] = {board: holes}
            d["boards"] = [board]
        elif kind == "J":
            idx = key
            st, n1, n2, col = L.J[idx]
            r1, r2 = pos[("J", idx, 0)], pos[("J", idx, 1)]
            a = node_label(n1, None if n1[1].startswith("r") else r1)
            b = node_label(n2, None if n2[1].startswith("r") else r2)
            cross = n1[0] != n2[0]
            d.update(ref=None, title=f"Jumper — {col}", value=f"{col} jumper wire", board=n1[0], colour=col, pic=pic("jumper", colour=col),
                     where=f"{a}  →  {b}", why=L.JN[idx] or "",
                     orient=("Any length; lay it flat. " + ("It runs from one board to the next — leave slack. " if cross else "") +
                             {"red": "Red = +9 V / +5 V.", "black": "Black = ground.", "orange": "Orange = 3.3 V."}.get(col, "Signal colour — just keep the same colour for the same net if you can.")))
            netn = net_of(n1)
            d["connects"] = f"carries {net_text(netn)}: one end {occ_text(n1, n)}, the other end {occ_text(n2, n)}."
            add_occ(n1, f"{col} jumper", n); add_occ(n2, f"{col} jumper", n)
            holes, win, boards = {}, {}, []
            for board in dict.fromkeys([n1[0], n2[0]]):
                boards.append(board)
                pts, cols = [], []
                for e, nd, rr in ((0, n1, r1), (1, n2, r2)):
                    if nd[0] != board:
                        continue
                    other = n2 if e == 0 else n1
                    if nd[1].startswith("r"):
                        cc = rail_col_for(nd, other, board)
                        pts.append([hx(cc), hy(nd[1])]); cols.append(cc)
                    else:
                        pts.append([hx(nd[2]), hy(rr)]); cols.append(nd[2])
                holes[board] = pts
                win[board] = [min(cols), max(cols)]
            d["holes"], d["win"], d["boards"] = holes, win, boards
            if cross:
                other = n2 if n2[0] != n1[0] else n1
                d["other"] = f"also on Board {other[0]}: " + (rail_name(other[1]) + f" ({L.RAIL_NETS[other]})" if other[1].startswith("r") else f"col {other[2]} row {r2 if other is n2 else r1}")
        else:  # W
            idx = key
            st, ref, pin, node, col = L.W[idx]
            r = pos[("W", idx)]
            board = node[0]
            pname = R.wire_pin_name(ref, pin)
            d.update(ref=ref, title=f"Wire — {ref} {pname} ({col})", value=f"{col} flying lead to {ref} {C[ref]['value']}", board=board, colour=col,
                     pic=pic_for_wire(ref, pin), pic2=pic("wire", colour=col),
                     where=node_label(node, None if node[1].startswith("r") else r), why=L.WN[idx] or "",
                     orient=(f"Solder or clip the other end to the {ref} {pname.upper()} lug. Flying lead, any length" +
                             (" (keep audio jack leads ≤ 15 cm)" if ref in ("J1", "J2", "J3") else "") + "; the drawing shows it as a dashed stub."))
            netn = net_of(node)
            d["connects"] = f"{ref} {pname} → {net_text(netn)} — {occ_text(node, n)}."
            add_occ(node, f"{ref} {pname} wire", n)
            if node[1].startswith("r"):
                x = hx(1 + (idx % 10) * 2)
                while (x - X0) // PITCH % 6 == 5:
                    x += PITCH
                cc = int((x - X0) // PITCH) + 1
                holes = [[x, hy(node[1])]]
                win = [cc, cc]
            else:
                holes = [[hx(node[2]), hy(r)]]
                win = [node[2], node[2]]
            d["holes"], d["win"], d["boards"] = {board: holes}, {board: win}, [board]
        # widen windows by the margin
        for bname, (c1, c2) in d["win"].items():
            d["win"][bname] = [max(1, c1 - MARGIN_COLS), min(63, c2 + MARGIN_COLS)]
        steps.append(d)
    # checkpoint screen
    n += 1
    title, imgs, intro, checks = BB_STAGE[stage]
    rows = []
    for i, r in enumerate(CHECKS[stage]):
        g = PR.row_geometry(stage, i)
        probe = None
        if g:
            probe = dict(boards=g["boards"], win=g["win"], badge=g["badge"], power=g["power"],
                         marks={b: PR.marks_svg(g, b) for b in g["boards"]})
        rows.append(dict(where=md_inline(r["where"]), expect=md_inline(expect_md(r)), ifnot=md_inline(r["if_not"]),
                         mode=MODE_BADGE[r["mode"]], power=r["power"], probe=probe))
    steps.append(dict(n=n, type="check", stage=stage, title=f"Checkpoint {stage}", rows=rows,
                      intro=md_inline(f"Measure before continuing (black probe on a GND rail unless stated). Full tables and the reasoning behind the numbers: BREADBOARD.md stage {stage}."),
                      bench=(stage == "A")))

TOTAL_PLACE = sum(1 for s in steps if s["type"] == "place")

# ----------------------------------------------------------------------------- check 1: numbering and text == ASSEMBLY.md
asm = open(ASSEMBLY, encoding="utf-8").read()
stage_pos = {st: R.assign_rows(st) for st in L.STAGES}
mismatch, rowdiff = [], []
for s in steps:
    if s["type"] != "place":
        if not re.search(rf"^\*\*Step {s['n']}\.\*\* \*\*Checkpoint {s['stage']}\.\*\*", asm, flags=re.M):
            mismatch.append((s["n"], "checkpoint"))
        continue
    kind, key = s["kind"], (s["id"][1:] if s["kind"] == "M" else int(s["id"][1:]))
    line_stage = R.item_line((kind, key), stage_pos[s["stage"]])      # exactly what ASSEMBLY.md printed
    if f"**Step {s['n']}.** {line_stage}" not in asm:
        mismatch.append((s["n"], line_stage))
    if line_stage != s["md"]:
        rowdiff.append((s["n"], line_stage, s["md"]))
if mismatch:
    for m in mismatch[:10]:
        print("STEP TEXT NOT IN ASSEMBLY.md:", m)
    raise SystemExit("viewer numbering/text does not match ASSEMBLY.md — rebuild ASSEMBLY.md first")
print(f"{TOTAL_PLACE} placement steps + {len(L.STAGES)} checkpoints match ASSEMBLY.md numbering (steps {len(PART0)+1}–{n}).")
for (sn, a, b) in rowdiff:
    print(f"  note: step {sn} row letter differs from the stage picture (same column, same net):\n        ASSEMBLY: {a}\n        viewer:   {b}")

# ----------------------------------------------------------------------------- check 2: the step sequence builds the netlist
uf = L.UF()
pin_node = {}
seen = set()
for s in steps:
    if s["type"] != "place":
        continue
    kind = s["kind"]
    assert s["id"] not in seen, s["id"]
    seen.add(s["id"])
    if kind == "M":
        m = L.MODULES[s["ref"]]
        for i, p in enumerate(m["top_pins"]):
            pin_node[(s["ref"], p)] = (m["board"], "t", m["col0"] + i); uf.f(pin_node[(s["ref"], p)])
        for i, p in enumerate(m["bot_pins"]):
            pin_node[(s["ref"], p)] = (m["board"], "b", m["col0"] + i); uf.f(pin_node[(s["ref"], p)])
    elif kind == "P":
        ref, st, n1, n2 = L.P[int(s["id"][1:])]
        pin_node[(ref, "1")] = n1; pin_node[(ref, "2")] = n2; uf.f(n1); uf.f(n2)
    elif kind == "J":
        st, n1, n2, col = L.J[int(s["id"][1:])]
        uf.u(n1, n2)
    else:
        st, ref, pin, node, col = L.W[int(s["id"][1:])]
        pin_node[(ref, pin)] = node; uf.f(node)
expected_ids = {f"M{r}" for r in L.MODULES} | {f"P{i}" for i in range(len(L.P))} | {f"J{i}" for i in range(len(L.J))} | {f"W{i}" for i in range(len(L.W))}
assert seen == expected_ids, ("missing", expected_ids - seen, "extra", seen - expected_ids)
groups = {}
for k, nd in pin_node.items():
    if C[k[0]]["pins"].get(k[1], "NC") == "NC":
        continue
    groups.setdefault(uf.f(nd), set()).add(k)
built = {frozenset(v) for v in groups.values()}
want = {frozenset(v): name for name, v in nets().items()}
missing = [name for s_, name in want.items() if s_ not in built]
extra = [sorted(g)[:4] for g in built if g not in want]
if missing or extra:
    print("NET MISMATCH", missing, extra)
    raise SystemExit("the step sequence does not build the schematic netlist")
print(f"step sequence builds all {len(want)} schematic nets exactly (no missing, no extra); every layout item appears once.")

# ----------------------------------------------------------------------------- boards as tagged SVG
boards_svg = {}
for board in "BAC":
    R.set_window(1, 63)
    svg = R.svg_board(board, "H", pos, highlight_stage=None, title="", vis=lambda k, key, st: 1.0, tag=True, chrome=False)
    svg = re.sub(r'id="([MPJW][^"]*)"', lambda m: f'id="{board}-{m.group(1)}"', svg)
    m = re.match(r'<svg[^>]*width="(\d+)" height="(\d+)"', svg)
    full_w, full_h = int(m.group(1)), int(m.group(2))
    svg = re.sub(r'^<svg[^>]*>', f'<svg xmlns="http://www.w3.org/2000/svg" id="svg{board}" class="board" data-w="{full_w}" data-h="{full_h}" viewBox="0 0 {full_w} {full_h}" font-family="Helvetica, Arial, sans-serif">', svg, count=1)
    boards_svg[board] = svg
    print(f"board {board}: {len(svg)//1024} KB svg, {svg.count('class=\"it\"')} items")

# ----------------------------------------------------------------------------- per-stage parts drawer
drawer = {}
for stage in L.STAGES:
    parts, jumpers, wires, mods = {}, {}, {}, []
    for (kind, key) in R.stage_items(stage):
        if kind == "M":
            mods.append(f"{key} {C[key]['value']}")
        elif kind == "P":
            ref = L.P[key][0]
            k = L.kind_of(ref)
            label = f"{R.human_value(ref)} {KIND_NAME[k]}"
            parts.setdefault(label, []).append(ref)
        elif kind == "J":
            jumpers[L.J[key][3]] = jumpers.get(L.J[key][3], 0) + 1
        else:
            ref = L.W[key][1]
            wires.setdefault(f"{ref} {C[ref]['value']}", 0)
            wires[f"{ref} {C[ref]['value']}"] += 1
    drawer[stage] = dict(mods=mods, parts=[(lab, refs) for lab, refs in parts.items()], jumpers=jumpers, wires=wires)

# ----------------------------------------------------------------------------- data for the page
stage_meta = {st: dict(title=BB_STAGE[st][0], first=first_step_of_stage[st], intro=md_inline(BB_STAGE[st][2])) for st in L.STAGES}
rail_labels = {b: {r: L.RAIL_NETS[(b, r)] for r in ("rt+", "rt-", "rb+", "rb-")} for b in "ABC"}
data = dict(
    steps=steps, totalPlace=TOTAL_PLACE, firstStep=len(PART0) + 1, lastStep=n,
    stages=L.STAGES, stageMeta=stage_meta, drawer=drawer, boards=L.BOARDS, railLabels=rail_labels,
    geom=dict(pitch=PITCH, x0=X0, y0=Y0, rowY=R.ROW_Y, rows=ROW_T + ROW_B),
    part0=[md_inline(t) for t in PART0],
    pics=PICS,
    play=dict(intro=md_inline(PLAY_TEST_INTRO), rows=[[md_inline(a), md_inline(b), md_inline(c)] for a, b, c in PLAY_TEST_ROWS]),
    bench=md_inline("**First power-up on a bench supply, not the wall adapter.** Noisebridge has two-channel bench supplies (BK Precision 1621A 0–18 V, Thandor TS1542S). "
                    "Set 9.0 V and the current limit to about 300 mA *before* connecting, clip + to the red (sleeve) wire end and − to the black (centre-pin) wire end, "
                    "then switch the output on. A wiring mistake now trips the limit (voltage collapses, the supply shows CC) instead of cooking a part. "
                    "Expected draw at this stage: under 20 mA. Only when every row below passes, swap to the wall adapter."),
)
for s in steps:
    s.pop("md", None)
payload = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")

# ----------------------------------------------------------------------------- the page
CSS = r"""
:root{--bg:#121519;--card:#1c2128;--card2:#232a33;--ink:#e9edf1;--mute:#9aa6b2;--acc:#ffd166;--ok:#2ec27e;--line:#2f3942;--bad:#ff6b6b}
*{box-sizing:border-box}
html,body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Helvetica,Arial,sans-serif;-webkit-text-size-adjust:100%}
header{position:sticky;top:0;z-index:5;background:var(--bg);border-bottom:1px solid var(--line);padding:8px 10px 6px}
.top{display:flex;align-items:center;gap:8px;flex-wrap:wrap}
h1{font-size:15px;margin:0;font-weight:600;color:var(--mute);flex:1 1 auto;white-space:nowrap}
.stages{display:flex;gap:4px;flex-wrap:wrap}
.stages button{min-width:34px;height:34px;border-radius:8px;border:1px solid var(--line);background:var(--card);color:var(--ink);font-weight:600;font-size:14px}
.stages button.cur{background:var(--acc);color:#111;border-color:var(--acc)}
.stages button.done{border-color:var(--ok);color:var(--ok)}
.stages button.cur.done{color:#111}
.bar{height:6px;background:var(--line);border-radius:3px;margin-top:8px;overflow:hidden}
.bar i{display:block;height:100%;background:var(--ok);width:0;transition:width .2s}
.sub{display:flex;justify-content:space-between;color:var(--mute);font-size:12px;margin-top:4px}
main{max-width:1200px;margin:0 auto;padding:10px;display:grid;gap:12px;grid-template-columns:1fr}
@media(min-width:900px){main{grid-template-columns:minmax(0,1.5fr) minmax(320px,1fr)}}
.draw{background:#0d1013;border:1px solid var(--line);border-radius:12px;padding:6px;position:relative;touch-action:pan-y pinch-zoom}
.draw svg{width:100%;height:auto;display:block;max-height:70vh}
.draw .tools{display:flex;gap:6px;flex-wrap:wrap;margin-bottom:6px;align-items:center}
.chip{border:1px solid var(--line);background:var(--card);color:var(--ink);border-radius:999px;padding:6px 12px;font-size:13px;min-height:34px}
.chip.on{background:var(--acc);color:#111;border-color:var(--acc)}
.chip.info{border-style:dashed;color:var(--mute)}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px}
.card h2{margin:0 0 4px;font-size:22px;line-height:1.2}
.card .stage{color:var(--acc);font-size:13px;font-weight:600;letter-spacing:.04em;text-transform:uppercase}
.card .kind{color:var(--mute);font-size:14px;margin-bottom:10px}
.row{display:grid;grid-template-columns:88px 1fr;gap:8px;padding:8px 0;border-top:1px solid var(--line);font-size:15px}
.row b.k{color:var(--mute);font-weight:600;font-size:13px;text-transform:uppercase;letter-spacing:.03em;padding-top:2px}
.row .v{word-wrap:break-word}
.where{font-size:17px;font-weight:600}
.sw{display:inline-block;width:14px;height:14px;border-radius:3px;vertical-align:-2px;margin-right:6px;border:1px solid #0008}
details{margin-top:10px;border-top:1px solid var(--line);padding-top:8px}
summary{cursor:pointer;color:var(--mute);font-size:14px;min-height:34px;display:flex;align-items:center}
.banner{background:var(--card2);border-left:4px solid var(--acc);padding:10px 12px;border-radius:8px;margin-bottom:10px;font-size:14px}
.banner.bench{border-left-color:var(--bad)}
.checks{width:100%;border-collapse:collapse;font-size:14px}
.checks th{text-align:left;color:var(--mute);font-weight:600;padding:6px 6px;border-bottom:1px solid var(--line);font-size:12px;text-transform:uppercase}
.checks td{padding:8px 6px;border-bottom:1px solid var(--line);vertical-align:top}
.checks tr.ok td{color:var(--mute)}
.checks label{display:flex;gap:8px;align-items:flex-start}
input[type=checkbox]{width:22px;height:22px;flex:0 0 22px;margin:0;accent-color:var(--ok)}
footer{position:sticky;bottom:0;background:var(--bg);border-top:1px solid var(--line);padding:8px 10px calc(8px + env(safe-area-inset-bottom));display:flex;gap:8px;align-items:center;max-width:1200px;margin:0 auto}
footer button{height:52px;border-radius:12px;border:1px solid var(--line);background:var(--card);color:var(--ink);font-size:17px;font-weight:600;flex:1}
footer button.primary{background:var(--acc);color:#111;border-color:var(--acc)}
footer label.done{flex:0 0 auto;display:flex;gap:8px;align-items:center;padding:0 10px;height:52px;border:1px solid var(--line);border-radius:12px;font-size:15px}
footer label.done.on{border-color:var(--ok);color:var(--ok)}
code{background:#0d1013;padding:1px 5px;border-radius:4px;font-size:.92em}
.drawer ul{margin:6px 0 0;padding-left:18px;font-size:14px}
.drawer li{margin:3px 0}
.hint{color:var(--mute);font-size:13px;margin-top:8px}
.stepnum{color:var(--mute);font-size:13px}
.intro p{margin:6px 0;font-size:15px}
.intro ol{padding-left:20px}
.intro li{margin:8px 0}
.pics{display:flex;gap:10px;flex-wrap:wrap;margin:8px 0 4px}
.pic{background:#f7f5ef;border-radius:10px;padding:4px;width:168px;flex:0 0 auto}
.pic svg{width:160px;height:120px;display:block}
.piccap{font-size:12px;color:#222;margin-top:4px;line-height:1.3}
.picrec{font-size:12px;color:var(--mute);margin-top:4px;line-height:1.3;max-width:360px}
.picwrap{display:flex;gap:10px;align-items:flex-start;flex-wrap:wrap;margin:6px 0 8px}
tr.probe-row{cursor:pointer}
tr.probe-row td:first-child{position:relative;padding-left:30px}
tr.probe-row td:first-child::before{content:"▸";position:absolute;left:6px;top:8px;color:var(--acc);font-size:16px}
tr.probe-row.open td:first-child::before{content:"▾"}
tr.probe-pane td{padding:6px 6px 12px;background:#0d1013}
.probebox{display:flex;flex-direction:column;gap:6px}
.probebox svg{width:100%;height:auto;max-height:52vh;background:#f4f1e8;border-radius:8px}
.probebadge{display:inline-block;background:#111;color:var(--acc);font-weight:700;border-radius:6px;padding:4px 10px;font-size:13px;margin-right:6px}
.probehint{font-size:12px;color:var(--mute)}
/* svg state */
svg.board g.it{transition:opacity .15s}
svg.board g.it.hid{display:none}
svg.board g.it.old{opacity:.28!important}
svg.board g.it.cur{opacity:1!important;filter:drop-shadow(0 0 3px #fff) drop-shadow(0 0 7px #ffd166)}
.ring{fill:none;stroke:#ffb703;stroke-width:3;animation:pulse 1.2s ease-in-out infinite}
@keyframes pulse{0%,100%{stroke-opacity:1;r:9px}50%{stroke-opacity:.5}}
.ovl text{font-size:12px;fill:#333;font-weight:600}
.ovl rect{fill:#f4f1e8;fill-opacity:.85}
"""

JS = r"""
const D = JSON.parse(document.getElementById('data').textContent);
const steps = D.steps, byN = {}; steps.forEach((s,i)=>byN[s.n]=i);
const KEY='btpedal-bb-steps-v1';
let state={pos:D.firstStep,done:{},checks:{},full:false,intro:true};
try{const raw=localStorage.getItem(KEY); if(raw){const o=JSON.parse(raw); if(o&&typeof o==='object') state=Object.assign(state,o);} }catch(e){}
function save(){try{localStorage.setItem(KEY,JSON.stringify(state));}catch(e){}}
const $=s=>document.querySelector(s);
const WIRE={red:'#d62728',black:'#222',orange:'#ff7f0e',blue:'#1f77b4',green:'#2ca02c',yellow:'#e3c000',white:'#f0f0f0',violet:'#7b3fbf',grey:'#8c8c8c',brown:'#8b5a2b'};
// screens: index -1 = intro, 0..steps.length-1 = steps, steps.length = play test
let idx = (state.intro===false && byN[state.pos]!==undefined) ? byN[state.pos] : -1;
if(state.pos==='play') idx=steps.length;
let viewBoard=null;
const svgs={}; document.querySelectorAll('svg.board').forEach(s=>svgs[s.id.slice(3)]=s);
const itemStep={}; steps.forEach(s=>{ if(s.type==='place') itemStep[s.id]=s.n; });
function esc(t){return String(t).replace(/[&<>]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;'}[c]));}
function setBoardState(board,cur){
  const svg=svgs[board];
  svg.querySelectorAll('g.it').forEach(g=>{
    const id=g.id.slice(2); const n=itemStep[id];
    g.classList.remove('hid','old','cur');
    if(n===undefined||n>cur) g.classList.add('hid'); else if(n<cur) g.classList.add('old'); else g.classList.add('cur');
  });
}
function overlay(board,vb,holes){
  const svg=svgs[board]; svg.querySelectorAll('g.ovl').forEach(e=>e.remove());
  o=document.createElementNS('http://www.w3.org/2000/svg','g'); o.setAttribute('class','ovl');
  const g=D.geom;
  // row letters + rail names at the left edge of the window
  const lab=(y,t,col)=>{const r=document.createElementNS('http://www.w3.org/2000/svg','rect'); r.setAttribute('x',vb[0]+2); r.setAttribute('y',y-9); r.setAttribute('width',col?44:16); r.setAttribute('height',18); o.appendChild(r);
    const e=document.createElementNS('http://www.w3.org/2000/svg','text'); e.setAttribute('x',vb[0]+5); e.setAttribute('y',y+4); e.textContent=t; if(col) e.setAttribute('fill',col); o.appendChild(e);};
  g.rows.forEach(r=>lab(g.y0+g.rowY[r]*g.pitch,r));
  const rl=D.railLabels[board];
  [['rt+','#d62728'],['rt-','#1f77b4'],['rb+','#d62728'],['rb-','#1f77b4']].forEach(([r,c])=>lab(g.y0+g.rowY[r]*g.pitch,rl[r],c));
  (holes||[]).forEach(([x,y])=>{const c=document.createElementNS('http://www.w3.org/2000/svg','circle'); c.setAttribute('cx',x); c.setAttribute('cy',y); c.setAttribute('r',9); c.setAttribute('class','ring'); o.appendChild(c);});
  svg.appendChild(o);
}
function showBoard(board,win,holes){
  Object.keys(svgs).forEach(b=>svgs[b].style.display=(b===board?'block':'none'));
  const svg=svgs[board], g=D.geom, W=+svg.dataset.w, H=+svg.dataset.h;
  let vb;
  if(state.full||!win) vb=[0,0,W,H];
  else { const x1=g.x0+(win[0]-1)*g.pitch-g.pitch*0.9-30, x2=g.x0+(win[1]-1)*g.pitch+g.pitch*0.9+30;
         const yb=g.y0+g.rowY['rb-']*g.pitch+30;
         vb=[Math.max(0,x1), g.y0-36, Math.min(W,x2)-Math.max(0,x1), yb-(g.y0-36)]; }
  svg.setAttribute('viewBox',vb.join(' '));
  overlay(board,vb,holes);
}
function swatch(c){return c?`<span class="sw" style="background:${WIRE[c]||'#888'}"></span>`:'';}
function renderStep(s){
  const stage=D.stageMeta[s.stage];
  const board=(viewBoard&&s.boards.includes(viewBoard))?viewBoard:s.boards[0];
  setBoardState(board,s.n);
  showBoard(board,s.win[board],s.holes[board]);
  let banner='';
  if(s.n===stage.first) banner=`<div class="banner"><b>Stage ${s.stage} — ${esc(stage.title)}.</b> ${stage.intro}${s.stage==='A'?' <b>Power stays off until Checkpoint A — and then a bench supply first (see the check screen).</b>':''}</div>`;
  const chips=s.boards.length>1?`<button class="chip ${board!==s.boards[0]?'on':''}" id="otherchip">${esc(s.other||('also on Board '+s.boards[1]))}</button>`:'';
  $('#tools').innerHTML=`<span class="chip info" id="boardname"></span>${chips}<button class="chip ${state.full?'on':''}" id="fullchip">${state.full?'whole board':'zoomed'}</button>`;
  $('#boardname').textContent=D.boards[board];
  $('#card').innerHTML=`${banner}
    <div class="stage">Stage ${s.stage} · ${esc(stage.title)}</div>
    <h2><span class="stepnum">Step ${s.n}</span><br>${swatch(s.colour)}${esc(s.title)}</h2>
    <div class="kind">${esc(s.kindname||s.value||'')}</div>
    ${picHtml(s)}
    <div class="row"><b class="k">Where</b><div class="v where">${esc(s.where)}</div></div>
    <div class="row"><b class="k">Orientation</b><div class="v">${esc(s.orient||'')}</div></div>
    ${s.why?`<div class="row"><b class="k">Why</b><div class="v">${esc(s.why)}</div></div>`:''}
    <div class="row"><b class="k">Connects</b><div class="v">${esc(s.connects||'')}</div></div>
    <details class="drawer"><summary>Parts for stage ${s.stage} (pre-sort)</summary>${drawerHtml(s.stage)}</details>
    <div class="hint">← → keys or swipe. The faded parts are already placed; the glowing one is this step; rings mark its holes.</div>`;
  $('#fullchip').onclick=()=>{state.full=!state.full;save();render();};
  const oc=$('#otherchip'); if(oc) oc.onclick=()=>{viewBoard=(board===s.boards[0])?s.boards[1]:s.boards[0];render();};
  $('#donelab').style.display='flex';
  $('#donebox').checked=!!state.done[s.n];
  $('#donelab').classList.toggle('on',!!state.done[s.n]);
}
function picHtml(s){
  const ids=[s.pic,s.pic2].filter(Boolean); if(!ids.length) return '';
  const main=D.pics[ids[0]];
  let h='<div class="picwrap"><div class="pics">';
  ids.forEach(id=>{const p=D.pics[id]; h+=`<div class="pic">${p.svg}<div class="piccap">${esc(p.cap)}</div></div>`;});
  h+='</div>';
  if(main.rec) h+=`<div class="picrec">${esc(main.rec)}</div>`;
  return h+'</div>';
}
function probePane(row){
  if(!row.probe) return '';
  const p=row.probe; const g=D.geom; let h='<div class="probebox">';
  h+=`<div><span class="probebadge">${esc(p.badge)}</span><span class="probebadge">${esc(p.power)}</span><span class="probehint">red = red probe, black = black probe; a probe on a dashed wire end = the flying lead to that panel part</span></div>`;
  p.boards.forEach(b=>{
    const src=svgs[b]; const W=+src.dataset.w, H=+src.dataset.h; const win=p.win[b];
    const x1=g.x0+(win[0]-1)*g.pitch-g.pitch*0.9-30, x2=g.x0+(win[1]-1)*g.pitch+g.pitch*0.9+30;
    const yb=g.y0+g.rowY['rb-']*g.pitch+30;
    const vb=[Math.max(0,x1), g.y0-40, Math.min(W,x2)-Math.max(0,x1), yb-(g.y0-40)];
    const clone=src.cloneNode(true); clone.removeAttribute('id'); clone.style.display='block';
    clone.querySelectorAll('g.ovl').forEach(e=>e.remove());
    clone.querySelectorAll('g.it').forEach(e=>{e.classList.remove('cur'); e.classList.toggle('old', !e.classList.contains('hid')); });
    clone.setAttribute('viewBox',vb.join(' '));
    const tmp=document.createElementNS('http://www.w3.org/2000/svg','g'); tmp.innerHTML=p.marks[b]; clone.appendChild(tmp);
    h+=`<div class="probehint">${esc(D.boards[b])}</div>`+clone.outerHTML;
  });
  return h+'</div>';
}
function drawerHtml(st){
  const d=D.drawer[st]; let h='<ul>';
  d.mods.forEach(m=>h+=`<li>${esc(m)}</li>`);
  d.parts.forEach(([lab,refs])=>h+=`<li>${esc(lab)} ×${refs.length} — ${esc(refs.join(', '))}</li>`);
  const j=Object.entries(d.jumpers); if(j.length) h+=`<li>jumpers: ${j.map(([c,n])=>`${swatch(c)}${n} ${c}`).join(', ')}</li>`;
  const w=Object.entries(d.wires); if(w.length) h+=`<li>flying leads: ${w.map(([r,n])=>`${esc(r)} (${n})`).join(', ')}</li>`;
  return h+'</ul>';
}
function renderCheck(s){
  const stage=D.stageMeta[s.stage];
  // drawing: whole stage faded in, nothing current
  const b=lastBoardOfStage(s.stage); setBoardState(b,s.n); showBoard(b,null,[]);
  svgs[b].querySelectorAll('g.it.old').forEach(e=>e.classList.remove('old'));   // nothing is "current": show all placed parts in full colour
  $('#tools').innerHTML=`<span class="chip info" id="boardname"></span><span class="chip info">everything up to here</span>`;
  $('#boardname').textContent=D.boards[b];
  let rows=s.rows.map((r,i)=>{const k=s.stage+':'+i; const on=!!state.checks[k]; const hasP=!!r.probe;
    return `<tr class="${on?'ok':''} ${hasP?'probe-row':''}" data-i="${i}"><td><label><input type="checkbox" data-k="${k}" ${on?'checked':''}><span>${r.where}</span></label></td><td>${r.expect}<div class="probehint">${esc(r.mode)}</div></td><td>${r.ifnot}</td></tr>`
      + (hasP?`<tr class="probe-pane" data-i="${i}" style="display:none"><td colspan="3"></td></tr>`:'');}).join('');
  $('#card').innerHTML=`<div class="stage">Stage ${s.stage} · ${esc(stage.title)}</div>
    <h2><span class="stepnum">Step ${s.n}</span><br>Check before continuing</h2>
    ${s.bench?`<div class="banner bench">${D.bench}</div>`:''}
    <p class="hint">${s.intro}</p>
    <table class="checks"><thead><tr><th>Where / what</th><th>Expect</th><th>If not</th></tr></thead><tbody>${rows}</tbody></table>
    <p class="hint"><button class="chip" id="allok">tick all</button></p>`;
  $('#card').querySelectorAll('input[data-k]').forEach(cb=>{cb.onchange=()=>{state.checks[cb.dataset.k]=cb.checked;save();cb.closest('tr').classList.toggle('ok',cb.checked);progress();}; cb.onclick=e=>e.stopPropagation();});
  $('#card').querySelectorAll('tr.probe-row').forEach(tr=>tr.onclick=e=>{
    if(e.target.tagName==='INPUT') return;
    const i=tr.dataset.i, pane=$('#card').querySelector(`tr.probe-pane[data-i="${i}"]`); const open=pane.style.display!=='none';
    $('#card').querySelectorAll('tr.probe-pane').forEach(p=>p.style.display='none'); $('#card').querySelectorAll('tr.probe-row').forEach(p=>p.classList.remove('open'));
    if(!open){ pane.querySelector('td').innerHTML=probePane(s.rows[i]); pane.style.display=''; tr.classList.add('open');
      // the main drawing follows the row too (useful on wide screens)
      const p=s.rows[i].probe, b0=p.boards[0]; showBoard(b0,p.win[b0],[]); svgs[b0].querySelectorAll('g.it.old').forEach(e=>e.classList.remove('old'));
      const tmp=document.createElementNS('http://www.w3.org/2000/svg','g'); tmp.setAttribute('class','ovl'); tmp.innerHTML=p.marks[b0]; svgs[b0].appendChild(tmp); $('#boardname').textContent=D.boards[b0]; }
  });
  $('#allok').onclick=()=>{s.rows.forEach((r,i)=>state.checks[s.stage+':'+i]=true);save();render();};
  $('#donelab').style.display='none';
}
function lastBoardOfStage(st){ let b='A'; for(const s of steps){ if(s.type==='place'&&s.stage===st) b=s.boards[0]; } return b; }
function renderIntro(){
  Object.keys(svgs).forEach(b=>svgs[b].style.display='none');
  $('#tools').innerHTML=`<span class="chip info">Before you start</span>`;
  $('#card').innerHTML=`<div class="stage">Breadboard build · steps ${D.firstStep}–${D.lastStep}</div><h2>One part per screen</h2>
   <div class="intro"><p>This is ASSEMBLY.md Part 1, one placement at a time, with the same step numbers. Boards sit side by side <b>B · A · C</b> left to right. Columns are numbered 1–63, rows a–e above the centre channel and f–j below; the five holes of one column-half are joined underneath. Rails: red = positive, blue = GND.</p>
   <p>Each screen: the board auto-zoomed to the holes you touch (tap <i>zoomed</i> for the whole board; pinch to zoom further), the part in full colour with its holes ringed, earlier parts faded, and a picture of the part itself so you can pick it out of the bag. Tick <b>done</b> as you go — the page remembers. On the check screens, tap a row to see where the two meter probes go.</p>
   <ol>${D.part0.map(t=>`<li>${t}</li>`).join('')}</ol>
   <p class="hint">Steps 1–6 above are ASSEMBLY.md Part 0 (tools, parts, conventions). The placements start at step ${D.firstStep}.</p></div>`;
  $('#donelab').style.display='none';
}
function renderPlay(){
  const b='A'; setBoardState(b,99999); showBoard(b,null,[]);
  $('#tools').innerHTML=`<span class="chip info" id="boardname"></span><span class="chip info">finished breadboard</span>`;
  $('#boardname').textContent=D.boards[b];
  let rows=D.play.rows.map((r,i)=>{const k='play:'+i; const on=!!state.checks[k];
    return `<tr class="${on?'ok':''}"><td><label><input type="checkbox" data-k="${k}" ${on?'checked':''}><span>${r[0]}</span></label></td><td>${r[1]}</td><td>${r[2]}</td></tr>`;}).join('');
  $('#card').innerHTML=`<div class="stage">After Checkpoint H</div><h2>Play test — the breadboard is the whole pedal</h2>
    <p>${D.play.intro}</p>
    <table class="checks"><thead><tr><th>Do</th><th>Expect</th><th>If not → where to look</th></tr></thead><tbody>${rows}</tbody></table>
    <p class="hint">"bring-up x.y" = firmware/HARDWARE-BRINGUP.md. When every row passes, the breadboard is signed off and ASSEMBLY.md Part 2 (perfboard) starts.</p>`;
  $('#card').querySelectorAll('input[data-k]').forEach(cb=>cb.onchange=()=>{state.checks[cb.dataset.k]=cb.checked;save();cb.closest('tr').classList.toggle('ok',cb.checked);});
  $('#donelab').style.display='none';
}
function progress(){
  const done=steps.filter(s=>s.type==='place'&&state.done[s.n]).length;
  $('#bar i').style.width=(100*done/D.totalPlace)+'%';
  $('#prog').textContent=`${done} / ${D.totalPlace} placements done`;
  const cur=idx>=0&&idx<steps.length?steps[idx]:null;
  document.querySelectorAll('.stages button').forEach(b=>{
    const st=b.dataset.st; b.classList.toggle('cur',!!cur&&cur.stage===st||(idx===steps.length&&st==='play'));
    const all=steps.filter(s=>s.type==='place'&&s.stage===st); b.classList.toggle('done',all.length>0&&all.every(s=>state.done[s.n]));
  });
  $('#where').textContent = idx<0?'intro':(idx>=steps.length?'play test':`step ${steps[idx].n} of ${D.lastStep}`);
}
function render(){
  if(idx<0){renderIntro(); state.intro=true; state.pos=D.firstStep;}
  else if(idx>=steps.length){renderPlay(); state.intro=false; state.pos='play';}
  else { const s=steps[idx]; state.intro=false; state.pos=s.n; if(s.type==='place') renderStep(s); else renderCheck(s); }
  save(); progress();
  $('#prev').disabled=idx<=-1; $('#next').textContent=idx>=steps.length?'Done':'Next ›';
  window.scrollTo({top:0});
}
function go(i){ idx=Math.max(-1,Math.min(steps.length,i)); viewBoard=null; Object.values(svgs).forEach(sv=>sv.querySelectorAll('g.ovl').forEach(e=>e.remove())); render(); }
$('#prev').onclick=()=>go(idx-1); $('#next').onclick=()=>go(idx+1);
$('#donebox').onchange=()=>{ const s=steps[idx]; if(!s||s.type!=='place') return; state.done[s.n]=$('#donebox').checked; if(!state.done[s.n]) delete state.done[s.n]; save(); $('#donelab').classList.toggle('on',!!state.done[s.n]); progress(); };
document.addEventListener('keydown',e=>{ if(e.target.tagName==='INPUT') return;
  if(e.key==='ArrowRight'||e.key==='PageDown'){go(idx+1);e.preventDefault();}
  else if(e.key==='ArrowLeft'||e.key==='PageUp'){go(idx-1);e.preventDefault();}
  else if(e.key==='d'||e.key==='D'){ const cb=$('#donebox'); if($('#donelab').style.display!=='none'){cb.checked=!cb.checked; cb.onchange();} }
  else if(e.key==='f'||e.key==='F'){state.full=!state.full;save();render();} });
// swipe (single finger only, so pinch-zoom keeps working)
let tx=null,ty=null,tn=0;
document.addEventListener('touchstart',e=>{ tn=e.touches.length; if(tn===1){tx=e.touches[0].clientX;ty=e.touches[0].clientY;} else {tx=null;} },{passive:true});
document.addEventListener('touchend',e=>{ if(tx===null||tn!==1||!e.changedTouches.length) return; const dx=e.changedTouches[0].clientX-tx, dy=e.changedTouches[0].clientY-ty; tx=null;
  if(Math.abs(dx)>70&&Math.abs(dx)>1.6*Math.abs(dy)&&window.visualViewport&&window.visualViewport.scale<=1.05){ if(dx<0) go(idx+1); else go(idx-1);} },{passive:true});
// stage picker
const sp=$('#stages');
D.stages.forEach(st=>{const b=document.createElement('button'); b.textContent=st; b.dataset.st=st; b.title=D.stageMeta[st].title; b.onclick=()=>go(byN[D.stageMeta[st].first]); sp.appendChild(b);});
const pb=document.createElement('button'); pb.textContent='▶'; pb.dataset.st='play'; pb.title='Play test'; pb.onclick=()=>go(steps.length); sp.appendChild(pb);
$('#where').onclick=()=>{ const w=$('#where'); if(w.querySelector('input')) return; const inp=document.createElement('input'); inp.type='number'; inp.min=D.firstStep; inp.max=D.lastStep; inp.placeholder='step '+D.firstStep+'–'+D.lastStep; inp.style.cssText='width:7.5em;font:inherit;background:#1b1d22;color:inherit;border:1px solid #444;border-radius:6px;padding:2px 6px'; const fin=ok=>{ const v=+inp.value; inp.remove(); if(ok&&byN[v]!==undefined) go(byN[v]); else progress(); }; inp.onkeydown=e=>{ if(e.key==='Enter') fin(true); if(e.key==='Escape') fin(false); e.stopPropagation(); }; inp.onblur=()=>fin(false); w.textContent=''; w.appendChild(inp); inp.focus(); };
render();
"""

page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>BT pedal — breadboard, one part at a time</title>
<meta name="claude:search" content="Step-by-step breadboard assembly viewer for a DIY digital guitar pedal (Daisy Seed3 + ESP32-C3). One screen per part: a zoomed breadboard drawing with the new part highlighted and its holes ringed, a card with the exact holes, value and orientation, a picture of the part, and a checklist with probe diagrams at the end of each stage. Dark, phone-sized, remembers your progress. Also called the breadboard step-through or build walkthrough.">
<style>{CSS}</style></head>
<body>
<header>
 <div class="top"><h1>BT pedal · breadboard build</h1><div class="stages" id="stages"></div></div>
 <div class="bar" id="bar"><i></i></div>
 <div class="sub"><span id="prog"></span><span id="where" title="tap to jump to a step"></span></div>
</header>
<main>
 <section class="draw"><div class="tools" id="tools"></div>
  {boards_svg['B']}
  {boards_svg['A']}
  {boards_svg['C']}
 </section>
 <section class="card" id="card"></section>
</main>
<footer>
 <button id="prev">‹ Prev</button>
 <label class="done" id="donelab"><input type="checkbox" id="donebox"> done</label>
 <button id="next" class="primary">Next ›</button>
</footer>
<script type="application/json" id="data">{payload}</script>
<script>{JS}</script>
</body></html>
"""
open(OUT, "w", encoding="utf-8").write(page)
print(f"wrote {OUT}: {os.path.getsize(OUT)/1024:.0f} KB, {len(steps)} screens (+ intro + play test), steps {len(PART0)+1}–{n}")
