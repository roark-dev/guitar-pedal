#!/usr/bin/env python3
"""Perfboard (70 x 90 mm, 2.54 mm grid) placement for the BT pedal + bottom-side wiring + validation.

Grid: 30 columns (1..30, along the 90 mm axis = enclosure X, left->right seen from the top, component side)
x 24 rows (A..X, along the 70 mm axis = enclosure Y; row A = rear / far wall / jacks, row X = front /
footswitches).  Hole (c, r) is at x = (c-15.5)*2.54, y = (12.5-i)*2.54 mm from the board centre (i = row index).
If Ben's board has more holes, keep the same positions relative to the centre.

Zones (see PERFBOARD.md drawing):
  row A            GND bus (bare wire, bottom)                     cols 9..30
  rows B..E        Z1 power (cols 19..30, 7805 legs row C 24..26)   Z3 controls (cols 9..18: expression network, knob caps)
  row F            +9V bus (bare)                                    cols 9..30
  row G            GND bus (bare)                                    cols 9..30
  rows H..P        analog: U2 + output L/R + VBIAS_OUT (cols 10..18), U1 + input + VBIAS_IN + VMID (cols 20..30)
                   GND bus columns 19 and 30 (rows H..P), 3V3A short bus row Q cols 26..30
  rows R / X       Seed3 sockets: rear row R = pins 40..21, front row X = pins 1..20, cols 6..25 (USB-C to the left)
  cols 1..5        left strip: LED/UART series resistors, OLED supply caps, C14; ESP32 above it (cols 2..8 rows B..I)
Buses are bare 0.6 mm wire soldered along the bottom; everything else is insulated 22 AWG, point to point.
"""
import os, sys, math
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
from btpedal_netlist import C, nets, ESP_PIN_NAMES, OLED_PIN_NAMES

COLS = 30
ROWS = "ABCDEFGHIJKLMNOPQRSTUVWX"
PITCH = 2.54


def xy(c, r):
    return ((c - 15.5) * PITCH, (12.5 - ROWS.index(r)) * PITCH)


# --------------------------------------------------------------------------- modules
MOD = {}
MOD["A1"] = {}
for i in range(20):
    MOD["A1"][str(40 - i)] = (6 + i, "R")      # rear row: 40 .. 21
    MOD["A1"][str(1 + i)] = (6 + i, "X")       # front row: 1 .. 20
# ESP32-C3 Super Mini, antenna toward the rear (row B end), USB toward the front (row I end).
# Right column (col 8) rows B..I = GPIO0 GPIO1 GPIO2 GPIO3 GPIO4 3V3 GND 5V ; left column (col 2) = GPIO21 GPIO20 GPIO10 GPIO9 GPIO8 GPIO7 GPIO6 GPIO5
MOD["A2"] = {}
for i, p in enumerate(["8", "7", "6", "5", "4", "3", "2", "1"]):
    MOD["A2"][p] = (8, ROWS[1 + i])
for i, p in enumerate(["16", "15", "14", "13", "12", "11", "10", "9"]):
    MOD["A2"][p] = (2, ROWS[1 + i])
MOD["U4"] = {"1": (24, "C"), "2": (25, "C"), "3": (26, "C")}          # IN GND OUT, heatsink standing toward row A
# TL072s, notch to the LEFT: front row L = pins 1 2 3 4 (left->right), rear row I = pins 8 7 6 5 (left->right)
MOD["U2"] = {"1": (10, "L"), "2": (11, "L"), "3": (12, "L"), "4": (13, "L"), "8": (10, "I"), "7": (11, "I"), "6": (12, "I"), "5": (13, "I")}
MOD["U1"] = {"1": (26, "L"), "2": (27, "L"), "3": (28, "L"), "4": (29, "L"), "8": (26, "I"), "7": (27, "I"), "6": (28, "I"), "5": (29, "I")}

# --------------------------------------------------------------------------- buses: net -> list of straight bare-wire runs
BUS = {
    "GND": [((9, "A"), (30, "A")), ((9, "G"), (30, "G")), ((19, "H"), (19, "Q")), ((30, "H"), (30, "P")), ((30, "U"), (30, "X")),
            ((5, "S"), (5, "X")), ((26, "X"), (30, "X"))],
    "+9V": [((9, "F"), (30, "F"))],
    "+3V3A": [((25, "Q"), (26, "Q")), ((9, "E"), (16, "E"))],
}

# --------------------------------------------------------------------------- two-lead parts: ref -> (hole of pin 1, hole of pin 2)
TWO = {}
def put(ref, p1, p2):
    TWO[ref] = (p1, p2)

# ---- Z1 power (cols 17..30, rows B..E). DC jack wires: sleeve (+9V_RAW) -> (18,E), centre (GND) -> (18,A).
put("C2", (17, "E"), (17, "G"))        # +9V_RAW (17,E) [bridge to (18,E)] / GND (17,G) bus hole
put("D1", (22, "E"), (18, "E"))        # K (22,E) = +9V [bridges (22,E)-(22,D)-(22,C)-(23,C) IN], A (18,E) = +9V_RAW
put("C1", (22, "B"), (22, "A"))        # + (22,B) +9V [bridge to (22,C)], - (22,A) GND bus
put("C3", (22, "D"), (20, "D"))        # +9V (22,D) / GND (20,D) [wire to (20,G)]
put("D2", (23, "E"), (27, "E"))        # K (23,E) +9V [bridge to (22,E)], A (27,E) +5V [bridge (27,E)-(27,D)-(27,C)-(26,C)-(25,C) OUT]
put("C4", (28, "C"), (28, "D"))        # + (28,C) +5V [bridges (28,C)-(27,C)-(26,C)-(25,C) OUT], - (28,D) GND [wire to (28,G)]
put("C5", (28, "E"), (28, "G"))        # +5V (28,E) [bridge to (27,E)] / GND bus (28,G)
put("FB2", (30, "E"), (30, "B"))       # +5V (30,E) [bridges (27,E)-(28,E)-(29,E)-(30,E)] -> 5V_FB (30,B)
put("D3", (25, "B"), (29, "B"))        # K (25,B) = ESP_5V [wire to C6 at (9,I)], A (29,B) = 5V_FB [bridge to (30,B)]
# ---- SEED_VIN branch in the left strip, next to the Seed3's VIN pin (7,R)
put("FB1", (4, "O"), (4, "S"))         # +9V (4,O) [wire from the +9V bus] -> SEED_VIN (4,S) [wire to pin 39 (7,R)]
put("C8", (3, "S"), (3, "T"))          # + (3,S) SEED_VIN [bridge to (4,S)], - (3,T) GND [bridges (3,T)-(4,T)-(5,T) bus]
put("C9", (2, "S"), (2, "U"))          # SEED_VIN (2,S) [bridge to (3,S)] / GND (2,U) [wire to (5,U)]
# ---- ESP32 supply caps right at its 5V / GND pins (8,I) / (8,H)
put("C6", (9, "I"), (9, "H"))          # + (9,I) ESP_5V [bridge to the 5V pin (8,I)], - (9,H) GND [bridge to the GND pin (8,H)]
put("C7", (7, "J"), (7, "L"))          # ESP_5V (7,J) [wire to (8,I)] / GND (7,L) [wire]
# ---- analog rail bulk + op-amp decoupling
put("C12", (20, "H"), (20, "G"))       # + (20,H) +9V [wire to (20,F)], - (20,G) GND bus
put("C13", (25, "H"), (25, "J"))       # film: +9V (25,H) [bridge to U1 V+ pad (26,H)] / GND (25,J)
put("C14", (9, "J"), (9, "L"))         # film: +9V (9,J) [wire to U2 V+ pad (10,H)] / GND (9,L)
# ---- OLED supply caps (left strip); the OLED's VCC/GND wires land on them
put("C10", (1, "P"), (1, "Q"))         # + (1,P) 3V3D [wire to pin 38 (8,R)], - (1,Q) GND
put("C11", (2, "P"), (2, "R"))         # 3V3D (2,P) [bridge to (1,P)] / GND (2,R)
# ---- Z3 controls (cols 9..18, rows B..D; row E = 3V3A bus cols 9..16; row A = GND bus)
put("R22", (9, "C"), (12, "C"))        # EXP_T (9,C) <- J5 tip wire ; EXP_TIP (12,C)
put("R23", (15, "E"), (15, "D"))       # standing: 3V3A bus (15,E) -> EXP_TIP (15,D) [bridges (15,D)-(14,D)-(14,C)-(13,C)-(12,C)]
put("C16", (14, "C"), (14, "A"))       # EXP_TIP (14,C) / GND bus (14,A)
put("R24", (9, "E"), (9, "D"))         # standing: 3V3A bus (9,E) -> EXP_R (9,D) <- J5 ring wire
put("R25", (10, "D"), (13, "D"))       # EXP_R (10,D) [bridge to (9,D)] -> EXP_RING (13,D) [wire to pin 27 (19,R)]
put("C17", (16, "D"), (18, "D"))       # EXP_RING (16,D) [wire from (13,D)] / GND (18,D) [wire to the row-A bus]
put("C28", (16, "C"), (16, "A"))       # KNOB1 (16,C) <- RV1 wiper ; GND bus (16,A)
put("C29", (17, "C"), (17, "A"))       # KNOB2
put("C30", (18, "C"), (18, "A"))       # KNOB3
put("C31", (10, "B"), (12, "B"))       # KNOB4 (10,B) <- RV4 wiper ; GND (12,B) [bridge to (12,A)]
# ---- Z4 output stage + VBIAS_OUT (cols 9..18, rows H..P); U2: pins 8 7 6 5 = (10..13,I), pins 1 2 3 4 = (10..13,L)
#      rear pads row H: (10,H) V+  (11,H) OUTB_R  (12,H) INN_R  (13,H) VBIAS_OUT ; front pads row M: (10,M) OUTB (11,M) INN (12,M) VBIAS_OUT (13,M) GND
put("R14", (18, "F"), (18, "J"))       # +9V bus (18,F) -> VBIAS_OUT (18,J)
put("R15", (16, "J"), (16, "N"))       # VBIAS_OUT (16,J) [bridges (16,J)-(17,J)-(18,J)] -> GND (16,N) [wire to (19,N)]
put("C26", (17, "J"), (17, "K"))       # + (17,J) VBIAS_OUT [bridge to (18,J)], - (17,K) GND [wire to (19,K)]
put("R10", (10, "M"), (11, "M"))       # standing: OUTB pad - INN pad
put("R9", (14, "N"), (11, "N"))        # OIN (14,N) -> INN (11,N) [bridge to (11,M)]
put("C23", (14, "O"), (14, "P"))       # + (14,O) OIN [bridge to (14,N)], - (14,P) SEED_OUT_L [wire from pin 18 (23,X)]
put("R11", (10, "N"), (10, "O"))       # standing: OUTB (10,N) [bridge to (10,M)] - OC (10,O)
put("C25", (10, "P"), (11, "P"))       # + (10,P) OC [bridge to (10,O)], - (11,P) OUT_TIP_L <- J2 tip wire
put("R12", (12, "P"), (13, "P"))       # standing: OUT_TIP_L (12,P) [bridge to (11,P)] - GND (13,P) [wire to (19,P)]
put("R28", (11, "H"), (12, "H"))       # standing: OUTB_R pad - INN_R pad
put("R27", (15, "M"), (15, "J"))       # OIN_R (15,M) -> INN_R (15,J) [wire to (12,H)]
put("C32", (15, "N"), (15, "O"))       # + (15,N) OIN_R [bridge to (15,M)], - (15,O) SEED_OUT_R [wire from pin 19 (24,X)]
put("R29", (14, "H"), (15, "H"))       # standing: OUTB_R (14,H) [wire to (11,H)] - OC_R (15,H)
put("C34", (16, "H"), (16, "I"))       # + (16,H) OC_R [bridge to (15,H)], - (16,I) OUT_TIP_R <- J3 tip wire
put("R30", (15, "I"), (14, "I"))       # standing: OUT_TIP_R (15,I) [bridge to (16,I)] - GND (14,I) [wire to (14,G)]
# ---- Z5 input stage + VBIAS_IN + VMID (cols 20..30, rows H..Q); U1: pins 8 7 6 5 = (26..29,I), pins 1 2 3 4 = (26..29,L)
#      rear pads row H: (26,H) V+ (27,H) VBIAS_IN (28,H) -B [bridge (27,H)-(28,H) = follower] (29,H) VDIV_IN
#      front pads row M: (26,M) OUTA (27,M) FB (28,M) INP (29,M) GND [bridge to (30,M) bus]
put("R1", (23, "F"), (23, "J"))        # +9V bus (23,F) -> R1MID (23,J)
put("R26", (24, "J"), (24, "N"))       # R1MID (24,J) [bridge to (23,J)] -> VDIV_IN (24,N) [wire to pad (29,H)]
put("R2", (25, "N"), (25, "K"))        # VDIV_IN (25,N) [bridge to (24,N)] -> GND (25,K) [bridge to (25,J) C13 GND]
put("C15", (24, "O"), (23, "O"))       # + (24,O) VDIV_IN [bridge to (24,N)], - (23,O) GND [wire to (19,O)]
put("C20", (30, "Q"), (28, "Q"))       # IN_TIP (30,Q) <- J1 tip wire ; IN1 (28,Q)
put("R31", (30, "R"), (30, "U"))       # tip bleed (review 2026-12-31): IN_TIP (30,R) [bridge to (30,Q)] -> GND (30,U) [col-30 GND bus U-X]
put("R4", (28, "P"), (28, "M"))        # IN1 (28,P) [bridge to (28,Q)] -> INP pad (28,M)
put("R3", (29, "P"), (29, "O"))        # standing: IN1 (29,P) [bridges (29,P)-(29,Q)-(28,Q)] - VBIAS_IN (29,O) [wire to (27,H)]
put("R5", (26, "M"), (27, "M"))        # standing: OUTA pad - FB pad
put("R6", (27, "N"), (27, "Q"))        # FB (27,N) [bridge to (27,M)] -> VBIAS_IN (27,Q) [wire to (27,H)]
put("C22", (26, "N"), (26, "O"))       # + (26,N) OUTA [bridge to (26,M)], - (26,O) CIN
put("R7", (26, "P"), (22, "P"))        # CIN (26,P) [bridge to (26,O)] -> SEED_IN_L (22,P) [wire to pin 16 (21,X)]
put("D5", (22, "Q"), (19, "Q"))        # K (22,Q) SEED_IN_L [bridge to (22,P)], A (19,Q) GND bus
put("D4", (21, "M"), (21, "P"))        # K (21,M) 3V3A [wire to (25,Q)], A (21,P) SEED_IN_L [bridge to (22,P)]
put("R8", (22, "O"), (22, "K"))        # SEED_IN_L (22,O) [bridge to (22,P)] -> VMID (22,K)
put("R16", (21, "H"), (21, "K"))       # 3V3A (21,H) [wire to (25,Q)] -> VMID (21,K) [bridge to (22,K)]
put("R17", (23, "K"), (23, "N"))       # VMID (23,K) [bridge to (22,K)] -> GND (23,N) [bridge to (23,O)]
put("C27", (20, "K"), (20, "M"))       # VMID (20,K) [bridge to (21,K)] / GND (20,M) [bridge to (19,M)]
put("R13", (20, "O"), (20, "P"))       # standing: SEED_IN_R (20,O) [wire to pin 17 (22,X)] - GND (20,P) [bridge to (19,P)]
# ---- left strip: LED and UART series resistors
put("R18", (1, "J"), (1, "N"))         # LED1 (1,J) [wire to pin 3 (8,X)] -> LED1_A (1,N) <- LED1 anode wire
put("R19", (2, "J"), (2, "N"))         # LED2 (2,J) [wire to pin 4 (9,X)] -> LED2_A (2,N) <- LED2 anode wire
put("R20", (3, "J"), (3, "N"))         # UART_TX (3,J) [wire to pin 14 (19,X)] -> ESP_RX (3,N) [wire to GPIO4 (8,F)]
put("R21", (4, "J"), (4, "N"))         # ESP_TX (4,J) [wire to GPIO5 (2,I)] -> UART_RX (4,N) [wire to pin 15 (20,X)]

# --------------------------------------------------------------------------- panel-part wire landing pads (ref, pin) -> hole
PAD = {
    ("J4", "2"): (18, "E"), ("J4", "1"): (18, "A"),
    ("J1", "T"): (30, "Q"), ("J1", "S"): (30, "P"),
    ("J2", "T"): (11, "P"), ("J2", "S"): (9, "G"),
    ("J3", "T"): (16, "I"), ("J3", "S"): (13, "G"),
    ("J5", "T"): (9, "C"), ("J5", "R"): (9, "D"), ("J5", "S"): (9, "A"),
    ("RV1", "2"): (16, "C"), ("RV2", "2"): (17, "C"), ("RV3", "2"): (18, "C"), ("RV4", "2"): (10, "B"),
    ("RV1", "3"): (16, "E"), ("RV2", "3"): (12, "E"), ("RV3", "3"): (11, "E"), ("RV4", "3"): (10, "E"),
    ("RV1", "1"): (10, "A"), ("RV2", "1"): (11, "A"), ("RV3", "1"): (13, "A"), ("RV4", "1"): (15, "A"),
    ("SW1", "1"): (6, "X"), ("SW1", "2"): (5, "W"),
    ("SW2", "1"): (7, "X"), ("SW2", "2"): (5, "V"),
    ("ENC1", "A"): (10, "X"), ("ENC1", "B"): (11, "X"), ("ENC1", "C"): (5, "U"), ("ENC1", "S1"): (12, "X"), ("ENC1", "S2"): (5, "T"),
    ("D6", "2"): (1, "N"), ("D6", "1"): (5, "S"),
    ("D7", "2"): (2, "N"), ("D7", "1"): (5, "X"),
    ("J6", "1"): (1, "Q"), ("J6", "2"): (1, "P"), ("J6", "3"): (14, "X"), ("J6", "4"): (16, "X"), ("J6", "5"): (17, "X"), ("J6", "6"): (15, "X"), ("J6", "7"): (13, "X"),
}


def hole_users():
    u = {}
    for ref, pins in MOD.items():
        for p, h in pins.items():
            u.setdefault(h, []).append((ref, p))
    for ref, (h1, h2) in TWO.items():
        u.setdefault(h1, []).append((ref, "1"))
        u.setdefault(h2, []).append((ref, "2"))
    for (ref, p), h in PAD.items():
        u.setdefault(h, []).append((ref, p))
    return u


SPAN_OK = {"R": (1, 4), "CE": (1, 1), "CF": (1, 2), "CC": (1, 2), "D35": (3, 4), "D41": (4, 5), "FB": (3, 5)}   # R span 1 = standing


def kind_of(ref):
    lib, fp = C[ref]["lib"], C[ref]["fp"]
    if lib == "Device:R":
        return "R"
    if lib == "Device:C_Polarized":
        return "CE"
    if lib == "Device:C":
        return "CF" if "Rect" in fp else "CC"
    if lib == "Device:D_Schottky":
        return "D41"
    if lib == "Device:D":
        return "D35"
    if lib == "Device:FerriteBead":
        return "FB"
    return "?"


def pin_hole(ref, pin):
    if ref in MOD:
        return MOD[ref][pin]
    if ref in TWO:
        return TWO[ref][0] if pin == "1" else TWO[ref][1]
    return PAD[(ref, pin)]


def bus_holes():
    bh = {}
    for net, segs in BUS.items():
        for (c1, r1), (c2, r2) in segs:
            if r1 == r2:
                for c in range(min(c1, c2), max(c1, c2) + 1):
                    bh.setdefault(net, set()).add((c, r1))
            else:
                for i in range(min(ROWS.index(r1), ROWS.index(r2)), max(ROWS.index(r1), ROWS.index(r2)) + 1):
                    bh.setdefault(net, set()).add((c1, ROWS[i]))
    return bh


def dist(h1, h2):
    (x1, y1), (x2, y2) = xy(*h1), xy(*h2)
    return math.hypot(x1 - x2, y1 - y2) / PITCH


def route():
    """net -> list of (h1, h2, kind) ; kind: 'bus' | 'bridge' (adjacent pads, solder blob) | 'wire' (insulated)."""
    N = nets()
    bh = bus_holes()
    out = {}
    for net, pins in N.items():
        holes = []
        for ref, p in pins:
            holes.append(pin_hole(ref, p))
        holes = list(dict.fromkeys(holes))
        segs = []
        if net in bh:
            for (a, b) in BUS[net]:
                segs.append((a, b, "bus"))
            busset = bh[net]
            # bus runs are joined to each other by a wire between their nearest holes
            runs = [set() for _ in BUS[net]]
            for i, ((c1, r1), (c2, r2)) in enumerate(BUS[net]):
                for h in busset:
                    if (r1 == r2 and h[1] == r1 and min(c1, c2) <= h[0] <= max(c1, c2)) or (c1 == c2 and h[0] == c1 and min(ROWS.index(r1), ROWS.index(r2)) <= ROWS.index(h[1]) <= max(ROWS.index(r1), ROWS.index(r2))):
                        runs[i].add(h)
            joined = [0]
            while len(joined) < len(runs):
                best = None
                for i in joined:
                    for j in range(len(runs)):
                        if j in joined:
                            continue
                        for a in runs[i]:
                            for b in runs[j]:
                                d = dist(a, b)
                                if best is None or d < best[0]:
                                    best = (d, a, b, j)
                d, a, b, j = best
                if d > 1e-6:
                    segs.append((a, b, "bridge" if d <= 1.01 else "wire"))
                joined.append(j)
            for h in holes:
                if h in busset:
                    continue
                best = min(busset, key=lambda b: dist(h, b))
                segs.append((h, best, "bridge" if dist(h, best) <= 1.01 else "wire"))
        else:
            if len(holes) <= 1:
                out[net] = segs
                continue
            intree = [holes[0]]
            rest = holes[1:]
            while rest:
                best = None
                for a in intree:
                    for b in rest:
                        d = dist(a, b)
                        if best is None or d < best[0]:
                            best = (d, a, b)
                d, a, b = best
                if d > 1e-6:
                    segs.append((a, b, "bridge" if d <= 1.01 else "wire"))
                intree.append(b); rest.remove(b)
        out[net] = segs
    return out


def validate(verbose=True):
    ok = True
    u = hole_users()
    for h, users in u.items():
        nts = {C[r]["pins"][p] for r, p in users}
        if len(nts) > 1:
            ok = False; print(f"HOLE {h} shared by nets {nts}: {users}")
        c, r = h
        if not (1 <= c <= COLS) or r not in ROWS:
            ok = False; print(f"HOLE {h} off the board ({users})")
        leads = [x for x in users if x[0] in TWO or x[0] in MOD]
        if len(leads) > 1:
            ok = False; print(f"HOLE {h} has two component leads: {leads}")
    bh = bus_holes()
    for net, hs in bh.items():
        for h in hs:
            if h in u:
                nts = {C[r]["pins"][p] for r, p in u[h]}
                if nts != {net}:
                    ok = False; print(f"BUS {net} runs through hole {h} used by {u[h]} ({nts})")
        for net2, hs2 in bh.items():
            if net2 != net and hs & hs2:
                ok = False; print(f"BUSES {net} and {net2} cross at {hs & hs2}")
    for ref, (h1, h2) in TWO.items():
        k = kind_of(ref)
        d = dist(h1, h2)
        if h1[0] != h2[0] and h1[1] != h2[1]:
            ok = False; print(f"{ref} placed diagonally {h1}->{h2}")
        lo, hi = SPAN_OK[k]
        if not (lo - 1e-6 <= d <= hi + 1e-6):
            ok = False; print(f"{ref} ({k}) span {d:.1f} not in {lo}..{hi}: {h1} {h2}")
    # a flat part must not lie over a hole that has a lead (standing/short parts excepted)
    for ref, (h1, h2) in TWO.items():
        if dist(h1, h2) >= 3:
            c1, r1 = h1; c2, r2 = h2
            between = []
            if r1 == r2:
                between = [(c, r1) for c in range(min(c1, c2) + 1, max(c1, c2))]
            else:
                between = [(c1, ROWS[i]) for i in range(min(ROWS.index(r1), ROWS.index(r2)) + 1, max(ROWS.index(r1), ROWS.index(r2)))]
            for h in between:
                if h in u and any(x[0] in TWO or x[0] in MOD for x in u[h]):
                    ok = False; print(f"{ref} body lies over {h} which has a lead ({u[h]})")
    for ref, c in C.items():
        for p, net in c["pins"].items():
            if net == "NC":
                continue
            try:
                pin_hole(ref, p)
            except KeyError:
                ok = False; print(f"NO HOLE for {ref}.{p} ({net})")

    def inbox(h, c1, c2, r1, r2):
        return c1 <= h[0] <= c2 and ROWS.index(r1) <= ROWS.index(h[1]) <= ROWS.index(r2)
    for h, users in u.items():
        refs = {r for r, p in users}
        if inbox(h, 3, 7, "B", "I"):
            ok = False; print(f"hole {h} ({users}) is under the ESP32 body")
        if inbox(h, 10, 13, "J", "K") or inbox(h, 26, 29, "J", "K"):
            ok = False; print(f"hole {h} ({users}) is under a TL072")
        if inbox(h, 13, 18, "A", "D"):
            for r, p in users:
                if r in TWO and kind_of(r) == "CE" or r == "U4":
                    ok = False; print(f"tall part {r} under the DC jack body at {h}")
    R = route()
    for net, segs in R.items():
        for a, b, k in segs:
            for h in (a, b):
                if h in u:
                    nts = {C[r]["pins"][p] for r, p in u[h]}
                    if nts != {net}:
                        ok = False; print(f"route of {net} touches {h} which belongs to {nts}")
    # connectivity proof: union-find over route segments + bus holes must reproduce the netlist partition
    parent = {}
    def f(x):
        parent.setdefault(x, x)
        while parent[x] != x:
            parent[x] = parent[parent[x]]; x = parent[x]
        return x
    def un(a, b):
        parent[f(a)] = f(b)
    for net, segs in R.items():
        for a, b, k in segs:
            if k == "bus":
                hs = [h for h in bh[net] if (a[1] == b[1] and h[1] == a[1] and min(a[0], b[0]) <= h[0] <= max(a[0], b[0])) or (a[0] == b[0] and h[0] == a[0] and min(ROWS.index(a[1]), ROWS.index(b[1])) <= ROWS.index(h[1]) <= max(ROWS.index(a[1]), ROWS.index(b[1])))]
                for h in hs:
                    un(h, a)
            else:
                un(a, b)
    groups = {}
    for ref, c in C.items():
        for p, net in c["pins"].items():
            if net == "NC":
                continue
            groups.setdefault(f(pin_hole(ref, p)), set()).add((ref, p))
    got = {frozenset(v) for v in groups.values()}
    want = {frozenset(v): k for k, v in nets().items()}
    for s, name in want.items():
        if s not in got:
            ok = False; print(f"NET {name} not reproduced on the perfboard: {sorted(s)}")
    if verbose:
        nw = sum(1 for v in R.values() for s in v if s[2] == "wire")
        nb = sum(1 for v in R.values() for s in v if s[2] == "bridge")
        print(f"{len(TWO)} two-lead parts, {len(MOD)} modules, {len(PAD)} panel pads; wiring: {nw} insulated wires, {nb} solder bridges, {sum(len(v) for v in BUS.values())} bus runs")
        print("PERFBOARD MATCHES SCHEMATIC" if ok else "PERFBOARD MISMATCH")
    return ok


if __name__ == "__main__":
    sys.exit(0 if validate() else 1)
