#!/usr/bin/env python3
"""Generate the KiCad 8 schematic (hardware/schematic/btpedal.kicad_sch + .kicad_pro) from
btpedal_netlist.py.  Library symbols are copied verbatim from the KiCad 8 standard libraries
(/usr/share/kicad/symbols) so that KiCad on Ben's Mac shows identical symbols.

Connectivity rule used here: every pin of every part is connected either by an explicit
wire (drawn for the linear analog chains) or by a short stub ending in a local net label /
power symbol.  check_netlist.py then proves that KiCad's own netlist equals the Python one.

Run:  python3 hardware/tools/gen_schematic.py
"""
import os, re, sys, uuid, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from btpedal_netlist import C, nets, POWER_NETS, OLED_PIN_NAMES, ESP_PIN_NAMES

SYMDIR = "/usr/share/kicad/symbols"
OUTDIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "schematic")
PROJECT = "btpedal"
ROOT_UUID = "7a1c2b3e-0001-4b5c-8d9e-btpedal00root".replace("btpedal00root", "0f1e2d3c4b5a")

# ------------------------------------------------------------------ library symbol handling
_libcache = {}


def lib_text(lib):
    if lib not in _libcache:
        _libcache[lib] = open(f"{SYMDIR}/{lib}.kicad_sym").read()
    return _libcache[lib]


def find_block(text, header_regex):
    m = re.search(header_regex, text)
    if not m:
        return None
    i = m.start()
    depth = 0
    j = i
    while True:
        c = text[j]
        if c == '(':
            depth += 1
        elif c == ')':
            depth -= 1
            if depth == 0:
                break
        j += 1
    return text[i:j + 1]


def lib_symbol_block(lib, name):
    b = find_block(lib_text(lib), r'\n\t\(symbol "%s"' % re.escape(name))
    if b is None:
        raise SystemExit(f"symbol {lib}:{name} not found")
    return b.lstrip()


PIN_RE = re.compile(r'\(pin\s+(\w+)\s+(\w+)\s*\(at\s+([-\d.]+)\s+([-\d.]+)\s+(\d+)\)\s*\(length\s+([-\d.]+)\)\s*\(name\s+"([^"]*)".*?\(number\s+"([^"]*)"', re.S)


def symbol_pins(block, name):
    """{(unit, number): (x, y, angle, length, name, type)}  unit 0 = common"""
    pins = {}
    for m in re.finditer(r'\(symbol "%s_(\d+)_(\d+)"' % re.escape(name), block):
        unit = int(m.group(1))
        sub = find_block(block, re.escape(m.group(0)))
        for p in PIN_RE.findall(sub):
            pins[(unit, p[7])] = (float(p[2]), float(p[3]), int(p[4]), float(p[5]), p[6], p[0])
    return pins


def prop_value(block, prop):
    m = re.search(r'\(property\s+"%s"\s+"([^"]*)"' % prop, block)
    return m.group(1) if m else ""


def flatten_extends(lib, name):
    """Return (block, basename) for a symbol, flattening (extends ...) like KiCad does on save."""
    blk = lib_symbol_block(lib, name)
    m = re.search(r'\(extends\s+"([^"]+)"\)', blk)
    if not m:
        return blk, name
    parent = m.group(1)
    pblk = lib_symbol_block(lib, parent)
    out = pblk.replace(f'(symbol "{parent}"', f'(symbol "{name}"', 1)
    out = re.sub(r'\(symbol "%s_(\d+)_(\d+)"' % re.escape(parent), lambda mm: f'(symbol "{name}_{mm.group(1)}_{mm.group(2)}"', out)
    for prop in ("Value", "Datasheet", "Description", "ki_keywords", "ki_fp_filters"):
        v = prop_value(blk, prop)
        if v:
            out = re.sub(r'(\(property\s+"%s"\s+)"[^"]*"' % prop, lambda mm: mm.group(1) + f'"{v}"', out, count=1)
    return out, name


def custom_symbol(name, ref_prefix, value, left_pins, right_pins, width=12.7):
    """Simple box symbol. left/right pins: list of (number, name, type). Returns block text."""
    n = max(len(left_pins), len(right_pins))
    h = (n + 1) * 2.54 / 2 + 1.27
    body = []
    body.append(f'(symbol "{name}" (pin_names (offset 1.016)) (exclude_from_sim no) (in_bom yes) (on_board yes)')
    body.append(f'  (property "Reference" "{ref_prefix}" (at 0 {h + 1.27:.2f} 0) (effects (font (size 1.27 1.27))))')
    body.append(f'  (property "Value" "{value}" (at 0 {-h - 1.27:.2f} 0) (effects (font (size 1.27 1.27))))')
    body.append('  (property "Footprint" "" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes)))')
    body.append('  (property "Datasheet" "" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes)))')
    body.append(f'  (property "Description" "{value}" (at 0 0 0) (effects (font (size 1.27 1.27)) (hide yes)))')
    base = name.split(":")[-1]
    body.append(f'  (symbol "{base}_0_1" (rectangle (start {-width:.2f} {h:.2f}) (end {width:.2f} {-h:.2f}) (stroke (width 0.254) (type default)) (fill (type background))))')
    body.append(f'  (symbol "{base}_1_1"')
    pins = {}
    for i, (num, pname, ptype) in enumerate(left_pins):
        y = h - 2.54 * (i + 1)
        body.append(f'    (pin {ptype} line (at {-width - 5.08:.2f} {y:.2f} 0) (length 5.08) (name "{pname}" (effects (font (size 1.27 1.27)))) (number "{num}" (effects (font (size 1.27 1.27)))))')
        pins[(1, num)] = (-width - 5.08, y, 0, 5.08, pname, ptype)
    for i, (num, pname, ptype) in enumerate(right_pins):
        y = h - 2.54 * (i + 1)
        body.append(f'    (pin {ptype} line (at {width + 5.08:.2f} {y:.2f} 180) (length 5.08) (name "{pname}" (effects (font (size 1.27 1.27)))) (number "{num}" (effects (font (size 1.27 1.27)))))')
        pins[(1, num)] = (width + 5.08, y, 180, 5.08, pname, ptype)
    body.append('  )')
    body.append(')')
    return "\n".join(body), pins


# gather lib symbols used
LIBSYMS = {}   # lib_id -> (block, pins)
for ref, c in C.items():
    lib_id = c["lib"]
    if lib_id in LIBSYMS:
        continue
    lib, name = lib_id.split(":")
    if lib == "btpedal":
        if name == "OLED_SSD1309_SPI":
            lp = [("1", "GND", "power_in"), ("2", "VCC", "power_in"), ("3", "SCK", "input"), ("4", "SDA", "input"),
                  ("5", "RES", "input"), ("6", "DC", "input"), ("7", "CS", "input")]
            blk, pins = custom_symbol(lib_id, "J", "OLED_SSD1309_SPI", lp, [], width=10.16)
        else:
            lp = [(str(i), ESP_PIN_NAMES[str(i)], "power_in" if i in (1, 2) else "power_out" if i == 3 else "bidirectional") for i in range(1, 9)]
            rp = [(str(i), ESP_PIN_NAMES[str(i)], "bidirectional") for i in range(9, 17)]
            blk, pins = custom_symbol(lib_id, "A", "ESP32-C3_SuperMini", lp, rp, width=12.7)
        LIBSYMS[lib_id] = (blk, pins)
    else:
        blk, base = flatten_extends(lib, name)
        pins = symbol_pins(blk, base)
        blk = blk.replace(f'(symbol "{name}"', f'(symbol "{lib_id}"', 1)
        LIBSYMS[lib_id] = (blk, pins)
for pw in ("power:GND", "power:+9V", "power:+5V", "power:+3V3", "power:+3.3VA", "power:PWR_FLAG"):
    lib, name = pw.split(":")
    blk, base = flatten_extends(lib, name)
    pins = symbol_pins(blk, base)
    blk = blk.replace(f'(symbol "{name}"', f'(symbol "{pw}"', 1)
    LIBSYMS[pw] = (blk, pins)

# ------------------------------------------------------------------ geometry helpers
def rot(px, py, r):
    a = math.radians(r)
    return (px * math.cos(a) - py * math.sin(a), px * math.sin(a) + py * math.cos(a))


def q(v):
    return round(v, 3)


def g(v):
    """snap to KiCad's 1.27 mm connection grid"""
    return round(round(v / 1.27) * 1.27, 2)


class Sch:
    def __init__(self):
        self.items = []
        self.wires = []       # list of (x1,y1,x2,y2)
        self.placed = {}      # ref -> dict(x,y,rot,unit)
        self.pinpos = {}      # (ref,pin) -> (x, y, outdir) outdir in schematic coords: 0 right, 90 up, 180 left, 270 down
        self.used_pins = set()

    def u(self):
        return str(uuid.uuid4())

    def place(self, ref, x, y, r=0, unit=1, mirror=None, ref_off=None, val_off=None, hide_value=False):
        x, y = g(x), g(y)
        c = C[ref]
        blk, pins = LIBSYMS[c["lib"]]
        self.placed.setdefault(ref, []).append(dict(x=x, y=y, rot=r, unit=unit, mirror=mirror, ref_off=ref_off, val_off=val_off, hide_value=hide_value))
        for (u_, num), (px, py, ang, ln, pname, ptype) in pins.items():
            if u_ not in (0, unit):
                continue
            sx, sy = px, py
            if mirror == "y":   # mirror about the y axis (flip left-right) before rotation
                sx = -sx
                ang = (180 - ang) % 360
            rx, ry = rot(sx, sy, r)
            X, Y = x + rx, y - ry
            outdir = (ang + 180 + r) % 360
            self.pinpos[(ref, num)] = (g(X), g(Y), outdir)

    def pin(self, ref, num):
        return self.pinpos[(ref, num)]

    def wire(self, *pts):
        pts = [(g(x), g(y)) for x, y in pts]
        for (x1, y1), (x2, y2) in zip(pts[:-1], pts[1:]):
            if (q(x1), q(y1)) != (q(x2), q(y2)):
                self.wires.append((q(x1), q(y1), q(x2), q(y2)))

    def connect(self, a, b, via="H"):
        """wire between two pins (ref,num) with an L bend; via='H' goes horizontal first."""
        x1, y1, _ = self.pin(*a)
        x2, y2, _ = self.pin(*b)
        self.used_pins.update([a, b])
        if abs(x1 - x2) < 1e-6 or abs(y1 - y2) < 1e-6:
            self.wire((x1, y1), (x2, y2))
        elif via == "H":
            self.wire((x1, y1), (x2, y1), (x2, y2))
        else:
            self.wire((x1, y1), (x1, y2), (x2, y2))

    def connect_pt(self, a, pt, via="H"):
        x1, y1, _ = self.pin(*a)
        x2, y2 = pt
        self.used_pins.add(a)
        if abs(x1 - x2) < 1e-6 or abs(y1 - y2) < 1e-6:
            self.wire((x1, y1), (x2, y2))
        elif via == "H":
            self.wire((x1, y1), (x2, y1), (x2, y2))
        else:
            self.wire((x1, y1), (x1, y2), (x2, y2))

    def label(self, name, x, y, r=0):
        x, y = g(x), g(y)
        just = {0: "left bottom", 180: "right bottom", 90: "left bottom", 270: "right bottom"}[r]
        self.items.append(f'  (label "{name}" (at {q(x)} {q(y)} {r}) (fields_autoplaced yes) (effects (font (size 1.27 1.27)) (justify {just})) (uuid "{self.u()}"))')

    def no_connect(self, x, y):
        x, y = g(x), g(y)
        self.items.append(f'  (no_connect (at {q(x)} {q(y)}) (uuid "{self.u()}"))')

    def power(self, net, x, y, r=0):
        lib_id = {"GND": "power:GND", "+9V": "power:+9V", "+5V": "power:+5V", "+3V3D": "power:+3V3", "+3V3A": "power:+3.3VA"}[net]
        ref = f"#PWR{len([i for i in self.items if '#PWR' in i]) + 1:03d}"
        self._power_symbol(lib_id, ref, net, x, y, r)

    def pwr_flag(self, x, y, r=0):
        ref = f"#FLG{len([i for i in self.items if '#FLG' in i]) + 1:03d}"
        self._power_symbol("power:PWR_FLAG", ref, "PWR_FLAG", x, y, r)

    def _power_symbol(self, lib_id, ref, value, x, y, r):
        x, y = g(x), g(y)
        hide_val = "" if lib_id != "power:PWR_FLAG" else ""
        down = (lib_id == "power:GND") ^ (r == 180)
        dy = 2.54 if down else -2.54
        dx = 0
        if r in (90, 270):
            dy = 0
            dx = 3.0 if ((lib_id == "power:GND") == (r == 90)) else -3.0
        self.items.append(
            f'  (symbol (lib_id "{lib_id}") (at {q(x)} {q(y)} {r}) (unit 1) (exclude_from_sim no) (in_bom yes) (on_board yes) (dnp no) (fields_autoplaced yes) (uuid "{self.u()}")\n'
            f'    (property "Reference" "{ref}" (at {q(x)} {q(y)} 0) (effects (font (size 1.27 1.27)) (hide yes)))\n'
            f'    (property "Value" "{value}" (at {q(x + dx)} {q(y + dy * 1.6)} 0) (effects (font (size 1.27 1.27)){" (justify left)" if dx > 0 else " (justify right)" if dx < 0 else ""}))\n'
            f'    (property "Footprint" "" (at {q(x)} {q(y)} 0) (effects (font (size 1.27 1.27)) (hide yes)))\n'
            f'    (property "Datasheet" "" (at {q(x)} {q(y)} 0) (effects (font (size 1.27 1.27)) (hide yes)))\n'
            f'    (property "Description" "" (at {q(x)} {q(y)} 0) (effects (font (size 1.27 1.27)) (hide yes)))\n'
            f'    (pin "1" (uuid "{self.u()}"))\n'
            f'    (instances (project "{PROJECT}" (path "/{ROOT_UUID}" (reference "{ref}") (unit 1))))\n'
            f'  )')

    def stub(self, ref, num, length=2.54, net=None, kind="auto"):
        """Draw a stub outward from a pin and terminate it with a label / power symbol / nothing."""
        x, y, d = self.pin(ref, num)
        self.used_pins.add((ref, num))
        net = net or C[ref]["pins"][num]
        dx, dy = {0: (1, 0), 90: (0, -1), 180: (-1, 0), 270: (0, 1)}[d]
        ex, ey = x + dx * length, y + dy * length
        if net == "NC":
            self.no_connect(x, y)
            return (x, y)
        self.wire((x, y), (ex, ey))
        if kind == "none":
            return (ex, ey)
        if net in POWER_NETS and net in ("GND", "+9V", "+5V", "+3V3D", "+3V3A") and kind in ("auto", "power"):
            # power symbol sits exactly at the stub end, rotated so its graphic points away from the part
            if net == "GND":
                r = {270: 0, 0: 90, 180: 270, 90: 180}[d]
            else:
                r = {90: 0, 0: 270, 180: 90, 270: 180}[d]
            self.power(net, ex, ey, r)
            return (ex, ey)
        self.label(net, ex, ey, {0: 0, 180: 180, 90: 90, 270: 270}[d])
        return (ex, ey)

    def auto_stubs(self):
        """stub + label every pin not yet connected"""
        for ref, c in C.items():
            if ref not in self.placed:
                raise SystemExit(f"{ref} not placed")
            for num in c["pins"]:
                if (ref, num) not in self.used_pins:
                    self.stub(ref, num)

    def text(self, s, x, y, size=2.5, bold=False):
        b = " (bold yes)" if bold else ""
        s = s.replace('"', "'")
        self.items.append(f'  (text "{s}" (exclude_from_sim no) (at {q(x)} {q(y)} 0) (effects (font (size {size} {size}){b}) (justify left bottom)) (uuid "{self.u()}"))')

    def box(self, x1, y1, x2, y2):
        self.items.append(f'  (rectangle (start {q(x1)} {q(y1)}) (end {q(x2)} {q(y2)}) (stroke (width 0.3) (type dash)) (fill (type none)) (uuid "{self.u()}"))')

    # ---------------- junctions: where 3+ wire ends meet, or a wire end sits on another wire's interior
    def junctions(self):
        ends = {}
        for (x1, y1, x2, y2) in self.wires:
            ends.setdefault((x1, y1), 0)
            ends[(x1, y1)] += 1
            ends.setdefault((x2, y2), 0)
            ends[(x2, y2)] += 1
        pts = set()
        for p, n in ends.items():
            if n >= 3:
                pts.add(p)
        # T on interior
        for p in list(ends):
            px, py = p
            for (x1, y1, x2, y2) in self.wires:
                if (px, py) in ((x1, y1), (x2, y2)):
                    continue
                if abs(x1 - x2) < 1e-6 and abs(px - x1) < 1e-6 and min(y1, y2) < py < max(y1, y2):
                    pts.add(p)
                if abs(y1 - y2) < 1e-6 and abs(py - y1) < 1e-6 and min(x1, x2) < px < max(x1, x2):
                    pts.add(p)
        return pts

    def split_wires(self, pts):
        """KiCad only connects wires at their endpoints: split every wire that has a junction point in its interior."""
        out = []
        for (x1, y1, x2, y2) in self.wires:
            inner = []
            for (px, py) in pts:
                if abs(x1 - x2) < 1e-6 and abs(px - x1) < 1e-6 and min(y1, y2) < py < max(y1, y2):
                    inner.append((px, py))
                elif abs(y1 - y2) < 1e-6 and abs(py - y1) < 1e-6 and min(x1, x2) < px < max(x1, x2):
                    inner.append((px, py))
            if not inner:
                out.append((x1, y1, x2, y2))
                continue
            inner.sort(key=lambda p: (p[0] - x1) ** 2 + (p[1] - y1) ** 2)
            prev = (x1, y1)
            for p in inner:
                out.append((prev[0], prev[1], p[0], p[1]))
                prev = p
            out.append((prev[0], prev[1], x2, y2))
        self.wires = out

    def emit_symbol(self, ref, inst):
        c = C[ref]
        blk, pins = LIBSYMS[c["lib"]]
        x, y, r, unit = inst["x"], inst["y"], inst["rot"], inst["unit"]
        mir = f" (mirror {inst['mirror']})" if inst.get("mirror") else ""
        # property placement
        if inst.get("ref_off"):
            rx, ry = inst["ref_off"]
        else:
            rx, ry = (2.54, -1.27) if r in (0, 180) else (-2.54, -3.0)
        if inst.get("val_off"):
            vx, vy = inst["val_off"]
        else:
            vx, vy = (2.54, 1.27) if r in (0, 180) else (-2.54, 2.2)
        just_r = "left" if rx >= 0 else "right"
        just_v = "left" if vx >= 0 else "right"
        unit_pins = [num for (u_, num) in pins if u_ in (0, unit)]
        hv = " (hide yes)" if inst.get("hide_value") else ""
        lines = [f'  (symbol (lib_id "{c["lib"]}") (at {q(x)} {q(y)} {r}){mir} (unit {unit}) (exclude_from_sim no) (in_bom yes) (on_board yes) (dnp no) (uuid "{self.u()}")',
                 f'    (property "Reference" "{ref}" (at {q(x + rx)} {q(y + ry)} 0) (effects (font (size 1.27 1.27)) (justify {just_r})))',
                 f'    (property "Value" "{c["value"]}" (at {q(x + vx)} {q(y + vy)} 0) (effects (font (size 1.27 1.27)) (justify {just_v}){hv}))',
                 f'    (property "Footprint" "{c["fp"]}" (at {q(x)} {q(y)} 0) (effects (font (size 1.27 1.27)) (hide yes)))',
                 f'    (property "Datasheet" "~" (at {q(x)} {q(y)} 0) (effects (font (size 1.27 1.27)) (hide yes)))',
                 f'    (property "Description" "{c["desc"].replace(chr(34), "")}" (at {q(x)} {q(y)} 0) (effects (font (size 1.27 1.27)) (hide yes)))']
        for num in unit_pins:
            lines.append(f'    (pin "{num}" (uuid "{self.u()}"))')
        lines.append(f'    (instances (project "{PROJECT}" (path "/{ROOT_UUID}" (reference "{ref}") (unit {unit}))))')
        lines.append('  )')
        return "\n".join(lines)

    def write(self, path, title):
        out = [f'(kicad_sch (version 20231120) (generator "btpedal_gen") (generator_version "8.0")', f'  (uuid "{ROOT_UUID}")', '  (paper "A2")',
               f'  (title_block (title "{title}") (date "2026-12-28") (rev "v1") (company "BT pedal project") (comment 1 "Generated by hardware/tools/gen_schematic.py from btpedal_netlist.py") (comment 2 "GND is the only ground; Seed3 AGND (pin 20) and DGND (pin 40) are both on it") (comment 3 "See hardware/ANALOG.md, POWER.md, PINMAP.md"))',
               '  (lib_symbols']
        for lib_id, (blk, pins) in LIBSYMS.items():
            out.append("    " + blk.replace("\n", "\n    "))
        out.append('  )')
        J = self.junctions()
        # also split wires at any pin end that lies on a wire interior (pins only connect at wire ends)
        self.split_wires(J | set((x, y) for (x, y, d) in self.pinpos.values()))
        for p in sorted(J):
            out.append(f'  (junction (at {q(p[0])} {q(p[1])}) (diameter 0) (color 0 0 0 0) (uuid "{self.u()}"))')
        for (x1, y1, x2, y2) in self.wires:
            out.append(f'  (wire (pts (xy {x1} {y1}) (xy {x2} {y2})) (stroke (width 0) (type default)) (uuid "{self.u()}"))')
        out.extend(self.items)
        for ref, insts in self.placed.items():
            for inst in insts:
                out.append(self.emit_symbol(ref, inst))
        out.append(f'  (sheet_instances (path "/" (page "1")))')
        out.append(')')
        with open(path, "w") as f:
            f.write("\n".join(out) + "\n")


# ------------------------------------------------------------------ the drawing
S = Sch()


def hline_node(ref, pin, y_rail):
    """vertical wire from a pin up/down to a rail at y_rail (x of the pin)."""
    px, py, _ = S.pin(ref, pin)
    S.wire((px, py), (px, y_rail))
    S.used_pins.add((ref, pin))


def flag_up(x, y):
    S.wire((x, y), (x, y - 2.54))
    S.pwr_flag(x, y - 2.54)


# ===================================================================== POWER
S.text("POWER   (POWER.md)", 15, 20, 4, True)
S.box(12, 12, 262, 101)
RY = 42.54                      # +9V / +5V rail y
S.place("J4", 22, 40, 0)                         # pin1 centre (37.46), pin3 switch (40), pin2 sleeve (42.54), all at x 29.62
S.place("D1", 50, RY, 180)                       # A (pin2) left 46.19, K (pin1) right 53.81
S.place("C2", 38, 54, 0)                         # +9V_RAW
S.place("C1", 62, 54, 0)
S.place("C3", 76, 54, 0)
S.place("U4", 92, RY, 0)                         # IN 84.38, OUT 99.62, GND (92, 50.16)
S.place("D2", 92, 31, 0)                         # K (pin1) left 88.19, A (pin2) right 95.81
S.place("C4", 112, 54, 0)
S.place("C5", 124, 54, 0)
S.place("FB2", 140, RY, 90)                      # pin1 left 136.19, pin2 right 143.81
S.place("D3", 158, RY, 180)                      # A left 154.19, K right 161.81
S.place("C6", 172, 54, 0)
S.place("C7", 184, 54, 0)
RY2 = 78
S.place("FB1", 140, RY2, 90)
S.place("C8", 158, 90, 0)
S.place("C9", 170, 90, 0)
S.place("C12", 214, 54, 0)
S.place("C13", 226, 54, 0)
S.place("C14", 238, 54, 0)
S.place("C10", 214, 90, 0)
S.place("C11", 226, 90, 0)

S.connect(("J4", "2"), ("D1", "2"))              # +9V_RAW, y = RY
S.stub("J4", "1")                                # GND (centre pin)
S.stub("J4", "3")                                # NC
hline_node("C2", "1", RY)
S.wire(S.pin("D1", "1")[:2], S.pin("U4", "1")[:2]); S.used_pins.update([("D1", "1"), ("U4", "1")])
hline_node("C1", "1", RY); hline_node("C3", "1", RY)
S.wire(S.pin("U4", "3")[:2], S.pin("FB2", "1")[:2]); S.used_pins.update([("U4", "3"), ("FB2", "1")])
hline_node("C4", "1", RY); hline_node("C5", "1", RY)
S.stub("U4", "2")
k = S.pin("D2", "1"); a = S.pin("D2", "2")
S.wire(k[:2], (80, k[1]), (80, RY))                              # K to +9V rail
S.wire(a[:2], (104, a[1]), (104, RY))                            # A to +5V rail
S.used_pins.update([("D2", "1"), ("D2", "2")])
S.connect(("FB2", "2"), ("D3", "2"))
d3k = S.pin("D3", "1")
S.wire(d3k[:2], (196, RY)); S.used_pins.add(("D3", "1"))
hline_node("C6", "1", RY); hline_node("C7", "1", RY)
S.label("ESP_5V", 196, RY, 0)
flag_up(178, RY)
# +9V -> FB1 -> SEED_VIN (feed taken from the +9V rail between C1 and C3, routed under the regulator)
f1 = S.pin("FB1", "1")
S.wire((69, RY), (69, RY2), f1[:2]); S.used_pins.add(("FB1", "1"))
f1o = S.pin("FB1", "2")
S.wire(f1o[:2], (196, RY2)); S.used_pins.add(("FB1", "2"))
hline_node("C8", "1", RY2); hline_node("C9", "1", RY2)
S.label("SEED_VIN", 196, RY2, 0)
flag_up(164, RY2)
flag_up(57, RY)                                                  # +9V
S.wire((72.39, RY), (72.39, RY - 2.54)); S.power("+9V", 72.39, RY - 2.54)
S.wire((107.95, RY), (107.95, RY - 2.54)); S.power("+5V", 107.95, RY - 2.54)
S.wire((148.59, RY), (148.59, RY - 2.54)); S.label("5V_FB", 148.59, RY - 2.54, 90)
S.wire((40.64, RY), (40.64, RY - 2.54)); S.label("+9V_RAW", 40.64, RY - 2.54, 90)
# GND flag on C1's ground
gx, gy, _ = S.pin("C1", "2")
S.wire((gx, gy), (gx, gy + 2.54), (gx + 5, gy + 2.54))
S.pwr_flag(gx + 5, gy + 2.54, 180)
S.power("GND", gx, gy + 2.54)
S.used_pins.add(("C1", "2"))
for ref in ("C2", "C3", "C4", "C5", "C6", "C7", "C8", "C9", "C10", "C11", "C12", "C13", "C14"):
    S.stub(ref, "2")
for ref in ("C10", "C11", "C12", "C13", "C14"):
    S.stub(ref, "1")
S.text("+9V rail 8.6 V", 60, RY - 2, 1.5)
S.text("+5V", 108, RY - 2, 1.5)
S.text("ESP32 '5V' pin 4.7 V", 164, RY - 2, 1.5)
S.text("Seed3 VIN 8.5 V", 150, RY2 - 2, 1.5)
S.text("C12-C14 live at the TL072s; C10/C11 at the OLED header", 204, 72, 1.5)
S.text("DC-099: centre pin = GND, sleeve = +9 V (centre-negative). D1 blocks a reversed plug.", 15, 99, 1.5)

# ===================================================================== SEED3
S.text("SEED3   (PINMAP.md v1)", 290, 108, 4, True)
S.box(268, 100, 404, 262)
S.place("A1", 335, 180, 0)
for num in map(str, range(1, 41)):
    S.stub("A1", num, 2.54, kind="label" if C["A1"]["pins"][num] == "SEED_VIN" else "auto")
S.text("pins 13, 28-37: free (no-connect).  AGND(20) and DGND(40) both on GND.", 270, 258, 1.5)

# ===================================================================== ANALOG IN
S.text("ANALOG IN:  jack -> TLC2272 x1.21 (TL072 fallback) -> clamps -> Seed3 pin 16   (ANALOG.md)", 15, 110, 4, True)
S.box(12, 103, 262, 178)
YI = 132.54                                      # signal row
S.place("J1", 24, YI, 0)                         # T (29.08, YI), S (29.08, YI-2.54)
S.place("R31", 36, 146, 0)                       # tip bleed: pin1 top 142.19 -> tip node; pin2 bottom 149.81 -> GND
S.place("C20", 44, YI, 90)                       # 40.19 / 47.81
S.place("R3", 56, 146, 0)                        # pin1 top 142.19 -> node; pin2 bottom 149.81 -> VBIAS_IN
S.place("R4", 68, YI, 90)                        # 64.19 / 71.81
S.place("U1", 96.52, 135.08, 0, unit=1)          # + (88.9, 132.54)  - (88.9, 137.62)  out (104.14, 135.08)
S.place("R5", 96.52, 150, 270)                   # pin2 (FB) left 92.71, pin1 (OUTA) right 100.33
S.place("R6", 88.9, 158, 0)                      # pin1 top 154.19 -> FB node; pin2 bottom 161.81 -> VBIAS_IN
S.place("C22", 120, 135.08, 90)                  # pin1 (+) left 116.19, pin2 right 123.81
S.place("R7", 136, 135.08, 90)                   # 132.19 / 139.81
S.place("R8", 152, 150, 0)                       # pin1 top 146.19 -> node; pin2 -> VMID
S.place("D4", 166, 124, 270)                     # A (pin2) bottom 127.81 -> node; K top 120.19 -> 3V3A
S.place("D5", 166, 148, 270)                     # K (pin1) top 144.19 -> node; A bottom 151.81 -> GND
S.place("R16", 204, 128, 0)                      # 3V3A top, VMID bottom (131.81)
S.place("R17", 204, 148, 0)
S.place("C27", 218, 148, 0)
S.place("R13", 244, 146, 0)

S.connect(("J1", "T"), ("C20", "1"))
S.stub("J1", "S")
S.connect(("C20", "2"), ("R4", "1"))
hline_node("R31", "1", YI)
S.stub("R31", "2")
hline_node("R3", "1", YI)
S.stub("R3", "2")
S.connect(("R4", "2"), ("U1", "3"))
m = S.pin("U1", "2"); o = S.pin("U1", "1")
S.wire(m[:2], (88.9, 150), S.pin("R5", "2")[:2])                 # FB node
S.wire(S.pin("R5", "1")[:2], (107.95, 150), (107.95, 135.08))    # OUTA back to output wire
S.wire(o[:2], S.pin("C22", "1")[:2])
S.used_pins.update([("U1", "2"), ("U1", "1"), ("R5", "1"), ("R5", "2"), ("C22", "1")])
hline_node("R6", "1", 150)
S.stub("R6", "2")
S.connect(("C22", "2"), ("R7", "1"))
NODE_Y = 135.08
S.wire(S.pin("R7", "2")[:2], (190, NODE_Y)); S.used_pins.add(("R7", "2"))
S.label("SEED_IN_L", 190, NODE_Y, 0)
hline_node("R8", "1", NODE_Y); hline_node("D4", "2", NODE_Y); hline_node("D5", "1", NODE_Y)
S.stub("D4", "1"); S.stub("D5", "2")
S.stub("R8", "2", kind="label")
S.connect(("R16", "2"), ("R17", "1"))
S.stub("R16", "1"); S.stub("R17", "2")
S.wire((204, 136), (218, 136), S.pin("C27", "1")[:2]); S.used_pins.add(("C27", "1"))
S.wire((218, 136), (226, 136)); S.label("VMID", 226, 136, 0)
S.stub("C27", "2")
S.stub("R13", "1"); S.stub("R13", "2")
S.text("1 V peak in -> 1.16 V peak at pin 16 (-3.8 dBFS).  Omit R6 for unity gain.", 15, 174, 1.5)
S.text("C22 '+' toward U1 (5.2 V).  Seed pin node sits at 1.65 V (VMID).", 128, 174, 1.5)

# ===================================================================== BIAS
S.text("BIAS:  VBIAS_IN 5.15 V (buffered, U1B)     VBIAS_OUT 4.3 V (divider only)", 15, 192, 4, True)
S.box(12, 184, 262, 241)
S.place("R1", 30, 204, 0)                        # pin1 top 200.19 -> +9V; pin2 207.81
S.place("R26", 30, 216, 0)                       # pin1 212.19, pin2 219.81 -> VDIV_IN node y 222
S.place("R2", 46, 228, 0)                        # pin1 224.19 (node), pin2 231.81 GND
S.place("C15", 58, 228, 0)
S.place("U1", 96.52, 219.46, 0, unit=2)          # + pin5 (88.9, 216.92)  - pin6 (88.9, 222.0)  out pin7 (104.14, 219.46)
S.place("R14", 160, 204, 0)                      # pin1 +9V top; pin2 207.81 -> node y 210
S.place("R15", 160, 216, 0)                      # pin1 212.19 -> node; pin2 GND
S.place("C26", 176, 216, 0)
S.connect(("R1", "2"), ("R26", "1"))
S.stub("R1", "1")
S.wire(S.pin("R26", "2")[:2], (30, 222), (46, 222), S.pin("R2", "1")[:2])
S.wire((46, 222), (58, 222), S.pin("C15", "1")[:2])
S.wire((58, 222), (74, 222), (74, 216.92), S.pin("U1", "5")[:2])
S.used_pins.update([("R26", "2"), ("R2", "1"), ("C15", "1"), ("U1", "5")])
S.label("VDIV_IN", 66, 222, 0)
S.stub("R2", "2"); S.stub("C15", "2")
p6 = S.pin("U1", "6"); p7 = S.pin("U1", "7")
S.wire(p6[:2], (84, p6[1]), (84, 230), (108, 230), (108, p7[1]), p7[:2])
S.wire(p7[:2], (118, p7[1]))
S.used_pins.update([("U1", "6"), ("U1", "7")])
S.label("VBIAS_IN", 118, p7[1], 0)
S.connect(("R14", "2"), ("R15", "1"))
S.stub("R14", "1"); S.stub("R15", "2"); S.stub("C26", "2")
S.wire((160, 210), (176, 210), S.pin("C26", "1")[:2])
S.wire((176, 210), (188, 210)); S.used_pins.add(("C26", "1"))
S.label("VBIAS_OUT", 188, 210, 0)
S.text("R1+R26 = 14.7k;  8.6 V x 22/(14.7+22) = 5.15 V;  C15: fc 0.18 Hz", 15, 239.5, 1.5)
S.text("22k/22k -> 4.3 V. No buffer: the inverting stages' + inputs draw no current.", 128, 239.5, 1.5)

# ===================================================================== ANALOG OUT L / R
def out_stage(yb, cc, r9, r10, r11, c25, r12, jack, unit, seed_net, title):
    S.text(title, 15, yb - 19, 4, True)
    S.box(12, yb - 24, 262, yb + 32)
    YS = yb + 5.08                              # op-amp output row
    S.place(cc, 36, yb + 7.62, 270)             # pin2 (SEED_OUT) left 32.19, pin1 (+, OIN) right 39.81 ; row = minus-input row
    S.place(r9, 56, yb + 7.62, 90)              # pin1 left 52.19, pin2 right 59.81
    S.place("U2", 96.52, YS, 0, unit=unit)      # - at (88.9, yb+7.62), + at (88.9, yb+2.54), out (104.14, YS)
    S.place(r10, 96.52, yb - 6, 90)             # pin1 left 92.71 (INN), pin2 right 100.33 (OUTB)
    S.place(r11, 124, YS, 90)                   # 120.19 / 127.81
    S.place(c25, 140, YS, 90)                   # pin1 (+) left 136.19, pin2 right 143.81
    S.place(r12, 156, yb + 18, 0)
    S.place(jack, 182, YS, 0, mirror="y")       # T at (176.92, YS), S at (176.92, YS-2.54)
    minus = ("U2", "2") if unit == 1 else ("U2", "6")
    plus = ("U2", "3") if unit == 1 else ("U2", "5")
    outp = ("U2", "1") if unit == 1 else ("U2", "7")
    S.wire(S.pin(cc, "2")[:2], (24, yb + 7.62)); S.used_pins.add((cc, "2"))
    S.label(seed_net, 24, yb + 7.62, 180)
    S.connect((cc, "1"), (r9, "1"))
    S.connect((r9, "2"), minus)
    S.stub(*plus)                                # VBIAS_OUT label
    o = S.pin(*outp); mm = S.pin(*minus)
    for part in (r10,):
        a1 = S.pin(part, "1"); b1 = S.pin(part, "2")
        S.wire(a1[:2], (84, a1[1]), (84, mm[1]), mm[:2])
        S.wire(b1[:2], (108, b1[1]), (108, o[1]))
        S.used_pins.update([(part, "1"), (part, "2")])
    S.wire(o[:2], S.pin(r11, "1")[:2]); S.used_pins.update([outp, (r11, "1"), minus])
    S.connect((r11, "2"), (c25, "1"))
    S.wire(S.pin(c25, "2")[:2], S.pin(jack, "T")[:2]); S.used_pins.update([(c25, "2"), (jack, "T")])
    hline_node(r12, "1", YS)
    S.stub(r12, "2")
    S.stub(jack, "S")


out_stage(268, "C23", "R9", "R10", "R11", "C25", "R12", "J2", 1, "SEED_OUT_L", "ANALOG OUT L:  Seed3 pin 18 -> TL072 x(-1) -> 100R -> 10u -> jack")
out_stage(326, "C32", "R27", "R28", "R29", "C34", "R30", "J3", 2, "SEED_OUT_R", "ANALOG OUT R (optional stereo):  Seed3 pin 19 -> jack, same circuit")
S.text("C23/C25 '+' toward U2 (4.3 V).  R11 100R (1k on hand works, -0.8 dB into 10k).  Drives 10k || 500 pF.", 15, 298.5, 1.5)
S.text("Leave out C32, C34, R27-R30 and J3 for a mono pedal.", 15, 356.5, 1.5)

S.text("TL072 power pins (U1, U2) - C13/C14 100 nF film across pins 8-4", 15, 367, 2.5, True)
S.box(12, 361, 262, 400)
S.place("U1", 40, 384, 0, unit=3)
S.place("U2", 80, 384, 0, unit=3)
for u in ("U1", "U2"):
    S.stub(u, "8"); S.stub(u, "4")

# ===================================================================== CONTROLS
S.text("CONTROLS", 420, 20, 4, True)
S.box(412, 12, 580, 241)
for i in range(1, 5):
    rv = f"RV{i}"; cc = f"C{27 + i}"
    x = 446 + (i - 1) * 34
    S.place(rv, x, 40, 180)                      # pin3 top (36.19) -> 3V3A, pin1 bottom (43.81) -> GND, wiper left (x-3.81, 40)
    S.place(cc, x - 14, 50, 0)                   # pin1 top 46.19
    S.stub(rv, "3"); S.stub(rv, "1")
    w = S.pin(rv, "2")
    S.wire(w[:2], (x - 14, 40), S.pin(cc, "1")[:2])
    S.wire((x - 14, 40), (x - 22, 40))
    S.used_pins.update([(rv, "2"), (cc, "1")])
    S.label(f"KNOB{i}", x - 22, 40, 180)
    S.stub(cc, "2")
S.text("Pot lug 3 (clockwise end) -> 3V3A, lug 1 -> GND, lug 2 (wiper) -> Seed3 A0..A3.  100 nF at each wiper.", 416, 64, 1.5)
S.place("SW1", 440, 84, 0)
S.place("SW2", 440, 96, 0)
S.place("ENC1", 510, 90, 0)
for sw in ("SW1", "SW2"):
    S.stub(sw, "1", 5.08); S.stub(sw, "2", 5.08)
for p in ("A", "B", "C", "S1", "S2"):
    S.stub("ENC1", p, 5.08)
S.text("Footswitches / encoder close to GND; the Seed3's internal pull-ups do the rest.", 416, 110, 1.5)
S.place("R18", 444, 126, 90)                     # pin1 left (LED1), pin2 right
S.place("D6", 466, 126, 180)                     # A (pin2) left 462.19, K right 469.81
S.place("R19", 444, 140, 90)
S.place("D7", 466, 140, 180)
for r, d in (("R18", "D6"), ("R19", "D7")):
    S.stub(r, "1")
    S.connect((r, "2"), (d, "2"))
    S.stub(d, "1")
S.text("LEDs: red 680R / blue 220R = 2 mA each from the GPIO (1k on hand: 1.3 mA / 0.45 mA - works, dim).", 416, 152, 1.5)
# TRS expression / switch jack
S.place("J5", 436, 184, 0)                       # S (441.08, 181.46)  R (441.08, 184)  T (441.08, 186.54)
S.place("R22", 462, 186.54, 90)                  # 458.19 / 465.81
S.place("R23", 480, 197.81, 180)                 # pin2 top (480, 194.0) -> tip node; pin1 bottom (480, 201.62) -> 3V3A
S.place("C16", 496, 197.81, 0)                   # pin1 top 194.0, pin2 bottom 201.62
S.place("R24", 524, 213.81, 180)                 # pin2 top (524, 210) on ring row; pin1 bottom 217.62 -> 3V3A
S.place("R25", 540, 210, 90)                     # 536.19 / 543.81
S.place("C17", 556, 221.81, 0)                   # pin1 top 218.0
# sleeve: label GND to the right-up
S.wire(S.pin("J5", "S")[:2], (446, 181.46), (446, 176)); S.label("GND", 446, 176, 90); S.used_pins.add(("J5", "S"))
# tip row
S.connect(("J5", "T"), ("R22", "1"))
S.wire(S.pin("R22", "2")[:2], (496, 186.54), (496, 194.0)); S.used_pins.update([("R22", "2"), ("C16", "1")])
S.wire((480, 186.54), (480, 194.0)); S.used_pins.add(("R23", "2"))
S.wire((496, 186.54), (506, 186.54)); S.label("EXP_TIP", 506, 186.54, 0)
S.stub("R23", "1", kind="label"); S.stub("C16", "2")
# ring row: right along y 184 past the tip network, down to 210
S.wire(S.pin("J5", "R")[:2], (520, 184), (520, 210), S.pin("R25", "1")[:2]); S.used_pins.update([("J5", "R"), ("R25", "1")])
S.used_pins.add(("R24", "2"))                    # its pin lands on the ring row (junction)
S.stub("R24", "1", kind="label")
S.wire(S.pin("R25", "2")[:2], (556, 210), (556, 218.0)); S.used_pins.update([("R25", "2"), ("C17", "1")])
S.wire((556, 210), (566, 210)); S.label("EXP_RING", 566, 210, 0)
S.stub("C17", "2")
S.text("TRS: tip = expression wiper / ext. switch A (pull-up 1M);  ring = 3V3A via 1k, sensed on A5 (= switch B);  sleeve = GND", 416, 233, 1.5)
S.text("Nothing plugged: ring 3.3 V.  TS plug: ring 0 V.  10k expression pedal: ring 3.0 V, tip 0..ring.", 416, 238.5, 1.5)
S.text("OLED 2.42in SSD1309, 4-wire SPI, VCC from Seed3 3V3D (check the header order on the module)", 416, 250, 2.0, True)
S.box(412, 244, 580, 292)
S.place("J6", 480, 272, 0)
for n in map(str, range(1, 8)):
    S.stub("J6", n)

# ===================================================================== ESP32
S.text("ESP32-C3 SUPER MINI  (BLE bridge, PROTOCOL.md)", 416, 302, 4, True)
S.box(412, 296, 580, 362)
S.place("A2", 500, 332, 0)
g4 = S.pin("A2", "4"); g5 = S.pin("A2", "9")
S.place("R20", 454, g4[1], 90)                   # pin1 left (UART_TX) 450.19, pin2 right 457.81 -> GPIO4
S.place("R21", 546, g5[1], 90)                   # pin1 left 542.19 <- GPIO5, pin2 right -> UART_RX
S.connect(("R20", "2"), ("A2", "4")); S.stub("R20", "1")
S.connect(("R21", "1"), ("A2", "9")); S.stub("R21", "2")
for n, net in C["A2"]["pins"].items():
    if (("A2", n)) not in S.used_pins:
        S.stub("A2", n, kind="label" if net == "ESP_5V" else "auto")
S.text("Seed3 D13 (TX) -> 1k -> GPIO4 (RX).   GPIO5 (TX) -> 1k -> Seed3 D14 (RX).   UART1, 115200 8N1.  ROM boot log stays on GPIO21.", 416, 359, 1.5)

S.auto_stubs()
os.makedirs(OUTDIR, exist_ok=True)
S.write(os.path.join(OUTDIR, f"{PROJECT}.kicad_sch"), "BT pedal - Daisy Seed3 + ESP32-C3 Bluetooth guitar pedal")

pro = """{
  "board": {"design_settings": {"defaults": {}, "rules": {}}, "layer_presets": [], "viewports": []},
  "boards": [], "cvpcb": {"equivalence_files": []},
  "libraries": {"pinned_footprint_libs": [], "pinned_symbol_libs": []},
  "meta": {"filename": "%s.kicad_pro", "version": 1},
  "net_settings": {"classes": [{"bus_width": 12, "clearance": 0.2, "diff_pair_gap": 0.25, "diff_pair_via_gap": 0.25, "diff_pair_width": 0.2, "line_style": 0, "microvia_diameter": 0.3, "microvia_drill": 0.1, "name": "Default", "pcb_color": "rgba(0, 0, 0, 0.000)", "schematic_color": "rgba(0, 0, 0, 0.000)", "track_width": 0.25, "via_diameter": 0.8, "via_drill": 0.4, "wire_width": 6}], "meta": {"version": 3}, "net_colors": null, "netclass_assignments": null, "netclass_patterns": []},
  "pcbnew": {"last_paths": {}, "page_layout_descr_file": ""},
  "schematic": {"annotate_start_num": 0, "bom_fmt_presets": [], "bom_fmt_settings": {"field_delimiter": ",", "keep_line_breaks": false, "keep_tabs": false, "name": "CSV", "ref_delimiter": ",", "ref_range_delimiter": "", "string_delimiter": "\\""}, "bom_presets": [], "bom_settings": {"exclude_dnp": false, "fields_ordered": [], "filter_string": "", "group_symbols": true, "name": "", "sort_asc": true, "sort_field": "Reference"},
    "drawing": {"default_line_thickness": 6.0, "default_text_size": 50.0, "field_names": [], "intersheets_ref_own_page": false, "intersheets_ref_prefix": "", "intersheets_ref_short": false, "intersheets_ref_show": false, "intersheets_ref_suffix": "", "junction_size_choice": 3, "label_size_ratio": 0.375, "pin_symbol_size": 25.0, "text_offset_ratio": 0.15},
    "legacy_lib_dir": "", "legacy_lib_list": [], "meta": {"version": 1}, "net_format_name": "", "page_layout_descr_file": "", "plot_directory": "", "spice_current_sheet_as_root": false, "spice_external_command": "spice \\"%%I\\"", "spice_model_current_sheet_as_root": true, "spice_save_all_currents": false, "spice_save_all_dissipations": false, "spice_save_all_voltages": false, "subpart_first_id": 65, "subpart_id_separator": 0},
  "sheets": [["%s", "Root"]], "text_variables": {}
}
""" % (PROJECT, ROOT_UUID)
with open(os.path.join(OUTDIR, f"{PROJECT}.kicad_pro"), "w") as f:
    f.write(pro)

# custom symbol library for Ben's KiCad (so the two btpedal:* symbols are editable, not only embedded)
lib = ['(kicad_symbol_lib (version 20231120) (generator "btpedal_gen") (generator_version "8.0")']
for lib_id, (blk, pins) in LIBSYMS.items():
    if lib_id.startswith("btpedal:"):
        lib.append("  " + blk.replace(f'(symbol "{lib_id}"', f'(symbol "{lib_id.split(":")[1]}"', 1).replace("\n", "\n  "))
lib.append(")")
with open(os.path.join(OUTDIR, "btpedal.kicad_sym"), "w") as f:
    f.write("\n".join(lib) + "\n")
with open(os.path.join(OUTDIR, "sym-lib-table"), "w") as f:
    f.write('(sym_lib_table (version 7)\n  (lib (name "btpedal")(type "KiCad")(uri "${KIPRJMOD}/btpedal.kicad_sym")(options "")(descr "BT pedal custom symbols"))\n)\n')
print("wrote", OUTDIR)
