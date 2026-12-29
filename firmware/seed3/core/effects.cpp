#include "effects.h"
#include <cmath>
#include "daisysp-lgpl.h" // ReverbSc

namespace btp
{

// ---------------------------------------------------------------------------
// Large buffers. SDRAM on target (see BTP_BIG_BSS), ordinary BSS on the host.
// 2.0 s at 48 kHz is 96000 samples; the extra 64 covers interpolation margin.
static constexpr size_t kDelayLen = 96064;
static float BTP_BIG_BSS g_delay_storage[kDelayLen];
static daisysp::ReverbSc BTP_BIG_BSS g_reverb; // ~396 KB: its delay lines are members
static constexpr size_t kChorusLen = 1024;     // 21 ms, enough for 7 ms +/- 4 ms
static float            g_chorus_storage[kChorusLen];

static const Param kNoParam = LinearParam("none", "none", 0.f, 1.f, 0.f);

// ---------------------------------------------------------------------------
// Bypass
static const int8_t kBypassMap[kMaxKnobs] = {-1, -1, -1, -1};
const Param&        BypassFx::ParamAt(int) const
{
    return kNoParam;
}
const int8_t* BypassFx::DefaultMap() const
{
    return kBypassMap;
}
void BypassFx::Process(const float* in, float* out, size_t n)
{
    for(size_t i = 0; i < n; i++)
        out[i] = in[i];
}

// ---------------------------------------------------------------------------
// Delay
static const Param kDelayParams[DelayFx::kNumParams] = {
    LogParam("Time", "ms", DelayFx::kMinMs, DelayFx::kMaxMs, 0.6215f), // ~350 ms
    PercentParam("Feedback", 0.35f),
    PercentParam("Mix", 0.40f),
};
static const int8_t kDelayMap[kMaxKnobs] = {DelayFx::kTime, DelayFx::kFeedback, DelayFx::kMix, -1};

const Param& DelayFx::ParamAt(int i) const
{
    return kDelayParams[i < 0 ? 0 : (i >= kNumParams ? kNumParams - 1 : i)];
}
const int8_t* DelayFx::DefaultMap() const
{
    return kDelayMap;
}
void DelayFx::Init(float sample_rate)
{
    sr_ = sample_rate;
    line_.Init(g_delay_storage, kDelayLen);
    ResetParams();
    delay_samples_ = Display(kTime) * 0.001f * sr_;
    // 50 ms time constant: fast enough to track a knob, slow enough that a
    // tap-tempo jump sounds like a tape machine changing speed, not a glitch.
    slew_a_ = 1.f - std::exp(-1.f / (0.05f * sr_));
    fb_tone_.SetCutoff(5000.f, sr_);
    fb_tone_.Reset();
}
void DelayFx::SetTempoMs(float ms)
{
    if(ms < kMinMs)
        ms = kMinMs;
    if(ms > kMaxMs)
        ms = kMaxMs;
    SetParam(kTime, ParamAt(kTime).FromDisplay(ms));
}
void DelayFx::Process(const float* in, float* out, size_t n)
{
    const float target = Display(kTime) * 0.001f * sr_;
    // 0..95 %: with the soft clipper in the loop even 95 % cannot run away,
    // but it can self-oscillate musically.
    const float fb  = GetParam(kFeedback) * 0.95f;
    const float mix = GetParam(kMix);
    for(size_t i = 0; i < n; i++)
    {
        delay_samples_ += slew_a_ * (target - delay_samples_);
        const float wet = line_.Read(delay_samples_);
        line_.Write(SoftClip(in[i] + fb_tone_.Process(wet) * fb));
        out[i] = in[i] * (1.f - mix) + wet * mix;
    }
}

// ---------------------------------------------------------------------------
// Tremolo
static const char* const kTremShapes[] = {"Sine", "Tri", "Square"};
static const Param kTremParams[TremoloFx::kNumParams] = {
    LogParam("Rate", "Hz", 0.5f, 15.f, 0.677f), // ~5 Hz
    PercentParam("Depth", 0.6f),
    EnumParam("Shape", kTremShapes, 3, 0.f),
};
static const int8_t kTremMap[kMaxKnobs] = {TremoloFx::kRate, TremoloFx::kDepth, TremoloFx::kShape, -1};

const Param& TremoloFx::ParamAt(int i) const
{
    return kTremParams[i < 0 ? 0 : (i >= kNumParams ? kNumParams - 1 : i)];
}
const int8_t* TremoloFx::DefaultMap() const
{
    return kTremMap;
}
void TremoloFx::Init(float sample_rate)
{
    sr_ = sample_rate;
    ResetParams();
    lfo_.phase = 0.f;
    gain_smooth_.SetTau(0.002f, sr_); // 2 ms: square stays punchy, no click
    gain_smooth_.Reset(1.f);
}
void TremoloFx::SetTempoMs(float ms)
{
    if(ms <= 0.f)
        return;
    SetParam(kRate, ParamAt(kRate).FromDisplay(1000.f / ms));
}
void TremoloFx::Process(const float* in, float* out, size_t n)
{
    lfo_.SetFreq(Display(kRate), sr_);
    const float depth = GetParam(kDepth);
    const int   shape = static_cast<int>(Display(kShape));
    for(size_t i = 0; i < n; i++)
    {
        const float p = lfo_.Tick();
        float       m = shape == 0 ? Lfo::Sine(p) : (shape == 1 ? Lfo::Tri(p) : Lfo::Square(p));
        // m in -1..1 -> gain in (1-depth)..1
        const float g = 1.f - depth * (0.5f - 0.5f * m);
        out[i]        = in[i] * gain_smooth_.Process(g);
    }
}

// ---------------------------------------------------------------------------
// Reverb (DaisySP ReverbSc)
static const Param kReverbParams[ReverbFx::kNumParams] = {
    PercentParam("Size", 0.5f),
    PercentParam("Damp", 0.4f),
    PercentParam("Mix", 0.3f),
};
static const int8_t kReverbMap[kMaxKnobs] = {ReverbFx::kSize, ReverbFx::kDamp, ReverbFx::kMix, -1};

const Param& ReverbFx::ParamAt(int i) const
{
    return kReverbParams[i < 0 ? 0 : (i >= kNumParams ? kNumParams - 1 : i)];
}
const int8_t* ReverbFx::DefaultMap() const
{
    return kReverbMap;
}
void ReverbFx::Init(float sample_rate)
{
    verb_ = &g_reverb;
    verb_->Init(sample_rate);
    ResetParams();
    in_hp_lp_.SetCutoff(40.f, sample_rate);
    in_hp_lp_.Reset();
}
void ReverbFx::Process(const float* in, float* out, size_t n)
{
    // Size 0..1 -> feedback 0.55..0.97 (ReverbSc's usable range; above 0.97 it rings).
    verb_->SetFeedback(0.55f + 0.42f * GetParam(kSize));
    // Damp 0..1 -> lowpass 16 kHz down to 1.2 kHz, log so the knob feels even.
    verb_->SetLpFreq(16000.f * std::pow(1200.f / 16000.f, GetParam(kDamp)));
    const float mix = GetParam(kMix);
    for(size_t i = 0; i < n; i++)
    {
        const float send = in[i] - in_hp_lp_.Process(in[i]); // keep rumble out of the tank
        float       l, r;
        verb_->Process(send, send, &l, &r);
        // 0.3 (not 0.5) on the L+R sum: ReverbSc's tank can exceed full scale
        // with sustained full-scale input (measured 1.56 peak); -4.4 dB keeps
        // the 100 %-wet case below 1.0 without clipping the tail.
        const float wet = FlushDenormal(0.3f * (l + r));
        out[i]          = in[i] * (1.f - mix) + wet * mix;
    }
}

// ---------------------------------------------------------------------------
// Overdrive
static const Param kOdParams[OverdriveFx::kNumParams] = {
    PercentParam("Drive", 0.5f),
    PercentParam("Tone", 0.5f),
    PercentParam("Level", 0.6f),
};
static const int8_t kOdMap[kMaxKnobs] = {OverdriveFx::kDrive, OverdriveFx::kTone, OverdriveFx::kLevel, -1};

const Param& OverdriveFx::ParamAt(int i) const
{
    return kOdParams[i < 0 ? 0 : (i >= kNumParams ? kNumParams - 1 : i)];
}
const int8_t* OverdriveFx::DefaultMap() const
{
    return kOdMap;
}
void OverdriveFx::Init(float sample_rate)
{
    sr_ = sample_rate;
    ResetParams();
    pre_hp_.SetCutoff(70.f, sr_); // tightens the low end before clipping (TS-style)
    pre_hp_.Reset();
    gain_smooth_.SetTau(0.01f, sr_);
    level_smooth_.SetTau(0.01f, sr_);
    gain_smooth_.Reset(1.f);
    level_smooth_.Reset(GetParam(kLevel));
}
void OverdriveFx::Process(const float* in, float* out, size_t n)
{
    const float d = GetParam(kDrive);
    // 1x .. 60x (0 .. +35.6 dB); squared so the first half of the knob is subtle.
    const float gain_target = 1.f + d * d * 59.f;
    tone_.SetCutoff(700.f * std::pow(8000.f / 700.f, GetParam(kTone)), sr_);
    const float level_target = GetParam(kLevel);
    for(size_t i = 0; i < n; i++)
    {
        const float g  = gain_smooth_.Process(gain_target);
        const float lv = level_smooth_.Process(level_target);
        float       x  = pre_hp_.Process(in[i]) * g;
        x              = SoftClip(x);
        // No DC blocker after the clipper: it is odd-symmetric and the input
        // high-pass already removed DC, and a 10 Hz blocker added ~10 % ripple
        // to clipped low notes (measured in tests).
        x              = tone_.Process(x);
        out[i]         = x * lv;
    }
}

// ---------------------------------------------------------------------------
// Chorus
static const Param kChorusParams[ChorusFx::kNumParams] = {
    LogParam("Rate", "Hz", 0.1f, 5.f, 0.53f), // ~0.8 Hz
    PercentParam("Depth", 0.5f),
    PercentParam("Mix", 0.5f),
};
static const int8_t kChorusMap[kMaxKnobs] = {ChorusFx::kRate, ChorusFx::kDepth, ChorusFx::kMix, -1};

const Param& ChorusFx::ParamAt(int i) const
{
    return kChorusParams[i < 0 ? 0 : (i >= kNumParams ? kNumParams - 1 : i)];
}
const int8_t* ChorusFx::DefaultMap() const
{
    return kChorusMap;
}
void ChorusFx::Init(float sample_rate)
{
    sr_ = sample_rate;
    line_.Init(g_chorus_storage, kChorusLen);
    ResetParams();
    lfo_.phase = 0.25f; // start at the LFO peak so the delay starts at its longest, no pitch bump
    depth_smooth_.SetTau(0.02f, sr_);
    depth_smooth_.Reset(GetParam(kDepth));
}
void ChorusFx::Process(const float* in, float* out, size_t n)
{
    lfo_.SetFreq(Display(kRate), sr_);
    const float depth_target = GetParam(kDepth);
    const float mix          = GetParam(kMix);
    const float base         = 0.007f * sr_; // 7 ms centre delay
    const float swing        = 0.004f * sr_; // +/- 4 ms at full depth
    for(size_t i = 0; i < n; i++)
    {
        const float dep = depth_smooth_.Process(depth_target);
        const float d   = base + swing * dep * Lfo::Sine(lfo_.Tick());
        line_.Write(in[i]);
        const float wet = line_.Read(d);
        out[i]          = in[i] * (1.f - mix) + wet * mix;
    }
}

// ---------------------------------------------------------------------------
EffectBank::EffectBank()
{
    fx_[0] = &bypass_;
    fx_[1] = &delay_;
    fx_[2] = &tremolo_;
    fx_[3] = &reverb_;
    fx_[4] = &overdrive_;
    fx_[5] = &chorus_;
}
void EffectBank::InitAll(float sample_rate)
{
    for(int i = 0; i < kCount; i++)
        fx_[i]->Init(sample_rate);
}

} // namespace btp
