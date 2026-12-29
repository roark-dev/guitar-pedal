#include "doctest.h"
#include "knob_mapper.h"
#include "effects.h"
#include <cstdint>

using namespace btp;

TEST_SUITE_BEGIN("knobs");

namespace
{
struct Rng
{
    uint32_t s = 0xC0FFEEu;
    float    Unit()
    {
        s = s * 1664525u + 1013904223u;
        return (s >> 8) / 16777216.f;
    }
};
} // namespace

TEST_CASE("loading an effect adopts its default map and applies knob positions")
{
    DelayFx    fx;
    KnobMapper km;
    fx.Init(kSampleRate);
    float raw[kMaxKnobs] = {0.1f, 0.2f, 0.3f, 0.4f};
    km.Update(raw, fx); // prime
    km.LoadDefaults(fx);
    CHECK(km.MapOf(0) == DelayFx::kTime);
    CHECK(km.MapOf(1) == DelayFx::kFeedback);
    CHECK(km.MapOf(2) == DelayFx::kMix);
    CHECK(km.MapOf(3) == -1); // only 3 knobs fitted
    CHECK(fx.GetParam(DelayFx::kTime) == doctest::Approx(0.1f));
    CHECK(fx.GetParam(DelayFx::kFeedback) == doctest::Approx(0.2f));
    CHECK(fx.GetParam(DelayFx::kMix) == doctest::Approx(0.3f));
}

TEST_CASE("Map validates ranges and applies immediately (no soft takeover)")
{
    DelayFx    fx;
    KnobMapper km;
    fx.Init(kSampleRate);
    float raw[kMaxKnobs] = {0.9f, 0.5f, 0.5f, 0.5f};
    km.Update(raw, fx);
    km.LoadDefaults(fx);
    CHECK(km.Map(0, DelayFx::kMix, fx));
    CHECK(fx.GetParam(DelayFx::kMix) == doctest::Approx(0.9f)); // knob 0 position, right away
    CHECK(km.MapOf(0) == DelayFx::kMix);
    CHECK(km.Map(1, -1, fx)); // unassign is legal
    CHECK(km.MapOf(1) == -1);
    CHECK_FALSE(km.Map(0, DelayFx::kNumParams, fx)); // NOPARAM
    CHECK_FALSE(km.Map(0, -2, fx));
    CHECK_FALSE(km.Map(3, 0, fx)); // 4th knob not fitted
    CHECK_FALSE(km.Map(-1, 0, fx));
    km.SetKnobCount(4);
    CHECK(km.Map(3, 0, fx));
}

TEST_CASE("unmapped knobs leave the parameter at its default")
{
    TremoloFx  fx;
    KnobMapper km;
    fx.Init(kSampleRate);
    float raw[kMaxKnobs] = {0.5f, 0.5f, 0.5f, 0.5f};
    km.Update(raw, fx);
    km.LoadDefaults(fx);
    km.Map(2, -1, fx);
    fx.ResetParams();
    raw[2] = 0.99f;
    for(int i = 0; i < 100; i++)
        km.Update(raw, fx);
    CHECK(fx.GetParam(TremoloFx::kShape) == doctest::Approx(fx.ParamAt(TremoloFx::kShape).def));
}

TEST_CASE("ADC noise below the hysteresis band produces no events")
{
    DelayFx    fx;
    KnobMapper km;
    fx.Init(kSampleRate);
    Rng   rng;
    float raw[kMaxKnobs] = {0.5f, 0.5f, 0.5f, 0.5f};
    km.Update(raw, fx);
    km.LoadDefaults(fx);
    // settle
    for(int i = 0; i < 200; i++)
        km.Update(raw, fx);
    // +/- 2 LSB of a 12-bit ADC = +/- 0.0005
    int events = 0;
    for(int i = 0; i < 5000; i++)
    {
        for(int k = 0; k < 3; k++)
            raw[k] = 0.5f + (rng.Unit() - 0.5f) * 0.002f;
        if(km.Update(raw, fx))
            events++;
    }
    CHECK(events == 0);
    CHECK(km.Value(0) == 500);
}

TEST_CASE("a real knob move is tracked, smoothed and reaches the end stops exactly")
{
    DelayFx    fx;
    KnobMapper km;
    fx.Init(kSampleRate);
    float raw[kMaxKnobs] = {0.f, 0.f, 0.f, 0.f};
    km.Update(raw, fx);
    km.LoadDefaults(fx);
    CHECK(km.Value(0) == 0);

    // Sweep knob 0 from 0 to 1 over 500 updates; values must be monotonic.
    int last = 0, events = 0;
    for(int i = 1; i <= 500; i++)
    {
        raw[0] = i / 500.f;
        if(km.Update(raw, fx) & 1u)
        {
            events++;
            CHECK(km.Value(0) >= last);
            last = km.Value(0);
        }
    }
    // Hold at 1.0; the smoother must land exactly on 1000 (end stop rule).
    for(int i = 0; i < 300; i++)
        km.Update(raw, fx);
    CHECK(km.Value(0) == 1000);
    CHECK(fx.GetParam(DelayFx::kTime) == doctest::Approx(1.f));
    CHECK(events > 50);  // not stuck
    CHECK(events < 500); // but hysteresis thins the stream
    // Back to zero lands on exactly 0.
    raw[0] = 0.f;
    for(int i = 0; i < 300; i++)
        km.Update(raw, fx);
    CHECK(km.Value(0) == 0);
}

TEST_CASE("Update reports a bitmask of changed knobs")
{
    DelayFx    fx;
    KnobMapper km;
    fx.Init(kSampleRate);
    float raw[kMaxKnobs] = {0.2f, 0.2f, 0.2f, 0.2f};
    uint32_t first = km.Update(raw, fx); // priming publishes all fitted knobs
    CHECK(first == 0b111u);
    km.LoadDefaults(fx);
    for(int i = 0; i < 100; i++)
        km.Update(raw, fx);
    raw[1] = 0.8f;
    uint32_t m = 0;
    for(int i = 0; i < 100; i++)
        m |= km.Update(raw, fx);
    CHECK(m == 0b010u);
    CHECK(fx.GetParam(DelayFx::kFeedback) == doctest::Approx(0.8f));
}

TEST_SUITE_END();
