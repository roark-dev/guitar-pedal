#pragma once
// Small DSP building blocks shared by the graph primitives. Header-only, no
// allocation. Everything here is a POD with explicit Init/Reset so it can live
// inside the NodeState union and be memset to zero.
#include <cmath>
#include <cstddef>
#include <cstdint>

namespace btp
{

constexpr float kPi = 3.14159265358979f;

// Memory placement for large buffers. On the Seed3 the 512 KB AXI SRAM cannot
// hold the per-slot delay/reverb pools (~3 MB per engine instance), so those
// live in the 64 MB SDRAM. Only PODs go there: SDRAM is initialised in
// hw.Init(), after static constructors have run, so nothing with a vtable or
// a non-trivial constructor may be placed in that section.
#if defined(BTPEDAL_TARGET)
#define BTP_BIG_BSS __attribute__((section(".sdram_bss")))
#else
#define BTP_BIG_BSS
#endif

// Values below this are treated as silence in feedback paths. Keeps recursive
// filters from grinding through subnormals on the host (the M7 FPU is
// configured flush-to-zero in main(), see src/main.cpp).
constexpr float kDenormalFloor = 1e-15f;
inline float    FlushDenormal(float x)
{
    return (x > -kDenormalFloor && x < kDenormalFloor) ? 0.f : x;
}
inline float Clampf(float v, float lo, float hi)
{
    return v < lo ? lo : (v > hi ? hi : v);
}

// One-pole lowpass used as a parameter smoother (anti-zipper) or tone control.
struct OnePole
{
    float z;
    float a; // coefficient: 1 = no smoothing

    void Reset(float v = 0.f) { z = v; }
    // tau in seconds: time to reach 63% of a step.
    void SetTau(float tau_s, float sr) { a = tau_s <= 0.f ? 1.f : 1.f - std::exp(-1.f / (tau_s * sr)); }
    void SetCutoff(float hz, float sr) { a = 1.f - std::exp(-2.f * kPi * hz / sr); }
    inline float Process(float x)
    {
        z += a * (x - z);
        z = FlushDenormal(z);
        return z;
    }
};

// One-pole highpass (DC blocker / low cut).
struct OnePoleHp
{
    OnePole lp;
    void    Reset() { lp.Reset(); }
    void    SetCutoff(float hz, float sr) { lp.SetCutoff(hz, sr); }
    inline float Process(float x) { return x - lp.Process(x); }
};

// Transposed direct form II biquad.
struct Biquad
{
    float b0, b1, b2, a1, a2;
    float z1, z2;
    void  Reset() { z1 = z2 = 0.f; }
    void  SetLowpass(float fc, float q, float sr)
    {
        const float w0    = 2.f * kPi * fc / sr;
        const float alpha = std::sin(w0) / (2.f * q);
        const float c     = std::cos(w0);
        const float a0    = 1.f + alpha;
        b0                = (1.f - c) * 0.5f / a0;
        b1                = (1.f - c) / a0;
        b2                = b0;
        a1                = -2.f * c / a0;
        a2                = (1.f - alpha) / a0;
    }
    // RBJ cookbook peaking EQ: gain_db boost/cut at fc with bandwidth from q.
    void SetPeaking(float fc, float q, float gain_db, float sr)
    {
        fc                = Clampf(fc, 10.f, 0.45f * sr);
        q                 = Clampf(q, 0.1f, 20.f);
        const float A     = std::pow(10.f, gain_db * 0.025f); // sqrt of the linear gain
        const float w0    = 2.f * kPi * fc / sr;
        const float alpha = std::sin(w0) / (2.f * q);
        const float c     = std::cos(w0);
        const float a0    = 1.f + alpha / A;
        b0                = (1.f + alpha * A) / a0;
        b1                = -2.f * c / a0;
        b2                = (1.f - alpha * A) / a0;
        a1                = -2.f * c / a0;
        a2                = (1.f - alpha / A) / a0;
    }
    // RBJ low/high shelf, slope S = 1 (the gentlest monotonic shelf).
    void SetShelf(bool high, float fc, float gain_db, float sr)
    {
        fc               = Clampf(fc, 10.f, 0.45f * sr);
        const float A    = std::pow(10.f, gain_db * 0.025f);
        const float w0   = 2.f * kPi * fc / sr;
        const float c    = std::cos(w0);
        const float beta = std::sin(w0) * std::sqrt(2.f * A); // 2*sqrt(A)*alpha with S = 1
        const float Ap1 = A + 1.f, Am1 = A - 1.f;
        float a0;
        if(!high)
        {
            b0 = A * (Ap1 - Am1 * c + beta);
            b1 = 2.f * A * (Am1 - Ap1 * c);
            b2 = A * (Ap1 - Am1 * c - beta);
            a0 = Ap1 + Am1 * c + beta;
            a1 = -2.f * (Am1 + Ap1 * c);
            a2 = Ap1 + Am1 * c - beta;
        }
        else
        {
            b0 = A * (Ap1 + Am1 * c + beta);
            b1 = -2.f * A * (Am1 + Ap1 * c);
            b2 = A * (Ap1 + Am1 * c - beta);
            a0 = Ap1 - Am1 * c + beta;
            a1 = 2.f * (Am1 - Ap1 * c);
            a2 = Ap1 - Am1 * c - beta;
        }
        const float inv = 1.f / a0;
        b0 *= inv;
        b1 *= inv;
        b2 *= inv;
        a1 *= inv;
        a2 *= inv;
    }
    inline float Process(float x)
    {
        const float y = b0 * x + z1;
        z1            = FlushDenormal(b1 * x - a1 * y + z2);
        z2            = FlushDenormal(b2 * x - a2 * y);
        return y;
    }
};

// First-order allpass section (phaser stage): unity magnitude, 90 degrees of
// phase shift at the corner. y = a*(x - y1) + x1, a = (t-1)/(t+1), t = tan(pi fc/fs).
struct Allpass1
{
    float x1, y1;
    void  Reset() { x1 = y1 = 0.f; }
    static inline float Coef(float fc, float sr)
    {
        const float t = std::tan(kPi * Clampf(fc, 10.f, 0.45f * sr) / sr);
        return (t - 1.f) / (t + 1.f);
    }
    inline float Process(float x, float a)
    {
        const float y = a * (x - y1) + x1;
        x1            = x;
        y1            = FlushDenormal(y);
        return y;
    }
};

// Trapezoidal state-variable filter (Simper). All four responses from one
// pass; stable under per-block coefficient changes, which is why it is the
// sweepable filter primitive.
struct Svf
{
    float g, k, a1, a2, a3;
    float ic1, ic2;
    void  Reset() { ic1 = ic2 = 0.f; }
    void  Set(float fc, float q, float sr)
    {
        fc = Clampf(fc, 10.f, 0.45f * sr);
        q  = Clampf(q, 0.1f, 20.f);
        g  = std::tan(kPi * fc / sr);
        k  = 1.f / q;
        a1 = 1.f / (1.f + g * (g + k));
        a2 = g * a1;
        a3 = g * a2;
    }
    // mode: 0 lp, 1 hp, 2 bp, 3 notch, 4 allpass (v0 - 2k v1: unity magnitude,
    // 180 degrees of phase shift at fc; the second-order phaser stage)
    inline float Process(float v0, int mode)
    {
        const float v3 = v0 - ic2;
        const float v1 = a1 * ic1 + a2 * v3;
        const float v2 = ic2 + a2 * ic1 + a3 * v3;
        ic1            = FlushDenormal(2.f * v1 - ic1);
        ic2            = FlushDenormal(2.f * v2 - ic2);
        switch(mode)
        {
            case 0: return v2;
            case 1: return v0 - k * v1 - v2;
            case 2: return v1;
            case 4: return v0 - 2.f * k * v1;
            default: return v0 - k * v1;
        }
    }
};

// Symmetric soft clipper: linear near zero, asymptotes to +/-1. Cheap rational
// shape, no transcendental call per sample.
inline float SoftClip(float x)
{
    if(x > 3.f)
        return 1.f;
    if(x < -3.f)
        return -1.f;
    const float x2 = x * x;
    return x * (27.f + x2) / (27.f + 9.f * x2);
}

// Fractional-delay circular buffer, linear interpolation. Length is a runtime
// value so one type serves 20 ms chorus lines and 2 s delays.
struct DelayBuffer
{
    float* buf;
    size_t len;
    size_t w;

    void Init(float* storage, size_t n)
    {
        buf = storage;
        len = n;
        Reset();
    }
    void Reset()
    {
        for(size_t i = 0; i < len; i++)
            buf[i] = 0.f;
        w = 0;
    }
    inline void Write(float x)
    {
        buf[w] = x;
        w      = (w + 1 == len) ? 0 : w + 1;
    }
    // delay in samples, 1 <= delay <= len-2.
    inline float Read(float delay) const
    {
        if(delay < 1.f)
            delay = 1.f;
        const float maxd = static_cast<float>(len - 2);
        if(delay > maxd)
            delay = maxd;
        const size_t di   = static_cast<size_t>(delay);
        const float  frac = delay - static_cast<float>(di);
        const size_t r0   = (w + len - di) % len;
        const size_t r1   = (r0 == 0) ? len - 1 : r0 - 1;
        return buf[r0] + frac * (buf[r1] - buf[r0]);
    }
};

// Phase accumulator LFO. Tick() advances by `inc` cycles and returns the new
// phase in 0..1; waveform helpers map a phase to -1..1.
struct Lfo
{
    float phase;
    float inc;
    float hold; // sample & hold value for the random shape
    uint32_t seed;
    void  SetFreq(float hz, float sr) { inc = hz / sr; }
    inline bool Tick() // returns true on wrap
    {
        phase += inc;
        if(phase >= 1.f)
        {
            phase -= 1.f;
            return true;
        }
        return false;
    }
    float NextRandom()
    {
        seed = seed * 1664525u + 1013904223u;
        return (static_cast<float>(seed >> 8) / 8388608.f) - 1.f;
    }
    static inline float Sine(float p) { return std::sin(2.f * kPi * p); }
    static inline float Tri(float p) { return p < 0.5f ? 4.f * p - 1.f : 3.f - 4.f * p; }
    static inline float Square(float p) { return p < 0.5f ? 1.f : -1.f; }
    static inline float Saw(float p) { return 1.f - 2.f * p; }  // falling
    static inline float Ramp(float p) { return 2.f * p - 1.f; } // rising
};

inline float DbToGain(float db)
{
    return std::pow(10.f, db * 0.05f);
}
inline float GainToDb(float g)
{
    return 20.f * std::log10(g < 1e-9f ? 1e-9f : g);
}

} // namespace btp
