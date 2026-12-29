#pragma once
// Effect interface. Everything an effect exposes to the rest of the pedal
// (names, parameter table, default knob map, tempo hook) is here so that the
// protocol layer, the OLED and the knob mapper never need to know which effect
// is loaded.
//
// Threading model (matters on target): Process() runs in the audio interrupt;
// SetParam()/SetTempoMs() run from the main loop. Parameter values are plain
// floats (single 32-bit stores are atomic on Cortex-M7 and x86), and every
// effect reads its parameters once at the start of a block and ramps toward
// them internally, so a half-updated block can never happen.
#include <cstddef>
#include <cstdint>
#include "param.h"

namespace btp
{

constexpr float kSampleRate = 48000.f;
constexpr size_t kBlockSize = 48; // 1 ms. Latency: in-DMA 1 block + out-DMA 1 block = 2 ms,
                                  // plus codec ADC/DAC group delay (TAC5242: well under 1 ms).

class Effect
{
  public:
    virtual ~Effect() = default;

    virtual const char*  Name() const                  = 0; // protocol token, <=16 chars
    virtual int          NumParams() const             = 0;
    virtual const Param& ParamAt(int i) const          = 0;
    virtual const int8_t* DefaultMap() const           = 0; // kMaxKnobs entries, -1 = unassigned
    virtual void         Init(float sample_rate)       = 0; // also resets params to defaults
    virtual void Process(const float* in, float* out, size_t n) = 0;

    // Tap tempo hook. Only effects that return true accept SetTempoMs.
    virtual bool  UsesTempo() const { return false; }
    virtual void  SetTempoMs(float) {}
    virtual float TempoMs() const { return 0.f; }

    void SetParam(int i, float norm)
    {
        if(i < 0 || i >= NumParams())
            return;
        values_[i] = Clamp01(norm);
        OnParamChanged(i);
    }
    float GetParam(int i) const
    {
        return (i < 0 || i >= NumParams()) ? 0.f : values_[i];
    }
    void ResetParams()
    {
        for(int i = 0; i < NumParams(); i++)
            values_[i] = ParamAt(i).def;
        for(int i = 0; i < NumParams(); i++)
            OnParamChanged(i);
    }

  protected:
    virtual void OnParamChanged(int) {}
    // Display value of parameter i (physical units), convenience for subclasses.
    float Display(int i) const { return ParamAt(i).ToDisplay(values_[i]); }
    float values_[kMaxParams] = {};
};

} // namespace btp
