# Seed3 pin assignment (draft v0 — electrical workstream owns and verifies this)

Daisy Seed / Seed3 pin names follow libDaisy (`seed::D0` …). Physical pin numbers
per the Seed pinout card. The electrical agent must verify every row against the
Seed3 datasheet and libDaisy's `daisy_seed.h`, then bump this to v1. Firmware
reads this file and nothing else for pin choices.

| Function | libDaisy pin | Physical pin | Notes |
|---|---|---|---|
| Footswitch 1 (bypass) | D0 | 1 | Momentary to GND, internal pull-up |
| Footswitch 2 (tap/aux) | D1 | 2 | Momentary to GND, internal pull-up |
| LED 1 (bypass) | D2 | 3 | Through series R, 5 mm red |
| LED 2 (tap) | D3 | 4 | Through series R, 5 mm blue |
| Encoder A | D4 | 5 | Internal pull-up |
| Encoder B | D5 | 6 | Internal pull-up |
| Encoder push | D6 | 7 | Internal pull-up |
| OLED CS | D7 | 8 | SPI1 NSS |
| OLED SCK | D8 | 9 | SPI1 SCK |
| (SPI1 MISO, unused) | D9 | 10 | leave free |
| OLED MOSI | D10 | 11 | SPI1 MOSI |
| OLED DC | D11 | 12 | GPIO |
| OLED RES | D12 | 13 | GPIO |
| UART1 TX → ESP32 RX | D13 | 14 | 115200 |
| UART1 RX ← ESP32 TX | D14 | 15 | 115200 |
| Knob 1 | D15 / A0 | 22 | 10k linear pot, wiper to pin, ends to 3V3 and AGND |
| Knob 2 | D16 / A1 | 23 | |
| Knob 3 | D17 / A2 | 24 | |
| Expression / ext switch (TRS) | D18 / A3 | 25 | Tip = wiper, Ring = 3V3, Sleeve = GND |
| Knob 4 (optional) | D19 / A4 | 26 | |
| Audio In L | AUDIO IN L | 16 | from input buffer |
| Audio In R | AUDIO IN R | 17 | unused in v1 (tie per datasheet) |
| Audio Out L | AUDIO OUT L | 18 | to output buffer |
| Audio Out R | AUDIO OUT R | 19 | second output jack, optional |
| VIN | VIN | 39 | 9 V after reverse-polarity diode |
| 3V3 analog | 3V3A | 21 | pot supply |
| AGND | AGND | 20 | pot and audio ground |
| GND | GND | 40 | |

ESP32-C3 Super Mini: UART1 on GPIO20 (RX) / GPIO21 (TX) to the Seed3; 5 V pin
fed from the 7805 through a ferrite bead; GND common. On-board LED (GPIO8,
active low) used as link indicator.
