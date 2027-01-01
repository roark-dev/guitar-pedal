| Ref | Value | Pin 1 hole | Pin 2 hole | Mount | Note |
|---|---|---|---|---|---|
| C1 | 100u/25V | 22B | 22A | flat | pin 1 = + (long leg); stripe = pin 2 9 V bulk |
| C2 | 100n | 17E | 17G | flat |  ceramic, across the DC jack |
| C3 | 100n | 22D | 20D | flat |  ceramic at 7805 IN |
| C4 | 100u/25V | 28C | 28D | flat | pin 1 = + (long leg); stripe = pin 2 5 V bulk |
| C5 | 100n | 28E | 28G | flat |  ceramic at 7805 OUT |
| C6 | 100u/25V | 9I | 9H | flat | pin 1 = + (long leg); stripe = pin 2 ESP32 TX-burst reservoir |
| C7 | 100n | 7J | 7L | flat |  ceramic at ESP32 5V pin |
| C8 | 47u/25V | 3S | 3T | flat | pin 1 = + (long leg); stripe = pin 2 Seed3 VIN bulk |
| C9 | 100n | 2S | 2U | flat |  ceramic at Seed3 VIN |
| C10 | 47u/25V | 1P | 1Q | flat | pin 1 = + (long leg); stripe = pin 2 OLED supply bulk, at the OLED header |
| C11 | 100n | 2P | 2R | flat |  ceramic at OLED header |
| C12 | 47u/25V | 20H | 20G | flat | pin 1 = + (long leg); stripe = pin 2 analog +9 V rail bulk, near the TL072s |
| C13 | 100n | 25H | 25J | flat |  film, across U1 pins 8-4 |
| C14 | 100n | 9J | 9L | flat |  film, across U2 pins 8-4 |
| C15 | 100u/25V | 24O | 23O | flat | pin 1 = + (long leg); stripe = pin 2 VBIAS_IN filter |
| C16 | 100n | 14C | 14A | flat |  ceramic, ADC reservoir |
| C17 | 100n | 16D | 18D | flat |  ceramic, ADC reservoir |
| C20 | 100n | 30Q | 28Q | flat |  film, input coupling |
| C22 | 10u/50V | 26N | 26O | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| C23 | 10u/50V | 14O | 14P | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| C25 | 10u/50V | 10P | 11P | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| C26 | 100u/25V | 17J | 17K | flat | pin 1 = + (long leg); stripe = pin 2 VBIAS_OUT filter |
| C27 | 1u | 20K | 20M | flat |  film, VMID filter |
| C28 | 100n | 16C | 16A | flat |  film, knob 1 wiper to GND |
| C29 | 100n | 17C | 17A | flat |  film, knob 2 wiper to GND |
| C30 | 100n | 18C | 18A | flat |  film, knob 3 wiper to GND |
| C31 | 100n | 10B | 12B | flat |  film, knob 4 wiper to GND |
| C32 | 10u/50V | 15N | 15O | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side (stereo option) |
| C34 | 10u/50V | 16H | 16I | flat | pin 1 = + (long leg); stripe = pin 2 + at op-amp side |
| D1 | 1N5817 | 22E | 18E | flat | band (cathode) at pin 1 hole reverse-polarity series diode |
| D2 | 1N4148 | 23E | 27E | flat | band (cathode) at pin 1 hole 7805 reverse-current protection (OUT->IN) |
| D3 | 1N5817 | 25B | 29B | flat | band (cathode) at pin 1 hole blocks USB back-feed into the 5 V rail |
| D4 | 1N4148 | 21M | 21P | flat | band (cathode) at pin 1 hole clamp to 3V3A |
| D5 | 1N4148 | 22Q | 19Q | flat | band (cathode) at pin 1 hole clamp to GND |
| FB1 | 76R@100MHz | 4O | 4S | flat |  bead to Seed3 VIN |
| FB2 | 76R@100MHz | 30E | 30B | flat |  bead to ESP32 branch |
| R1 | 10k (brown-black-black-red-brown) | 23F | 23J | flat |  VBIAS_IN divider top (with R26) |
| R2 | 22k (red-red-black-red-brown) | 25N | 25K | flat |  VBIAS_IN divider bottom -> 5.15 V |
| R3 | 1M (brown-black-black-yellow-brown) | 29P | 29O | standing (one lead folded over the top) |  input bias; Zin = R31 || R3 = 500k |
| R4 | 1k (brown-black-black-brown-brown) | 28P | 28M | flat |  gate series |
| R5 | 4.7k (yellow-violet-black-brown-brown) | 26M | 27M | standing (one lead folded over the top) |  feedback |
| R6 | 22k (red-red-black-red-brown) | 27N | 27Q | flat |  gain set: G = 1 + 4.7k/22k = 1.21; omit for unity |
| R7 | 1k (brown-black-black-brown-brown) | 26P | 22P | flat |  series into the Seed3 |
| R8 | 100k (brown-black-black-orange-brown) | 22O | 22K | flat |  Seed pin DC reference (1.65 V) |
| R9 | 10k (brown-black-black-red-brown) | 14N | 11N | flat |  inverting input R |
| R10 | 10k (brown-black-black-red-brown) | 10M | 11M | standing (one lead folded over the top) |  feedback, gain -1 |
| R11 | 100R (brown-black-black-black-brown) | 10N | 10O | standing (one lead folded over the top) |  output series (1k fallback) |
| R12 | 10k (brown-black-black-red-brown) | 12P | 13P | standing (one lead folded over the top) |  jack pull-down; 10k (was 100k) so the bias power-up ramp is differentiated away (review 2026-12-31) |
| R13 | 10k (brown-black-black-red-brown) | 20O | 20P | standing (one lead folded over the top) |  mutes the unused Audio In R |
| R14 | 22k (red-red-black-red-brown) | 18F | 18J | flat |  VBIAS_OUT divider top |
| R15 | 22k (red-red-black-red-brown) | 16J | 16N | flat |  VBIAS_OUT divider bottom -> 4.3 V |
| R16 | 100k (brown-black-black-orange-brown) | 21H | 21K | flat |  VMID divider |
| R17 | 100k (brown-black-black-orange-brown) | 23K | 23N | flat |  VMID divider |
| R18 | 680R (blue-grey-black-black-brown) | 1J | 1N | flat |  red LED series, 1.9 mA (1k on hand = 1.3 mA) |
| R19 | 220R (red-red-black-black-brown) | 2J | 2N | flat |  blue LED series, 2.0 mA (1k on hand = 0.45 mA, dim) |
| R20 | 1k (brown-black-black-brown-brown) | 3J | 3N | flat |  Seed3 TX -> ESP32 GPIO4 series |
| R21 | 1k (brown-black-black-brown-brown) | 4J | 4N | flat |  ESP32 GPIO5 -> Seed3 RX series |
| R22 | 10k (brown-black-black-red-brown) | 9C | 12C | flat |  tip series |
| R23 | 1M (brown-black-black-yellow-brown) | 15E | 15D | flat hairpin (body horizontal 2 mm above the board, lead folded back down) - under the DC-jack body |  tip pull-up |
| R24 | 1k (brown-black-black-brown-brown) | 9E | 9D | standing (one lead folded over the top) |  ring supply, current limit |
| R25 | 10k (brown-black-black-red-brown) | 10D | 13D | flat |  ring sense series |
| R26 | 4.7k (yellow-violet-black-brown-brown) | 24J | 24N | flat |  in series with R1 |
| R27 | 10k (brown-black-black-red-brown) | 15M | 15J | flat |   |
| R28 | 10k (brown-black-black-red-brown) | 11H | 12H | standing (one lead folded over the top) |   |
| R29 | 100R (brown-black-black-black-brown) | 14H | 15H | standing (one lead folded over the top) |  output series (1k fallback) |
| R30 | 10k (brown-black-black-red-brown) | 15I | 14I | standing (one lead folded over the top) |  jack pull-down; 10k (was 100k), see R12 |
| R31 | 1M (brown-black-black-yellow-brown) | 30R | 30U | flat |  tip bleed: keeps the unplugged tip at 0 V so plugging in does not pop (review 2026-12-31) |

Modules: Seed3 pins 40…21 in holes 6R…25R (rear row), pins 1…20 in 6X…25X (front row). ESP32-C3: col 8 rows B…I = GPIO0, GPIO1, GPIO2, GPIO3, GPIO4, 3V3, GND, 5V; col 2 rows B…I = GPIO21, GPIO20, GPIO10, GPIO9, GPIO8, GPIO7, GPIO6, GPIO5. U1: 26L 27L 28L 29L = pins 1 2 3 4, 26I 27I 28I 29I = pins 8 7 6 5. U2: 10L…13L = pins 1…4, 10I…13I = pins 8…5. U4 7805: 24C IN, 25C GND, 26C OUT.
