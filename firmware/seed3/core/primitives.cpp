#include "primitives.h"
#include <cmath>
#include <cstring>
#include "Effects/reverbsc.h" // ReverbSc

namespace btp
{

// ---------------------------------------------------------------------------
// Catalogue
static const char* const kLfoShapes[]    = {"sine", "tri", "square", "saw", "ramp", "random"};
static const char* const kFilterTypes[]  = {"lp", "hp", "bp", "notch", "allpass"};
static const char* const kShaperTypes[]  = {"soft", "hard", "tube", "fold"};
static const char* const kShelfTypes[]   = {"low", "high"};

#define A(name) {name, PortKind::Audio}
#define C(name) {name, PortKind::Control}
#define P(name, unit, mn, mx, df) {name, unit, mn, mx, df, nullptr, 0}
#define E(name, arr, df) {name, "enum", 0.f, (float)(sizeof(arr) / sizeof(arr[0]) - 1), df, arr, (int)(sizeof(arr) / sizeof(arr[0]))}

// Costs: rough cycles-per-sample on the Cortex-M7 divided by 10, measured on
// the host and scaled; to be calibrated on hardware (chunk 5 prints CPU load).
// Budget 100 ~ 10 % of one core per slot, leaving headroom for both slots,
// the OLED and UART at 480 MHz.
static const PrimDef kPrims[static_cast<int>(PrimType::Count)] = {
    /* Gain */ {"gain", 2, {A("in"), C("mod")}, 2, A("out"),
                {P("gain", "none", 0.f, 10.f, 1.f)}, 1},
    /* Mix2 */ {"mix2", 2, {A("a"), A("b"), C("mod")}, 3, A("out"),
                {P("mix", "none", 0.f, 1.f, 0.5f)}, 1},
    /* Delay */ {"delay", 20, {A("in"), C("mod")}, 2, A("out"),
                 {P("time_ms", "ms", 1.f, 2000.f, 350.f), P("feedback", "none", 0.f, 0.98f, 0.3f),
                  P("tone", "none", 0.f, 1.f, 0.7f), P("mod_depth_ms", "ms", 0.f, 50.f, 5.f)}, 4},
    /* ModDelay */ {"moddelay", 10, {A("in"), C("mod")}, 2, A("out"),
                    {P("base_ms", "ms", 0.5f, 50.f, 7.f), P("depth_ms", "ms", 0.f, 20.f, 3.f),
                     P("feedback", "none", -0.9f, 0.9f, 0.f)}, 3},
    /* Lfo */ {"lfo", 1, {}, 0, C("out"),
               {P("rate_hz", "Hz", 0.05f, 20.f, 1.f), E("shape", kLfoShapes, 0.f), P("phase", "none", 0.f, 1.f, 0.f),
                P("depth", "none", 0.f, 1.f, 1.f), P("offset", "none", -1.f, 1.f, 0.f)}, 5},
    /* Env */ {"env", 2, {A("in")}, 1, C("out"),
               {P("attack_ms", "ms", 1.f, 500.f, 10.f), P("release_ms", "ms", 5.f, 2000.f, 200.f),
                P("gain", "none", 0.f, 20.f, 4.f)}, 3},
    /* Filter */ {"filter", 4, {A("in"), C("mod")}, 2, A("out"),
                  {E("type", kFilterTypes, 0.f), P("cutoff_hz", "Hz", 20.f, 20000.f, 1000.f),
                   P("q", "none", 0.3f, 10.f, 0.707f), P("mod_oct", "none", 0.f, 8.f, 2.f)}, 4},
    /* Shaper */ {"shaper", 6, {A("in")}, 1, A("out"),
                  {P("drive", "none", 1.f, 50.f, 5.f), E("type", kShaperTypes, 0.f), P("bias", "none", -0.5f, 0.5f, 0.f)}, 3},
    /* Tone */ {"tone", 3, {A("in")}, 1, A("out"),
                {P("bass", "dB", -12.f, 12.f, 0.f), P("treble", "dB", -12.f, 12.f, 0.f)}, 2},
    /* Reverb */ {"reverb", 45, {A("in")}, 1, A("out"),
                  {P("size", "none", 0.f, 1.f, 0.5f), P("damp", "none", 0.f, 1.f, 0.4f), P("predelay_ms", "ms", 0.f, 100.f, 0.f)}, 3},
    /* Bitcrush */ {"bitcrush", 2, {A("in")}, 1, A("out"),
                    {P("bits", "none", 2.f, 16.f, 8.f), P("rate_div", "none", 1.f, 64.f, 1.f)}, 2},
    /* DcBlock */ {"dcblock", 1, {A("in")}, 1, A("out"), {}, 0},
    // v1.1 additions
    /* Phaser */ {"phaser", 16, {A("in"), C("mod")}, 2, A("out"),
                  {P("stages", "none", 4.f, 8.f, 4.f), P("centre_hz", "Hz", 100.f, 5000.f, 800.f),
                   P("depth_oct", "none", 0.f, 4.f, 1.5f), P("feedback", "none", -0.9f, 0.9f, 0.3f),
                   P("mix", "none", 0.f, 1.f, 0.5f)}, 5},
    /* Peq */ {"peq", 3, {A("in")}, 1, A("out"),
               {P("freq_hz", "Hz", 20.f, 20000.f, 800.f), P("q", "none", 0.3f, 10.f, 1.f),
                P("gain_db", "dB", -15.f, 15.f, 0.f)}, 3},
    /* Shelf */ {"shelf", 3, {A("in")}, 1, A("out"),
                 {E("type", kShelfTypes, 0.f), P("freq_hz", "Hz", 20.f, 20000.f, 200.f),
                  P("gain_db", "dB", -15.f, 15.f, 0.f)}, 3},
    /* Comp */ {"comp", 4, {A("in")}, 1, A("out"),
                {P("threshold_db", "dB", -60.f, 0.f, -20.f), P("ratio", "none", 1.f, 20.f, 4.f),
                 P("attack_ms", "ms", 0.1f, 100.f, 10.f), P("release_ms", "ms", 10.f, 1000.f, 100.f),
                 P("makeup_db", "dB", 0.f, 24.f, 0.f)}, 5},
    /* Gate */ {"gate", 3, {A("in")}, 1, A("out"),
                {P("threshold_db", "dB", -80.f, -20.f, -50.f), P("attack_ms", "ms", 0.1f, 50.f, 1.f),
                 P("release_ms", "ms", 10.f, 1000.f, 100.f), P("range_db", "dB", -80.f, 0.f, -60.f)}, 4},
};
#undef A
#undef C
#undef P
#undef E

const PrimDef& PrimAt(PrimType t)
{
    return kPrims[static_cast<int>(t)];
}

const PrimDef* FindPrim(const char* type, size_t len)
{
    for(int i = 0; i < static_cast<int>(PrimType::Count); i++)
        if(std::strlen(kPrims[i].type) == len && std::memcmp(kPrims[i].type, type, len) == 0)
            return &kPrims[i];
    return nullptr;
}

int FindPrimParam(const PrimDef& p, const char* name, size_t len)
{
    for(int i = 0; i < p.n_params; i++)
        if(std::strlen(p.params[i].name) == len && std::memcmp(p.params[i].name, name, len) == 0)
            return i;
    return -1;
}

int FindPrimInput(const PrimDef& p, const char* name, size_t len)
{
    for(int i = 0; i < p.n_in; i++)
        if(std::strlen(p.inputs[i].name) == len && std::memcmp(p.inputs[i].name, name, len) == 0)
            return i;
    return -1;
}

// ---------------------------------------------------------------------------
// DSP
namespace
{
inline float Ramp(float from, float to, size_t i, size_t n)
{
    return from + (to - from) * (static_cast<float>(i + 1) / static_cast<float>(n));
}

// delay: time slewed over 50 ms so knob/tap/LFO changes glide like tape.
void DelayProcess(NodeState& s, const float* p, float sr, const float* in, float ctrl, float* out, size_t n)
{
    const float time_ms = Clampf(p[0] + ctrl * p[3], 1.f, 2000.f);
    const float target  = time_ms * 0.001f * sr;
    const float fb      = Clampf(p[1], 0.f, 0.98f);
    // tone 0..1 -> loop lowpass 800 Hz .. 16 kHz (log)
    s.delay.tone.SetCutoff(800.f * std::pow(20.f, Clampf(p[2], 0.f, 1.f)), sr);
    for(size_t i = 0; i < n; i++)
    {
        s.delay.cur_delay += s.delay.slew_a * (target - s.delay.cur_delay);
        const float wet = s.delay.line.Read(s.delay.cur_delay);
        // Soft clipper in the loop: 98 % feedback can sustain but never run away.
        s.delay.line.Write(FlushDenormal(SoftClip(in[i] + s.delay.tone.Process(wet) * fb)));
        out[i] = wet;
    }
}

void ModDelayProcess(NodeState& s, const float* p, float sr, const float* in, float ctrl, float* out, size_t n)
{
    const float base  = Clampf(p[0], 0.5f, 50.f) * 0.001f * sr;
    const float depth = Clampf(p[1], 0.f, 20.f) * 0.001f * sr;
    const float fb    = Clampf(p[2], -0.9f, 0.9f);
    const float m0    = s.moddelay.prev_mod;
    const float m1    = Clampf(ctrl, -1.f, 1.f);
    const float minD  = 0.0005f * sr;
    for(size_t i = 0; i < n; i++)
    {
        float d = base + depth * Ramp(m0, m1, i, n);
        if(d < minD)
            d = minD;
        const float wet = s.moddelay.line.Read(d);
        // Soft clipper in the loop: at 90 % feedback a flanger resonates up to
        // 10x otherwise; this caps the recirculating level at 1.0.
        s.moddelay.line.Write(FlushDenormal(SoftClip(in[i] + wet * fb)));
        out[i] = wet;
    }
    s.moddelay.prev_mod = m1;
}

void LfoProcess(NodeState& s, const float* p, float sr, float* ctrl_out, size_t n)
{
    Lfo& l = s.lfo.lfo;
    if(!s.lfo.started)
    {
        l.phase       = Clampf(p[2], 0.f, 1.f);
        l.hold        = l.NextRandom();
        s.lfo.started = true;
    }
    const int   shape = static_cast<int>(p[1] + 0.5f);
    float       v;
    const float ph = l.phase;
    switch(shape)
    {
        case 1: v = Lfo::Tri(ph); break;
        case 2: v = Lfo::Square(ph); break;
        case 3: v = Lfo::Saw(ph); break;
        case 4: v = Lfo::Ramp(ph); break;
        case 5: v = l.hold; break;
        default: v = Lfo::Sine(ph); break;
    }
    *ctrl_out = p[4] + p[3] * v;
    // Advance by one block (control rate = block rate).
    l.inc = Clampf(p[0], 0.05f, 20.f) * static_cast<float>(n) / sr;
    if(l.Tick())
        l.hold = l.NextRandom();
}

void EnvProcess(NodeState& s, const float* p, float sr, const float* in, float* ctrl_out, size_t n)
{
    const float a_att = 1.f - std::exp(-1.f / (Clampf(p[0], 1.f, 500.f) * 0.001f * sr));
    const float a_rel = 1.f - std::exp(-1.f / (Clampf(p[1], 5.f, 2000.f) * 0.001f * sr));
    float       e     = s.env.env;
    for(size_t i = 0; i < n; i++)
    {
        const float a = std::fabs(in[i]);
        e += (a > e ? a_att : a_rel) * (a - e);
    }
    s.env.env = FlushDenormal(e);
    *ctrl_out = e * p[2];
}

void FilterProcess(NodeState& s, const float* p, float sr, const float* in, float ctrl, float* out, size_t n)
{
    const int   mode = static_cast<int>(p[0] + 0.5f);
    const float fc   = p[1] * std::pow(2.f, Clampf(ctrl, -1.f, 1.f) * p[3]);
    s.filter.svf.Set(fc, p[2], sr);
    for(size_t i = 0; i < n; i++)
        out[i] = s.filter.svf.Process(in[i], mode);
}

inline float Shape(float x, int type)
{
    switch(type)
    {
        case 1: return Clampf(x, -1.f, 1.f);                      // hard
        case 2: return x / (1.f + std::fabs(x));                  // tube: slow, asymmetric with bias
        case 3:                                                   // fold: triangle wavefolder
        {
            float t = std::fmod(std::fabs(x) + 1.f, 4.f);
            float f = t < 2.f ? t - 1.f : 3.f - t;
            return x < 0.f ? -f : f;
        }
        default: return SoftClip(x);
    }
}

// shaper: 2x oversampled waveshaper. Zero-stuff up, 4th-order Butterworth at
// 20 kHz (96 kHz rate) both ways, decimate. Internal 3 Hz DC blocker handles
// the asymmetry that `bias` or "tube" introduce.
void ShaperProcess(NodeState& s, const float* p, float sr, const float* in, float* out, size_t n)
{
    const int   type        = static_cast<int>(p[1] + 0.5f);
    const float bias        = Clampf(p[2], -0.5f, 0.5f);
    const float drive_tgt   = Clampf(p[0], 1.f, 50.f);
    (void)sr;
    for(size_t i = 0; i < n; i++)
    {
        const float drive = s.shaper.drive_smooth.Process(drive_tgt);
        // upsample: x, 0 (gain 2 restores level)
        float u0 = s.shaper.up[1].Process(s.shaper.up[0].Process(2.f * in[i]));
        float u1 = s.shaper.up[1].Process(s.shaper.up[0].Process(0.f));
        u0       = Shape(u0 * drive + bias, type);
        u1       = Shape(u1 * drive + bias, type);
        s.shaper.down[1].Process(s.shaper.down[0].Process(u0));
        const float y = s.shaper.down[1].Process(s.shaper.down[0].Process(u1));
        out[i]        = s.shaper.dc.Process(y);
    }
}

void ToneProcess(NodeState& s, const float* p, const float* in, float* out, size_t n)
{
    const float gb = DbToGain(Clampf(p[0], -12.f, 12.f)) - 1.f;
    const float gt = DbToGain(Clampf(p[1], -12.f, 12.f)) - 1.f;
    for(size_t i = 0; i < n; i++)
    {
        const float x  = in[i];
        const float lo = s.tone.lp_bass.Process(x);
        const float hi = x - s.tone.lp_treble.Process(x);
        out[i]         = x + gb * lo + gt * hi;
    }
}

void ReverbProcess(NodeState& s, const float* p, float sr, const float* in, float* out, size_t n)
{
    daisysp::ReverbSc* v = s.reverb.verb;
    // size 0..1 -> feedback 0.55..0.97 (ReverbSc's usable range; above it rings)
    v->SetFeedback(0.55f + 0.42f * Clampf(p[0], 0.f, 1.f));
    // damp 0..1 -> lowpass 16 kHz down to 1.2 kHz, log so the knob feels even
    v->SetLpFreq(16000.f * std::pow(1200.f / 16000.f, Clampf(p[1], 0.f, 1.f)));
    const float pre = Clampf(p[2], 0.f, 100.f) * 0.001f * sr;
    for(size_t i = 0; i < n; i++)
    {
        s.reverb.pre.Write(in[i]);
        const float x    = pre < 1.f ? in[i] : s.reverb.pre.Read(pre);
        const float send = x - s.reverb.in_hp.Process(x); // keep rumble out of the tank
        float       l, r;
        v->Process(send, send, &l, &r);
        // 0.3 (not 0.5) on the L+R sum: the tank can exceed full scale with
        // sustained full-scale input (measured 1.56 peak); -4.4 dB keeps the
        // 100 %-wet case below 1.0 without clipping the tail.
        out[i] = FlushDenormal(0.3f * (l + r));
    }
}

void BitcrushProcess(NodeState& s, const float* p, const float* in, float* out, size_t n)
{
    const float bits   = Clampf(p[0], 2.f, 16.f);
    const float levels = std::pow(2.f, bits - 1.f);
    const int   div    = static_cast<int>(Clampf(p[1], 1.f, 64.f) + 0.5f);
    for(size_t i = 0; i < n; i++)
    {
        if(s.bitcrush.count <= 0)
        {
            s.bitcrush.hold  = std::round(Clampf(in[i], -1.f, 1.f) * levels) / levels;
            s.bitcrush.count = div;
        }
        s.bitcrush.count--;
        out[i] = s.bitcrush.hold;
    }
}
// phaser: N first-order allpass stages swept by `mod` (octaves around
// centre_hz, like filter.mod_oct), regeneration from the wet output, dry/wet
// mix. Coefficient computed at the block edges and ramped (tan once per block).
void PhaserProcess(NodeState& s, const float* p, float sr, const float* in, float ctrl, float* out, size_t n)
{
    int stages = static_cast<int>(Clampf(p[0], 4.f, static_cast<float>(kPhaserMaxStages)) + 0.5f);
    stages     = (stages / 2) * 2; // 4, 6 or 8
    const float m1   = Clampf(ctrl, -1.f, 1.f);
    const float fc   = Clampf(p[1], 100.f, 5000.f) * std::pow(2.f, m1 * Clampf(p[2], 0.f, 4.f));
    const float fb   = Clampf(p[3], -0.9f, 0.9f);
    const float mix  = Clampf(p[4], 0.f, 1.f);
    const float c1   = Allpass1::Coef(fc, sr);
    if(!s.phaser.started)
    {
        s.phaser.prev_coef = c1;
        s.phaser.started   = true;
    }
    const float c0 = s.phaser.prev_coef;
    float       z  = s.phaser.fb_z;
    for(size_t i = 0; i < n; i++)
    {
        const float a = Ramp(c0, c1, i, n);
        float       y = in[i] + fb * z;
        for(int k = 0; k < stages; k++)
            y = s.phaser.ap[k].Process(y, a);
        z      = FlushDenormal(y);
        out[i] = in[i] * (1.f - mix) + y * mix;
    }
    s.phaser.fb_z      = z;
    s.phaser.prev_coef = c1;
    s.phaser.prev_mod  = m1;
}

void PeqProcess(NodeState& s, const float* p, float sr, const float* in, float* out, size_t n)
{
    const float f = Clampf(p[0], 20.f, 20000.f), q = Clampf(p[1], 0.3f, 10.f), g = Clampf(p[2], -15.f, 15.f);
    if(f != s.peq.last_f || q != s.peq.last_q || g != s.peq.last_g)
    {
        s.peq.bq.SetPeaking(f, q, g, sr);
        s.peq.last_f = f;
        s.peq.last_q = q;
        s.peq.last_g = g;
    }
    for(size_t i = 0; i < n; i++)
        out[i] = s.peq.bq.Process(in[i]);
}

void ShelfProcess(NodeState& s, const float* p, float sr, const float* in, float* out, size_t n)
{
    const int   type = static_cast<int>(p[0] + 0.5f);
    const float f = Clampf(p[1], 20.f, 20000.f), g = Clampf(p[2], -15.f, 15.f);
    if(f != s.shelf.last_f || g != s.shelf.last_g || type != s.shelf.last_type)
    {
        s.shelf.bq.SetShelf(type == 1, f, g, sr);
        s.shelf.last_f    = f;
        s.shelf.last_g    = g;
        s.shelf.last_type = type;
    }
    for(size_t i = 0; i < n; i++)
        out[i] = s.shelf.bq.Process(in[i]);
}

// comp: feed-forward peak compressor. The detector runs per sample
// (attack/release one-pole on |x|); the gain computer (log/pow) runs once per
// block on the detector's value and the gain is ramped across the block, so
// the gain lags the detector by at most one block (1 ms). Fixed 6 dB soft knee.
void CompProcess(NodeState& s, const float* p, float sr, const float* in, float* out, size_t n)
{
    constexpr float kKneeDb = 6.f;
    const float thr   = Clampf(p[0], -60.f, 0.f);
    const float ratio = Clampf(p[1], 1.f, 20.f);
    const float a_att = 1.f - std::exp(-1.f / (Clampf(p[2], 0.1f, 100.f) * 0.001f * sr));
    const float a_rel = 1.f - std::exp(-1.f / (Clampf(p[3], 10.f, 1000.f) * 0.001f * sr));
    const float makeup = Clampf(p[4], 0.f, 24.f);
    // gain for this block from the detector state at its start
    const float level = GainToDb(s.comp.env);
    const float over  = level - thr;
    float       yd;
    if(2.f * std::fabs(over) <= kKneeDb)
        yd = level + (1.f / ratio - 1.f) * (over + 0.5f * kKneeDb) * (over + 0.5f * kKneeDb) / (2.f * kKneeDb);
    else if(over > 0.5f * kKneeDb)
        yd = thr + over / ratio;
    else
        yd = level;
    const float g1 = DbToGain(yd - level + makeup);
    const float g0 = s.comp.gain;
    float       e  = s.comp.env;
    for(size_t i = 0; i < n; i++)
    {
        const float a = std::fabs(in[i]);
        e += (a > e ? a_att : a_rel) * (a - e);
        out[i] = in[i] * Ramp(g0, g1, i, n);
    }
    s.comp.env  = FlushDenormal(e);
    s.comp.gain = g1;
}

// gate: opens above threshold, closes 4 dB below it (hysteresis), attenuates
// by range_db when closed. Detector 0.1 ms / 50 ms; the gain follows with
// attack (opening) / release (closing) one-poles per sample.
void GateProcess(NodeState& s, const float* p, float sr, const float* in, float* out, size_t n)
{
    const float thr_open  = DbToGain(Clampf(p[0], -80.f, -20.f));
    const float thr_close = thr_open * 0.631f; // -4 dB
    const float a_att     = 1.f - std::exp(-1.f / (Clampf(p[1], 0.1f, 50.f) * 0.001f * sr));
    const float a_rel     = 1.f - std::exp(-1.f / (Clampf(p[2], 10.f, 1000.f) * 0.001f * sr));
    const float floor_g   = DbToGain(Clampf(p[3], -80.f, 0.f));
    const float d_att     = 1.f - std::exp(-1.f / (0.0001f * sr));
    const float d_rel     = 1.f - std::exp(-1.f / (0.05f * sr));
    float       e = s.gate.env, g = s.gate.gain;
    bool        open = s.gate.open;
    for(size_t i = 0; i < n; i++)
    {
        const float a = std::fabs(in[i]);
        e += (a > e ? d_att : d_rel) * (a - e);
        if(open ? e < thr_close : e > thr_open)
            open = !open;
        const float target = open ? 1.f : floor_g;
        g += (target > g ? a_att : a_rel) * (target - g);
        out[i] = in[i] * g;
    }
    s.gate.env  = FlushDenormal(e);
    s.gate.gain = g;
    s.gate.open = open;
}
} // namespace

bool PrimInit(PrimType t, NodeState& s, const float* p, float sr, EnginePools& pools, int* cursor)
{
    std::memset(&s, 0, sizeof s);
    switch(t)
    {
        case PrimType::Gain: s.gain.cur = p[0]; break;
        case PrimType::Mix2: s.mix2.cur = p[0]; break;
        case PrimType::Delay:
        {
            int& c = cursor[static_cast<int>(PrimType::Delay)];
            if(c >= kDelayPool)
                return false;
            s.delay.line.Init(pools.delay[c++], kDelayLineLen);
            s.delay.cur_delay = Clampf(p[0], 1.f, 2000.f) * 0.001f * sr;
            s.delay.slew_a    = 1.f - std::exp(-1.f / (0.05f * sr));
            s.delay.tone.Reset();
            break;
        }
        case PrimType::ModDelay:
        {
            int& c = cursor[static_cast<int>(PrimType::ModDelay)];
            if(c >= kModDelayPool)
                return false;
            s.moddelay.line.Init(pools.moddelay[c++], kModDelayLineLen);
            break;
        }
        case PrimType::Lfo: s.lfo.lfo.seed = 0x1234567u; break;
        case PrimType::Env: break;
        case PrimType::Filter: s.filter.svf.Reset(); break;
        case PrimType::Shaper:
            // Butterworth 4th order = Q 0.5412 and 1.3066, designed at 2x rate.
            for(int k = 0; k < 2; k++)
            {
                const float q = k == 0 ? 0.5412f : 1.3066f;
                s.shaper.up[k].SetLowpass(20000.f, q, 2.f * sr);
                s.shaper.down[k].SetLowpass(20000.f, q, 2.f * sr);
                s.shaper.up[k].Reset();
                s.shaper.down[k].Reset();
            }
            s.shaper.dc.SetCutoff(3.f, sr);
            s.shaper.dc.Reset();
            s.shaper.drive_smooth.SetTau(0.01f, sr);
            s.shaper.drive_smooth.Reset(Clampf(p[0], 1.f, 50.f));
            break;
        case PrimType::Tone:
            s.tone.lp_bass.SetCutoff(250.f, sr);
            s.tone.lp_treble.SetCutoff(2500.f, sr);
            s.tone.lp_bass.Reset();
            s.tone.lp_treble.Reset();
            break;
        case PrimType::Reverb:
        {
            int& c = cursor[static_cast<int>(PrimType::Reverb)];
            if(c >= kReverbPool)
                return false;
            s.reverb.verb = pools.reverb[c];
            s.reverb.pre.Init(pools.predelay[c], kPredelayLen);
            c++;
            s.reverb.verb->Init(sr);
            s.reverb.in_hp.SetCutoff(40.f, sr);
            s.reverb.in_hp.Reset();
            break;
        }
        case PrimType::Bitcrush: break;
        case PrimType::DcBlock:
            s.dcblock.hp.SetCutoff(5.f, sr);
            s.dcblock.hp.Reset();
            break;
        case PrimType::Phaser:
            for(int k = 0; k < kPhaserMaxStages; k++)
                s.phaser.ap[k].Reset();
            break;
        case PrimType::Peq:
            s.peq.bq.Reset();
            s.peq.last_f = -1.f; // force the first coefficient computation
            break;
        case PrimType::Shelf:
            s.shelf.bq.Reset();
            s.shelf.last_f = -1.f;
            break;
        case PrimType::Comp: s.comp.gain = DbToGain(Clampf(p[4], 0.f, 24.f)); break;
        case PrimType::Gate:
            s.gate.gain = DbToGain(Clampf(p[3], -80.f, 0.f));
            s.gate.open = false;
            break;
        default: return false;
    }
    return true;
}

void PrimProcess(PrimType t, NodeState& s, const float* p, float sr, const float* const* in, const float* ctrl,
                 float* out, float* ctrl_out, size_t n)
{
    switch(t)
    {
        case PrimType::Gain:
        {
            const float target = Clampf(p[0] * (1.f + ctrl[1]), 0.f, 20.f);
            const float g0     = s.gain.cur;
            for(size_t i = 0; i < n; i++)
                out[i] = in[0][i] * Ramp(g0, target, i, n);
            s.gain.cur = target;
            break;
        }
        case PrimType::Mix2:
        {
            // Equal-power crossfade; the two gains are computed once per block
            // and ramped linearly (two sincos per block, not per sample).
            const float target = Clampf(p[0] + ctrl[2], 0.f, 1.f);
            const float m0 = s.mix2.cur * (0.5f * kPi), m1 = target * (0.5f * kPi);
            const float ga0 = std::cos(m0), gb0 = std::sin(m0);
            const float ga1 = std::cos(m1), gb1 = std::sin(m1);
            for(size_t i = 0; i < n; i++)
                out[i] = in[0][i] * Ramp(ga0, ga1, i, n) + in[1][i] * Ramp(gb0, gb1, i, n);
            s.mix2.cur = target;
            break;
        }
        case PrimType::Delay: DelayProcess(s, p, sr, in[0], ctrl[1], out, n); break;
        case PrimType::ModDelay: ModDelayProcess(s, p, sr, in[0], ctrl[1], out, n); break;
        case PrimType::Lfo: LfoProcess(s, p, sr, ctrl_out, n); break;
        case PrimType::Env: EnvProcess(s, p, sr, in[0], ctrl_out, n); break;
        case PrimType::Filter: FilterProcess(s, p, sr, in[0], ctrl[1], out, n); break;
        case PrimType::Shaper: ShaperProcess(s, p, sr, in[0], out, n); break;
        case PrimType::Tone: ToneProcess(s, p, in[0], out, n); break;
        case PrimType::Reverb: ReverbProcess(s, p, sr, in[0], out, n); break;
        case PrimType::Bitcrush: BitcrushProcess(s, p, in[0], out, n); break;
        case PrimType::DcBlock:
            for(size_t i = 0; i < n; i++)
                out[i] = s.dcblock.hp.Process(in[0][i]);
            break;
        case PrimType::Phaser: PhaserProcess(s, p, sr, in[0], ctrl[1], out, n); break;
        case PrimType::Peq: PeqProcess(s, p, sr, in[0], out, n); break;
        case PrimType::Shelf: ShelfProcess(s, p, sr, in[0], out, n); break;
        case PrimType::Comp: CompProcess(s, p, sr, in[0], out, n); break;
        case PrimType::Gate: GateProcess(s, p, sr, in[0], out, n); break;
        default:
            for(size_t i = 0; i < n; i++)
                out[i] = 0.f;
            break;
    }
}

} // namespace btp
