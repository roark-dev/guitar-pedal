#pragma once
// Small DSP building blocks shared by the effects. Header-only, no allocation.
#include <cmath>
#include <cstddef>

namespace btp
{

// Memory placement for large buffers. On the Seed3 the 512 KB AXI SRAM cannot
// hold a 2 s delay line (384 KB) *and* ReverbSc (396 KB), so those live in the
// 64 MB SDRAM. Only PODs go there: SDRAM is initialised in hw.Init(), after
// static constructors have run, so nothing with a vtable or a non-trivial
// constructor may be placed in that section.
#if defined(BTPEDAL_TARGET)
#define BTP_BIG_BSS __attribute__((section(".sdram_bss")))
#else
#define BTP_BIG_BSS
#endif

// Values below this are treated as silence in feedback paths. Keeps recursive
// filters from grinding through subnormals on the host (the M7 FPU is
// configured flush-to-zero in main(), see src/main.cpp).
constexpr float kDenormalFloor = 1e-15f;
inline float FlushDenormal(float x)
{
    return (x > -kDenormalFloor && x < kDenormalFloor) ? 0.f : x;
}

// One-pole lowpass used as a parameter smoother (anti-zipper) or tone control.
struct OnePole
{
    float z = 0.f;
    float a = 1.f; // coefficient: 1 = no smoothing

    // tau in seconds: time to reach 63% of a step.
    void SetTau(float tau_s, float sr)
    {
        a = tau_s <= 0.f ? 1.f : 1.f - std::exp(-1.f / (tau_s * sr));
    }
    void SetCutoff(float hz, float sr)
    {
        a = 1.f - std::exp(-2.f * 3.14159265f * hz / sr);
    }
    inline float Process(float x)
    {
        z += a * (x - z);
        z = FlushDenormal(z);
        return z;
    }
    void Reset(float v = 0.f) { z = v; }
};

// One-pole highpass (DC blocker / low cut).
struct OnePoleHp
{
    OnePole lp;
    void SetCutoff(float hz, float sr) { lp.SetCutoff(hz, sr); }
    inline float Process(float x) { return x - lp.Process(x); }
    void Reset() { lp.Reset(); }
};

// Symmetric soft clipper: linear near zero, asymptotes to ±1. Cheap rational
// shape, no transcendental call per sample.
inline float SoftClip(float x)
{
    if(x > 3.f)
        return 1.f;
    if(x < -3.f)
        return -1.f;
    // Pade-like approximation of tanh, exact at 0, monotonic, |y| <= 1 on [-3,3].
    const float x2 = x * x;
    return x * (27.f + x2) / (27.f + 9.f * x2);
}

// Fractional-delay circular buffer, linear interpolation. Length is a runtime
// value so one template serves 20 ms chorus lines and 2 s delays.
class DelayBuffer
{
  public:
    void Init(float* storage, size_t len)
    {
        buf_ = storage;
        len_ = len;
        Reset();
    }
    void Reset()
    {
        for(size_t i = 0; i < len_; i++)
            buf_[i] = 0.f;
        w_ = 0;
    }
    inline void Write(float x)
    {
        buf_[w_] = x;
        w_       = (w_ + 1 == len_) ? 0 : w_ + 1;
    }
    // delay in samples, 1 <= delay <= len-2.
    inline float Read(float delay) const
    {
        if(delay < 1.f)
            delay = 1.f;
        const float maxd = static_cast<float>(len_ - 2);
        if(delay > maxd)
            delay = maxd;
        const size_t di   = static_cast<size_t>(delay);
        const float  frac = delay - static_cast<float>(di);
        size_t       r0   = (w_ + len_ - di) % len_;
        size_t       r1   = (r0 == 0) ? len_ - 1 : r0 - 1;
        return buf_[r0] + frac * (buf_[r1] - buf_[r0]);
    }
    size_t Length() const { return len_; }

  private:
    float* buf_ = nullptr;
    size_t len_ = 0;
    size_t w_   = 0;
};

// Phase accumulator LFO with sine / triangle / square outputs in -1..1.
struct Lfo
{
    float phase = 0.f;  // 0..1
    float inc   = 0.f;
    void  SetFreq(float hz, float sr) { inc = hz / sr; }
    inline float Tick()
    {
        phase += inc;
        if(phase >= 1.f)
            phase -= 1.f;
        return phase;
    }
    static inline float Sine(float p) { return std::sin(6.28318530f * p); }
    static inline float Tri(float p) { return p < 0.5f ? 4.f * p - 1.f : 3.f - 4.f * p; }
    static inline float Square(float p) { return p < 0.5f ? 1.f : -1.f; }
};

inline float DbToGain(float db)
{
    return std::pow(10.f, db * 0.05f);
}

} // namespace btp
