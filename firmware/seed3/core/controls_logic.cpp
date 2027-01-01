#include "controls_logic.h"

namespace btp
{

void ControlsLogic::Tick(const Inputs& in, uint32_t now_ms, Pedal& pedal, Ui& ui)
{
    left_.Update(in.foot_left, now_ms);
    right_.Update(in.foot_right, now_ms);
    enc_.Update(in.enc_push, now_ms);

    // Left footswitch: short press acts on release (so a hold does not also
    // toggle), hold 1 s fires once while still held.
    if(left_.Hold())
        pedal.FootLeftHold(now_ms);
    if(left_.Short())
        pedal.FootLeft(now_ms);

    // Right footswitch: in BYPASS_TAP the press itself is the tap (timing
    // matters for tempo), so it acts on the rising edge; in AB mode it is a
    // toggle and acts on release like the left one. The hold (toggle B in
    // BYPASS_TAP) fires at 1 s either way.
    if(right_.Rising() && pedal.Mode() == SwMode::BypassTap)
        pedal.FootRight(now_ms);
    if(right_.Hold())
        pedal.FootRightHold(now_ms);
    if(right_.Short() && pedal.Mode() == SwMode::AB)
        pedal.FootRight(now_ms);

    // Encoder
    if(in.enc_delta != 0)
        ui.OnEncoder(in.enc_delta, now_ms);
    if(enc_.Hold())
        ui.OnLongPush(now_ms);
    if(enc_.Short())
        ui.OnPush(now_ms);

    // Expression jack (PINMAP.md detection table): ring ~3.3 V and tip below
    // it = expression pedal (ratiometric); ring ~0 V = TS plug with a
    // momentary switch on the tip (tap tempo). An empty jack reads
    // tip = ring = rail, which used to pass as "toe-down"; now it is "nothing
    // plugged" (rule in controls_logic.h) and knob 5 is left alone.
    if(in.exp_ring > 0.5f)
    {
        const float e = in.exp_tip / in.exp_ring;
        const bool  pedal_seen = in.exp_ring < kExpRingPluggedMax || in.exp_tip < in.exp_ring - kExpTipBelowRing;
        if(pedal_seen)
        {
            exp_plugged_      = true;
            exp_last_seen_ms_ = now_ms;
        }
        else if(exp_plugged_ && now_ms - exp_last_seen_ms_ >= kExpUnplugMs)
            exp_plugged_ = false;
        exp_wire_        = NormToWire(e > 1.f ? 1.f : e);
        ext_sw_debounce_ = 0;
    }
    else
    {
        exp_plugged_ = false;
        const bool pressed = in.exp_tip < 0.3f;
        ext_sw_debounce_   = static_cast<uint8_t>((ext_sw_debounce_ << 1) | (pressed ? 1 : 0));
        if(ext_sw_debounce_ == 0xFF && !ext_sw_pressed_)
        {
            ext_sw_pressed_ = true;
            pedal.Tap(now_ms);
        }
        else if(ext_sw_debounce_ == 0x00)
            ext_sw_pressed_ = false;
    }
    pedal.UpdateExpression(exp_wire_ * 0.001f, exp_plugged_);
}

} // namespace btp
