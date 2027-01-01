#!/usr/bin/env python3
"""Checkpoint tables of the breadboard build (stages A–H) as data.

One dict per row:
  where    text of the first column (printed verbatim in ASSEMBLY.md / BREADBOARD.md)
  expect   the number / state you should read
  tol      tolerance or qualifier that follows `expect` in the table ("" if none)
  if_not   what to look at when it is wrong
  mode     DCV | ACV | OHM | CONT | DIODE | DCA | touch | look
  power    "on" | "off" | "usb" (USB only) — what the supply state must be for this row
  probes   list of {"red": point, "black": point-or-None}; None = no diagram (non-locational row).
           black None -> the nearest GND rail of the red point's board/half.
  Points:
     ("col",  board, half, col)        a free hole of that column-half ("t" rows a–e, "b" rows f–j)
     ("rail", board, rail, near_col)   a rail hole ("rt+", "rt-", "rb+", "rb-")
     ("lug",  ref, pin)                the end of the flying wire to that panel-part lug (drawn as a stub)
     ("part", ref)                     a module body (7805 heatsink etc.)

The Markdown table is rendered by table_md(stage); its wording is the published one.
"""

CHECK_HEADER = {"H": "| Probe pair / point | Expect | If not |"}        # others use the default header
DEFAULT_HEADER = "| Where | Expect | If not |"
MODE_BADGE = {"DCV": "DC V 20", "ACV": "AC V 2", "OHM": "Ω 2M", "CONT": "beep (continuity)", "DIODE": "diode",
              "DCA": "A 200 m — meter in series", "touch": "finger", "look": "eyes"}


def row(where, expect, tol, if_not, mode, power, probes):
    return dict(where=where, expect=expect, tol=tol, if_not=if_not, mode=mode, power=power, probes=probes)


def P(red, black=None):
    return {"red": red, "black": black}


J4_RED, J4_BLK = ("lug", "J4", "2"), ("lug", "J4", "1")          # sleeve wire (red, +9 V) / centre-pin wire (black, GND)

CHECKS = {
    "A": [
        row("between the DC jack's red and black wire ends, adapter in", "+9.0 V", "(8.5–9.8)", "−9 V: swap the two wires on the jack",
            "DCV", "on", [P(J4_RED, J4_BLK)]),
        row("+9V rail vs GND rail, power off, resistance", "OL", "(> 1 MΩ)", "beep: a jumper in the wrong rail, or two leads touching",
            "OHM", "off", [P(("rail", "A", "rt+", 8), ("rail", "A", "rt-", 8))]),
        row("A col 2", "9.0 V", "(8.5–9.8)", "0: adapter/jack", "DCV", "on", [P(("col", "A", "t", 2))]),
        row("top red rail (+9V), measured at col 5 AND at col 60", "8.6 V", "(8.2–9.5) at both",
            "one end dead: the rail is split in the middle — add jumpers across the gap on both rails",
            "DCV", "on", [P(("rail", "A", "rt+", 5)), P(("rail", "A", "rt+", 60))]),
        row("A col 11 (+5V)", "5.00 V", "(4.90–5.10)", "0: 7805 legs in the wrong columns (IN must be col 9); 8.6 V: unplug at once, IN/OUT swapped",
            "DCV", "on", [P(("col", "A", "t", 11))]),
        row("A col 18 (ESP_5V)", "4.7 V", "(4.5–4.9)", "0: D3 band must point to col 18", "DCV", "on", [P(("col", "A", "t", 18))]),
        row("A col 24 (SEED_VIN)", "8.5 V", "(≈ +9V rail − 0.1)", "0: jumper at col 21", "DCV", "on", [P(("col", "A", "t", 24))]),
        row("board B top red rail, board C blue rails", "8.6 V / 0 V", "", "missing link jumpers",
            "DCV", "on", [P(("rail", "B", "rt+", 20)), P(("rail", "C", "rt-", 20), ("rail", "A", "rb-", 20))]),
        row("heatsink after 5 minutes", "barely warm", "", "hot: wrong 7805 pinout", "touch", "on", None),
    ],
    "B": [
        row("B col 10 row e (U1 pin 8)", "8.6 V", "", "red-rail jumper", "DCV", "on", [P(("col", "B", "t", 10))]),
        row("B col 13 row f (U1 pin 4)", "0.00 V", "", "blue-rail jumper", "DCV", "on", [P(("col", "B", "b", 13))]),
        row("B col 13 top (VDIV_IN)", "5.15 V", "(4.9–5.4)", "4.3: R26 missing; 8.6: R2 missing", "DCV", "on", [P(("col", "B", "t", 13))]),
        row("B col 11 top (VBIAS_IN)", "= VDIV_IN", "± 0.03 V", "1.5 or 7 V: jumper col 11↔12 missing or chip reversed", "DCV", "on", [P(("col", "B", "t", 11))]),
        row("B col 33 top (VBIAS_OUT)", "4.30 V", "(4.1–4.6)", "8.6: R15; 0: R14", "DCV", "on", [P(("col", "B", "t", 33))]),
        row("B col 32 row f (U2 pin 3)", "4.30 V", "", "jumper col 32 bottom ↔ col 33 top", "DCV", "on", [P(("col", "B", "b", 32))]),
        row("9 V current", "6–15 mA", "", "> 40 mA: a chip is in backwards (hot) — unplug",
            "DCA", "on", [P(J4_RED, ("col", "A", "t", 2))]),
    ],
    "C": [
        row("B col 12 row f (U1 pin 3), DC", "5.15 V", "± 0.05", "0: jumper from col 20 bottom to col 11 top", "DCV", "on", [P(("col", "B", "b", 12))]),
        row("B col 10 row f (U1 pin 1), DC", "= pin 3", "± 0.03", "volts off: feedback jumper col 11 ↔ col 7", "DCV", "on", [P(("col", "B", "b", 10))]),
        row("B col 10 row f, AC with the tone in", "1.21 × V_in", "(±6 %)", "= V_in: R6 open; 0: C20/R4", "ACV", "on", [P(("col", "B", "b", 10))]),
        row("B col 5 bottom, AC", "≈ 0.96 × V_in now; 1.16 × V_in once the Seed3 is in (stage D)", "",
            "much lower: D5 conducting because VMID is missing (R16/R17/C27)", "ACV", "on", [P(("col", "B", "b", 5))]),
        row("power off, diode mode: red probe col 5 bottom, black on the 3V3A rail", "0.55–0.70 V (D4); swapped: OL", "",
            "0.0: short; OL both ways: wrong column", "DIODE", "off", [P(("col", "B", "b", 5), ("rail", "B", "rb+", 5))]),
        row("diode mode: red on GND rail, black col 5 bottom", "0.55–0.70 V (D5); swapped: OL", "", "—",
            "DIODE", "off", [P(("rail", "B", "rb-", 5), ("col", "B", "b", 5))]),
        row("B col 18 bottom (jack tip), DC, nothing plugged in", "0.00 V", "(< 0.02)", "drifts up toward 5 V: R31 missing or its GND jumper (col 22) — that drift is the plug-in pop R31 prevents",
            "DCV", "on", [P(("col", "B", "b", 18))]),
    ],
    "D": [
        row("USB only: A col 36 top (3V3D)", "3.30 V", "(3.20–3.40)", "0: Seed not seated / USB cable charge-only", "DCV", "usb", [P(("col", "A", "t", 36))]),
        row("USB only: A col 53 top and every bottom red rail (3V3A)", "3.30 V", "", "0 on the rails: jumper A col 53 → bottom red rail",
            "DCV", "usb", [P(("col", "A", "t", 53)), P(("rail", "B", "rb+", 30)), P(("rail", "C", "rt+", 30))]),
        row("USB only: B col 5 bottom (SEED_IN node) and B col 4 top (VMID)", "1.65 V", "(1.55–1.75)", "0: 3V3A not reaching board B",
            "DCV", "usb", [P(("col", "B", "b", 5)), P(("col", "B", "t", 4))]),
        row("+ 9 V plugged: A col 35 top (pin 39)", "8.5 V", "", "jumper from A col 24", "DCV", "on", [P(("col", "A", "t", 35))]),
        row("9 V current", "0.10–0.25 A", "", "> 0.4 A: stop", "DCA", "on", [P(J4_RED, ("col", "A", "t", 2))]),
        row("pass-through, tone in, **bypass** (tap A col 34 bottom = Seed pin 1 to GND for a moment with a jumper — that is footswitch 1; a tap under ½ s toggles bypass, a 1 s hold opens the tuner page instead): AC at A col 51 bottom (Seed pin 18)",
            "**≈ 0.91 × V_in**", "(Seed datasheet levels); 1.16× or 1.10× = other codec full-scale cases, both fine — write down which",
            "0: codec not running (serial log `cpu 0%`), see bring-up 1.2; wobbling: not in bypass", "ACV", "on", [P(("col", "A", "b", 51))]),
        row("DC at A col 51 bottom, no tone", "≈ 0 V", "(< 0.1)", "1.6 V: Seed3 output not AC-coupled — harmless, C23 handles it", "DCV", "on", [P(("col", "A", "b", 51))]),
    ],
    "E": [
        row("B col 30 row f (U2 pin 1), DC", "4.30 V", "± 0.1", "far off: jumper col 30 → col 35 (R10 feedback)", "DCV", "on", [P(("col", "B", "b", 30))]),
        row("B col 40 bottom (jack tip), DC", "0.00 V", "(< 0.05 within a second of power-up)", "4.3 V: C25 in the wrong columns; slow to settle: R12 is 100 k instead of 10 k", "DCV", "on", [P(("col", "B", "b", 40))]),
        row("jack tip, AC, tone in, bypass", "0.98 × the pin-18 reading", "(≈ 0.89 × V_in)", "0: C23/R9; half: R12 in the wrong column", "ACV", "on", [P(("lug", "J2", "T"))]),
        row("B col 55 top (jack R tip), AC", "≈ same as L", "", "—", "ACV", "on", [P(("col", "B", "t", 55))]),
        row("amp on OUT L", "dry guitar in bypass, echoes with Delay", "", "hum: jack sleeve wire", "look", "on", None),
    ],
    "F": [
        row("knob column (C col 25 top / 29 top / 25 bottom / 29 bottom), knob anticlockwise → clockwise", "0.00 → 3.30 V", "", "reversed: swap the pot's two end wires",
            "DCV", "usb", [P(("col", "C", "t", 25)), P(("col", "C", "t", 29)), P(("col", "C", "b", 25)), P(("col", "C", "b", 29))]),
        row("A col 34 / 35 bottom (footswitch 1 / 2)", "3.3 V released, 0 V pressed", "", "always 0: wrong lug pair",
            "DCV", "usb", [P(("col", "A", "b", 34)), P(("col", "A", "b", 35))]),
        row("A cols 38, 39 bottom (encoder A, B)", "3.3 V, flickers while turning", "", "stuck: common lug not on GND",
            "DCV", "usb", [P(("col", "A", "b", 38)), P(("col", "A", "b", 39))]),
        row("A col 40 bottom (encoder push)", "3.3 V / 0 pressed", "", "—", "DCV", "usb", [P(("col", "A", "b", 40))]),
        row("across R18 (C col 12 ↔ 16 bottom) with LED 1 lit", "1.3 V", "(680 Ω → 1.9 mA; 1 kΩ → 1.3 mA)", "LED dark: legs swapped",
            "DCV", "usb", [P(("col", "C", "b", 12), ("col", "C", "b", 16))]),
        row("across R19 with LED 2 lit", "0.45 V", "(220 Ω → 2.0 mA)", "—", "DCV", "usb", [P(("col", "C", "b", 18), ("col", "C", "b", 22))]),
        row("C col 40 top (EXP tip), nothing plugged", "3.30 V", "", "0: R23", "DCV", "usb", [P(("col", "C", "t", 40))]),
        row("C col 32 bottom (EXP ring), nothing / TS plug / 10 k pedal", "3.30 / 0 / 3.00 V", "", "3.3 with a pedal: ring not wired", "DCV", "usb", [P(("col", "C", "b", 32))]),
    ],
    "G": [
        row("OLED VCC pin", "3.30 V", "(3.20–3.40), also with the screen all-white", "sagging: move VCC to the +5V rail (A col 11) and report it",
            "DCV", "usb", [P(("lug", "J6", "2"))]),
        row("screen", "home screen within 1 s of reset (`HARDWARE-BRINGUP.md` 4.1)", "",
            "blank: RES must be on pin 12 (A col 45 bottom), DC on pin 10 (A col 43 bottom); module strapped to I²C — check its solder jumpers", "look", "usb", None),
    ],
    "H": [
        row("power off: Seed pin 14 (A col 47 bottom) ↔ ESP GPIO4 (C col 5 bottom)", "≈ 1.0 kΩ", "", "OL: jumper missing",
            "OHM", "off", [P(("col", "A", "b", 47), ("col", "C", "b", 5))]),
        row("power off: Seed pin 15 (A col 48 bottom) ↔ ESP GPIO5 (C col 2 top)", "≈ 1.0 kΩ", "", "—",
            "OHM", "off", [P(("col", "A", "b", 48), ("col", "C", "t", 2))]),
        row("power off: Seed pin 14 ↔ ESP GPIO5", "OL", "", "1 kΩ: TX→TX — swap at the ESP end",
            "OHM", "off", [P(("col", "A", "b", 47), ("col", "C", "t", 2))]),
        row("power on: ESP 5V pin (C col 2 bottom)", "4.7 V", "(4.5–4.9)", "—", "DCV", "on", [P(("col", "C", "b", 2))]),
        row("ESP 3V3 pin (C col 4 bottom)", "3.30 V", "", "0: module dead", "DCV", "on", [P(("col", "C", "b", 4))]),
        row("GPIO4 and GPIO5, both boards running, idle", "≈ 3.3 V each", "", "0 on one side: that firmware is not on UART1 pins 4/5",
            "DCV", "on", [P(("col", "C", "b", 5)), P(("col", "C", "t", 2))]),
        row("phone, nRF Connect", "`BTPedal-xxxx`, `PING` → `PONG` (`HARDWARE-BRINGUP.md` 5.x)", "", "—", "look", "on", None),
    ],
}


def expect_md(r):
    return r["expect"] + (" " + r["tol"] if r["tol"] else "")


def table_md(stage):
    lines = [CHECK_HEADER.get(stage, DEFAULT_HEADER), "|---|---|---|"]
    for r in CHECKS[stage]:
        lines.append(f"| {r['where']} | {expect_md(r)} | {r['if_not']} |")
    return "\n".join(lines)


if __name__ == "__main__":
    n = sum(len(v) for v in CHECKS.values())
    loc = sum(1 for v in CHECKS.values() for r in v if r["probes"])
    print(f"{n} rows, {loc} with probe points, {n - loc} non-locational")
