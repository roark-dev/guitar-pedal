#pragma once
// Pin assignments, copied from hardware/PINMAP.md v1 (2026-12-28). Firmware
// reads that file and nothing else for pin choices; this header is the
// transcription. If PINMAP.md changes, change it here too.
#include "daisy_seed.h"

namespace hwcfg
{
using daisy::seed::D0;
// Footswitches: momentary to GND, internal pull-up, active low.
constexpr daisy::Pin kFootLeft  = daisy::seed::D0; // pin 1, bypass / A
constexpr daisy::Pin kFootRight = daisy::seed::D1; // pin 2, tap / B
// LEDs: GPIO -> series R -> LED -> GND, active high.
constexpr daisy::Pin kLedLeft  = daisy::seed::D2; // pin 3, red
constexpr daisy::Pin kLedRight = daisy::seed::D3; // pin 4, blue
// Encoder with push, internal pull-ups, common to GND.
constexpr daisy::Pin kEncA    = daisy::seed::D4; // pin 5
constexpr daisy::Pin kEncB    = daisy::seed::D5; // pin 6
constexpr daisy::Pin kEncPush = daisy::seed::D6; // pin 7
// OLED SSD1309, 4-wire SPI1: CS D7, SCK D8, DC D9, MOSI D10, RES D11 (pins 8-12).
constexpr daisy::Pin kOledCs   = daisy::seed::D7;
constexpr daisy::Pin kOledSck  = daisy::seed::D8;
constexpr daisy::Pin kOledDc   = daisy::seed::D9;  // v1: libDaisy's default DC pin
constexpr daisy::Pin kOledMosi = daisy::seed::D10;
constexpr daisy::Pin kOledRes  = daisy::seed::D11; // v1: overrides libDaisy's default D30
// UART1 to the ESP32-C3 (GPIO4 RX / GPIO5 TX on the Super Mini), 115200 8N1.
constexpr daisy::Pin kUartTx = daisy::seed::D13; // pin 14, PB6
constexpr daisy::Pin kUartRx = daisy::seed::D14; // pin 15, PB7
// Analog inputs (3V3A full scale).
constexpr daisy::Pin kKnob1   = daisy::seed::A0; // pin 22
constexpr daisy::Pin kKnob2   = daisy::seed::A1; // pin 23
constexpr daisy::Pin kKnob3   = daisy::seed::A2; // pin 24
constexpr daisy::Pin kKnob4   = daisy::seed::A3; // pin 25 (v1: knob 4 moved here)
constexpr daisy::Pin kExpTip  = daisy::seed::A4; // pin 26 (v1: expression tip)
constexpr daisy::Pin kExpRing = daisy::seed::A5; // pin 27 (v1: new ring sense)

// PINMAP v1: the output stage inverts polarity; the firmware negates samples
// so the jack sees the same polarity as the input.
constexpr bool kInvertOutput = true;

// Timing
constexpr uint32_t kHoldMs      = 1000; // footswitch hold = 1 s
constexpr uint32_t kLongPushMs  = 600;  // encoder long push
constexpr uint32_t kFrameMs     = 50;   // OLED refresh at most 20 fps
constexpr uint32_t kLogPeriodMs = 1000; // DIAG line over USB serial (ADC raw, input peak, CPU)

// QSPI flash layout (offsets into the 8 MB chip). With the Daisy bootloader
// the firmware image itself is stored from offset 0x40000 (and the first
// 256 KB belong to the bootloader), so our data lives at the top of the chip.
constexpr uint32_t kGraphStoreOffset  = 0x700000; // 16 x 8 KB custom graph records (7 MB)
constexpr uint32_t kGraphRecordBytes  = 0x2000;
constexpr uint32_t kSettingsOffset    = 0x7F0000; // PersistentStorage<PedalSettings>, last 64 KB
} // namespace hwcfg
