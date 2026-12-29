#pragma once
// Physical knobs -> effect parameters.
//
// The phone only decides *which* parameter a knob drives; the knob's position
// is always the value (no soft takeover, by design, see PROTOCOL.md). So when a
// mapping changes or an effect loads, the current knob positions are applied
// immediately.
//
// Raw ADC input is noisy (a 12-bit converter on a 10k pot through a long wire
// easily wobbles 2–3 LSB). Two defences:
//   1. a one-pole smoother (~10 ms at a 1 kHz update rate), and
//   2. hysteresis in the 0..1000 wire domain: a knob has to move by
//      kHysteresis counts before a new value is published, except at the
//      end stops, which are always reachable.
#include <cstdint>
#include "effect.h"

namespace btp
{

class KnobMapper
{
  public:
    static constexpr int   kHysteresis    = 3;     // 0.3 % of travel
    static constexpr float kSmoothA       = 0.15f; // per update; 1 kHz -> tau ~6 ms
    static constexpr int   kSettleUpdates = 50;    // 50 ms of an unchanged reading -> snap

    KnobMapper();

    // Number of physical knobs fitted (3 or 4). Affects MAP?/KNOBS? replies.
    void SetKnobCount(int n);
    int  KnobCount() const { return knob_count_; }

    // Load an effect: adopt its default map and push current knob values in.
    void LoadDefaults(Effect& fx);
    // Set a map explicitly (knob 0-based, param index or -1). Returns false if
    // out of range for the effect. Applies the knob's current value at once.
    bool Map(int knob, int param_idx, Effect& fx);
    int8_t MapOf(int knob) const;
    // Restore a persisted map without touching the effect (used at boot before
    // the ADC has settled; LoadDefaults is skipped in that path).
    void SetMapRaw(const int8_t* map);

    // Feed one raw sample per knob, 0..1. Returns a bitmask of knobs whose
    // published (0..1000) value changed; those parameters have been updated
    // on the effect already. Call at ~1 kHz from the main loop.
    uint32_t Update(const float* raw, Effect& fx);
    // Force the next Update() to re-publish every knob (after a reset/reload).
    void ForceRepublish();

    int   Value(int knob) const; // published 0..1000
    float Norm(int knob) const { return Value(knob) * 0.001f; }

  private:
    void ApplyKnob(int knob, Effect& fx);

    struct Knob
    {
        float   smooth    = 0.f;
        int     published = 0;
        int     last_q    = -1;
        uint8_t stable    = 0;
        int8_t  map       = -1;
        bool    primed    = false; // first sample seeds the smoother
    };
    Knob knobs_[kMaxKnobs];
    int  knob_count_ = 3;
};

} // namespace btp
