#pragma once
// Physical knobs -> (slot, parameter).
//
// The phone only decides *which* parameter a knob drives; the knob's position
// is always the value (no soft takeover, by design, see PROTOCOL.md). So when a
// mapping changes or an effect loads, the current knob positions are applied
// immediately.
//
// Raw ADC input is noisy (a 12-bit converter on a 10k pot through a long wire
// easily wobbles 2–3 LSB). Three defences:
//   1. a one-pole smoother (~6 ms at a 1 kHz update rate),
//   2. hysteresis in the 0..1000 wire domain: a knob has to move by
//      kHysteresis counts before a new value is published, except at the
//      end stops, which are always reachable, and
//   3. settle-snap: once the smoothed reading has sat on one count for 50 ms
//      the published value snaps to it, so hysteresis never parks it 1–2
//      counts away from where the knob really is.
#include <cstdint>
#include "graph.h"

namespace btp
{

// Knobs fitted on this build. Ben's pedal has four; three still works.
#ifndef BTP_KNOB_COUNT
#define BTP_KNOB_COUNT 4
#endif
constexpr int kKnobCount = BTP_KNOB_COUNT;       // physical pots, knobs 1..kKnobCount on the wire
constexpr int kExpKnob   = kMaxKnobs - 1;       // the expression pedal is knob kMaxKnobs (5) on the wire
static_assert(kKnobCount >= 1 && kKnobCount <= kMaxKnobs - 1, "knob count");

constexpr int kNumSlots = 2; // A = 0, B = 1

struct KnobMap
{
    int8_t slot;  // -1 = unassigned
    int8_t param; // index into the slot's exposed params
    bool   Assigned() const { return slot >= 0; }
};

class KnobMapper
{
  public:
    static constexpr int   kHysteresis    = 3;     // 0.3 % of travel
    static constexpr float kSmoothA       = 0.15f; // per update; 1 kHz -> tau ~6 ms
    static constexpr int   kSettleUpdates = 50;    // 50 ms of an unchanged reading -> snap

    // The default map is a pure function of what is loaded (documented in
    // STATUS.md / README):
    //   one slot loaded : knobs 1..4 -> that slot's params 0..3
    //   both loaded     : knobs 1..3 -> A params 0..2, knob 4 -> B param 0
    //   (params that do not exist stay unassigned)
    static void DefaultMap(int nparams_a, int nparams_b, KnobMap* out);

    // Replace the whole map (after FX) and push knob positions into the slots.
    void SetMap(const KnobMap* map, GraphInstance* const* slots);
    // One knob (MAP command). Caller validated slot/param. Applies at once.
    void Map(int knob, KnobMap m, GraphInstance* const* slots);
    KnobMap MapOf(int knob) const;

    // Feed one raw sample per knob, 0..1. Returns a bitmask of knobs whose
    // published (0..1000) value changed; their parameters have been written
    // to the slots already. Call at ~1 kHz from the main loop.
    uint32_t Update(const float* raw, GraphInstance* const* slots);
    // The expression pedal (knob kExpKnob): same smoothing/hysteresis as a
    // pot while `plugged`; unplugged, the knob keeps its last value but is
    // never applied to a parameter. Returns true when the published value or
    // the plugged state changed. Call at ~1 kHz like Update().
    bool UpdateExpression(float raw, bool plugged, GraphInstance* const* slots);
    bool ExpressionPlugged() const { return exp_plugged_; }
    // Re-apply every published knob value to the slots (after a slot swap).
    void Reapply(GraphInstance* const* slots);
    // Set a knob directly from a clean source (host library, tests): no
    // smoothing or hysteresis, applied to the mapped parameter at once.
    void SetValue(int knob, int wire, GraphInstance* const* slots);

    int   Value(int knob) const; // published 0..1000
    float Norm(int knob) const { return Value(knob) * 0.001f; }

  private:
    void ApplyKnob(int knob, GraphInstance* const* slots);
    bool UpdateOne(int k, float r, GraphInstance* const* slots);
    static bool IsKnob(int k) { return (k >= 0 && k < kKnobCount) || k == kExpKnob; }

    struct Knob
    {
        float   smooth    = 0.f;
        int     published = 0;
        int     last_q    = -1;
        uint8_t stable    = 0;
        bool    primed    = false; // first sample seeds the smoother
        KnobMap map{-1, -1};
    };
    Knob knobs_[kMaxKnobs];
    bool exp_plugged_ = false;
};

} // namespace btp
