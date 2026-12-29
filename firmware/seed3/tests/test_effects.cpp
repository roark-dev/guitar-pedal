#include "doctest.h"
#include "effects.h"
#include <cmath>
#include <cstdint>
#include <vector>
#include <string>
#include <functional>
#include <initializer_list>
#include <algorithm>

using namespace btp;

TEST_SUITE_BEGIN("effects");

namespace
{
// Deterministic noise so failures reproduce.
struct Rng
{
    uint32_t s = 0x12345678u;
    float    Next()
    {
        s ^= s << 13;
        s ^= s >> 17;
        s ^= s << 5;
        return (static_cast<float>(s & 0xFFFFFF) / 8388608.f) - 1.f; // -1..1
    }
};

struct Stats
{
    bool  finite    = true;
    bool  subnormal = false;
    float peak      = 0.f;
    double sumsq    = 0.0;
    size_t n        = 0;
    void Add(float x)
    {
        if(!std::isfinite(x))
            finite = false;
        if(std::fpclassify(x) == FP_SUBNORMAL)
            subnormal = true;
        float a = std::fabs(x);
        if(a > peak)
            peak = a;
        sumsq += double(x) * x;
        n++;
    }
    float Rms() const { return n ? float(std::sqrt(sumsq / n)) : 0.f; }
};

// Run `seconds` of a signal through the effect in kBlockSize blocks, exactly
// as the target does.
Stats RunSignal(Effect& fx, float seconds, const std::function<float(size_t)>& gen)
{
    Stats  st;
    float  in[kBlockSize], out[kBlockSize];
    size_t total = static_cast<size_t>(seconds * kSampleRate);
    for(size_t pos = 0; pos < total; pos += kBlockSize)
    {
        for(size_t i = 0; i < kBlockSize; i++)
            in[i] = gen(pos + i);
        fx.Process(in, out, kBlockSize);
        for(size_t i = 0; i < kBlockSize; i++)
            st.Add(out[i]);
    }
    return st;
}

void SetAll(Effect& fx, float v)
{
    for(int i = 0; i < fx.NumParams(); i++)
        fx.SetParam(i, v);
}
} // namespace

TEST_CASE("every effect is stable for full-scale input at extreme settings")
{
    EffectBank bank;
    bank.InitAll(kSampleRate);
    Rng rng;
    for(int id = 0; id < bank.Count(); id++)
    {
        Effect*     fx = bank.At(id);
        std::string name(fx->Name());
        CAPTURE(name);
        for(float setting : {0.f, 0.5f, 1.f})
        {
            CAPTURE(setting);
            fx->Init(kSampleRate);
            SetAll(*fx, setting);
            // 2 s of full-scale noise, then 2 s full-scale square at 110 Hz,
            // then 3 s + 3 s of silence.
            Stats a = RunSignal(*fx, 2.f, [&](size_t) { return rng.Next(); });
            Stats b = RunSignal(*fx, 2.f, [](size_t i) { return ((i / 218) & 1) ? 1.f : -1.f; });
            Stats c = RunSignal(*fx, 3.f, [](size_t) { return 0.f; });
            Stats d = RunSignal(*fx, 3.f, [](size_t) { return 0.f; });
            CHECK(a.finite);
            CHECK(b.finite);
            CHECK(c.finite);
            CHECK(d.finite);
            CHECK_FALSE(a.subnormal);
            CHECK_FALSE(b.subnormal);
            CHECK_FALSE(c.subnormal);
            CHECK_FALSE(d.subnormal);
            // Bounded: nothing in the chain has gain > 1 except reverb/delay
            // sums, which stay well under 2x full scale.
            CHECK(a.peak < 2.5f);
            CHECK(b.peak < 2.5f);
            CHECK(c.peak < 1.5f);
            // Silence in -> output never grows (a 2 s delay at 95 % feedback
            // legitimately still echoes after 3 s; the delay test checks decay).
            CHECK(d.Rms() <= c.Rms() + 1e-6f);
            CHECK(d.Rms() < 1.0f);
        }
    }
}

TEST_CASE("bypass is bit-exact")
{
    BypassFx fx;
    fx.Init(kSampleRate);
    float in[kBlockSize], out[kBlockSize];
    for(size_t i = 0; i < kBlockSize; i++)
        in[i] = 0.01f * i - 0.2f;
    fx.Process(in, out, kBlockSize);
    for(size_t i = 0; i < kBlockSize; i++)
        CHECK(out[i] == in[i]);
}

TEST_CASE("delay time follows tap tempo")
{
    DelayFx fx;
    fx.Init(kSampleRate);
    fx.SetParam(DelayFx::kMix, 1.f);      // wet only, so the echo is easy to find
    fx.SetParam(DelayFx::kFeedback, 0.f); // single repeat
    for(float tempo_ms : {120.f, 500.f, 1234.f})
    {
        CAPTURE(tempo_ms);
        fx.SetTempoMs(tempo_ms);
        CHECK(fx.TempoMs() == doctest::Approx(tempo_ms).epsilon(0.002));
        // Let the 50 ms slew settle fully, then fire an impulse.
        RunSignal(fx, 1.5f, [](size_t) { return 0.f; });
        std::vector<float> out;
        float              in[kBlockSize], o[kBlockSize];
        for(size_t pos = 0; pos < 2.5f * kSampleRate; pos += kBlockSize)
        {
            for(size_t i = 0; i < kBlockSize; i++)
                in[i] = (pos + i == 0) ? 1.f : 0.f;
            fx.Process(in, o, kBlockSize);
            out.insert(out.end(), o, o + kBlockSize);
        }
        size_t argmax = 0;
        for(size_t i = 1; i < out.size(); i++)
            if(out[i] > out[argmax])
                argmax = i;
        float measured_ms = argmax * 1000.f / kSampleRate;
        CHECK(measured_ms == doctest::Approx(tempo_ms).epsilon(0.005));
    }
    // Clamped at both ends of the range.
    fx.SetTempoMs(5.f);
    CHECK(fx.TempoMs() == doctest::Approx(DelayFx::kMinMs));
    fx.SetTempoMs(9999.f);
    CHECK(fx.TempoMs() == doctest::Approx(DelayFx::kMaxMs));
}

TEST_CASE("delay with max feedback stays bounded and eventually decays")
{
    DelayFx fx;
    fx.Init(kSampleRate);
    fx.SetParam(DelayFx::kTime, 0.f);     // 20 ms: many loop iterations per second
    fx.SetParam(DelayFx::kFeedback, 1.f); // 95 %
    fx.SetParam(DelayFx::kMix, 1.f);
    Stats loud = RunSignal(fx, 2.f, [](size_t i) { return std::sin(i * 0.05f); });
    CHECK(loud.finite);
    CHECK(loud.peak <= 1.05f); // soft clipper in the loop caps the recirculating level
    Stats tail = RunSignal(fx, 20.f, [](size_t) { return 0.f; });
    CHECK(tail.finite);
    Stats later = RunSignal(fx, 2.f, [](size_t) { return 0.f; });
    CHECK(later.Rms() < loud.Rms());
}

TEST_CASE("reverb tail decays and is longer for a larger size")
{
    ReverbFx fx;
    fx.Init(kSampleRate);
    fx.SetParam(ReverbFx::kMix, 1.f);
    fx.SetParam(ReverbFx::kDamp, 0.3f);
    auto tail_rms_after = [&](float size, float t_after_burst) {
        fx.Init(kSampleRate);
        fx.SetParam(ReverbFx::kMix, 1.f);
        fx.SetParam(ReverbFx::kDamp, 0.3f);
        fx.SetParam(ReverbFx::kSize, size);
        Rng rng;
        RunSignal(fx, 0.5f, [&](size_t) { return 0.5f * rng.Next(); });
        RunSignal(fx, t_after_burst, [](size_t) { return 0.f; });
        return RunSignal(fx, 0.25f, [](size_t) { return 0.f; }).Rms();
    };
    float small_early = tail_rms_after(0.2f, 0.25f);
    float small_late  = tail_rms_after(0.2f, 3.0f);
    float large_early = tail_rms_after(1.0f, 0.25f);
    float large_late  = tail_rms_after(1.0f, 3.0f);
    CAPTURE(small_early);
    CAPTURE(small_late);
    CAPTURE(large_early);
    CAPTURE(large_late);
    CHECK(small_early > 0.f);
    CHECK(small_late < small_early * 0.1f);   // > 20 dB down after 3 s on a small room
    CHECK(large_late < large_early);          // still decaying
    CHECK(large_late / large_early > small_late / small_early); // but slower
    // 10 s after the burst even the hall is essentially silent (< -60 dBFS).
    CHECK(tail_rms_after(1.0f, 10.f) < 1e-3f);
}

TEST_CASE("tremolo modulates at the requested rate and depth")
{
    TremoloFx fx;
    fx.Init(kSampleRate);
    fx.SetParam(TremoloFx::kShape, 0.f); // sine
    fx.SetParam(TremoloFx::kDepth, 1.f);
    fx.SetParam(TremoloFx::kRate, fx.ParamAt(TremoloFx::kRate).FromDisplay(4.f));
    // DC input makes the output the gain curve itself.
    std::vector<float> g;
    float              in[kBlockSize], o[kBlockSize];
    for(size_t i = 0; i < kBlockSize; i++)
        in[i] = 1.f;
    for(size_t pos = 0; pos < 2 * (size_t)kSampleRate; pos += kBlockSize)
    {
        fx.Process(in, o, kBlockSize);
        g.insert(g.end(), o, o + kBlockSize);
    }
    // Count upward zero-crossings of (g - 0.5) in the second second = cycles/s.
    int   crossings = 0;
    float mn = 1.f, mx = 0.f;
    for(size_t i = kSampleRate + 1; i < g.size(); i++)
    {
        if(g[i - 1] < 0.5f && g[i] >= 0.5f)
            crossings++;
        mn = std::min(mn, g[i]);
        mx = std::max(mx, g[i]);
    }
    CHECK(crossings == 4);
    CHECK(mx == doctest::Approx(1.f).epsilon(0.02));
    CHECK(mn == doctest::Approx(0.f).epsilon(0.02).scale(1.f));

    // Tap tempo: 250 ms taps -> 4 Hz.
    fx.SetTempoMs(250.f);
    CHECK(fx.ParamAt(TremoloFx::kRate).ToDisplay(fx.GetParam(TremoloFx::kRate)) == doctest::Approx(4.f).epsilon(0.01));

    // Square shape must not jump by a full step in one sample (click guard).
    fx.SetParam(TremoloFx::kShape, 1.f);
    g.clear();
    for(size_t pos = 0; pos < (size_t)kSampleRate; pos += kBlockSize)
    {
        fx.Process(in, o, kBlockSize);
        g.insert(g.end(), o, o + kBlockSize);
    }
    float max_step = 0.f;
    for(size_t i = 1; i < g.size(); i++)
        max_step = std::max(max_step, std::fabs(g[i] - g[i - 1]));
    CHECK(max_step < 0.05f);
}

TEST_CASE("overdrive output never exceeds the level setting")
{
    OverdriveFx fx;
    fx.Init(kSampleRate);
    fx.SetParam(OverdriveFx::kDrive, 1.f);
    fx.SetParam(OverdriveFx::kTone, 1.f);
    for(float level : {0.25f, 0.6f, 1.f})
    {
        fx.SetParam(OverdriveFx::kLevel, level);
        RunSignal(fx, 0.2f, [](size_t) { return 0.f; }); // let level smoother settle
        Stats s = RunSignal(fx, 1.f, [](size_t i) { return std::sin(i * 2.f * 3.14159f * 220.f / kSampleRate); });
        CAPTURE(level);
        CHECK(s.peak <= level * 1.02f);
        CHECK(s.peak > level * 0.7f); // and it is actually driven hard
    }
    // More drive = more harmonics = higher RMS for the same peak.
    fx.SetParam(OverdriveFx::kLevel, 1.f);
    fx.SetParam(OverdriveFx::kDrive, 0.f);
    RunSignal(fx, 0.2f, [](size_t) { return 0.f; });
    float clean = RunSignal(fx, 1.f, [](size_t i) { return 0.3f * std::sin(i * 0.03f); }).Rms();
    fx.SetParam(OverdriveFx::kDrive, 1.f);
    RunSignal(fx, 0.2f, [](size_t) { return 0.f; });
    float dirty = RunSignal(fx, 1.f, [](size_t i) { return 0.3f * std::sin(i * 0.03f); }).Rms();
    CHECK(dirty > clean * 2.f);
}

TEST_CASE("chorus is unity at mix 0 and wet-only at mix 1 is a delayed copy")
{
    ChorusFx fx;
    fx.Init(kSampleRate);
    fx.SetParam(ChorusFx::kMix, 0.f);
    float in[kBlockSize], o[kBlockSize];
    for(size_t i = 0; i < kBlockSize; i++)
        in[i] = std::sin(i * 0.2f);
    fx.Process(in, o, kBlockSize);
    for(size_t i = 0; i < kBlockSize; i++)
        CHECK(o[i] == doctest::Approx(in[i]));

    fx.Init(kSampleRate);
    fx.SetParam(ChorusFx::kMix, 1.f);
    fx.SetParam(ChorusFx::kDepth, 0.f);
    RunSignal(fx, 0.5f, [](size_t) { return 0.f; }); // depth smoother -> 0
    // Impulse should come out ~7 ms later.
    std::vector<float> out;
    for(size_t pos = 0; pos < 1024; pos += kBlockSize)
    {
        for(size_t i = 0; i < kBlockSize; i++)
            in[i] = (pos + i == 0) ? 1.f : 0.f;
        fx.Process(in, o, kBlockSize);
        out.insert(out.end(), o, o + kBlockSize);
    }
    size_t argmax = 0;
    for(size_t i = 1; i < out.size(); i++)
        if(out[i] > out[argmax])
            argmax = i;
    CHECK(argmax == doctest::Approx(0.007f * kSampleRate).epsilon(0.01));
}

TEST_SUITE_END();
