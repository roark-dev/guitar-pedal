#include "doctest.h"
#include "knob_mapper.h"
#include "effect_bank.h"
#include "test_util.h"
#include <cstdint>

using namespace btp;

TEST_SUITE_BEGIN("knobs");

namespace
{
struct NoiseRng
{
    uint32_t s = 0xC0FFEEu;
    float    Unit()
    {
        s = s * 1664525u + 1013904223u;
        return (s >> 8) / 16777216.f;
    }
};

struct TwoSlots
{
    RamGraphStore  store;
    EffectBank     bank;
    TestPools      pa, pb;
    GraphInstance  a, b;
    GraphInstance* slots[kNumSlots] = {&a, &b};
    TwoSlots(int fxa, int fxb)
    {
        REQUIRE(bank.Init(&store));
        a.BindPools(pa.pools);
        b.BindPools(pb.pools);
        if(fxa)
            REQUIRE(a.Compile(*bank.Desc(fxa), kSampleRate));
        else
            a.CompileEmpty(kSampleRate);
        if(fxb)
            REQUIRE(b.Compile(*bank.Desc(fxb), kSampleRate));
        else
            b.CompileEmpty(kSampleRate);
    }
};
} // namespace

TEST_CASE("default map rule")
{
    KnobMap m[kMaxKnobs];
    KnobMapper::DefaultMap(4, 0, m);
    CHECK((m[0].slot == 0 && m[0].param == 0));
    CHECK((m[3].slot == 0 && m[3].param == 3));
    KnobMapper::DefaultMap(0, 3, m);
    CHECK((m[0].slot == 1 && m[0].param == 0));
    CHECK((m[2].slot == 1 && m[2].param == 2));
    CHECK_FALSE(m[3].Assigned());
    KnobMapper::DefaultMap(4, 4, m);
    CHECK((m[0].slot == 0 && m[0].param == 0));
    CHECK((m[2].slot == 0 && m[2].param == 2));
    CHECK((m[3].slot == 1 && m[3].param == 0));
    KnobMapper::DefaultMap(2, 4, m);
    CHECK((m[1].slot == 0 && m[1].param == 1));
    CHECK_FALSE(m[2].Assigned());
    CHECK((m[3].slot == 1 && m[3].param == 0));
    KnobMapper::DefaultMap(0, 0, m);
    for(int k = 0; k < kMaxKnobs; k++)
        CHECK_FALSE(m[k].Assigned());
}

TEST_CASE("setting a map applies the current knob positions (no soft takeover)")
{
    TwoSlots   ts(1, 3);
    KnobMapper km;
    float      raw[kMaxKnobs] = {0.1f, 0.2f, 0.3f, 0.4f};
    km.Update(raw, ts.slots); // prime
    KnobMap m[kMaxKnobs];
    KnobMapper::DefaultMap(4, 4, m);
    km.SetMap(m, ts.slots);
    CHECK(ts.a.GetParam(0) == doctest::Approx(0.1f));
    CHECK(ts.a.GetParam(1) == doctest::Approx(0.2f));
    CHECK(ts.a.GetParam(2) == doctest::Approx(0.3f));
    CHECK(ts.b.GetParam(0) == doctest::Approx(0.4f));
    // remap knob 1 to B Mix: B Mix jumps to 0.1 at once
    km.Map(0, KnobMap{1, 2}, ts.slots);
    CHECK(ts.b.GetParam(2) == doctest::Approx(0.1f));
    // unassigned knob leaves the param alone
    km.Map(3, KnobMap{-1, -1}, ts.slots);
    raw[3] = 0.99f;
    for(int i = 0; i < 100; i++)
        km.Update(raw, ts.slots);
    CHECK(ts.b.GetParam(0) == doctest::Approx(0.4f));
}

TEST_CASE("ADC noise below the hysteresis band produces no events")
{
    TwoSlots   ts(1, 0);
    KnobMapper km;
    NoiseRng   rng;
    float      raw[kMaxKnobs] = {0.5f, 0.5f, 0.5f, 0.5f};
    km.Update(raw, ts.slots);
    for(int i = 0; i < 200; i++)
        km.Update(raw, ts.slots);
    int events = 0;
    for(int i = 0; i < 5000; i++)
    {
        for(int k = 0; k < kKnobCount; k++)
            raw[k] = 0.5f + (rng.Unit() - 0.5f) * 0.002f; // +/- 2 LSB of 12 bits
        if(km.Update(raw, ts.slots))
            events++;
    }
    CHECK(events == 0);
    CHECK(km.Value(0) == 500);
}

TEST_CASE("a real knob move is tracked, smoothed, snaps when settled, and reaches the end stops")
{
    TwoSlots   ts(1, 0);
    KnobMapper km;
    float      raw[kMaxKnobs] = {0.f, 0.f, 0.f, 0.f};
    km.Update(raw, ts.slots);
    KnobMap m[kMaxKnobs];
    KnobMapper::DefaultMap(4, 0, m);
    km.SetMap(m, ts.slots);
    CHECK(km.Value(0) == 0);
    int last = 0, events = 0;
    for(int i = 1; i <= 500; i++)
    {
        raw[0] = i / 500.f;
        if(km.Update(raw, ts.slots) & 1u)
        {
            events++;
            CHECK(km.Value(0) >= last);
            last = km.Value(0);
        }
    }
    for(int i = 0; i < 300; i++)
        km.Update(raw, ts.slots);
    CHECK(km.Value(0) == 1000);
    CHECK(ts.a.GetParam(0) == doctest::Approx(1.f));
    CHECK(events > 50);
    CHECK(events < 500);
    // stop at 0.8 exactly: hysteresis alone would park at 798/799, settle-snap lands on 800
    raw[0] = 0.8f;
    for(int i = 0; i < 300; i++)
        km.Update(raw, ts.slots);
    CHECK(km.Value(0) == 800);
    raw[0] = 0.f;
    for(int i = 0; i < 300; i++)
        km.Update(raw, ts.slots);
    CHECK(km.Value(0) == 0);
}

TEST_CASE("Update reports a bitmask of changed knobs")
{
    TwoSlots   ts(1, 0);
    KnobMapper km;
    float      raw[kMaxKnobs] = {0.2f, 0.2f, 0.2f, 0.2f};
    uint32_t   first = km.Update(raw, ts.slots);
    CHECK(first == 0b1111u);
    KnobMap m[kMaxKnobs];
    KnobMapper::DefaultMap(4, 0, m);
    km.SetMap(m, ts.slots);
    for(int i = 0; i < 100; i++)
        km.Update(raw, ts.slots);
    raw[1] = 0.8f;
    uint32_t mask = 0;
    for(int i = 0; i < 100; i++)
        mask |= km.Update(raw, ts.slots);
    CHECK(mask == 0b0010u);
    CHECK(ts.a.GetParam(1) == doctest::Approx(0.8f));
}

TEST_CASE("expression pedal is knob 5: default map leaves it alone, plug state gates it")
{
    KnobMap m[kMaxKnobs];
    KnobMapper::DefaultMap(4, 4, m);
    CHECK_FALSE(m[kExpKnob].Assigned());
    KnobMapper::DefaultMap(5, 0, m); // a 5-param effect: knob 4 = param 3, expression still free
    CHECK((m[3].slot == 0 && m[3].param == 3));
    CHECK_FALSE(m[kExpKnob].Assigned());

    TwoSlots   ts(1, 3); // Delay in A, Reverb in B
    KnobMapper km;
    KnobMapper::DefaultMap(4, 4, m);
    km.SetMap(m, ts.slots);
    const float before = ts.b.GetParam(2); // Reverb Mix, default
    // Map the expression to B Mix while nothing is plugged: nothing happens.
    km.Map(kExpKnob, KnobMap{1, 2}, ts.slots);
    CHECK(km.MapOf(kExpKnob).Assigned());
    CHECK_FALSE(km.ExpressionPlugged());
    CHECK(ts.b.GetParam(2) == before);
    // Plug in at heel-down: seeds without a sweep, applies at once.
    CHECK(km.UpdateExpression(0.f, true, ts.slots));
    CHECK(km.ExpressionPlugged());
    CHECK(km.Value(kExpKnob) == 0);
    CHECK(ts.b.GetParam(2) == 0.f);
    // Move to 0.8: smoothed, ends within hysteresis of 800.
    for(int n = 0; n < 300; n++)
        km.UpdateExpression(0.8f, true, ts.slots);
    CHECK(km.Value(kExpKnob) >= 797);
    CHECK(km.Value(kExpKnob) <= 803);
    CHECK(ts.b.GetParam(2) == doctest::Approx(km.Value(kExpKnob) * 0.001f));
    // Unplug: the parameter keeps its last value, the knob reports the change once.
    CHECK(km.UpdateExpression(1.f, false, ts.slots));
    CHECK_FALSE(km.ExpressionPlugged());
    CHECK_FALSE(km.UpdateExpression(1.f, false, ts.slots));
    CHECK(ts.b.GetParam(2) == doctest::Approx(0.8f).epsilon(0.01));
    // While unplugged, re-applying the map must not touch the parameter.
    km.Reapply(ts.slots);
    km.Map(kExpKnob, KnobMap{1, 2}, ts.slots);
    CHECK(ts.b.GetParam(2) == doctest::Approx(0.8f).epsilon(0.01));
    // Plug back in at toe-down: seeds at 1.0 instead of gliding from 0.8.
    CHECK(km.UpdateExpression(1.f, true, ts.slots));
    CHECK(km.Value(kExpKnob) == 1000);
    CHECK(ts.b.GetParam(2) == 1.f);
    // Knob indices outside 0..3 and 4 are ignored.
    km.Map(5, KnobMap{0, 0}, ts.slots);
    CHECK_FALSE(km.MapOf(5).Assigned());
    km.SetValue(5, 500, ts.slots);
    CHECK(km.Value(5) == 0);
    // SetValue on the expression knob counts as plugged (host library / tests).
    KnobMapper km2;
    km2.SetMap(m, ts.slots);
    km2.Map(kExpKnob, KnobMap{0, 2}, ts.slots); // Delay Mix
    km2.SetValue(kExpKnob, 250, ts.slots);
    CHECK(km2.ExpressionPlugged());
    CHECK(ts.a.GetParam(2) == doctest::Approx(0.25f));
}

TEST_SUITE_END();
