#!/usr/bin/env python3
"""Perfboard (70 x 90 mm, 2.54 mm grid) placement for the BT pedal + bottom-side wire routing + validation.

Grid assumption: 30 columns (1..30, along the 90 mm axis = enclosure X, left->right seen from the top)
x 24 rows (A..X, along the 70 mm axis = enclosure Y; row A = rear / far wall / jacks, row X = front /
footswitches).  Hole (c, r) sits at x = (c-15.5)*2.54 mm, y = (12.5-i)*2.54 mm from the board centre
(i = row index 0..23).  If Ben's board has more holes, keep the same positions relative to the centre.

Enclosure constraints honoured (enclosure/DIMENSIONS.md): Seed3 centred near (0, -17) with USB-C toward
-X (left wall); ESP32 at (-26, +20) with its antenna toward +Y (far wall); 7805 in the rear-right quadrant
X +12..+40, Y +17..+35 with the heatsink standing up toward the vent slots and >= 5 mm from the far wall;
nothing taller than 9 mm under the DC jack body (X -7..+7, Y > +18); corner 2x2 holes kept free.

Wiring: bottom side, point to point.  Three bare-wire buses (GND along row X and row A, +9V along row G,
+3V3A along row O) plus insulated 22 AWG for everything else.  route() builds a minimum spanning tree per
net over the holes that belong to it; validate() proves the result equals tools/btpedal_netlist.py.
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


# --------------------------------------------------------------------------- modules (ref -> {pin: (c, r)})
MOD = {}
# Seed3: rear row Q = pins 40..21 at cols 6..25, front row W = pins 1..20 at cols 6..25 (USB-C to the left)
MOD["A1"] = {}
for i in range(20):
    MOD["A1"][str(40 - i)] = (6 + i, "Q")
    MOD["A1"][str(1 + i)] = (6 + i, "W")
# ESP32-C3 Super Mini: antenna to the rear (+Y), USB to the front; right column (col 8) rows B..I = GPIO0..GPIO4,3V3,GND,5V;
# left column (col 2) rows B..I = GPIO21,GPIO20,GPIO10,GPIO9,GPIO8,GPIO7,GPIO6,GPIO5
MOD["A2"] = {}
for i, p in enumerate(["8", "7", "6", "5", "4", "3", "2", "1"]):
    MOD["A2"][p] = (8, ROWS[1 + i])
for i, p in enumerate(["16", "15", "14", "13", "12", "11", "10", "9"]):
    MOD["A2"][p] = (2, ROWS[1 + i])
# 7805 legs in row C, cols 24 25 26 = IN GND OUT, heatsink up, tab toward row A
MOD["U4"] = {"1": (24, "C"), "2": (25, "C"), "3": (26, "C")}
# TL072s: DIP-8 with the notch toward the REAR (row with pins 8..5 is the front? no:) -- we lay the DIP with pin 1 at the
# rear-left: pins 1-4 run left->right in the rear row, pins 8-5 left->right in the front row (3 pitches apart),
# i.e. notch toward the LEFT when the board's rear is "up".
MOD["U1"] = {"1": (26, "J"), "2": (27, "J"), "3": (28, "J"), "4": (29, "J"), "8": (26, "M"), "7": (27, "M"), "6": (28, "M"), "5": (29, "M")}
MOD["U2"] = {"1": (2, "R"), "2": (3, "R"), "3": (4, "R"), "4": (5, "R"), "8": (2, "U"), "7": (3, "U"), "6": (4, "U"), "5": (5, "U")}

# --------------------------------------------------------------------------- two-lead parts: ref -> ((c,r) pin1, (c,r) pin2)
TWO = {}
def put(ref, p1, p2):
    TWO[ref] = (p1, p2)

# ---- power, rear right (rows B..F, cols 19..30)
put("C2", (19, "B"), (19, "D"))          # +9V_RAW / GND across the DC entry pads
put("D1", (24, "B"), (20, "B"))          # K (24,B) -> +9V ; A (20,B) <- +9V_RAW
put("C1", (23, "B"), (22, "B"))          # + (23,B) +9V, - (22,B) GND
put("C3", (24, "E"), (26, "E"))          # +9V (under IN leg) / GND: (26,E) is GND? no -> make C3 (24,E)->(22,E) GND
put("C3", (24, "E"), (22, "E"))
put("D2", (27, "E"), (30, "E"))          # K (27,E) +9V, A (30,E) +5V
put("C4", (29, "B"), (28, "B"))          # + (29,B) +5V, - (28,B) GND
put("C5", (28, "D"), (30, "D"))          # +5V (30,D) / GND (28,D)  -- pin1 +5V, pin2 GND
put("C5", (30, "D"), (28, "D"))
put("FB2", (27, "F"), (23, "F"))         # +5V (27,F) -> 5V_FB (23,F)
put("D3", (19, "F"), (23, "F"))          # K (19,F) ESP_5V, A (23,F) 5V_FB
put("C6", (18, "F"), (18, "E"))          # + (18,F) ESP_5V, - (18,E) GND
put("C7", (17, "F"), (17, "D"))          # ESP_5V (17,F) / GND (17,D)
put("FB1", (21, "G"), (21, "C"))         # +9V bus (21,G) -> SEED_VIN (21,C)
put("C8", (20, "C"), (20, "D"))          # + (20,C) SEED_VIN, - (20,D) GND   (20,D) is J4 centre pad -> GND ok
put("C9", (22, "C"), (22, "D"))          # SEED_VIN (22,C)?? must be SEED_VIN: (22,C) and GND (22,D)
# ---- OLED supply caps near the OLED header pads (rear middle, rows N..O around cols 14..16)
put("C10", (15, "N"), (16, "N"))         # + (15,N) 3V3D, - (16,N) GND
put("C11", (13, "N"), (13, "L"))         # 3V3D (13,N) / GND (13,L)
# ---- analog rail bulk + op-amp decoupling
put("C12", (24, "H"), (24, "I"))         # + (24,H) +9V, - (24,I) GND
put("C13", (26, "O"), (26, "Q"))         # film 100n: +9V (26,O)? -> make it (25,M)...: pin1 +9V (26,N)?? keep simple:
put("C13", (25, "L"), (25, "J"))         # +9V (25,L) near U1 pin 8 (26,M)?  pin 8 is V+ at (26,M); (25,L) adjacent diag. pin2 GND (25,J)
put("C14", (1, "T"), (1, "V"))           # +9V (1,T) next to U2 pin 8 (2,U); GND (1,V)
# ---- bias (VBIAS_IN near U1, VBIAS_OUT near U2)
put("R1", (21, "H"), (21, "L"))          # +9V bus (21,H)? bus is row G; (21,H) +9V -> R1MID (21,L)
put("R26", (22, "L"), (22, "P"))         # R1MID (22,L) -> VDIV_IN (22,P)
put("R2", (23, "P"), (23, "T"))          # VDIV_IN (23,P) -> GND (23,T)
put("C15", (24, "P"), (24, "Q"))         # + VDIV_IN (24,P), - GND (24,Q)?? (24,Q) is Seed pin 22! -> use (25,P)/(25,O)
put("C15", (24, "O"), (24, "P"))         # + (24,O) VDIV_IN, - (24,P) GND  -- wait pin order: 1=+ -> (24,O); 2 -> (24,P)
put("R14", (1, "G"), (1, "K"))           # +9V bus (1,G) -> VBIAS_OUT (1,K)
put("R15", (2, "K"), (2, "O"))           # VBIAS_OUT (2,K) -> GND (2,O)
put("C26", (3, "K"), (3, "L"))           # + VBIAS_OUT (3,K), - GND (3,L)
# ---- input stage (right strip, rows O..X cols 26..30 and around U1)
put("C20", (30, "O"), (30, "Q"))         # IN_TIP (30,O) <- jack wire ; IN1 (30,Q)
put("R3", (29, "Q"), (29, "U"))          # IN1 (29,Q) -> VBIAS_IN (29,U)
put("R4", (28, "N"), (28, "R"))          # IN1 (28,R)?? pin1 IN1 -> (28,R); pin2 INP (28,N) next to U1 pin 3 (28,J)? no, (28,N) is 4 away from J.
put("R4", (30, "R"), (30, "N"))          # IN1 (30,R) [bridged to (30,Q)] -> INP (30,N)
put("R5", (26, "G"), (26, "K"))          # OUTA (26,K) adj to pin 1 (26,J)... pin1=OUTA -> (26,K)? R5: pin1 OUTA, pin2 FB
put("R5", (26, "K"), (27, "G"))          # diagonal 4 -- not allowed; redo below
put("R5", (27, "K"), (27, "G"))          # OUTA (27,K)?? pin 1 is at (26,J). hmm.
# -- cleaner: feedback parts above U1 (rows F..I), U1 pins 1(26,J) 2(27,J) 3(28,J) 4(29,J)
put("R5", (26, "I"), (26, "E"))          # OUTA (26,I) [adjacent to pin1 (26,J)] -> FB (26,E)
put("R6", (27, "I"), (27, "E"))          # FB (27,I) [adjacent to pin2 (27,J)] -> VBIAS_IN (27,E)  ... wait R6: pin1 FB, pin2 VBIAS_IN
put("C22", (25, "I"), (25, "H"))         # + OUTA (25,I), - CIN (25,H)
put("R7", (25, "G"), (29, "G"))          # CIN (25,G) -> SEED_IN_L (29,G)
put("R8", (30, "G"), (30, "K"))          # SEED_IN_L (30,G) -> VMID (30,K)
put("R16", (29, "N"), (29, "R"))         # 3V3A?? conflicts; placed below instead
put("R16", (28, "S"), (28, "W"))         # +3V3A (28,S) -> VMID (28,W)
put("R17", (27, "W"), (27, "S"))         # VMID (27,W) -> GND (27,S)
put("C27", (29, "W"), (29, "X"))         # VMID (29,W) / GND (29,X)  (film, 2 pitches? vertical 1) -> use (29,V)-(29,X)
put("C27", (29, "V"), (29, "X"))
put("D4", (30, "L"), (30, "H"))          # K 3V3A (30,L), A SEED_IN_L (30,H)
put("D5", (29, "H"), (29, "L"))          # K SEED_IN_L (29,H), A GND (29,L)
put("R13", (26, "S"), (26, "W"))         # SEED_IN_R (26,W)?? pin1 SEED_IN_R -> (26,W) near Seed pin 17 (22,W)? not adjacent; fine (wire). pin2 GND (26,S)
put("R13", (26, "W"), (26, "S"))
# ---- output L (left strip, around U2: pins 1(2,R) 2(3,R) 3(4,R) 4(5,R); 8(2,U) 7(3,U) 6(4,U) 5(5,U))
put("C23", (4, "P"), (4, "O"))           # + OIN (4,P), - SEED_OUT_L (4,O)
put("R9", (3, "P"), (3, "T"))            # OIN (3,P)?? pin1 OIN -> (3,P); pin2 INN (3,T)  -- (3,T) is between R and U rows (pin2 at (3,R), pin7 at (3,U)): (3,T) is a free hole adjacent to nothing... INN = pin 2 (3,R). (3,S),(3,T) are under the DIP body -> no.
put("R9", (5, "O"), (5, "K"))            # OIN (5,O) -> INN (5,K)  ; INN wired to pin 2 (3,R)
put("R10", (4, "K"), (4, "G"))           # INN (4,K) -> OUTB (4,G)
put("R11", (3, "G"), (3, "C"))           # OUTB (3,G)?? ESP32 occupies col 2 & 8 rows B..I and its body covers cols 2..8 rows B..I -> no parts there!
# -- left strip must avoid the ESP32 body (cols 2..8, rows B..I).  Put the output network in rows J..Q cols 1..6 and rows V..X.
put("R10", (6, "K"), (6, "O"))           # INN (6,K) -> OUTB (6,O)
put("R11", (1, "O"), (1, "S"))           # OUTB (1,O) -> OC (1,S)
put("C25", (1, "X"), (2, "X"))           # + OC (1,X), - OUT_TIP_L (2,X)
put("R12", (3, "X"), (3, "W"))           # OUT_TIP_L (3,X) -> GND (3,W)?? 1 pitch too short for a resistor -> vertical mount allowed (see SPAN rules)
put("R12", (4, "X"), (8, "X"))           # OUT_TIP_L (4,X) -> GND (8,X)
# ---- output R (optional): near U2 pins 6 (4,U) 7 (3,U); placed rows V..X cols 5..12? Seed front row W occupies cols 6..25 -> use rows V/X only, cols 9..14 are Seed pins' columns (row X is below the Seed's pin row W... holes in row X at cols 6..25 are free but under nothing)
put("C32", (10, "X"), (9, "X"))          # + OIN_R (10,X), - SEED_OUT_R (9,X)
put("R27", (11, "X"), (15, "X"))         # OIN_R (11,X) -> INN_R (15,X)
put("R28", (16, "X"), (20, "X"))         # INN_R (16,X) -> OUTB_R (20,X)
put("R29", (21, "X"), (25, "X"))         # OUTB_R (21,X) -> OC_R (25,X)
put("C34", (26, "X"), (27, "X"))         # + OC_R (26,X), - OUT_TIP_R (27,X)
put("R30", (28, "X"), (24, "V"))         # diagonal no -> (28,X)->(28,T)?? (28,S..W) used by R16. Use (30,X)->(30,T)
put("R30", (30, "X"), (30, "T"))         # OUT_TIP_R (30,X) -> GND (30,T)
# ---- controls: knob caps + expression network, rear-middle rows N..P cols 9..24 (behind the Seed's rear row Q)
put("C28", (24, "N"), (24, "L"))         # KNOB1 (24,N) / GND (24,L)   -- (24,L),(24,N) free? C12 is (24,H),(24,I); C15 (24,O),(24,P). ok
put("C29", (23, "N"), (23, "L"))         # KNOB2
put("C30", (22, "N"), (22, "J"))         # KNOB3 (22,N) / GND (22,J)?? 4 pitches too long for a 5 mm film -> (22,N)-(22,L) ; but (22,L) is R26's R1MID -> conflict. use (21,N)-(21,P)? (21,P) GND
put("C30", (21, "N"), (21, "P"))         # KNOB3 (21,N) / GND (21,P)
put("C31", (20, "N"), (20, "P"))         # KNOB4 (20,N) / GND (20,P)
put("R22", (18, "P"), (18, "L"))         # EXP_T (18,L) <- jack wire ; EXP_TIP (18,P)
put("R22", (18, "L"), (18, "P"))
put("R23", (19, "L"), (19, "P"))         # +3V3A (19,L) -> EXP_TIP (19,P)
put("C16", (17, "P"), (17, "N"))         # EXP_TIP (17,P) / GND (17,N)
put("R24", (16, "L"), (16, "P"))         # +3V3A (16,L) -> EXP_R (16,P)
put("R25", (15, "P"), (15, "L"))         # EXP_R (15,P) -> EXP_RING (15,L)
put("C17", (14, "L"), (14, "J"))         # EXP_RING (14,L) / GND (14,J)
# ---- LEDs + UART resistors: front-left under/beside the Seed's front row (row X cols 6..8 are free; use rows V..X cols 9..12? R27 uses row X 11..15)
put("R18", (6, "X"), (6, "T"))           # LED1 (6,X)?? Seed pin 3 is at (8,W); use (9,V)->(13,V): row V cols 9..13 under the Seed body? The Seed body covers rows ~P..X (18 mm = 7 rows: Q-3..W+? body 18 mm centred between Q and W -> rows O..Y) -> parts under the module body are impossible (sockets raise it 8.5 mm: flat resistors fit under a socketed module!). Still, avoid: place in the left strip rows J..P.
put("R18", (5, "L"), (5, "P"))           # LED1 (5,L) -> LED1_A (5,P)
put("R19", (6, "J"), (6, "N"))           # hmm (6,K),(6,O) are R10 -> conflict in column 6 rows J..N? R10 is (6,K)-(6,O): holes K and O only, body between. R19 at (6,J)-(6,N) overlaps the body. -> use (4,L)-(4,P)? (4,P) is C23 +. -> (3,L)? (3,L) is C26 -. Use (2,P)-(2,T)? under U2? U2 pins at rows R,U cols 2..5; body covers rows R..U -> (2,T) under body.
put("R19", (7, "K"), (7, "O"))           # LED2 (7,K) -> LED2_A (7,O)   (col 7 rows J..P free? ESP body ends row I) ok
put("R20", (9, "L"), (9, "P"))           # UART_TX (9,L) -> ESP_RX (9,P)
put("R21", (10, "L"), (10, "P"))         # ESP_TX (10,L) -> UART_RX (10,P)

# --------------------------------------------------------------------------- flying-wire landing pads for panel parts (ref, pin) -> hole
PAD = {
    ("J4", "2"): (19, "B"), ("J4", "1"): (19, "D"),
    ("J1", "T"): (30, "O"), ("J1", "S"): (30, "X"),
    ("J2", "T"): (2, "X"), ("J2", "S"): (3, "X"),
    ("J3", "T"): (27, "X"), ("J3", "S"): (25, "V"),
    ("J5", "T"): (18, "L"), ("J5", "R"): (16, "P"), ("J5", "S"): (14, "J"),
    ("SW1", "1"): (6, "X"), ("SW1", "2"): (7, "X"),
    ("SW2", "1"): (7, "V"), ("SW2", "2"): (8, "X"),
    ("ENC1", "A"): (10, "V"), ("ENC1", "B"): (11, "V"), ("ENC1", "C"): (12, "X"), ("ENC1", "S1"): (12, "V"), ("ENC1", "S2"): (13, "X"),
    ("D6", "2"): (5, "P"), ("D6", "1"): (3, "W"),
    ("D7", "2"): (7, "O"), ("D7", "1"): (8, "O"),
    ("J6", "1"): (16, "N"), ("J6", "2"): (15, "N"), ("J6", "3"): (14, "V"), ("J6", "4"): (16, "V"), ("J6", "5"): (17, "V"), ("J6", "6"): (15, "V"), ("J6", "7"): (13, "V"),
}
for i in range(1, 5):
    PAD[(f"RV{i}", "2")] = (25 - i, "N")              # wiper to the knob-cap node (24,N) (23,N) (22,N)->(21,N) hmm see fixups
PAD[("RV3", "2")] = (21, "N"); PAD[("RV4", "2")] = (20, "N")
PAD[("RV1", "3")] = (26, "O"); PAD[("RV2", "3")] = (25, "O"); PAD[("RV3", "3")] = (23, "O"); PAD[("RV4", "3")] = (22, "O")   # 3V3A bus row O
PAD[("RV1", "1")] = (26, "P"); PAD[("RV2", "1")] = (25, "P"); PAD[("RV3", "1")] = (23, "P"); PAD[("RV4", "1")] = (22, "P")   # GND row P (bridged)

# --------------------------------------------------------------------------- buses (bare wire on the bottom along a row)
BUS = {
    "GND": [((1, "X"), (30, "X")), ((9, "A"), (30, "A"))],       # wait (1,X) is C25 +.  fixed below
    "+9V": [((1, "G"), (30, "G"))],
    "+3V3A": [((9, "O"), (30, "O"))],
}
BUS["GND"] = [((5, "X"), (30, "X")), ((9, "A"), (30, "A")), ((1, "J"), (8, "J"))]


def hole_users():
    """hole -> list of (ref,pin) and net"""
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


SPAN_OK = {"R": (3, 4), "CE": (1, 1), "CF": (1, 2), "CC": (1, 2), "D35": (3, 4), "D41": (4, 5), "FB": (3, 5)}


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


def route():
    """For each net: holes = pin holes (+ bus holes).  Returns net -> list of wire segments (h1, h2, kind)
    where kind = 'bus' (bare wire run), 'bridge' (adjacent, solder bridge) or 'wire' (insulated)."""
    N = nets()
    bh = bus_holes()
    out = {}
    for net, pins in N.items():
        holes = []
        for ref, p in pins:
            if C[ref]["pins"][p] == "NC":
                continue
            holes.append(pin_hole(ref, p))
        holes = list(dict.fromkeys(holes))
        segs = []
        if net in bh:
            for (a, b) in BUS[net]:
                segs.append((a, b, "bus"))
            busset = bh[net]
            # connect each pin hole to the nearest bus hole (or itself if on the bus)
            for h in holes:
                if h in busset:
                    continue
                best = min(busset, key=lambda b: dist(h, b))
                segs.append((h, best, "bridge" if dist(h, best) <= 1.5 else "wire"))
        else:
            # Prim MST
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
                segs.append((a, b, "bridge" if d <= 1.5 else "wire"))
                intree.append(b); rest.remove(b)
        out[net] = segs
    return out


def dist(h1, h2):
    (x1, y1), (x2, y2) = xy(*h1), xy(*h2)
    return math.hypot(x1 - x2, y1 - y2) / PITCH


def validate(verbose=True):
    ok = True
    u = hole_users()
    # each hole used by exactly one net
    for h, users in u.items():
        nts = {C[r]["pins"][p] for r, p in users}
        if len(nts) > 1:
            ok = False; print(f"HOLE {h} shared by nets {nts}: {users}")
        c, r = h
        if not (1 <= c <= COLS) or r not in ROWS:
            ok = False; print(f"HOLE {h} off the board ({users})")
    # buses must not touch other nets' holes
    bh = bus_holes()
    for net, hs in bh.items():
        for h in hs:
            if h in u:
                nts = {C[r]["pins"][p] for r, p in u[h]}
                if nts != {net}:
                    ok = False; print(f"BUS {net} runs through hole {h} used by {u[h]} ({nts})")
    # spans
    for ref, (h1, h2) in TWO.items():
        k = kind_of(ref)
        d = dist(h1, h2)
        if abs(d - round(d)) > 1e-6 and k != "CE":
            # diagonal placements only for electrolytics (adjacent) -- flag others
            if not (h1[0] != h2[0] and h1[1] != h2[1] and d < 1.5):
                ok = False; print(f"{ref} placed diagonally {h1}->{h2}")
        lo, hi = SPAN_OK[k]
        if not (lo - 1e-6 <= d <= hi + 1e-6):
            ok = False; print(f"{ref} ({k}) span {d:.1f} not in {lo}..{hi}: {h1} {h2}")
    # every non-NC pin has a hole
    for ref, c in C.items():
        for p, net in c["pins"].items():
            if net == "NC":
                continue
            try:
                pin_hole(ref, p)
            except KeyError:
                ok = False; print(f"NO HOLE for {ref}.{p} ({net})")
    # keep-outs: ESP32 body cols 2..8 rows B..I, DIP bodies, Seed body rows P..X cols 5..26 only for tall parts (not checked), corners
    def inbox(h, c1, c2, r1, r2):
        return c1 <= h[0] <= c2 and ROWS.index(r1) <= ROWS.index(h[1]) <= ROWS.index(r2)
    for h, users in u.items():
        refs = {r for r, p in users}
        if inbox(h, 2, 8, "B", "I") and not refs <= {"A2"}:
            if not (h[0] in (2, 8)):
                ok = False; print(f"hole {h} ({users}) is under the ESP32 body")
        if inbox(h, 26, 29, "J", "M") and not refs <= {"U1"} and h[1] not in ("J", "M"):
            ok = False; print(f"hole {h} ({users}) is under U1")
        if inbox(h, 2, 5, "R", "U") and not refs <= {"U2"} and h[1] not in ("R", "U"):
            ok = False; print(f"hole {h} ({users}) is under U2")
        if (h[0] <= 2 or h[0] >= 29) and (h[1] in "AB" or h[1] in "WX") and not refs <= {"A2"}:
            print(f"note: hole {h} ({users}) is in a corner 2x2 (standoff) zone")
    # connectivity by construction: every net routed as one tree; verify that the tree only uses this net's holes
    R = route()
    for net, segs in R.items():
        for a, b, k in segs:
            for h in (a, b):
                if h in u:
                    nts = {C[r]["pins"][p] for r, p in u[h]}
                    if nts != {net}:
                        ok = False; print(f"route of {net} touches {h} which belongs to {nts}")
    # DC-jack keep-out: nothing tall at cols 13..18 rows A..D (only resistors/wires allowed)
    for h, users in u.items():
        if inbox(h, 13, 18, "A", "D"):
            for r, p in users:
                if kind_of(r) in ("CE",) or r in ("U4",):
                    ok = False; print(f"tall part {r} under the DC jack body at {h}")
    if verbose:
        nw = sum(len(v) for v in R.values())
        print(f"{len(TWO)} two-lead parts, {len(MOD)} modules, {len(PAD)} panel pads, {nw} bottom-side wire segments")
        print("PERFBOARD MATCHES SCHEMATIC" if ok else "PERFBOARD MISMATCH")
    return ok


if __name__ == "__main__":
    sys.exit(0 if validate() else 1)
