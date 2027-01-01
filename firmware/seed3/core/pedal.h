#pragma once
// The pedal's control model (PROTOCOL.md "Pedal model"): two slots A->B,
// per-slot on/off, global bypass, footswitch modes, tempo, knob map, custom
// graph uploads. Hardware-independent: the Seed3 main loop feeds it lines,
// ADC values, footswitch gestures and a millisecond clock; the audio callback
// calls ProcessAudio(). Replies and events go to a LineSink (the UART).
//
// Threads: everything except ProcessAudio() runs on the main loop. Hand-over
// to the audio thread is one index swap per slot, published with a
// release-store on `pending_swap` and consumed with an acquire-load, and the
// audio thread fades through dry around it. The same code runs under a real
// second thread in the host library (Apple Silicon), so the handshake uses
// std::atomic rather than relying on the M7's single core; on the M7 these
// compile to plain loads/stores plus a barrier. Parameter values themselves
// are single word-sized floats written by the control side and read per
// block by the audio side (relaxed by design, see graph.h).
#include <atomic>
#include <cstddef>
#include <cstdint>
#include "effect_bank.h"
#include "graph.h"
#include "knob_mapper.h"
#include "tap_tempo.h"

namespace btp
{

enum class SwMode : uint8_t
{
    BypassTap = 0,
    AB        = 1,
};
const char* SwModeName(SwMode m);
bool        ParseSwMode(const char* s, SwMode* out);

// What survives a power cycle (PersistentStorage on target).
struct PedalSettings
{
    uint8_t  fx[kNumSlots];
    uint8_t  on[kNumSlots];
    uint8_t  bypass;
    uint8_t  swmode;
    uint16_t tempo_ms;
    KnobMap  map[kMaxKnobs];
    bool     operator==(const PedalSettings& o) const;
    bool     operator!=(const PedalSettings& o) const { return !(*this == o); }
    static PedalSettings Factory();
};

class LineSink
{
  public:
    virtual ~LineSink()                               = default;
    virtual void Write(const char* text, size_t len) = 0;
};

class Pedal
{
  public:
    static constexpr uint32_t kKnobEventIntervalMs = 50;   // <= 20 EV KNOB per second
    static constexpr uint32_t kSaveDelayMs         = 2000; // flash write debounce
    static constexpr size_t   kFadeSamples         = 240;  // 5 ms fades (on/off, bypass, swap)

    Pedal(EffectBank& bank, LineSink& sink);

    // pools[slot][side]: two engine instances per slot (active + staging).
    void Init(const EnginePools pools[kNumSlots][2], float sample_rate, const PedalSettings& restore);

    // ---- main loop ------------------------------------------------------
    void HandleLine(const char* line, size_t len); // complete line, no '\n'
    void HandleLineTooLong();
    void Tick(uint32_t now_ms);                       // throttled events
    void UpdateKnobs(const float* raw);               // kKnobCount values 0..1, ~1 kHz
    void SetKnobValue(int knob, int wire);            // clean value (host library / tests); knob 4 = expression
    // Expression pedal = knob 5 (kExpKnob). From the jack (ControlsLogic) at
    // ~1 kHz with plug detection; SetExpression() is the clean-value form for
    // the host library and tests (implies plugged).
    void UpdateExpression(float raw01, bool plugged);
    void SetExpression(int wire_value) { SetKnobValue(kExpKnob, wire_value); }
    void SetExpressionUnplugged();
    // Host library support: a slot switch is normally completed by the audio
    // thread; when no audio thread is running, the control thread can do it.
    bool HasPendingSwap() const
    {
        return slots_[0].pending_swap.load(std::memory_order_acquire) || slots_[1].pending_swap.load(std::memory_order_acquire);
    }
    void FlushPendingSwaps();

    // Footswitch gestures (the switch layer debounces and detects holds).
    void FootLeft(uint32_t now_ms);
    void FootLeftHold(uint32_t now_ms);
    void FootRight(uint32_t now_ms);
    void FootRightHold(uint32_t now_ms);
    // Tap from the encoder push or the TRS external switch.
    void Tap(uint32_t now_ms);
    // On-pedal effect selection (encoder menu).
    bool SelectEffect(int slot, int fx_id);
    void ToggleSlot(int slot);
    void ToggleBypass();
    void SetSwMode(SwMode m) { SetMode(m, true); }
    // Absolute setters used by the host library (events go to the sink as usual).
    void SetSlotEnabled(int slot, bool on) { if(slot >= 0 && slot < kNumSlots) SetSlotOn(slot, on, true); }
    void SetBypassed(bool on) { if(mode_ == SwMode::BypassTap) SetBypass(on, true); }
    void SetTempoMs(float ms) { SetTempo(ms, true); }

    // ---- state for the UI / LEDs -------------------------------------
    SwMode      Mode() const { return mode_; }
    bool        Bypassed() const { return bypass_; }
    bool        SlotOn(int s) const { return slots_[s].on.load(std::memory_order_relaxed); }
    int         SlotFx(int s) const { return slots_[s].fx_id; }
    const char* SlotName(int s) const { return Ctl(s)->Desc().name; }
    float       TempoMs() const { return tempo_ms_; }
    bool        LinkUp() const { return link_; }
    bool        TunerMode() const { return tuner_; }
    void        ExitTuner() { tuner_ = false; }
    bool        LedLeft() const;
    bool        LedRight(uint32_t now_ms) const;
    // Control-plane view of a slot's graph (the one knobs write to).
    GraphInstance*       Ctl(int s) { return &slots_[s].inst[CtlSide(slots_[s])]; }
    const GraphInstance* Ctl(int s) const { return &slots_[s].inst[CtlSide(slots_[s])]; }
    KnobMapper&          Knobs() { return knobs_; }
    const KnobMapper&    Knobs() const { return knobs_; }
    // 0..1000 while a pedal is plugged, 0 otherwise (what KNOBS? reports).
    int                  Expression() const { return knobs_.ExpressionPlugged() ? knobs_.Value(kExpKnob) : 0; }
    bool                 ExpressionPlugged() const { return knobs_.ExpressionPlugged(); }
    EffectBank&          Bank() { return bank_; }

    // ---- persistence ----------------------------------------------------
    PedalSettings Settings() const;
    // True once, kSaveDelayMs after the last change.
    bool PollSave(uint32_t now_ms, PedalSettings* out);

    // ---- audio thread ---------------------------------------------------
    // in and out must not alias.
    void ProcessAudio(const float* in, float* out, size_t n);

  private:
    struct Slot
    {
        GraphInstance     inst[2];
        std::atomic<int>  active;       // written by the audio thread (or FlushPendingSwaps when no audio runs)
        std::atomic<bool> pending_swap; // control: store(release); audio: load(acquire)
        std::atomic<bool> on;
        int             fx_id;
        int             pending_fx_id;
        float           gain;   // audio thread: wet amount, ramped
        float           wet[kBlock];
    };
    struct Upload
    {
        bool     active;
        int      id;
        size_t   bytes;
        size_t   received;
        char     name[kNameLen + 1];
        char     buf[kMaxGraphJson];
    };

    // protocol.cpp
    void Reply(const char* fmt, ...);
    void Event(const char* fmt, ...);
    void Error(const char* code, const char* text);
    void CmdFxList();
    void CmdParams(int fx);
    void CmdPrims();
    void CmdState();
    void CmdKnobs();
    void CmdMapQuery();
    void CmdExpQuery();
    void CmdUpload(int argc, char** argv);
    void CmdData(const char* b64);
    void CmdCommit(const char* crc_hex);
    void CmdDelete(int id);
    void CmdGraphQuery(int id);
    void FormatMap(int knob, char* out, size_t n) const;
    // " m1 m2 m3 m4[ m5]": one token per pot, plus the expression knob only
    // while it is assigned (keeps v1 replies byte-identical when it is not).
    void FormatMaps(char* out, size_t n) const;
    void OnExpressionChanged(bool value_changed, bool plug_changed);

    // Which side the control plane writes to: staging while a swap is pending.
    static int CtlSide(const Slot& s)
    {
        const int a = s.active.load(std::memory_order_acquire);
        return s.pending_swap.load(std::memory_order_acquire) ? 1 - a : a;
    }

    // pedal.cpp
    bool LoadSlot(int slot, int fx_id, bool emit);
    void ApplyDefaultMap(bool emit);
    void SetSlotOn(int slot, bool on, bool emit);
    void SetBypass(bool on, bool emit);
    void SetMode(SwMode m, bool emit);
    void SetTempo(float ms, bool emit, bool from_tap = false);
    bool SlotRuns(int fx_id) const;
    void Touch() { dirty_ = true; last_change_ms_ = now_ms_; }
    void ProcessSlot(Slot& s, const float* in, float* out, size_t n);

    EffectBank& bank_;
    LineSink&   sink_;
    float       sr_ = 48000.f;
    Slot        slots_[kNumSlots];
    KnobMapper  knobs_;
    TapTempo    tap_;
    Upload      upload_{};
    SwMode      mode_     = SwMode::BypassTap;
    std::atomic<bool> bypass_{false}; // read once per block by the audio thread
    float       bypass_gain_ = 0.f; // audio thread: 1 = dry
    float       tempo_ms_ = 0.f;
    bool        link_     = false;
    bool        tuner_    = false;
    uint32_t    now_ms_   = 0;
    bool        knobs_primed_ = false;
    uint32_t    knob_dirty_ = 0;
    int         knob_rr_    = 0;
    uint32_t    last_knob_event_ms_ = 0;
    bool        dirty_          = false;
    uint32_t    last_change_ms_ = 0;
    float       chain_[kBlock];
};

} // namespace btp
