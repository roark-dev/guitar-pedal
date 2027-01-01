#pragma once
// The primitive catalogue (EFFECT_GRAPH.md "Primitives"). This table is the
// single source of truth: PRIMS replies, protocol/primitives.json (generated
// by tools/prims_dump), the graph validator and the DSP all read it.
//
// Firmware extensions over the spec table (all documented in primitives.json):
//   lfo.depth / lfo.offset   scale and shift the control output
//   delay.mod_depth_ms       how far a full-scale `mod` offsets the time
//   filter.mod_oct           how many octaves a full-scale `mod` sweeps
//   shaper includes a 3 Hz DC blocker (the spec's "dcblock inserted
//   automatically"); the explicit dcblock node is still available.
//   pitch is deferred (not in the catalogue).
// v1.1 (chunk 10): filter type `allpass`; new primitives `phaser` (4/6/8
//   first-order allpass stages, regen, mix, swept through `mod` like
//   moddelay), `peq` (peaking biquad), `shelf` (low/high shelf), `comp`
//   (feed-forward compressor, fixed 6 dB soft knee, gain computed per block),
//   `gate` (noise gate with 4 dB hysteresis); gain.gain max 4 -> 10 (+20 dB).
#include <cstddef>
#include <cstdint>
#include "dsp_util.h"

namespace daisysp
{
class ReverbSc;
}

namespace btp
{

constexpr float  kSampleRate  = 48000.f;
constexpr size_t kBlock       = 48; // samples per Process() call, 1 ms at 48 kHz. Latency: in-DMA 1 block + out-DMA 1 block = 2 ms, plus codec group delay (< 1 ms).
constexpr int    kMaxNodes    = 12;
constexpr int    kMaxConns    = 24;
constexpr int    kMaxNodeParams = 5;
constexpr int    kMaxPorts    = 3; // inputs per primitive
constexpr int    kBudget      = 100; // per-slot cost budget reported by PRIMS

// Pool sizes per engine instance, derived from the budget so any graph that
// passes the cost check can always be allocated.
constexpr int    kDelayPool       = kBudget / 20;    // delay cost 20 -> 5
constexpr size_t kDelayLineLen    = 96064;           // 2.0 s @ 48 kHz + margin
constexpr int    kModDelayPool    = kBudget / 10;    // moddelay cost 10 -> 10
constexpr size_t kModDelayLineLen = 3584;            // 50 + 20 ms + margin
constexpr int    kReverbPool      = kBudget / 45;    // reverb cost 45 -> 2
constexpr size_t kPredelayLen     = 4800 + 64;       // 100 ms

enum class PrimType : uint8_t
{
    Gain,
    Mix2,
    Delay,
    ModDelay,
    Lfo,
    Env,
    Filter,
    Shaper,
    Tone,
    Reverb,
    Bitcrush,
    DcBlock,
    Phaser,
    Peq,
    Shelf,
    Comp,
    Gate,
    Count
};

constexpr int kPhaserMaxStages = 8;

enum class PortKind : uint8_t
{
    Audio,
    Control
};

struct PortDef
{
    const char* name;
    PortKind    kind;
};

struct PrimParamDef
{
    const char*        name;
    const char*        unit; // "none" "ms" "Hz" "dB" "enum"
    float              min, max, def;
    const char* const* enums; // enum: names, value = index
    int                enum_count;
};

struct PrimDef
{
    const char*  type;
    int          cost;
    PortDef      inputs[kMaxPorts];
    int          n_in;
    PortDef      output; // every primitive has exactly one output
    PrimParamDef params[kMaxNodeParams];
    int          n_params;
};

const PrimDef& PrimAt(PrimType t);
const PrimDef* FindPrim(const char* type, size_t len);
int            FindPrimParam(const PrimDef& p, const char* name, size_t len);
int            FindPrimInput(const PrimDef& p, const char* name, size_t len);

// Big buffers an engine instance borrows (SDRAM on target).
struct EnginePools
{
    float*             delay[kDelayPool];
    float*             moddelay[kModDelayPool];
    daisysp::ReverbSc* reverb[kReverbPool];
    float*             predelay[kReverbPool];
};

// Per-node runtime state. A union of PODs (memset to zero at compile time).
union NodeState
{
    struct
    {
        float cur; // ramped gain
    } gain;
    struct
    {
        float cur;
    } mix2;
    struct
    {
        DelayBuffer line;
        float       cur_delay; // samples, slewed
        float       slew_a;
        OnePole     tone;
    } delay;
    struct
    {
        DelayBuffer line;
        float       prev_mod;
    } moddelay;
    struct
    {
        Lfo   lfo;
        bool  started;
    } lfo;
    struct
    {
        float env;
    } env;
    struct
    {
        Svf   svf;
        float prev_mod;
    } filter;
    struct
    {
        Biquad    up[2], down[2];
        OnePoleHp dc;
        OnePole   drive_smooth;
    } shaper;
    struct
    {
        OnePole lp_bass, lp_treble;
    } tone;
    struct
    {
        daisysp::ReverbSc* verb;
        DelayBuffer        pre;
        OnePole            in_hp;
    } reverb;
    struct
    {
        float hold;
        int   count;
    } bitcrush;
    struct
    {
        OnePoleHp hp;
    } dcblock;
    struct
    {
        Allpass1 ap[kPhaserMaxStages];
        float    prev_mod;
        float    prev_coef;
        float    fb_z; // last wet sample, for regeneration
        bool     started;
    } phaser;
    struct
    {
        Biquad bq;
        float  last_f, last_q, last_g; // recompute coefficients only on change
    } peq;
    struct
    {
        Biquad bq;
        float  last_f, last_g;
        int    last_type;
    } shelf;
    struct
    {
        float env;  // detector, linear
        float gain; // applied gain at the end of the last block (linear)
    } comp;
    struct
    {
        float env;
        float gain;
        bool  open;
    } gate;
};

// Called once per node at compile time (main thread). Returns false if the
// pool entry needed by this node is unavailable.
bool PrimInit(PrimType t, NodeState& s, const float* params, float sr, EnginePools& pools, int* pool_cursor);

// One block. `in[]` holds one summed buffer per declared input port (audio
// ports) and `ctrl[]` one summed value per port (control ports); entries for
// the other kind are unused. `out` is the node's output buffer, `ctrl_out`
// its control output (lfo/env). `params` are the live node parameters.
void PrimProcess(PrimType t, NodeState& s, const float* params, float sr,
                 const float* const* in, const float* ctrl, float* out, float* ctrl_out, size_t n);

} // namespace btp
