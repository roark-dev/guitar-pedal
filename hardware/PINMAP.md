# Seed3 pin assignment — v1 (verified; electrical workstream owns this file)

**Firmware reads this file and nothing else for pin choices.** Every row below was checked
against three sources:

1. `libDaisy/src/daisy_seed.h` (commit `d74d16d`, 2026-12-14): `seed::D0 … D30`, `A0 … A11`
   → STM32 port/pin. Local clone used; the table's "STM32" column is copied from that file.
2. Daisy Seed datasheet v1.0.5, Table 2 (pin number ↔ Dx/Ax ↔ STM32 pin) and the
   "5 V tolerant" note. The Seed3 is pin-for-pin compatible with this table (Electrosmith
   statement; also confirmed by `libDaisy` using the same `seed::` constants and the same
   KiCad symbol `MCU_Module:Electrosmith_Daisy_Seed_Rev4` in Electrosmith's own
   Seed3 Pedal Dev Kit schematic, `hardware/ref/es-seed3-pedal-devkit-rev4-daisy-sheet.png`).
3. Peripheral alternate functions: `libDaisy/src/per/uart.cpp` (USART1 TX=PB6, RX=PB7),
   `libDaisy/src/per/spi.cpp` (SPI1 SCK=PG11, MISO=PB4, MOSI=PB5, NSS=PG10),
   `libDaisy/src/dev/oled_ssd130x.h` (`SSD130x4WireSpiTransport::Config::Defaults()`:
   SPI1, DC=PB4, RESET=PB15).

Physical pin numbering: pin 1 is D0 at the corner nearest the USB connector; pins 1–20 run
down one long side, 21–40 run back up the other side (20 = AGND and 21 = 3V3A are at the
far end, 40 = GND and 39 = VIN are next to pin 1). Same as every Daisy Seed pinout card.

**Board:** Electrosmith Daisy Seed3, **65 MB SDRAM variant** (confirmed from Ben's order, 2026-12-31) — the firmware's delay/reverb pools are sized for it; the 1 MB variant would not run the same build. Pin-out is identical for both.

## Seed3 header

| Function | libDaisy pin | STM32 | Phys. pin | Electrical notes |
|---|---|---|---|---|
| Footswitch 1 (bypass) | `seed::D0` | PB12 | 1 | SPST momentary to GND. `Switch` class, internal pull-up (STM32 ≈ 40 kΩ). Active low. |
| Footswitch 2 (tap/aux) | `seed::D1` | PC11 | 2 | as above |
| LED 1 (left, red) | `seed::D2` | PC10 | 3 | GPIO → **680 Ω** → red LED → GND ≈ 1.9 mA. Active high. Both LEDs are sized for the same current (≈2 mA) because the firmware can assign either LED to bypass/tap or to slot A/B state. 1 kΩ (on hand) gives 1.3 mA — usable for bring-up. |
| LED 2 (right, blue) | `seed::D3` | PC9 | 4 | GPIO → **220 Ω** → blue LED → GND ≈ 2.0 mA. Active high. 1 kΩ gives only ≈0.45 mA (dim, but lights for bring-up). If blue still looks brighter than red at equal current (InGaN LEDs usually do), use 330 Ω. |
| Encoder A | `seed::D4` | PC8 | 5 | `Encoder::Init(D4, D5, D6)`; internal pull-ups; common to GND |
| Encoder B | `seed::D5` | PD2 | 6 | |
| Encoder push | `seed::D6` | PC12 | 7 | |
| OLED CS | `seed::D7` | PG10 | 8 | SPI1 NSS, hardware NSS output (libDaisy OLED default) |
| OLED SCK | `seed::D8` | PG11 | 9 | SPI1 SCK (default) |
| OLED DC | `seed::D9` | PB4 | 10 | **CHANGED from D11.** This is libDaisy's default `pin_config.dc`. D9 is SPI1 MISO, which a write-only OLED never uses. |
| OLED MOSI | `seed::D10` | PB5 | 11 | SPI1 MOSI (default) |
| OLED RES | `seed::D11` | PB8 | 12 | **CHANGED from D12.** libDaisy's default is D30 (pin 37, far side of the board); we override with one line so the whole OLED harness is pins 8–12, five adjacent pins. Firmware: `cfg.driver_config.transport_config.pin_config.reset = seed::D11;` |
| (free) | `seed::D12` | PB9 | 13 | I2C1 SDA — kept free for a future I2C device |
| UART TX → ESP32 | `seed::D13` | PB6 | 14 | USART1_TX, 115200 8N1. 1 kΩ series resistor on the board, then ESP32-C3 **GPIO4** (RX). |
| UART RX ← ESP32 | `seed::D14` | PB7 | 15 | USART1_RX. 1 kΩ series, from ESP32-C3 **GPIO5** (TX). `UartHandler::Config::Peripheral::USART_1`, tx=D13, rx=D14. |
| Audio In L | AUDIO_IN_1 | — | 16 | From input buffer. On-board AC coupled (Seed datasheet §audio; Electrosmith's Seed3 kit drives this pin with a 4.5 V-biased op-amp output, so the Seed3 is AC coupled too). |
| Audio In R | AUDIO_IN_2 | — | 17 | **Unused: 10 kΩ to AGND** (mute; same as Electrosmith's unplugged-input treatment). |
| Audio Out L | AUDIO_OUT_1 | — | 18 | To output buffer L |
| Audio Out R | AUDIO_OUT_2 | — | 19 | To output buffer R → second jack (optional; firmware should write `out[1]` = `out[0]` when no stereo effect). |
| AGND | AGND | — | 20 | Analog ground. Tie to DGND (datasheet Fig 1.1 requires it). |
| 3V3A | +3V3A | — | 21 | Pot top ends (4 × 10 kΩ = 1.3 mA), expression ring (via 1 kΩ), expression tip pull-up (1 MΩ), clamp diode reference. ≈1.3 mA pots + ≤3.3 mA expression. |
| Knob 1 | `seed::D15` / `A0` | PC0 | 22 | 10 kΩ linear, ends to 3V3A/AGND, wiper → pin, 100 nF wiper→AGND. 5 V-tolerant pin. |
| Knob 2 | `seed::D16` / `A1` | PA3 | 23 | as above. 5 V-tolerant pin. |
| Knob 3 | `seed::D17` / `A2` | PB1 | 24 | as above. **3.3 V-only pin** (fine: internal pot from 3V3A). |
| Knob 4 | `seed::D18` / `A3` | PA7 | 25 | **CHANGED (was expression).** Standard part (Ben: four knobs). 3.3 V-only pin, fine for an internal pot from 3V3A. |
| Expression TIP | `seed::D19` / `A4` | PA6 | 26 | **CHANGED (was knob 4).** Tip → 10 kΩ → pin; 1 MΩ pull-up to 3V3A and 100 nF to AGND at the pin. 5 V-tolerant pin — chosen because the jack is external. |
| Expression RING sense | `seed::D20` / `A5` | PC1 | 27 | **NEW.** Ring → 10 kΩ → pin; 100 nF to AGND. Ring is also fed from 3V3A through 1 kΩ. 5 V-tolerant pin. Lets firmware read the pedal ratiometrically and detect what is plugged in (see below). |
| (free) | `D21`…`D28` | — | 28–35 | A6–A8 (pins 28–30) are 3.3 V-only; A9–A11 are 5 V-tolerant. |
| (free) | `D29`, `D30` | PB14, PB15 | 36, 37 | USB HS D−/D+. D30 is libDaisy's default OLED reset — **not used**, we use D11. |
| 3V3D | +3V3D | — | 38 | **OLED VCC** (+ 47 µF + 100 nF at the OLED header). See POWER.md for why 3V3 and not 5 V. |
| VIN | VIN | — | 39 | +9 V rail → ferrite bead → 47 µF ∥ 100 nF → VIN. (4–17 V allowed.) |
| GND | DGND | — | 40 | Star point for the digital ground. |

ADC note for firmware: libDaisy's default sample time is `SPEED_8CYCLES_5`. With a 10 kΩ pot
(≤2.5 kΩ wiper impedance) plus the 100 nF wiper cap this is fine, but Electrosmith's own
pedal kit uses `AdcChannelConfig::ConversionSpeed::SPEED_810CYCLES_5`; use that or at least
`SPEED_64CYCLES_5`. Four pots (A0–A3). Full-scale is 3V3A, so a pot gives 0 … 65535 (16-bit `GetAdcValue`) /
0.0 … 1.0 (`GetAdcFloat`) end to end.

## ESP32-C3 Super Mini

| Super Mini pin | Function | Notes |
|---|---|---|
| `5V` | power in | From +5 V rail via ferrite bead FB2 and series 1N5817 (D3) → ≈4.7 V at the pin. On-board ME6211 LDO makes 3.3 V. Local 100 µF + 100 nF. |
| `GND` | ground | Common with pedal GND |
| `3V3` | — | **Do not use** (board's own LDO output; leave open) |
| `GPIO4` | **UART1 RX** ← Seed3 D13 (TX) via 1 kΩ | **CHANGED from GPIO20.** |
| `GPIO5` | **UART1 TX** → Seed3 D14 (RX) via 1 kΩ | **CHANGED from GPIO21.** |
| `GPIO20` / `GPIO21` | UART0 (ROM console) | Left free. The ROM bootloader prints its boot log on GPIO21 at 115200 baud at every reset; keeping it off the Seed3 link avoids garbage on the protocol line and keeps a debug console available. Firmware: `Serial1.begin(115200, SERIAL_8N1, /*rx*/4, /*tx*/5);` (Arduino) or `uart_set_pin(UART_NUM_1, 5, 4, -1, -1)` (ESP-IDF). |
| `GPIO8` | on-board LED, active low | BLE link indicator (strapping pin, has pull-up; fine) |
| `GPIO9` | BOOT button | strapping; do not load |
| `GPIO2` | strapping | leave free |
| USB-C | programming / serial | May be connected while the pedal is on 9 V: D3 blocks back-feed into the 5 V rail. |

## TRS expression / external-switch jack — detection scheme

Wiring: TIP → 10 kΩ → A4 (1 MΩ pull-up to 3V3A, 100 nF to AGND); RING ← 1 kΩ ← 3V3A,
RING → 10 kΩ → A5 (100 nF to AGND); SLEEVE → AGND.

| What is plugged in | V(A5) ring | V(A4) tip | Firmware rule |
|---|---|---|---|
| Nothing | 3.3 V | 3.3 V (pull-up) | idle |
| Expression pedal, TRS, pot 10 k–100 k (wiper on tip) | 3.0 V (10 k) … 3.27 V (100 k), steady | 0 … V(ring), continuous | `exp = V(tip)/V(ring)` (ratiometric, so the 1 kΩ loss cancels), then min/max learn |
| TS plug (mono cable, single external momentary switch tip↔sleeve) | ≈0 V always (ring shorted by the plug body) | 3.3 V open / 0 V pressed | one external button |
| TRS dual momentary switch box (A: tip↔sleeve, B: ring↔sleeve) | 3.3 V open / 0 V pressed | 3.3 V open / 0 V pressed | two external buttons |

Because "expression pedal at full travel" and "dual switch, nothing pressed" look alike for
an instant, expose a menu setting `EXP jack: Expression / 1 switch / 2 switches` and use the
table only as the default guess. Maximum continuous current drawn from 3V3A if a TS plug
shorts the ring: 3.3 V / 1 kΩ = 3.3 mA.

### Recommended external two-button footswitch wiring (what to tell the user to build/buy)

**Preferred — two switches on a TRS cable (works with any "dual momentary" box such as a
Boss FS-6 set to momentary, or a DIY box):**

```
 TRS plug          box
  TIP   ───────── SW_A (momentary, normally open) ───┐
  RING  ───────── SW_B (momentary, normally open) ───┤
  SLEEVE ─────────────────────────────────────────────┘ (common)
```
Reading: A pressed → V(A4) 0 V; B pressed → V(A5) 0 V; both independent. No resistors needed in
the box. Pressing B sinks 3.3 mA from 3V3A through the 1 kΩ — harmless.

**Alternative — single-conductor (TS) cable, resistor ladder on the tip:**
```
  TIP ──┬── SW_A ───────────────┬── SLEEVE
        └── SW_B ── 470 kΩ ─────┘
```
With the 1 MΩ pull-up: idle 3.30 V, B = 3.3·470k/(1M+470k) = **1.05 V**, A (or A+B) = **0 V**.
Thresholds for firmware: > 2.4 V idle, 0.5–1.8 V = B, < 0.3 V = A. The 100 nF node cap makes
the B transition slow (τ ≈ 47 ms) — debounce at ≥ 60 ms in this mode. A TS plug grounds the
ring, so V(A5) ≈ 0 tells firmware a TS device is present. Use the preferred TRS wiring when
possible; the ladder exists so a plain guitar cable plus a two-button box also works.

## Changelog

- **v1 (2026-12-28, electrical agent)**
  - Verified all Dx → STM32 mappings against `daisy_seed.h`; v0 had them right.
  - **OLED DC: D11 → D9** (libDaisy default; D9/MISO is unused by a write-only display).
  - **OLED RES: D12 → D11** (keeps the OLED harness on five adjacent pins 8–12; one-line
    override of libDaisy's default D30).
  - **Expression tip: A3/D18 (pin 25) → A4/D19 (pin 26)** — A3 is a 3.3 V-only pin
    (datasheet: pins 24, 25, 28, 29, 30 are 3.3 V-only); an external jack deserves a
    5 V-tolerant pin.
  - **Knob 4: A4/D19 → A3/D18 (pin 25)** — swapped with the above. Knob 4 is a standard part (Ben's decision, 2026-12-28), not optional.
  - **New: expression ring sense on A5/D20 (pin 27)** for ratiometric reading and
    plug detection.
  - **ESP32-C3 UART: GPIO20/21 → GPIO4 (RX) / GPIO5 (TX)**, UART1, to stay off the ROM
    boot-log console. 1 kΩ series resistors in both lines.
  - Audio In R (pin 17) now explicitly tied to AGND through 10 kΩ.
  - OLED powered from 3V3D (pin 38); ESP32 from the 7805 5 V rail (POWER.md).
  - LED resistor values stated (red 680 Ω, blue 220 Ω — both on the shopping delta; sized for equal ≈2 mA because either LED may show a slot state).
  - TRS jack doubles as a two-button external footswitch input: detection table + recommended box wiring added.
- **v1.1 (2026-12-31)** — **J7 rear USB-C port** (Ben's decision): a flanged panel-mount USB-C extension (female on the wall → male plug into the Seed3's own USB-C) for closed-box firmware updates. No pin change: it is the Seed3's USB, nothing else. The Seed3 header has no 5 V pin, so a laptop on J7 cannot reach the pedal's rails; USB + 9 V together is the vendor-approved case. Expect ground-loop hum while a laptop is attached (POWER.md).
- **v0** — initial draft from the planning agent.
