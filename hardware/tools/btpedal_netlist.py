#!/usr/bin/env python3
"""BT-pedal circuit: the single source of truth.

Every component, its KiCad symbol, footprint, value, and pin -> net assignment.
Used by: gen_schematic.py (KiCad 8 schematic), gen_bom.py (BOM.csv + SHOPPING-DELTA.md),
check_netlist.py (compares kicad-cli's exported netlist with this file), and the
assembly diagram renderer (harness tables).

Pin numbers follow the KiCad library symbols (see gen_schematic.py for which symbol).
Net names: +9V_RAW, +9V, +5V, 5V_FB, ESP_5V, SEED_VIN, +3V3A, +3V3D, GND, and signals.
GND is the one and only ground; AGND (Seed3 pin 20) is tied to it (datasheet requirement).
"""

# footprints (for Ben's future PCB; irrelevant for breadboard/perfboard)
FP_R = "Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P10.16mm_Horizontal"
FP_CFILM = "Capacitor_THT:C_Rect_L7.2mm_W2.5mm_P5.00mm_FKS2_FKP2_MKS2_MKP2"
FP_CCER = "Capacitor_THT:C_Disc_D5.0mm_W2.5mm_P5.00mm"
FP_CP10 = "Capacitor_THT:CP_Radial_D5.0mm_P2.00mm"
FP_CP47 = "Capacitor_THT:CP_Radial_D6.3mm_P2.50mm"
FP_DIP8 = "Package_DIP:DIP-8_W7.62mm_Socket"
FP_TO220 = "Package_TO_SOT_THT:TO-220-3_Vertical"
FP_D35 = "Diode_THT:D_DO-35_SOD27_P7.62mm_Horizontal"
FP_D41 = "Diode_THT:D_DO-41_SOD81_P10.16mm_Horizontal"
FP_LED5 = "LED_THT:LED_D5.0mm"
FP_POT = "Potentiometer_THT:Potentiometer_Alpha_RD901F-40-00D_Single_Vertical"
FP_FB = "Inductor_THT:L_Axial_L5.3mm_D2.2mm_P10.16mm_Horizontal_Vishay_IM-1"
FP_DAISY = "Module:Electrosmith_Daisy_Seed"

C = {}   # ref -> dict


def add(ref, lib, value, pins, fp="", desc="", onhand=True, panel=False, group="", note=""):
    C[ref] = dict(ref=ref, lib=lib, value=value, pins=dict(pins), fp=fp, desc=desc,
                  onhand=onhand, panel=panel, group=group, note=note)


# ------------------------------------------------------------------ POWER
add("J4", "Connector:Barrel_Jack_Switch", "DC-099 2.1mm", {"1": "GND", "2": "+9V_RAW", "3": "NC"},
    desc="DC jack, 9 V centre-negative: centre pin = GND, sleeve = +9 V", panel=True, group="power")
add("D1", "Device:D_Schottky", "1N5817", {"1": "+9V", "2": "+9V_RAW"}, FP_D41, "reverse-polarity series diode", group="power")
add("C2", "Device:C", "100n", {"1": "+9V_RAW", "2": "GND"}, FP_CCER, "ceramic, across the DC jack", group="power")
add("C1", "Device:C_Polarized", "100u/25V", {"1": "+9V", "2": "GND"}, FP_CP47, "9 V bulk", group="power")
add("C3", "Device:C", "100n", {"1": "+9V", "2": "GND"}, FP_CCER, "ceramic at 7805 IN", group="power")
add("U4", "Regulator_Linear:L7805", "7805", {"1": "+9V", "2": "GND", "3": "+5V"}, FP_TO220, "5 V regulator, with heatsink", group="power")
add("D2", "Device:D", "1N4148", {"1": "+9V", "2": "+5V"}, FP_D35, "7805 reverse-current protection (OUT->IN)", group="power")
add("C4", "Device:C_Polarized", "100u/25V", {"1": "+5V", "2": "GND"}, FP_CP47, "5 V bulk", group="power")
add("C5", "Device:C", "100n", {"1": "+5V", "2": "GND"}, FP_CCER, "ceramic at 7805 OUT", group="power")
add("FB2", "Device:FerriteBead", "76R@100MHz", {"1": "+5V", "2": "5V_FB"}, FP_FB, "bead to ESP32 branch", group="power")
add("D3", "Device:D_Schottky", "1N5817", {"1": "ESP_5V", "2": "5V_FB"}, FP_D41, "blocks USB back-feed into the 5 V rail", group="power")
add("C6", "Device:C_Polarized", "100u/25V", {"1": "ESP_5V", "2": "GND"}, FP_CP47, "ESP32 TX-burst reservoir", group="power")
add("C7", "Device:C", "100n", {"1": "ESP_5V", "2": "GND"}, FP_CCER, "ceramic at ESP32 5V pin", group="power")
add("FB1", "Device:FerriteBead", "76R@100MHz", {"1": "+9V", "2": "SEED_VIN"}, FP_FB, "bead to Seed3 VIN", group="power")
add("C8", "Device:C_Polarized", "47u/25V", {"1": "SEED_VIN", "2": "GND"}, FP_CP47, "Seed3 VIN bulk", group="power")
add("C9", "Device:C", "100n", {"1": "SEED_VIN", "2": "GND"}, FP_CCER, "ceramic at Seed3 VIN", group="power")
add("C10", "Device:C_Polarized", "47u/25V", {"1": "+3V3D", "2": "GND"}, FP_CP47, "OLED supply bulk, at the OLED header", group="power")
add("C11", "Device:C", "100n", {"1": "+3V3D", "2": "GND"}, FP_CCER, "ceramic at OLED header", group="power")
add("C12", "Device:C_Polarized", "47u/25V", {"1": "+9V", "2": "GND"}, FP_CP47, "analog +9 V rail bulk, near the TL072s", group="power")
add("C13", "Device:C", "100n", {"1": "+9V", "2": "GND"}, FP_CFILM, "film, across U1 pins 8-4", group="power")
add("C14", "Device:C", "100n", {"1": "+9V", "2": "GND"}, FP_CFILM, "film, across U2 pins 8-4", group="power")

# ------------------------------------------------------------------ SEED3
SEED_PINS = {
    "1": "FSW1", "2": "FSW2", "3": "LED1", "4": "LED2", "5": "ENC_A", "6": "ENC_B", "7": "ENC_SW",
    "8": "OLED_CS", "9": "OLED_SCK", "10": "OLED_DC", "11": "OLED_MOSI", "12": "OLED_RES", "13": "NC",
    "14": "UART_TX", "15": "UART_RX", "16": "SEED_IN_L", "17": "SEED_IN_R", "18": "SEED_OUT_L", "19": "SEED_OUT_R",
    "20": "GND", "21": "+3V3A", "22": "KNOB1", "23": "KNOB2", "24": "KNOB3", "25": "KNOB4", "26": "EXP_TIP", "27": "EXP_RING",
    "28": "NC", "29": "NC", "30": "NC", "31": "NC", "32": "NC", "33": "NC", "34": "NC", "35": "NC", "36": "NC", "37": "NC",
    "38": "+3V3D", "39": "SEED_VIN", "40": "GND",
}
add("A1", "MCU_Module:Electrosmith_Daisy_Seed_Rev4", "Daisy Seed3", SEED_PINS, FP_DAISY,
    "Electrosmith Daisy Seed3, 65 MB SDRAM variant (Ben's order; delay/reverb pools need it) — pin-compatible with the Seed Rev4 symbol; on 2x20 female headers", group="seed")

# ------------------------------------------------------------------ ANALOG (see ANALOG.md)
# TL072 pin numbers: A: 1 out, 2 -, 3 +; B: 5 +, 6 -, 7 out; 4 V-, 8 V+
add("U1", "Amplifier_Operational:TL072", "TLC2272",
    {"1": "OUTA", "2": "FB", "3": "INP", "5": "VDIV_IN", "6": "VBIAS_IN", "7": "VBIAS_IN", "4": "GND", "8": "+9V"},
    FP_DIP8, "A = input buffer, B = VBIAS_IN follower. TLC2272 (CMOS, input CM down to V-) per the 2026-12-31 review; TL072 is the fallback until it arrives (same pinout, same socket)", group="analog", onhand=False,
    note="TLC2272IP (DIP-8). Input common-mode range reaches 0 V, so 1.5 V peaks on the 5.15 V bias cannot phase-reverse; TL072 only guarantees linear operation 4 V above V-")
add("U2", "Amplifier_Operational:TL072", "TL072",
    {"1": "OUTB", "2": "INN", "3": "VBIAS_OUT", "5": "VBIAS_OUT", "6": "INN_R", "7": "OUTB_R", "4": "GND", "8": "+9V"},
    FP_DIP8, "A = output L, B = output R", group="analog")
# bias
add("R1", "Device:R", "10k", {"1": "+9V", "2": "R1MID"}, FP_R, "VBIAS_IN divider top (with R26)", group="analog")
add("R26", "Device:R", "4.7k", {"1": "R1MID", "2": "VDIV_IN"}, FP_R, "in series with R1", group="analog")
add("R2", "Device:R", "22k", {"1": "VDIV_IN", "2": "GND"}, FP_R, "VBIAS_IN divider bottom -> 5.15 V", group="analog")
add("C15", "Device:C_Polarized", "100u/25V", {"1": "VDIV_IN", "2": "GND"}, FP_CP47, "VBIAS_IN filter", group="analog")
add("R14", "Device:R", "22k", {"1": "+9V", "2": "VBIAS_OUT"}, FP_R, "VBIAS_OUT divider top", group="analog")
add("R15", "Device:R", "22k", {"1": "VBIAS_OUT", "2": "GND"}, FP_R, "VBIAS_OUT divider bottom -> 4.3 V", group="analog")
add("C26", "Device:C_Polarized", "100u/25V", {"1": "VBIAS_OUT", "2": "GND"}, FP_CP47, "VBIAS_OUT filter", group="analog")
# input stage
add("J1", "Connector_Audio:AudioJack2", "1/4in TS IN", {"T": "IN_TIP", "S": "GND"}, desc="input jack", panel=True, group="analog")
add("C20", "Device:C", "100n", {"1": "IN_TIP", "2": "IN1"}, FP_CFILM, "film, input coupling", group="analog")
add("R3", "Device:R", "1M", {"1": "IN1", "2": "VBIAS_IN"}, FP_R, "input bias; Zin = R31 || R3 = 500k", group="analog")
add("R31", "Device:R", "1M", {"1": "IN_TIP", "2": "GND"}, FP_R, "tip bleed: keeps the unplugged tip at 0 V so plugging in does not pop (review 2026-12-31)", group="analog")
add("R4", "Device:R", "1k", {"1": "IN1", "2": "INP"}, FP_R, "gate series", group="analog")
add("R5", "Device:R", "4.7k", {"1": "OUTA", "2": "FB"}, FP_R, "feedback", group="analog")
add("R6", "Device:R", "22k", {"1": "FB", "2": "VBIAS_IN"}, FP_R, "gain set: G = 1 + 4.7k/22k = 1.21; omit for unity", group="analog")
add("C22", "Device:C_Polarized", "10u/50V", {"1": "OUTA", "2": "CIN"}, FP_CP10, "+ at op-amp side", group="analog")
add("R7", "Device:R", "1k", {"1": "CIN", "2": "SEED_IN_L"}, FP_R, "series into the Seed3", group="analog")
add("R8", "Device:R", "100k", {"1": "SEED_IN_L", "2": "VMID"}, FP_R, "Seed pin DC reference (1.65 V)", group="analog")
add("R16", "Device:R", "100k", {"1": "+3V3A", "2": "VMID"}, FP_R, "VMID divider", group="analog")
add("R17", "Device:R", "100k", {"1": "VMID", "2": "GND"}, FP_R, "VMID divider", group="analog")
add("C27", "Device:C", "1u", {"1": "VMID", "2": "GND"}, FP_CFILM, "film, VMID filter", group="analog")
add("D4", "Device:D", "1N4148", {"1": "+3V3A", "2": "SEED_IN_L"}, FP_D35, "clamp to 3V3A", group="analog")
add("D5", "Device:D", "1N4148", {"1": "SEED_IN_L", "2": "GND"}, FP_D35, "clamp to GND", group="analog")
add("R13", "Device:R", "10k", {"1": "SEED_IN_R", "2": "GND"}, FP_R, "mutes the unused Audio In R", group="analog")
# output stage L
add("C23", "Device:C_Polarized", "10u/50V", {"1": "OIN", "2": "SEED_OUT_L"}, FP_CP10, "+ at op-amp side", group="analog")
add("R9", "Device:R", "10k", {"1": "OIN", "2": "INN"}, FP_R, "inverting input R", group="analog")
add("R10", "Device:R", "10k", {"1": "INN", "2": "OUTB"}, FP_R, "feedback, gain -1", group="analog")
add("R11", "Device:R", "100R", {"1": "OUTB", "2": "OC"}, FP_R, "output series (1k fallback)", onhand=False, group="analog")
add("C25", "Device:C_Polarized", "10u/50V", {"1": "OC", "2": "OUT_TIP_L"}, FP_CP10, "+ at op-amp side", group="analog")
add("R12", "Device:R", "10k", {"1": "OUT_TIP_L", "2": "GND"}, FP_R, "jack pull-down; 10k (was 100k) so the bias power-up ramp is differentiated away (review 2026-12-31)", group="analog")
add("J2", "Connector_Audio:AudioJack2", "1/4in TS OUT L", {"T": "OUT_TIP_L", "S": "GND"}, desc="output jack L", panel=True, group="analog")
# output stage R (optional stereo)
add("C32", "Device:C_Polarized", "10u/50V", {"1": "OIN_R", "2": "SEED_OUT_R"}, FP_CP10, "+ at op-amp side (stereo option)", group="analog_r")
add("R27", "Device:R", "10k", {"1": "OIN_R", "2": "INN_R"}, FP_R, "", group="analog_r")
add("R28", "Device:R", "10k", {"1": "INN_R", "2": "OUTB_R"}, FP_R, "", group="analog_r")
add("R29", "Device:R", "100R", {"1": "OUTB_R", "2": "OC_R"}, FP_R, "output series (1k fallback)", onhand=False, group="analog_r")
add("C34", "Device:C_Polarized", "10u/50V", {"1": "OC_R", "2": "OUT_TIP_R"}, FP_CP10, "+ at op-amp side", group="analog_r")
add("R30", "Device:R", "10k", {"1": "OUT_TIP_R", "2": "GND"}, FP_R, "jack pull-down; 10k (was 100k), see R12", group="analog_r")
add("J3", "Connector_Audio:AudioJack2", "1/4in TS OUT R", {"T": "OUT_TIP_R", "S": "GND"}, desc="output jack R (optional)", panel=True, group="analog_r")

# ------------------------------------------------------------------ CONTROLS
# pot lugs seen from the front with the shaft toward you: 1 (left/CCW end) 2 (wiper) 3 (right/CW end).
# lug 3 to +3V3A so clockwise = more.
for i in range(1, 5):
    add(f"RV{i}", "Device:R_Potentiometer", "B10K", {"1": "GND", "2": f"KNOB{i}", "3": "+3V3A"}, FP_POT,
        f"knob {i}, Alpha 16 mm linear; lug 3 -> 3V3A (CW = up)", panel=True, group="controls")
    add(f"C{27 + i}", "Device:C", "100n", {"1": f"KNOB{i}", "2": "GND"}, FP_CFILM, f"film, knob {i} wiper to GND", group="controls")
add("SW1", "Switch:SW_Push", "FOOTSW 1", {"1": "FSW1", "2": "GND"}, desc="SPST momentary footswitch (left)", panel=True, group="controls")
add("SW2", "Switch:SW_Push", "FOOTSW 2", {"1": "FSW2", "2": "GND"}, desc="SPST momentary footswitch (right)", panel=True, group="controls")
add("ENC1", "Device:RotaryEncoder_Switch", "EC11", {"A": "ENC_A", "B": "ENC_B", "C": "GND", "S1": "ENC_SW", "S2": "GND"},
    desc="EC11 encoder with push", panel=True, group="controls")
add("R18", "Device:R", "680R", {"1": "LED1", "2": "LED1_A"}, FP_R, "red LED series, 1.9 mA (1k on hand = 1.3 mA)", onhand=False, group="controls")
add("D6", "Device:LED", "RED 5mm", {"1": "GND", "2": "LED1_A"}, FP_LED5, "LED 1 (left)", panel=True, group="controls")
add("R19", "Device:R", "220R", {"1": "LED2", "2": "LED2_A"}, FP_R, "blue LED series, 2.0 mA (1k on hand = 0.45 mA, dim)", onhand=False, group="controls")
add("D7", "Device:LED", "BLUE 5mm", {"1": "GND", "2": "LED2_A"}, FP_LED5, "LED 2 (right)", panel=True, group="controls")
# expression / external switch TRS
add("J5", "Connector_Audio:AudioJack3", "1/4in TRS EXP", {"T": "EXP_T", "R": "EXP_R", "S": "GND"},
    desc="expression / 2-button switch jack", panel=True, group="controls")
add("R22", "Device:R", "10k", {"1": "EXP_T", "2": "EXP_TIP"}, FP_R, "tip series", group="controls")
add("R23", "Device:R", "1M", {"1": "+3V3A", "2": "EXP_TIP"}, FP_R, "tip pull-up", group="controls")
add("C16", "Device:C", "100n", {"1": "EXP_TIP", "2": "GND"}, FP_CCER, "ceramic, ADC reservoir", group="controls")
add("R24", "Device:R", "1k", {"1": "+3V3A", "2": "EXP_R"}, FP_R, "ring supply, current limit", group="controls")
add("R25", "Device:R", "10k", {"1": "EXP_R", "2": "EXP_RING"}, FP_R, "ring sense series", group="controls")
add("C17", "Device:C", "100n", {"1": "EXP_RING", "2": "GND"}, FP_CCER, "ceramic, ADC reservoir", group="controls")

# ------------------------------------------------------------------ OLED + ESP32
add("J6", "btpedal:OLED_SSD1309_SPI", "OLED 2.42in SSD1309",
    {"1": "GND", "2": "+3V3D", "3": "OLED_SCK", "4": "OLED_MOSI", "5": "OLED_RES", "6": "OLED_DC", "7": "OLED_CS"},
    desc="7-pin header: GND VCC SCK SDA RES DC CS (check the silkscreen order on the actual module!)", panel=True, group="digital")
ESP_PINS = {"1": "ESP_5V", "2": "GND", "3": "NC", "4": "ESP_RX", "5": "NC", "6": "NC", "7": "NC", "8": "NC",
            "9": "ESP_TX", "10": "NC", "11": "NC", "12": "NC", "13": "NC", "14": "NC", "15": "NC", "16": "NC"}
add("A2", "btpedal:ESP32-C3_SuperMini", "ESP32-C3 Super Mini", ESP_PINS, desc="BLE bridge; on 2x 1x8 female headers", group="digital")
add("R20", "Device:R", "1k", {"1": "UART_TX", "2": "ESP_RX"}, FP_R, "Seed3 TX -> ESP32 GPIO4 series", group="digital")
add("R21", "Device:R", "1k", {"1": "ESP_TX", "2": "UART_RX"}, FP_R, "ESP32 GPIO5 -> Seed3 RX series", group="digital")

# custom symbol pin names (for the schematic generator and the harness tables)
OLED_PIN_NAMES = {"1": "GND", "2": "VCC", "3": "SCK", "4": "SDA", "5": "RES", "6": "DC", "7": "CS"}
ESP_PIN_NAMES = {"1": "5V", "2": "GND", "3": "3V3", "4": "GPIO4", "5": "GPIO3", "6": "GPIO2", "7": "GPIO1", "8": "GPIO0",
                 "9": "GPIO5", "10": "GPIO6", "11": "GPIO7", "12": "GPIO8", "13": "GPIO9", "14": "GPIO10", "15": "GPIO20", "16": "GPIO21"}

POWER_NETS = {"+9V_RAW", "+9V", "+5V", "5V_FB", "ESP_5V", "SEED_VIN", "+3V3A", "+3V3D", "GND"}


def nets():
    """net -> list of (ref, pin)"""
    n = {}
    for ref, c in C.items():
        for pin, net in c["pins"].items():
            if net == "NC":
                continue
            n.setdefault(net, []).append((ref, pin))
    return n


if __name__ == "__main__":
    N = nets()
    print(f"{len(C)} components, {len(N)} nets")
    singles = [k for k, v in N.items() if len(v) < 2]
    print("single-pin nets (should be empty):", singles)
    for k in sorted(N):
        print(f"{k:12s} {N[k]}")
