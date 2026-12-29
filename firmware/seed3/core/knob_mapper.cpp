#include "knob_mapper.h"

namespace btp
{

KnobMapper::KnobMapper() {}

void KnobMapper::SetKnobCount(int n)
{
    knob_count_ = n < 1 ? 1 : (n > kMaxKnobs ? kMaxKnobs : n);
}

void KnobMapper::LoadDefaults(Effect& fx)
{
    const int8_t* def = fx.DefaultMap();
    for(int k = 0; k < kMaxKnobs; k++)
    {
        knobs_[k].map = (k < knob_count_ && def[k] < fx.NumParams()) ? def[k] : -1;
        ApplyKnob(k, fx);
    }
}

bool KnobMapper::Map(int knob, int param_idx, Effect& fx)
{
    if(knob < 0 || knob >= knob_count_)
        return false;
    if(param_idx < -1 || param_idx >= fx.NumParams())
        return false;
    knobs_[knob].map = static_cast<int8_t>(param_idx);
    ApplyKnob(knob, fx);
    return true;
}

int8_t KnobMapper::MapOf(int knob) const
{
    return (knob < 0 || knob >= kMaxKnobs) ? -1 : knobs_[knob].map;
}

void KnobMapper::SetMapRaw(const int8_t* map)
{
    for(int k = 0; k < kMaxKnobs; k++)
        knobs_[k].map = map[k];
}

void KnobMapper::ApplyKnob(int knob, Effect& fx)
{
    const Knob& kn = knobs_[knob];
    if(kn.map >= 0 && kn.primed)
        fx.SetParam(kn.map, kn.published * 0.001f);
}

void KnobMapper::ForceRepublish()
{
    for(int k = 0; k < kMaxKnobs; k++)
        knobs_[k].primed = false;
}

uint32_t KnobMapper::Update(const float* raw, Effect& fx)
{
    uint32_t changed = 0;
    for(int k = 0; k < knob_count_; k++)
    {
        Knob& kn = knobs_[k];
        float r  = Clamp01(raw[k]);
        if(!kn.primed)
        {
            // Seed instead of ramping from zero so boot does not sweep every
            // parameter from 0 to its real position.
            kn.smooth    = r;
            kn.published = NormToWire(r);
            kn.primed    = true;
            changed |= 1u << k;
            ApplyKnob(k, fx);
            continue;
        }
        kn.smooth += kSmoothA * (r - kn.smooth);
        const int q    = NormToWire(kn.smooth);
        const int diff = q > kn.published ? q - kn.published : kn.published - q;
        const bool end_stop = (q == 0 && kn.published != 0) || (q == 1000 && kn.published != 1000);
        // Hysteresis alone can park the published value 1–2 counts away from
        // where the knob actually sits. Once the smoothed reading has held the
        // same count for kSettleUpdates in a row, snap to it.
        if(q == kn.last_q)
        {
            if(kn.stable < 255)
                kn.stable++;
        }
        else
        {
            kn.stable = 0;
            kn.last_q = q;
        }
        const bool settled = diff > 0 && kn.stable >= kSettleUpdates;
        if(diff >= kHysteresis || end_stop || settled)
        {
            kn.published = q;
            changed |= 1u << k;
            ApplyKnob(k, fx);
        }
    }
    return changed;
}

int KnobMapper::Value(int knob) const
{
    return (knob < 0 || knob >= kMaxKnobs) ? 0 : knobs_[knob].published;
}

} // namespace btp
