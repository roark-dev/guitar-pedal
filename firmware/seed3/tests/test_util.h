#pragma once
// Shared helpers for the host tests: deterministic noise, signal statistics,
// block-wise rendering through a GraphInstance, and a set of engine pools.
#include <cmath>
#include <cstdint>
#include <functional>
#include <vector>
#include "graph.h"
#include "Effects/reverbsc.h"

namespace btp
{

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
    bool   finite    = true;
    bool   subnormal = false;
    float  peak      = 0.f;
    double sumsq     = 0.0;
    size_t n         = 0;
    void   Add(float x)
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

// One complete set of engine pools (what one GraphInstance needs).
struct TestPools
{
    std::vector<float>             delay[kDelayPool];
    std::vector<float>             moddelay[kModDelayPool];
    std::vector<float>             predelay[kReverbPool];
    std::vector<daisysp::ReverbSc> reverbs;
    EnginePools                    pools{};
    TestPools()
    {
        reverbs.resize(kReverbPool);
        for(int i = 0; i < kDelayPool; i++)
        {
            delay[i].assign(kDelayLineLen, 0.f);
            pools.delay[i] = delay[i].data();
        }
        for(int i = 0; i < kModDelayPool; i++)
        {
            moddelay[i].assign(kModDelayLineLen, 0.f);
            pools.moddelay[i] = moddelay[i].data();
        }
        for(int i = 0; i < kReverbPool; i++)
        {
            predelay[i].assign(kPredelayLen, 0.f);
            pools.predelay[i] = predelay[i].data();
            pools.reverb[i]   = &reverbs[i];
        }
    }
};

inline Stats RunSignal(GraphInstance& fx, float seconds, const std::function<float(size_t)>& gen)
{
    Stats  st;
    float  in[kBlock], out[kBlock];
    size_t total = static_cast<size_t>(seconds * kSampleRate);
    for(size_t pos = 0; pos < total; pos += kBlock)
    {
        for(size_t i = 0; i < kBlock; i++)
            in[i] = gen(pos + i);
        fx.Process(in, out, kBlock);
        for(size_t i = 0; i < kBlock; i++)
            st.Add(out[i]);
    }
    return st;
}

inline std::vector<float> Capture(GraphInstance& fx, float seconds, const std::function<float(size_t)>& gen)
{
    std::vector<float> out;
    float              in[kBlock], o[kBlock];
    size_t             total = static_cast<size_t>(seconds * kSampleRate);
    for(size_t pos = 0; pos < total; pos += kBlock)
    {
        for(size_t i = 0; i < kBlock; i++)
            in[i] = gen(pos + i);
        fx.Process(in, o, kBlock);
        out.insert(out.end(), o, o + kBlock);
    }
    return out;
}

} // namespace btp
