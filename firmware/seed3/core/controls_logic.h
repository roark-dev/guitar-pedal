#pragma once
// Hardware-independent control logic shared by the Seed3 glue
// (src/hw_controls.cpp) and the virtual pedal (seed3/virtual): footswitch
// gestures (short press / 1 s hold), encoder (rotate / push / 600 ms long
// push) and the TRS expression jack rules from PINMAP.md. The hardware layer
// only debounces and supplies "is pressed" + a millisecond clock, so both
// builds behave identically. Zero cost on target: inline state machines.
#include <cstdint>
#include "pedal.h"
#include "ui/ui.h"

namespace btp
{

constexpr uint32_t kFootHoldMs    = 1000; // footswitch hold = tuner / toggle B
constexpr uint32_t kEncLongPushMs = 600;  // encoder long push = next page

// TRS jack "something plugged" rule (PINMAP.md detection table, 3V3A = 1.0):
//   nothing plugged      ring 1.00 (1 k feed, no load), tip 1.00 (1 M pull-up)
//   expression pedal     ring 0.91 (10 k pot) .. 0.99 (100 k), tip = wiper <= ring
// So a pedal is present when the ring is pulled below kExpRingPluggedMax by the
// pot, or when the tip sits visibly below the ring (the wiper is off the toe
// stop). A pedal with a pot above ~60 k parked at toe-down therefore looks
// unplugged after kExpUnplugMs; its parameter simply keeps the last value.
constexpr float    kExpRingPluggedMax = 0.985f;
constexpr float    kExpTipBelowRing   = 0.03f;
constexpr uint32_t kExpUnplugMs       = 1000;

// A momentary button with "short press" (released before the hold time) and
// "hold" (fires once while still pressed) gestures.
class HoldButton
{
  public:
    explicit HoldButton(uint32_t hold_ms) : hold_ms_(hold_ms) {}
    // Feed the debounced state every tick. Afterwards query the edges.
    void Update(bool pressed, uint32_t now_ms)
    {
        rising_ = pressed && !pressed_;
        falling_ = !pressed && pressed_;
        hold_edge_ = false;
        if(rising_)
        {
            down_ms_    = now_ms;
            hold_fired_ = false;
        }
        if(pressed && !hold_fired_ && now_ms - down_ms_ >= hold_ms_)
        {
            hold_fired_ = true;
            hold_edge_  = true;
        }
        short_ = falling_ && !hold_fired_;
        pressed_ = pressed;
    }
    bool Rising() const { return rising_; }   // just pressed
    bool Short() const { return short_; }     // released before the hold time
    bool Hold() const { return hold_edge_; }  // held for hold_ms (once)
    bool Pressed() const { return pressed_; }

  private:
    uint32_t hold_ms_;
    bool     pressed_ = false, rising_ = false, falling_ = false, short_ = false, hold_edge_ = false, hold_fired_ = false;
    uint32_t down_ms_ = 0;
};

// Drives Pedal/Ui from the three buttons, the encoder and the expression jack.
class ControlsLogic
{
  public:
    struct Inputs
    {
        bool  foot_left;  // debounced, true = pressed
        bool  foot_right;
        bool  enc_push;
        int   enc_delta;  // detents since the last tick
        float exp_tip;    // ADC 0..1 (1.0 = open, pull-up)
        float exp_ring;   // ADC 0..1 (1.0 = nothing plugged)
    };

    void Tick(const Inputs& in, uint32_t now_ms, Pedal& pedal, Ui& ui);
    int  ExpressionWire() const { return exp_wire_; }
    bool ExpressionPlugged() const { return exp_plugged_; }

  private:
    HoldButton left_{kFootHoldMs}, right_{kFootHoldMs}, enc_{kEncLongPushMs};
    int        exp_wire_        = 0;
    bool       exp_plugged_     = false;
    uint32_t   exp_last_seen_ms_ = 0;
    bool       ext_sw_pressed_  = false;
    uint8_t    ext_sw_debounce_ = 0;
};

} // namespace btp
