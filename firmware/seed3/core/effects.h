#pragma once
// The v1 effect set. IDs are the index in EffectBank and are part of the wire
// protocol (FXLIST / FX <id>), so new effects go at the end.
#include "effect.h"
#include "dsp_util.h"

namespace daisysp
{
class ReverbSc;
}

namespace btp
{

class BypassFx : public Effect
{
  public:
    const char*   Name() const override { return "Bypass"; }
    int           NumParams() const override { return 0; }
    const Param&  ParamAt(int) const override;
    const int8_t* DefaultMap() const override;
    void          Init(float) override { ResetParams(); }
    void          Process(const float* in, float* out, size_t n) override;
};

class DelayFx : public Effect
{
  public:
    enum { kTime, kFeedback, kMix, kNumParams };
    static constexpr float kMinMs = 20.f, kMaxMs = 2000.f;

    const char*   Name() const override { return "Delay"; }
    int           NumParams() const override { return kNumParams; }
    const Param&  ParamAt(int i) const override;
    const int8_t* DefaultMap() const override;
    void          Init(float sample_rate) override;
    void          Process(const float* in, float* out, size_t n) override;
    bool          UsesTempo() const override { return true; }
    void          SetTempoMs(float ms) override;
    float         TempoMs() const override { return Display(kTime); }

  private:
    float       sr_ = kSampleRate;
    DelayBuffer line_;
    float       delay_samples_ = 0.f; // ramps toward the target to avoid clicks
    float       slew_a_        = 0.f;
    OnePole     fb_tone_;             // darkens repeats like tape/BBD
};

class TremoloFx : public Effect
{
  public:
    enum { kRate, kDepth, kShape, kNumParams };

    const char*   Name() const override { return "Tremolo"; }
    int           NumParams() const override { return kNumParams; }
    const Param&  ParamAt(int i) const override;
    const int8_t* DefaultMap() const override;
    void          Init(float sample_rate) override;
    void          Process(const float* in, float* out, size_t n) override;
    bool          UsesTempo() const override { return true; }
    void          SetTempoMs(float ms) override; // one cycle per tap interval
    float         TempoMs() const override { return 1000.f / Display(kRate); }

  private:
    float   sr_ = kSampleRate;
    Lfo     lfo_;
    OnePole gain_smooth_; // rounds square-wave edges so they do not click
};

class ReverbFx : public Effect
{
  public:
    enum { kSize, kDamp, kMix, kNumParams };

    const char*   Name() const override { return "Reverb"; }
    int           NumParams() const override { return kNumParams; }
    const Param&  ParamAt(int i) const override;
    const int8_t* DefaultMap() const override;
    void          Init(float sample_rate) override;
    void          Process(const float* in, float* out, size_t n) override;

  private:
    daisysp::ReverbSc* verb_ = nullptr; // lives in SDRAM, see effects.cpp
    OnePole            in_hp_lp_;        // part of a 40 Hz high-pass on the send
};

class OverdriveFx : public Effect
{
  public:
    enum { kDrive, kTone, kLevel, kNumParams };

    const char*   Name() const override { return "Overdrive"; }
    int           NumParams() const override { return kNumParams; }
    const Param&  ParamAt(int i) const override;
    const int8_t* DefaultMap() const override;
    void          Init(float sample_rate) override;
    void          Process(const float* in, float* out, size_t n) override;

  private:
    float     sr_ = kSampleRate;
    OnePoleHp pre_hp_;
    OnePole   tone_;
    OnePole   gain_smooth_, level_smooth_;
};

class ChorusFx : public Effect
{
  public:
    enum { kRate, kDepth, kMix, kNumParams };

    const char*   Name() const override { return "Chorus"; }
    int           NumParams() const override { return kNumParams; }
    const Param&  ParamAt(int i) const override;
    const int8_t* DefaultMap() const override;
    void          Init(float sample_rate) override;
    void          Process(const float* in, float* out, size_t n) override;

  private:
    float       sr_ = kSampleRate;
    DelayBuffer line_;
    Lfo         lfo_;
    OnePole     depth_smooth_;
};

// All effects compiled into the firmware, in protocol ID order.
class EffectBank
{
  public:
    static constexpr int kCount = 6;
    EffectBank();
    void    InitAll(float sample_rate);
    int     Count() const { return kCount; }
    Effect* At(int id) { return (id >= 0 && id < kCount) ? fx_[id] : nullptr; }
    const Effect* At(int id) const { return (id >= 0 && id < kCount) ? fx_[id] : nullptr; }

  private:
    BypassFx    bypass_;
    DelayFx     delay_;
    TremoloFx   tremolo_;
    ReverbFx    reverb_;
    OverdriveFx overdrive_;
    ChorusFx    chorus_;
    Effect*     fx_[kCount];
};

} // namespace btp
