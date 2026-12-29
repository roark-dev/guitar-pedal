#!/usr/bin/env python3
"""Breadboard layout (three 830-point boards) for the BT pedal, as data + a validator.

Node naming:  (board, half, col)  half = "t" (rows a-e, above the channel) or "b" (rows f-j)
              (board, "rt+") / (board, "rt-")  top rails red / blue;  (board, "rb+") / (board, "rb-") bottom rails.
Columns 1..63.  Row letters are assigned automatically for drawing.

Board A = power chain + Seed3.   Board B = analog (U1, U2, bias, in/out networks).
Board C = ESP32-C3 + controls (knob caps, LED resistors, expression network, UART resistors).
Boards sit side by side in the order  B | A | C  so that the Seed3's audio pins (right end of its
bottom row... see ORIENTATION below) are close to board B and its control pins close to board C.

ORIENTATION of the Seed3 on board A: USB-C pointing LEFT (toward column 1). Then the BOTTOM row
(row h) carries pins 1..20 left->right in columns 34..53 and the TOP row (row d) carries pins
40..21 left->right in columns 34..53.  (Pinout card: USB up, pin 1 top-left; rotate 90 deg CCW.)

Validation (run this file): every column-half holds one net, <= 5 leads/wires per column-half,
lead spans fit the part, and the resulting connectivity equals tools/btpedal_netlist.py.
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
from btpedal_netlist import C, nets, POWER_NETS, ESP_PIN_NAMES, OLED_PIN_NAMES

BOARDS = {"A": "Board A — power + Seed3", "B": "Board B — analog", "C": "Board C — ESP32-C3 + controls"}
RAIL_NETS = {
    ("A", "rt+"): "+9V", ("A", "rt-"): "GND", ("A", "rb+"): "+3V3A", ("A", "rb-"): "GND",
    ("B", "rt+"): "+9V", ("B", "rt-"): "GND", ("B", "rb+"): "+3V3A", ("B", "rb-"): "GND",
    ("C", "rt+"): "+3V3A", ("C", "rt-"): "GND", ("C", "rb+"): "+3V3A", ("C", "rb-"): "GND",
}
STAGES = ["A", "B", "C", "D", "E", "F", "G", "H"]
STAGE_TITLES = {
    "A": "Power rails from the 9 V supply",
    "B": "Bias voltages (TL072s powered)",
    "C": "Input buffer + clamps",
    "D": "Seed3 in, USB first, then 9 V, pass-through firmware",
    "E": "Output buffer(s)",
    "F": "Pots, footswitches, encoder, LEDs, expression jack",
    "G": "OLED",
    "H": "ESP32-C3 + UART cross-wiring",
}

# --------------------------------------------------------------------------- modules
# ref -> dict(board, col0, rows=(top_row, bottom_row), top_pins=[pins left->right in top row], bot_pins=[...])
MODULES = {
    "A1": dict(board="A", col0=34, rows=("d", "h"), stage="D",
               top_pins=[str(n) for n in range(40, 20, -1)],       # 40..21
               bot_pins=[str(n) for n in range(1, 21)],            # 1..20
               label="Daisy Seed3 (USB-C to the LEFT)"),
    "U1": dict(board="B", col0=10, rows=("e", "f"), stage="B",
               top_pins=["8", "7", "6", "5"], bot_pins=["1", "2", "3", "4"], label="U1 TL072 (notch LEFT)"),
    "U2": dict(board="B", col0=30, rows=("e", "f"), stage="B",
               top_pins=["8", "7", "6", "5"], bot_pins=["1", "2", "3", "4"], label="U2 TL072 (notch LEFT)"),
    # ESP32-C3 Super Mini, USB pointing LEFT: bottom row = 5V GND 3V3 GPIO4 GPIO3 GPIO2 GPIO1 GPIO0 (left->right),
    # top row = GPIO5 GPIO6 GPIO7 GPIO8 GPIO9 GPIO10 GPIO20 GPIO21.  (Check your board's silkscreen!)
    "A2": dict(board="C", col0=2, rows=("d", "h"), stage="H",
               top_pins=[str(n) for n in range(9, 17)], bot_pins=[str(n) for n in range(1, 9)],
               label="ESP32-C3 Super Mini (USB to the LEFT)"),
    # 7805: three legs in a row in the top half of board A (IN, GND, OUT), heatsink upright
    "U4": dict(board="A", col0=9, rows=("c", None), stage="A", top_pins=["1", "2", "3"], bot_pins=[], label="U4 7805 + heatsink"),
}


def module_pin_nodes():
    m = {}
    for ref, d in MODULES.items():
        for i, p in enumerate(d["top_pins"]):
            m[(ref, p)] = (d["board"], "t", d["col0"] + i)
        for i, p in enumerate(d["bot_pins"]):
            m[(ref, p)] = (d["board"], "b", d["col0"] + i)
    return m


# --------------------------------------------------------------------------- two-lead parts
# (ref, stage, node_pin1, node_pin2)  -- pin "1"/"2" per the KiCad symbol (diode: 1=K, 2=A; electrolytic: 1=+)
P = []
def part(ref, stage, n1, n2):
    P.append((ref, stage, n1, n2))

A, B, Cb = "A", "B", "C"
# ---- stage A: power chain on board A, top half
part("C2", "A", (A, "t", 2), (A, "t", 3))
part("D1", "A", (A, "t", 6), (A, "t", 2))            # K at col 6 (+9V), A at col 2 (+9V_RAW)
part("C1", "A", (A, "t", 6), (A, "t", 7))
part("C3", "A", (A, "t", 9), (A, "t", 10))
part("D2", "A", (A, "t", 8), (A, "t", 11))           # K col 8 (-> jumper to IN col 9), A col 11 (OUT)
part("C4", "A", (A, "t", 11), (A, "t", 12))
part("C5", "A", (A, "t", 11), (A, "t", 12))
part("FB2", "A", (A, "t", 11), (A, "t", 14))
part("D3", "A", (A, "t", 18), (A, "t", 14))          # K col 18 (ESP_5V), A col 14
part("C6", "A", (A, "t", 18), (A, "t", 19))
part("C7", "A", (A, "t", 18), (A, "t", 19))
part("FB1", "A", (A, "t", 21), (A, "t", 24))
part("C8", "A", (A, "t", 24), (A, "t", 25))
part("C9", "A", (A, "t", 24), (A, "t", 25))
part("C12", "B", (B, "rt+"), (B, "rt-"))             # across board B's top rails (0.1 in apart)
# ---- stage B: bias on board B
part("C13", "B", (B, "t", 10), (B, "t", 8))
part("R1", "B", (B, "t", 21), (B, "t", 17))          # pin1 +9V (col 21), pin2 R1MID (col 17)
part("R26", "B", (B, "t", 17), (B, "t", 13))         # R1MID -> VDIV_IN (U1 pin 5 column)
part("R2", "B", (B, "t", 13), (B, "t", 9))
part("C15", "B", (B, "t", 13), (B, "t", 14))
part("C14", "B", (B, "t", 30), (B, "t", 28))
part("R14", "B", (B, "t", 37), (B, "t", 33))         # +9V node col 37 -> VBIAS_OUT (U2 pin 5 column)
part("R15", "B", (B, "t", 33), (B, "t", 29))
part("C26", "B", (B, "t", 33), (B, "t", 34))
# ---- stage C: input buffer on board B (bottom half around U1A)
part("C20", "C", (B, "b", 18), (B, "b", 16))         # pin1 IN_TIP col 18, pin2 IN1 col 16
part("R3", "C", (B, "b", 16), (B, "b", 20))          # IN1 -> VBIAS_IN node col 20
part("R4", "C", (B, "b", 16), (B, "b", 12))          # IN1 -> INP (U1 pin 3)
part("R5", "C", (B, "b", 10), (B, "b", 7))           # OUTA -> FB node col 7
part("R6", "C", (B, "b", 7), (B, "b", 3))            # FB -> VBIAS_IN node col 3
part("C22", "C", (B, "b", 10), (B, "b", 9))          # + at OUTA
part("R7", "C", (B, "b", 9), (B, "b", 5))            # CIN -> SEED_IN node col 5
part("R8", "C", (B, "b", 5), (B, "b", 1))            # SEED_IN -> VMID col 1
part("D5", "C", (B, "b", 5), (B, "b", 2))            # K SEED_IN, A GND col 2
part("D4", "C", (B, "b", 8), (B, "b", 4))            # K 3V3A node col 8, A SEED_IN (col 4 = jumpered to 5)
part("R16", "C", (B, "t", 1), (B, "t", 4))           # 3V3A node col 1 (top) -> VMID col 4 (top)
part("R17", "C", (B, "t", 4), (B, "t", 8))           # VMID -> GND col 8 (top)
part("C27", "C", (B, "t", 4), (B, "t", 6))           # VMID -> GND col 6 (top)
# ---- stage D: on board A
part("R13", "D", (A, "b", 50), (A, "b", 54))         # Seed pin 17 -> GND node col 54
part("C10", "G", (A, "t", 28), (A, "t", 29))         # 3V3D node col 28, GND col 29
part("C11", "G", (A, "t", 28), (A, "t", 29))
# ---- stage E: output L on board B (bottom half around U2A)
part("C23", "E", (B, "b", 27), (B, "b", 26))         # + at OIN col 27, - SEED_OUT_L col 26
part("R9", "E", (B, "b", 27), (B, "b", 31))          # OIN -> INN (U2 pin 2)
part("R10", "E", (B, "b", 31), (B, "b", 35))         # INN -> OUTB node col 35 (jumpered from pin 1)
part("R11", "E", (B, "b", 35), (B, "b", 39))         # OUTB -> OC col 39
part("C25", "E", (B, "b", 39), (B, "b", 40))         # + at OC, - OUT_TIP_L col 40
part("R12", "E", (B, "b", 40), (B, "b", 44))         # OUT_TIP_L -> GND col 44
# ---- stage E: output R (optional) on board B top half right of U2
part("C32", "E", (B, "t", 42), (B, "t", 41))         # + OIN_R col 42, - SEED_OUT_R col 41
part("R27", "E", (B, "t", 42), (B, "t", 46))         # OIN_R -> INN_R node col 46
part("R28", "E", (B, "t", 46), (B, "t", 50))         # INN_R -> OUTB_R node col 50
part("R29", "E", (B, "t", 50), (B, "t", 54))         # OUTB_R -> OC_R col 54
part("C34", "E", (B, "t", 54), (B, "t", 55))         # + OC_R, - OUT_TIP_R col 55
part("R30", "E", (B, "t", 55), (B, "t", 59))         # OUT_TIP_R -> GND col 59
# ---- stage F: controls on board C
part("C28", "F", (Cb, "t", 25), (Cb, "t", 27))       # KNOB1 node col 25, GND col 27
part("C29", "F", (Cb, "t", 29), (Cb, "t", 31))       # KNOB2 node col 29
part("C30", "F", (Cb, "b", 25), (Cb, "b", 27))       # KNOB3 node col 25 bottom
part("C31", "F", (Cb, "b", 29), (Cb, "b", 31))       # KNOB4 node col 29 bottom
part("R18", "F", (Cb, "b", 12), (Cb, "b", 16))       # LED1 net col 12 -> LED1_A col 16
part("R19", "F", (Cb, "b", 18), (Cb, "b", 22))       # LED2 net col 18 -> LED2_A col 22
part("R22", "F", (Cb, "t", 36), (Cb, "t", 40))       # EXP_T col 36 -> EXP_TIP col 40
part("R23", "F", (Cb, "t", 44), (Cb, "t", 40))       # 3V3A node col 44 -> EXP_TIP
part("C16", "F", (Cb, "t", 40), (Cb, "t", 42))       # EXP_TIP -> GND col 42
part("R24", "F", (Cb, "b", 40), (Cb, "b", 36))       # 3V3A node col 40 (bottom) -> EXP_R col 36
part("R25", "F", (Cb, "b", 36), (Cb, "b", 32))       # EXP_R -> EXP_RING col 32
part("C17", "F", (Cb, "b", 32), (Cb, "b", 34))       # EXP_RING -> GND col 34
# ---- stage H: UART resistors on board C top half
part("R20", "H", (Cb, "t", 12), (Cb, "t", 16))       # UART_TX node col 12 -> ESP_RX col 16
part("R21", "H", (Cb, "t", 18), (Cb, "t", 22))       # ESP_TX node col 18 -> UART_RX col 22

# --------------------------------------------------------------------------- jumpers (stage, node, node, colour)
J = []
def jumper(stage, n1, n2, color):
    J.append((stage, n1, n2, color))

RED, BLK, ORG, BLU, GRN, YEL, WHT, VIO, GRY = "red", "black", "orange", "blue", "green", "yellow", "white", "violet", "grey"
# stage A: board A power
jumper("A", (A, "t", 3), (A, "rt-"), BLK)
jumper("A", (A, "t", 6), (A, "rt+"), RED)
jumper("A", (A, "t", 7), (A, "rt-"), BLK)
jumper("A", (A, "rt+"), (A, "t", 9), RED)
jumper("A", (A, "t", 8), (A, "t", 9), RED)
jumper("A", (A, "t", 10), (A, "rt-"), BLK)
jumper("A", (A, "t", 12), (A, "rt-"), BLK)
jumper("A", (A, "t", 19), (A, "rt-"), BLK)
jumper("A", (A, "rt+"), (A, "t", 21), RED)
jumper("A", (A, "t", 25), (A, "rt-"), BLK)
# rail links: within A (top GND <-> bottom GND), A->B (+9V, GND), A->C (3V3A, GND)
jumper("A", (A, "rt-"), (A, "rb-"), BLK)
jumper("A", (A, "rt+"), (B, "rt+"), RED)
jumper("A", (A, "rt-"), (B, "rt-"), BLK)
jumper("A", (B, "rt-"), (B, "rb-"), BLK)
jumper("A", (A, "rb-"), (Cb, "rt-"), BLK)
jumper("A", (Cb, "rt-"), (Cb, "rb-"), BLK)
jumper("D", (A, "rb+"), (B, "rb+"), ORG)              # 3V3A appears once the Seed3 is in
jumper("D", (A, "rb+"), (Cb, "rt+"), ORG)
jumper("D", (Cb, "rt+"), (Cb, "rb+"), ORG)
# stage B: bias on board B
jumper("B", (B, "t", 10), (B, "rt+"), RED)            # U1 V+
jumper("B", (B, "t", 8), (B, "rt-"), BLK)             # C13 / R17 GND node
jumper("B", (B, "b", 13), (B, "rb-"), BLK)            # U1 pin 4 GND
jumper("B", (B, "t", 11), (B, "t", 12), BLU)          # U1B follower: out -> -in
jumper("B", (B, "t", 21), (B, "rt+"), RED)            # R1 top
jumper("B", (B, "t", 9), (B, "rt-"), BLK)             # R2 bottom
jumper("B", (B, "t", 14), (B, "rt-"), BLK)            # C15 -
jumper("B", (B, "t", 30), (B, "rt+"), RED)            # U2 V+
jumper("B", (B, "t", 28), (B, "rt-"), BLK)            # C14 GND
jumper("B", (B, "b", 33), (B, "rb-"), BLK)            # U2 pin 4 GND
jumper("B", (B, "b", 32), (B, "t", 33), GRN)          # VBIAS_OUT: U2 pin 3 <-> pin 5 node
jumper("B", (B, "t", 37), (B, "rt+"), RED)            # R14 top
jumper("B", (B, "t", 29), (B, "rt-"), BLK)            # R15 bottom
jumper("B", (B, "t", 34), (B, "rt-"), BLK)            # C26 -
# stage C: input buffer
jumper("C", (B, "b", 7), (B, "b", 11), BLU)           # FB node <-> U1 pin 2
jumper("C", (B, "b", 3), (B, "t", 11), GRN)           # VBIAS_IN -> R6 end
jumper("C", (B, "b", 20), (B, "t", 11), GRN)          # VBIAS_IN -> R3 end
jumper("C", (B, "b", 2), (B, "rb-"), BLK)             # D5 anode GND
jumper("C", (B, "b", 8), (B, "rb+"), ORG)             # D4 cathode 3V3A
jumper("C", (B, "b", 4), (B, "b", 5), YEL)            # SEED_IN node extension
jumper("C", (B, "t", 1), (B, "rb+"), ORG)             # R16 top -> 3V3A (long, to the bottom rail)
jumper("C", (B, "t", 6), (B, "rt-"), BLK)             # C27 GND
jumper("C", (B, "t", 4), (B, "b", 1), VIO)            # VMID top <-> R8 end
# stage D: Seed3
jumper("D", (A, "t", 34), (A, "rt-"), BLK)            # pin 40 GND
jumper("D", (A, "t", 24), (A, "t", 35), RED)          # SEED_VIN -> pin 39
jumper("D", (A, "t", 53), (A, "rb+"), ORG)            # pin 21 3V3A -> bottom red rail
jumper("D", (A, "b", 53), (A, "rb-"), BLK)            # pin 20 AGND
jumper("D", (A, "b", 54), (A, "rb-"), BLK)            # R13 GND
jumper("D", (B, "b", 4), (A, "b", 49), YEL)           # SEED_IN_L -> pin 16
jumper("D", (A, "b", 51), (B, "b", 26), WHT)          # pin 18 -> output L input
jumper("D", (A, "b", 52), (B, "t", 41), GRY)          # pin 19 -> output R input (optional)
# stage E: outputs
jumper("E", (B, "b", 30), (B, "b", 35), BLU)          # U2 pin 1 -> OUTB node
jumper("E", (B, "b", 44), (B, "rb-"), BLK)            # R12 GND
jumper("E", (B, "t", 31), (B, "t", 50), BLU)          # U2 pin 7 -> OUTB_R node
jumper("E", (B, "t", 32), (B, "t", 46), VIO)          # U2 pin 6 -> INN_R node
jumper("E", (B, "t", 59), (B, "rt-"), BLK)            # R30 GND
# stage F: controls (board C <-> Seed on board A)
jumper("F", (Cb, "t", 25), (A, "t", 52), GRN)         # KNOB1 -> pin 22
jumper("F", (Cb, "t", 29), (A, "t", 51), GRN)         # KNOB2 -> pin 23
jumper("F", (Cb, "b", 25), (A, "t", 50), GRN)         # KNOB3 -> pin 24
jumper("F", (Cb, "b", 29), (A, "t", 49), GRN)         # KNOB4 -> pin 25
jumper("F", (Cb, "t", 27), (Cb, "rt-"), BLK)
jumper("F", (Cb, "t", 31), (Cb, "rt-"), BLK)
jumper("F", (Cb, "b", 27), (Cb, "rb-"), BLK)
jumper("F", (Cb, "b", 31), (Cb, "rb-"), BLK)
jumper("F", (Cb, "b", 12), (A, "b", 36), BLU)         # LED1 net -> pin 3
jumper("F", (Cb, "b", 18), (A, "b", 37), BLU)         # LED2 net -> pin 4
jumper("F", (Cb, "t", 40), (A, "t", 48), YEL)         # EXP_TIP -> pin 26
jumper("F", (Cb, "b", 32), (A, "t", 47), YEL)         # EXP_RING -> pin 27
jumper("F", (Cb, "t", 44), (Cb, "rt+"), ORG)          # R23 pull-up 3V3A
jumper("F", (Cb, "t", 42), (Cb, "rt-"), BLK)          # C16 GND
jumper("F", (Cb, "b", 40), (Cb, "rb+"), ORG)          # R24 3V3A
jumper("F", (Cb, "b", 34), (Cb, "rb-"), BLK)          # C17 GND
# stage G: OLED supply node on board A
jumper("G", (A, "t", 36), (A, "t", 28), ORG)          # pin 38 3V3D -> node
jumper("G", (A, "t", 29), (A, "rt-"), BLK)
# stage H: ESP32
jumper("H", (A, "t", 18), (Cb, "b", 2), RED)          # ESP_5V -> ESP 5V pin
jumper("H", (Cb, "b", 3), (Cb, "rb-"), BLK)           # ESP GND
jumper("H", (A, "b", 47), (Cb, "t", 12), BLU)         # Seed pin 14 TX -> R20
jumper("H", (Cb, "t", 16), (Cb, "b", 5), BLU)         # R20 -> ESP GPIO4
jumper("H", (Cb, "t", 2), (Cb, "t", 18), WHT)         # ESP GPIO5 TX -> R21
jumper("H", (Cb, "t", 22), (A, "b", 48), WHT)         # R21 -> Seed pin 15 RX

# --------------------------------------------------------------------------- flying wires to panel parts (stage, ref, pin, node, colour)
W = []
def wire(stage, ref, pin, node, color):
    W.append((stage, ref, pin, node, color))

wire("A", "J4", "2", (A, "t", 2), RED)                 # sleeve = +9V_RAW
wire("A", "J4", "1", (A, "t", 3), BLK)                 # centre = GND
wire("C", "J1", "T", (B, "b", 18), WHT)
wire("C", "J1", "S", (B, "rb-"), BLK)
wire("E", "J2", "T", (B, "b", 40), WHT)
wire("E", "J2", "S", (B, "rb-"), BLK)
wire("E", "J3", "T", (B, "t", 55), GRY)
wire("E", "J3", "S", (B, "rt-"), BLK)
for i, node in ((1, (Cb, "t", 25)), (2, (Cb, "t", 29)), (3, (Cb, "b", 25)), (4, (Cb, "b", 29))):
    wire("F", f"RV{i}", "2", node, GRN)
    wire("F", f"RV{i}", "3", (Cb, "rt+") if i <= 2 else (Cb, "rb+"), ORG)
    wire("F", f"RV{i}", "1", (Cb, "rt-") if i <= 2 else (Cb, "rb-"), BLK)
wire("F", "SW1", "1", (A, "b", 34), BLU); wire("F", "SW1", "2", (A, "rb-"), BLK)
wire("F", "SW2", "1", (A, "b", 35), BLU); wire("F", "SW2", "2", (A, "rb-"), BLK)
wire("F", "ENC1", "A", (A, "b", 38), GRN); wire("F", "ENC1", "B", (A, "b", 39), GRN); wire("F", "ENC1", "C", (A, "rb-"), BLK)
wire("F", "ENC1", "S1", (A, "b", 40), BLU); wire("F", "ENC1", "S2", (A, "rb-"), BLK)
wire("F", "D6", "2", (Cb, "b", 16), RED); wire("F", "D6", "1", (Cb, "rb-"), BLK)
wire("F", "D7", "2", (Cb, "b", 22), BLU); wire("F", "D7", "1", (Cb, "rb-"), BLK)
wire("F", "J5", "T", (Cb, "t", 36), YEL); wire("F", "J5", "R", (Cb, "b", 36), ORG); wire("F", "J5", "S", (Cb, "rt-"), BLK)
wire("G", "J6", "1", (A, "t", 29), BLK); wire("G", "J6", "2", (A, "t", 28), ORG)
wire("G", "J6", "3", (A, "b", 42), YEL); wire("G", "J6", "4", (A, "b", 44), BLU); wire("G", "J6", "5", (A, "b", 45), WHT)
wire("G", "J6", "6", (A, "b", 43), GRN); wire("G", "J6", "7", (A, "b", 41), GRY)

# --------------------------------------------------------------------------- part drawing kinds / lead-span rules (in 0.1 in columns)
def kind_of(ref):
    c = C[ref]
    lib, v, fp = c["lib"], c["value"], c["fp"]
    if lib == "Device:R":
        return "R"
    if lib == "Device:C_Polarized":
        return "CE"
    if lib == "Device:C":
        return "CF" if ("Rect" in fp) else "CC"
    if lib == "Device:D_Schottky":
        return "D41"
    if lib == "Device:D":
        return "D35"
    if lib == "Device:FerriteBead":
        return "FB"
    return "?"


SPAN_OK = {"R": (3, 4), "CE": (1, 1), "CF": (2, 2), "CC": (1, 2), "D35": (3, 4), "D41": (4, 5), "FB": (3, 5)}


# --------------------------------------------------------------------------- validation
class UF:
    def __init__(self):
        self.p = {}

    def f(self, x):
        self.p.setdefault(x, x)
        while self.p[x] != x:
            self.p[x] = self.p[self.p[x]]
            x = self.p[x]
        return x

    def u(self, a, b):
        self.p[self.f(a)] = self.f(b)


def connectivity(upto_stage="H"):
    """union-find over nodes; returns (uf, pin_node) for all items with stage <= upto_stage"""
    order = {s: i for i, s in enumerate(STAGES)}
    uf = UF()
    pin_node = {}
    for (ref, st, n1, n2) in P:
        if order[st] <= order[upto_stage]:
            pin_node[(ref, "1")] = n1
            pin_node[(ref, "2")] = n2
            uf.f(n1); uf.f(n2)
    for ref, d in MODULES.items():
        if order[d["stage"]] <= order[upto_stage]:
            for k, v in module_pin_nodes().items():
                if k[0] == ref:
                    pin_node[k] = v
                    uf.f(v)
    for (st, n1, n2, col) in J:
        if order[st] <= order[upto_stage]:
            uf.u(n1, n2)
    for (st, ref, pin, node, col) in W:
        if order[st] <= order[upto_stage]:
            pin_node[(ref, pin)] = node
            uf.f(node)
    # rails that carry the same net on different boards are only joined by explicit jumpers (checked below)
    return uf, pin_node


def validate(verbose=True):
    ok = True
    uf, pin_node = connectivity("H")
    # 1. hole counts per column-half
    use = {}
    for (ref, st, n1, n2) in P:
        for n in (n1, n2):
            use.setdefault(n, []).append(ref)
    for (st, n1, n2, col) in J:
        for n in (n1, n2):
            use.setdefault(n, []).append("jumper")
    for (st, ref, pin, node, col) in W:
        use.setdefault(node, []).append(f"wire {ref}.{pin}")
    modcols = {}
    for ref, d in MODULES.items():
        for k, v in module_pin_nodes().items():
            if k[0] == ref:
                modcols[v] = ref
                use.setdefault(v, []).append(f"{ref} pin")
    for n, items in use.items():
        if len(n) == 3:
            if len(items) > 5:
                ok = False; print(f"TOO MANY leads in {n}: {items}")
    # 2. spans
    for (ref, st, n1, n2) in P:
        k = kind_of(ref)
        if n1[1] in ("t", "b") and n2[1] in ("t", "b"):
            if n1[0] != n2[0] or n1[1] != n2[1]:
                ok = False; print(f"{ref} spans boards/halves: {n1} {n2}")
            else:
                span = abs(n1[2] - n2[2])
                lo, hi = SPAN_OK[k]
                if not (lo <= span <= hi):
                    ok = False; print(f"{ref} ({k}) span {span} not in {lo}..{hi}: {n1} {n2}")
        elif n1[1].startswith("r") and n2[1].startswith("r"):
            pass   # across rails (C12)
        else:
            ok = False; print(f"{ref} between a rail and a column: {n1} {n2}")
    # 3. every schematic pin placed exactly once (NC pins may be absent)
    placed = set(pin_node)
    for ref, c in C.items():
        for pin, net in c["pins"].items():
            if net == "NC":
                continue
            if (ref, pin) not in placed:
                ok = False; print(f"NOT PLACED: {ref}.{pin} ({net})")
    for k in placed:
        if k[0] not in C:
            ok = False; print(f"unknown part {k}")
    # 4. nets
    groups = {}
    for k, n in pin_node.items():
        if k[0] in C and C[k[0]]["pins"].get(k[1], "NC") == "NC":
            continue
        groups.setdefault(uf.f(n), set()).add(k)
    bb = {frozenset(v) for v in groups.values()}
    ref_nets = {frozenset(v): name for name, v in nets().items()}
    for s, name in ref_nets.items():
        if s not in bb:
            ok = False
            print(f"NET MISMATCH for {name}: schematic {sorted(s)}")
            for g in bb:
                if g & s:
                    print(f"    breadboard group has {sorted(g & s)} plus {sorted(g - s)}")
    for g in bb:
        if g not in ref_nets:
            if not any(g & s for s in ref_nets):
                ok = False; print(f"EXTRA breadboard net {sorted(g)}")
    # 5. rail nets consistent: each rail must be in the group of the net it is labelled with
    for rail, name in RAIL_NETS.items():
        root = uf.f(rail)
        members = groups.get(root, set())
        want = set(nets()[name])
        if not members:
            print(f"warning: rail {rail} ({name}) has no parts on it")
        elif not (members <= want):
            ok = False; print(f"RAIL {rail} labelled {name} but carries {sorted(members - want)[:5]}")
    if verbose:
        print(f"{len(P)} two-lead parts, {len(MODULES)} modules, {len(J)} jumpers, {len(W)} panel wires")
        print("BREADBOARD MATCHES SCHEMATIC" if ok else "BREADBOARD MISMATCH")
    return ok


if __name__ == "__main__":
    sys.exit(0 if validate() else 1)
