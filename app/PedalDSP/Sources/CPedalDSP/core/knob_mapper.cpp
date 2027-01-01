#include "knob_mapper.h"

namespace btp
{

void KnobMapper::DefaultMap(int na, int nb, KnobMap* out)
{
    for(int k = 0; k < kMaxKnobs; k++)
        out[k] = KnobMap{-1, -1};
    if(na > 0 && nb > 0)
    {
        for(int k = 0; k < kKnobCount - 1 && k < na; k++)
            out[k] = KnobMap{0, static_cast<int8_t>(k)};
        if(kKnobCount >= 2)
            out[kKnobCount - 1] = KnobMap{1, 0};
    }
    else if(na > 0 || nb > 0)
    {
        const int8_t slot = na > 0 ? 0 : 1;
        const int    n    = na > 0 ? na : nb;
        for(int k = 0; k < kKnobCount && k < n; k++)
            out[k] = KnobMap{slot, static_cast<int8_t>(k)};
    }
}

void KnobMapper::SetMap(const KnobMap* map, GraphInstance* const* slots)
{
    for(int k = 0; k < kMaxKnobs; k++)
    {
        knobs_[k].map = IsKnob(k) ? map[k] : KnobMap{-1, -1};
        ApplyKnob(k, slots);
    }
}

void KnobMapper::Map(int knob, KnobMap m, GraphInstance* const* slots)
{
    if(!IsKnob(knob))
        return;
    knobs_[knob].map = m;
    ApplyKnob(knob, slots);
}

KnobMap KnobMapper::MapOf(int knob) const
{
    return (knob < 0 || knob >= kMaxKnobs) ? KnobMap{-1, -1} : knobs_[knob].map;
}

void KnobMapper::ApplyKnob(int knob, GraphInstance* const* slots)
{
    const Knob& kn = knobs_[knob];
    if(knob == kExpKnob && !exp_plugged_)
        return; // an empty jack never drives a parameter
    if(kn.map.Assigned() && kn.primed && kn.map.slot < kNumSlots)
        slots[kn.map.slot]->SetParam(kn.map.param, kn.published * 0.001f);
}

void KnobMapper::SetValue(int knob, int wire, GraphInstance* const* slots)
{
    if(!IsKnob(knob))
        return;
    if(knob == kExpKnob)
        exp_plugged_ = true; // a clean value means something is driving it
    Knob& kn     = knobs_[knob];
    wire         = wire < 0 ? 0 : (wire > 1000 ? 1000 : wire);
    kn.published = wire;
    kn.smooth    = wire * 0.001f;
    kn.last_q    = wire;
    kn.stable    = 0;
    kn.primed    = true;
    ApplyKnob(knob, slots);
}

void KnobMapper::Reapply(GraphInstance* const* slots)
{
    for(int k = 0; k < kMaxKnobs; k++)
        if(IsKnob(k))
            ApplyKnob(k, slots);
}

bool KnobMapper::UpdateOne(int k, float r, GraphInstance* const* slots)
{
    Knob& kn = knobs_[k];
    r        = Clamp01(r);
    if(!kn.primed)
    {
        // Seed instead of ramping from zero so boot does not sweep every
        // parameter from 0 to its real position.
        kn.smooth    = r;
        kn.published = NormToWire(r);
        kn.last_q    = kn.published;
        kn.primed    = true;
        ApplyKnob(k, slots);
        return true;
    }
    kn.smooth += kSmoothA * (r - kn.smooth);
    const int  q        = NormToWire(kn.smooth);
    const int  diff     = q > kn.published ? q - kn.published : kn.published - q;
    const bool end_stop = (q == 0 && kn.published != 0) || (q == 1000 && kn.published != 1000);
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
        ApplyKnob(k, slots);
        return true;
    }
    return false;
}

uint32_t KnobMapper::Update(const float* raw, GraphInstance* const* slots)
{
    uint32_t changed = 0;
    for(int k = 0; k < kKnobCount; k++)
        if(UpdateOne(k, raw[k], slots))
            changed |= 1u << k;
    return changed;
}

bool KnobMapper::UpdateExpression(float raw, bool plugged, GraphInstance* const* slots)
{
    bool changed = false;
    if(plugged != exp_plugged_)
    {
        exp_plugged_ = plugged;
        changed      = true;
        if(!plugged)
        {
            // Forget the smoother so the next plug-in seeds from the real
            // position instead of gliding from wherever it was left.
            knobs_[kExpKnob].primed = false;
            return true;
        }
    }
    if(plugged)
        changed |= UpdateOne(kExpKnob, raw, slots);
    return changed;
}

int KnobMapper::Value(int knob) const
{
    return (knob < 0 || knob >= kMaxKnobs) ? 0 : knobs_[knob].published;
}

} // namespace btp
