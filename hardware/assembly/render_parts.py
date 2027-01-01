#!/usr/bin/env python3
"""Small 'what the part looks like' pictures for the step viewer — one SVG template per part
kind, filled with the step's real markings (band colours, cap codes, printed values, lug names).

    picture(kind, **kw) -> (svg_string, caption, recognise)   viewBox 0 0 160 120 (CSS ~160x120 px)

Kinds: R, CC, CF, CE, D35, D41, FB, U4, TL072, jumper, wire, A1, A2, J6, RV, ENC1, SW, LED, TS, TRS, DC
Shared with nothing else; render_breadboard supplies bands5()/BAND/HUMAN_BAND so the colours are the
same ones printed in the step text.
"""
import html, sys, os
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from render_breadboard import bands5, BAND, HUMAN_BAND, WIRE_COLORS

BG = '<rect x="0" y="0" width="160" height="120" rx="10" fill="#f7f5ef"/>'
HL = "#ffb703"          # highlight colour


def svg(body):
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 120" width="160" height="120" font-family="Helvetica, Arial, sans-serif">{BG}{body}</svg>'


def text(x, y, s, size=10, anchor="middle", weight="normal", fill="#222"):
    return f'<text x="{x}" y="{y}" font-size="{size}" text-anchor="{anchor}" font-weight="{weight}" fill="{fill}">{html.escape(str(s))}</text>'


def ohms_label(v):
    return v.replace("R", " Ω") if v.endswith("R") else v + "Ω"


def cap_code(v):
    """100n -> 104, 10n -> 103, 1n -> 102, 22p -> 22, 1u -> 105"""
    u = v[-1]
    num = float(v[:-1])
    pf = num * {"p": 1, "n": 1e3, "u": 1e6}[u]
    if pf < 100:
        return f"{pf:.0f}"
    e = 0
    while pf >= 100:
        pf /= 10; e += 1
    return f"{pf:.0f}{e}"


def cap_human(v):
    return {"p": "pF", "n": "nF", "u": "µF"}[v[-1]].join([v[:-1], ""])


# ----------------------------------------------------------------------------- two-lead parts
def resistor(value):
    b = bands5(value)
    body = ['<line x1="12" y1="60" x2="148" y2="60" stroke="#888" stroke-width="3"/>',
            '<rect x="40" y="46" width="80" height="28" rx="12" fill="#e8d3a2" stroke="#8a7a52"/>']
    xs = [52, 64, 76, 88, 106]
    for x, c in zip(xs, b):
        body.append(f'<rect x="{x - 3}" y="46" width="7" height="28" fill="{BAND[c]}"/>')
    body.append(text(80, 96, ohms_label(value), 12, weight="bold"))
    body.append(text(80, 110, "-".join(HUMAN_BAND[c] for c in b[:4]) + "-brown", 8, fill="#555"))
    cap = f"{ohms_label(value)} · {'-'.join(HUMAN_BAND[c] for c in b[:4])}-brown"
    return svg("".join(body)), cap, "Five bands: read from the end where the first band sits closest to the edge; the lone brown band at the other end is the 1 % tolerance. Measure with the meter to be sure."


def ceramic(value):
    code = cap_code(value)
    body = ['<line x1="66" y1="80" x2="66" y2="112" stroke="#888" stroke-width="3"/><line x1="94" y1="80" x2="94" y2="112" stroke="#888" stroke-width="3"/>',
            '<ellipse cx="80" cy="58" rx="34" ry="30" fill="#e9a23b" stroke="#8a5a1a" stroke-width="1.5"/>',
            text(80, 63, code, 16, weight="bold", fill="#3b2a10")]
    return svg("".join(body)), f"{cap_human(value)} ceramic · printed “{code}”", "The 3-digit code is picofarads with a multiplier: 104 = 100 nF, 103 = 10 nF, 102 = 1 nF — one digit apart, so read the print, not the colour."


def film(value):
    code = cap_code(value)
    body = ['<line x1="62" y1="86" x2="62" y2="112" stroke="#888" stroke-width="3"/><line x1="98" y1="86" x2="98" y2="112" stroke="#888" stroke-width="3"/>',
            '<rect x="40" y="30" width="80" height="56" rx="6" fill="#c0392b" stroke="#6b1d14" stroke-width="1.5"/>',
            text(80, 55, code, 15, weight="bold", fill="#fff"), text(80, 72, "63V", 9, fill="#fbd")]
    return svg("".join(body)), f"{cap_human(value)} film (box) · printed “{code}”", "Rectangular box, legs 5 mm apart, no polarity. Same 3-digit code as ceramics (104 = 100 nF, 105 = 1 µF)."


def electrolytic(value):
    uf, volt = value.split("/")
    label = f"{uf.replace('u', 'µ')}F"
    body = ['<line x1="66" y1="96" x2="66" y2="118" stroke="#888" stroke-width="3"/>',           # long leg (+)
            '<line x1="94" y1="96" x2="94" y2="106" stroke="#888" stroke-width="3"/>',           # short leg (-)
            '<rect x="46" y="18" width="68" height="78" rx="8" fill="#223a8c" stroke="#111"/>',
            '<rect x="96" y="18" width="14" height="78" fill="#cfd3dc"/>',
            text(103, 60, "−", 14, weight="bold", fill="#223a8c"),
            text(72, 50, label, 13, weight="bold", fill="#fff"), text(72, 68, volt, 11, fill="#dde"),
            text(66, 112, "+ long", 8, fill="#d62728", weight="bold")]
    return svg("".join(body)), f"{label} {volt} electrolytic · long leg = +", "10 µF and 100 µF cans look alike — read the print. The grey stripe marks −; the longer leg is +."


def diode(kind):
    if kind == "D41":
        body = ['<line x1="12" y1="60" x2="148" y2="60" stroke="#888" stroke-width="3"/>',
                '<rect x="44" y="46" width="72" height="28" rx="6" fill="#222" stroke="#000"/>',
                '<rect x="50" y="46" width="9" height="28" fill="#ddd"/>',
                text(84, 64, "1N5817", 10, fill="#fff")]
        name, rec = "1N5817 Schottky · band = cathode", "The bigger, black one with a thick grey/white band. Band end = cathode (pin 1 in the steps)."
    else:
        body = ['<line x1="12" y1="60" x2="148" y2="60" stroke="#888" stroke-width="3"/>',
                '<rect x="54" y="49" width="52" height="22" rx="8" fill="#f0a35a" stroke="#a65" fill-opacity="0.9"/>',
                '<rect x="60" y="49" width="5" height="22" fill="#111"/>',
                text(84, 63, "4148", 8, fill="#431")]
        name, rec = "1N4148 · band = cathode", "The small glass one, orange/red inside, with a thin black band. Band end = cathode (pin 1 in the steps)."
    bx = 54 if kind == "D41" else 62
    body.append(f'<path d="M{bx} 30 L{bx} 42" stroke="#d62728" stroke-width="2"/><path d="M{bx - 4} 38 L{bx} 44 L{bx + 4} 38" fill="none" stroke="#d62728" stroke-width="2"/>')
    body.append(text(bx, 26, "band (cathode)", 8, fill="#d62728", weight="bold"))
    return svg("".join(body)), name, rec


def ferrite():
    body = ['<line x1="12" y1="60" x2="148" y2="60" stroke="#888" stroke-width="3"/>',
            '<rect x="52" y="48" width="56" height="24" rx="12" fill="#6d6d6d" stroke="#333"/>',
            text(80, 96, "ferrite bead", 10, weight="bold")]
    return svg("".join(body)), "ferrite bead on a wire (76 Ω @ 100 MHz) · no bands, no polarity", "Looks like a plain grey resistor with no colour bands. Any way round."


# ----------------------------------------------------------------------------- ICs / modules
def to220():
    body = ['<rect x="52" y="10" width="56" height="30" fill="#9aa5b1" stroke="#555"/><circle cx="80" cy="22" r="4" fill="#f7f5ef" stroke="#555"/>',
            '<rect x="52" y="40" width="56" height="42" fill="#222" stroke="#000"/>', text(80, 66, "7805", 13, weight="bold", fill="#fff"),
            '<path d="M40 14 h8 v70 h-8 z M112 14 h8 v70 h-8 z" fill="#b8c0c8" stroke="#666"/>']
    for x, lab in ((62, "IN"), (80, "GND"), (98, "OUT")):
        body.append(f'<line x1="{x}" y1="82" x2="{x}" y2="106" stroke="#888" stroke-width="4"/>')
        body.append(text(x, 116, lab, 8, weight="bold"))
    return svg("".join(body)), "7805 · printed face toward you: IN · GND · OUT left→right · heatsink clipped on", "Metal tab at the back. If the print faces you and the legs hang down, the left leg is IN."


def dip8(name="TL072"):
    body = ['<rect x="34" y="34" width="92" height="52" rx="3" fill="#222" stroke="#000"/>',
            '<path d="M34 60 a7 7 0 0 0 14 0 a7 7 0 0 0 -14 0" fill="#f7f5ef"/>',
            '<circle cx="46" cy="76" r="3" fill="#eee"/>', text(86, 64, name, 12, weight="bold", fill="#fff")]
    for i in range(4):
        x = 46 + i * 24
        body.append(f'<rect x="{x - 3}" y="86" width="6" height="12" fill="#999"/><rect x="{x - 3}" y="22" width="6" height="12" fill="#999"/>')
        body.append(text(x, 110, str(i + 1), 8)); body.append(text(x, 18, str(8 - i), 8))
    body.append(text(80, 10, "notch LEFT · pin 1 at the dot", 8, fill="#555"))
    if name == "TLC2272":
        return svg("".join(body)), "TLC2272 · DIP-8 · notch/dot marks pin 1 (U1 only)", "Read the print: U1 is the TLC2272, U2 the TL072 — same package, same notch-left orientation, not interchangeable once both are in. Until the TLC2272 arrives, a TL072 in U1's socket works."
    return svg("".join(body)), f"{name} · DIP-8 · notch/dot marks pin 1", "The TL072s are identical — either one for U2 (and for U1 as the fallback). The half-moon notch (or a dot) marks the pin-1 end."


def jumper(colour, u=True):
    c = WIRE_COLORS.get(colour, "#888")
    stroke = c if colour != "white" else "#ddd"
    if u:
        body = [f'<path d="M40 100 v-50 a40 40 0 0 1 80 0 v50" fill="none" stroke="{stroke}" stroke-width="7" stroke-linecap="round"/>',
                '<line x1="40" y1="100" x2="40" y2="112" stroke="#aaa" stroke-width="3"/><line x1="120" y1="100" x2="120" y2="112" stroke="#aaa" stroke-width="3"/>']
        cap = f"{colour} jumper (U-shaped from the kit, or 22 AWG solid core cut to length)"
    else:
        body = [f'<path d="M16 70 C 50 20, 110 100, 144 50" fill="none" stroke="{stroke}" stroke-width="7" stroke-linecap="round"/>',
                '<line x1="8" y1="76" x2="18" y2="68" stroke="#aaa" stroke-width="3"/><line x1="142" y1="52" x2="152" y2="44" stroke="#aaa" stroke-width="3"/>']
        cap = f"{colour} flying lead, stripped 5 mm each end (solder one end to the panel part)"
    body.append(text(80, 116, colour, 9, fill="#555"))
    return svg("".join(body)), cap, ("Colour is only a convention (red +9 V/+5 V, orange 3V3, black GND, others signals) — any colour works electrically." if colour not in ("red", "black") else "")


def seed3(highlight=None):
    body = ['<rect x="22" y="22" width="124" height="76" rx="4" fill="#2e7d32" stroke="#1b4d1e"/>',
            '<rect x="12" y="50" width="14" height="20" fill="#999" stroke="#555"/>', text(19, 82, "USB-C", 7, fill="#333"),
            '<rect x="60" y="44" width="40" height="30" fill="#111"/>', text(80, 63, "STM32", 7, fill="#aaa")]
    for i in range(20):
        x = 28 + i * 6
        body.append(f'<circle cx="{x}" cy="29" r="1.8" fill="#ddd"/><circle cx="{x}" cy="91" r="1.8" fill="#ddd"/>')
    body.append(f'<circle cx="28" cy="91" r="4" fill="none" stroke="{HL}" stroke-width="2"/>')
    body.append(text(40, 108, "pin 1 (corner by the USB-C)", 8, anchor="start", fill="#555"))
    body.append(text(28, 14, "pins 40…21 →", 7, anchor="start", fill="#555")); body.append(text(146, 116, "pins 1…20 along the bottom row", 7, anchor="end", fill="#555"))
    return svg("".join(body)), "Daisy Seed3 · 2 × 20 pins · USB-C pointing LEFT · pin 1 = corner nearest the USB-C", "Pin 1 is the corner pin next to the USB-C on the row that ends up at the bottom (row h). Never plug or unplug with power on."


def esp32():
    body = ['<rect x="30" y="30" width="100" height="60" rx="4" fill="#1a1a2e" stroke="#000"/>',
            '<rect x="20" y="52" width="14" height="16" fill="#999" stroke="#555"/>', text(27, 80, "USB-C", 7, fill="#333"),
            '<rect x="112" y="36" width="14" height="48" fill="#333" stroke="#777" stroke-dasharray="2 2"/>', text(119, 100, "antenna", 7, fill="#555"),
            '<rect x="62" y="46" width="30" height="28" fill="#444"/>', text(77, 63, "C3", 8, fill="#ccc")]
    for i in range(8):
        x = 40 + i * 9
        body.append(f'<circle cx="{x}" cy="36" r="1.8" fill="#ddd"/><circle cx="{x}" cy="84" r="1.8" fill="#ddd"/>')
    body.append(f'<circle cx="40" cy="84" r="4" fill="none" stroke="{HL}" stroke-width="2"/>')
    body.append(text(40, 112, "5V pin (bottom row, USB end)", 8, anchor="start", fill="#555"))
    return svg("".join(body)), "ESP32-C3 Super Mini · 2 × 8 pins · USB-C LEFT, antenna RIGHT", "Pin order differs between clones: read the silkscreen. Bottom row should start 5V · GND · 3V3 · GPIO4 at the USB end."


def oled(highlight=None):
    names = ["GND", "VCC", "SCK", "SDA", "RES", "DC", "CS"]
    body = ['<rect x="14" y="14" width="132" height="70" rx="3" fill="#1f2a44" stroke="#000"/>',
            '<rect x="22" y="20" width="116" height="52" fill="#0b1020" stroke="#345"/>', text(80, 50, "2.42\" OLED", 10, fill="#9bd")]
    for i, nm in enumerate(names):
        x = 32 + i * 16
        hl = (highlight == nm)
        body.append(f'<rect x="{x - 4}" y="88" width="8" height="12" fill="{HL if hl else "#999"}"/>')
        body.append(text(x, 112, nm, 7, weight="bold" if hl else "normal", fill="#222" if not hl else "#a60"))
    return svg("".join(body)), "OLED module · 7-pin header GND VCC SCK SDA RES DC CS (order varies!)", "Wire by the NAMES printed next to the header, not by position — modules differ. SCK may be printed D0 and SDA D1."


# ----------------------------------------------------------------------------- panel parts
def pot(highlight=None):
    body = ['<rect x="40" y="30" width="80" height="50" rx="8" fill="#5a5a5a" stroke="#222"/>',
            '<rect x="70" y="8" width="20" height="24" fill="#999" stroke="#444"/>', text(80, 20, "shaft", 7, fill="#fff"),
            text(80, 56, "B10K", 10, weight="bold", fill="#eee"), text(80, 22, "back view", 7, fill="#555", anchor="start")]
    for i, x in enumerate((52, 80, 108), 1):
        hl = (highlight == str(i))
        body.append(f'<rect x="{x - 6}" y="80" width="12" height="18" rx="2" fill="{HL if hl else "#c9a227"}" stroke="#664"/>')
        body.append(text(x, 112, f"lug {i}", 8, weight="bold" if hl else "normal"))
    return svg("".join(body)), "16 mm pot B10K · looking at the BACK, shaft toward you, lugs down: 1 · 2 (wiper) · 3", "Lug 1 → GND, 2 (middle) → signal, 3 → 3V3A gives clockwise = more. The three pots from the brief plus the one to buy are all B10K."


def encoder(highlight=None):
    body = ['<rect x="44" y="26" width="72" height="56" rx="6" fill="#6a6a6a" stroke="#222"/>',
            '<rect x="70" y="6" width="20" height="22" fill="#999" stroke="#444"/>', text(80, 56, "EC11", 10, weight="bold", fill="#eee")]
    for nm, x, y in (("A", 56, 84), ("C", 80, 84), ("B", 104, 84), ("S1", 60, 20), ("S2", 100, 20)):
        hl = (highlight == nm)
        yy = y if y > 50 else 10
        body.append(f'<rect x="{x - 5}" y="{yy + (0 if y > 50 else 10)}" width="10" height="12" rx="2" fill="{HL if hl else "#c9a227"}" stroke="#664"/>')
        body.append(text(x, (112 if y > 50 else 8), nm, 8, weight="bold" if hl else "normal"))
    body.append(text(80, 112, "", 8))
    return svg("".join(body)), "EC11 encoder · three lugs A · C (common, middle) · B on one side, S1 · S2 (push switch) on the other", "The side with three lugs is the rotary part; its middle lug is the common. The two lugs opposite are the push switch."


def footswitch(highlight=None):
    body = ['<circle cx="80" cy="40" r="30" fill="#777" stroke="#222"/><circle cx="80" cy="40" r="18" fill="#999" stroke="#333"/>',
            '<rect x="56" y="70" width="48" height="22" fill="#444" stroke="#111"/>', text(80, 114, "2 lugs · either way round", 8, fill="#555")]
    for i, x in enumerate((68, 92), 1):
        hl = (highlight == str(i))
        body.append(f'<rect x="{x - 5}" y="90" width="10" height="12" rx="2" fill="{HL if hl else "#c9a227"}" stroke="#664"/>')
    return svg("".join(body)), "footswitch (SPST momentary) · 2 lugs, either way round", "Meter in beep mode: the two lugs must be open until pressed. If yours has more lugs, find such a pair."


def led(colour, highlight=None):
    c = {"red": "#e53935", "blue": "#1e88e5"}.get(colour, "#999")
    hl_a, hl_k = highlight == "2", highlight == "1"
    body = [f'<path d="M58 60 v-24 a22 22 0 0 1 44 0 v24 z" fill="{c}" fill-opacity="0.85" stroke="#333"/>',
            '<rect x="54" y="60" width="52" height="6" fill="#bbb" stroke="#333"/>',
            f'<line x1="70" y1="66" x2="70" y2="112" stroke="{HL if hl_a else "#888"}" stroke-width="4"/>',
            f'<line x1="90" y1="66" x2="90" y2="98" stroke="{HL if hl_k else "#888"}" stroke-width="4"/>',
            text(70, 118, "+ anode (long)", 7, weight="bold" if hl_a else "normal", fill="#d62728"),
            text(94, 108, "− (short, flat side)", 7, anchor="start", weight="bold" if hl_k else "normal")]
    return svg("".join(body)), f"5 mm {colour} LED · long leg = anode (+), short leg / flat rim = cathode (−)", "If both legs were cut, the flat spot on the rim marks the cathode (−)."


def jack(kind, highlight=None):
    lugs = [("T", "tip", 40), ("S", "sleeve", 100)] if kind == "TS" else [("T", "tip", 30), ("R", "ring", 80), ("S", "sleeve", 130)]
    body = ['<rect x="18" y="28" width="124" height="44" rx="6" fill="#999" stroke="#333"/>',
            '<rect x="4" y="40" width="16" height="20" fill="#666" stroke="#222"/>', text(4, 70, "bushing", 6, fill="#444", anchor="start"),
            text(80, 20, '1/4" ' + kind + " jack", 9, weight="bold")]
    for key, nm, x in lugs:
        hl = (highlight == key)
        body.append(f'<rect x="{x - 6}" y="72" width="12" height="18" rx="2" fill="{HL if hl else "#c9a227"}" stroke="#664"/>')
        body.append(text(x, 104, nm, 8, weight="bold" if hl else "normal"))
    body.append(text(80, 116, "sleeve lug = the one joined to the bushing (meter: 0 Ω)", 6, fill="#555"))
    cap = f'1/4" {kind} jack · lugs: ' + " · ".join(nm for _, nm, _ in lugs)
    return svg("".join(body)), cap, "Find tip/ring/sleeve with a plug inserted and the meter: sleeve ↔ bushing beeps; tip ↔ plug tip beeps."


def dcjack(highlight=None):
    body = ['<rect x="30" y="30" width="100" height="44" rx="4" fill="#222" stroke="#000"/>',
            '<circle cx="42" cy="52" r="10" fill="#555" stroke="#999"/><circle cx="42" cy="52" r="3" fill="#ccc"/>',
            text(80, 20, "DC-099 2.1 mm", 9, weight="bold")]
    for key, nm, x in (("1", "centre pin", 52), ("2", "sleeve", 88), (None, "switch", 124)):
        hl = (highlight == key)
        body.append(f'<rect x="{x - 6}" y="74" width="12" height="16" rx="2" fill="{HL if hl else ("#c9a227" if key else "#bbb")}" stroke="#664"/>')
        body.append(text(x, 102, nm, 7, weight="bold" if hl else "normal"))
    body.append(text(80, 116, "SLEEVE lug = +9 V · CENTRE pin = 0 V", 7, fill="#d62728", weight="bold"))
    return svg("".join(body)), "DC jack · 3 lugs: centre pin, sleeve, switch (leave the switch lug empty)", "Jacks differ: confirm with the meter which lug the plug's outer sleeve touches, and that the wire ends read +9 V red-to-black before mounting."


# ----------------------------------------------------------------------------- dispatcher
def picture(kind, **kw):
    if kind == "R":
        return resistor(kw["value"])
    if kind == "CC":
        return ceramic(kw["value"])
    if kind == "CF":
        return film(kw["value"])
    if kind == "CE":
        return electrolytic(kw["value"])
    if kind in ("D35", "D41"):
        return diode(kind)
    if kind == "FB":
        return ferrite()
    if kind == "U4":
        return to220()
    if kind in ("TL072", "TLC2272"):
        return dip8(kind)
    if kind == "jumper":
        return jumper(kw["colour"], u=True)
    if kind == "wire":
        return jumper(kw["colour"], u=False)
    if kind == "A1":
        return seed3()
    if kind == "A2":
        return esp32()
    if kind == "J6":
        return oled(kw.get("highlight"))
    if kind == "RV":
        return pot(kw.get("highlight"))
    if kind == "ENC1":
        return encoder(kw.get("highlight"))
    if kind == "SW":
        return footswitch(kw.get("highlight"))
    if kind == "LED":
        return led(kw.get("colour", "red"), kw.get("highlight"))
    if kind in ("TS", "TRS"):
        return jack(kind, kw.get("highlight"))
    if kind == "DC":
        return dcjack(kw.get("highlight"))
    raise KeyError(kind)


if __name__ == "__main__":
    # contact sheet for a visual check
    tests = [("R", dict(value="1M")), ("R", dict(value="4.7k")), ("CC", dict(value="100n")), ("CF", dict(value="1u")), ("CE", dict(value="100u/25V")),
             ("D41", {}), ("D35", {}), ("FB", {}), ("U4", {}), ("TL072", {}), ("jumper", dict(colour="red")), ("wire", dict(colour="white")),
             ("A1", {}), ("A2", {}), ("J6", dict(highlight="DC")), ("RV", dict(highlight="2")), ("ENC1", dict(highlight="C")), ("SW", dict(highlight="1")),
             ("LED", dict(colour="blue", highlight="2")), ("TS", dict(highlight="S")), ("TRS", dict(highlight="R")), ("DC", dict(highlight="2"))]
    cols = 6
    cells = []
    for i, (k, kw) in enumerate(tests):
        s, cap, rec = picture(k, **kw)
        x, y = (i % cols) * 170, (i // cols) * 150
        inner = s.replace('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 120" width="160" height="120"', f'<svg x="{x}" y="{y}" viewBox="0 0 160 120" width="160" height="120"')
        cells.append(inner + f'<text x="{x + 80}" y="{y + 134}" font-size="7" text-anchor="middle" font-family="Helvetica">{html.escape(cap[:60])}</text>')
    sheet = f'<svg xmlns="http://www.w3.org/2000/svg" width="{cols * 170}" height="{(len(tests) // cols + 1) * 150}"><rect width="100%" height="100%" fill="#fff"/>' + "".join(cells) + "</svg>"
    out = os.path.join("/tmp", "parts_sheet.svg")
    open(out, "w").write(sheet)
    from render_breadboard import png
    print(png(out, target_w=1600, force=True))
