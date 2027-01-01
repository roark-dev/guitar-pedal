#include "pedal.h"
#include <atomic>
#include <cstring>

namespace btp
{

const char* SwModeName(SwMode m)
{
    return m == SwMode::AB ? "AB" : "BYPASS_TAP";
}
bool ParseSwMode(const char* s, SwMode* out)
{
    if(std::strcmp(s, "BYPASS_TAP") == 0)
        return *out = SwMode::BypassTap, true;
    if(std::strcmp(s, "AB") == 0)
        return *out = SwMode::AB, true;
    return false;
}

bool PedalSettings::operator==(const PedalSettings& o) const
{
    return std::memcmp(this, &o, sizeof o) == 0;
}

PedalSettings PedalSettings::Factory()
{
    // First power-up: Delay in A so Ben hears something, B empty.
    PedalSettings s{};
    s.fx[0]    = 1;
    s.fx[1]    = 0;
    s.on[0]    = 1;
    s.on[1]    = 1;
    s.bypass   = 0;
    s.swmode   = static_cast<uint8_t>(SwMode::BypassTap);
    s.tempo_ms = 0;
    KnobMapper::DefaultMap(4, 0, s.map);
    return s;
}

// ---------------------------------------------------------------------------
Pedal::Pedal(EffectBank& bank, LineSink& sink) : bank_(bank), sink_(sink)
{
    std::memset(&upload_, 0, sizeof upload_);
    for(Slot& s : slots_)
    {
        s.active.store(0);
        s.pending_swap.store(false);
        s.on.store(true);
        s.fx_id         = 0;
        s.pending_fx_id = 0;
        s.gain          = 0.f;
    }
}

void Pedal::Init(const EnginePools pools[kNumSlots][2], float sample_rate, const PedalSettings& restore)
{
    sr_ = sample_rate;
    for(int s = 0; s < kNumSlots; s++)
    {
        for(int side = 0; side < 2; side++)
        {
            slots_[s].inst[side].BindPools(pools[s][side]);
            slots_[s].inst[side].CompileEmpty(sr_);
        }
        slots_[s].active.store(0);
        slots_[s].pending_swap.store(false);
        slots_[s].on.store(restore.on[s] != 0);
        slots_[s].gain = restore.on[s] != 0 ? 1.f : 0.f;
        // Compile straight into the active side: no audio is running yet.
        const GraphDesc* d = bank_.Desc(restore.fx[s]);
        if(restore.fx[s] != 0 && d && slots_[s].inst[0].Compile(*d, sr_))
            slots_[s].fx_id = restore.fx[s];
        else
            slots_[s].fx_id = 0;
    }
    mode_   = restore.swmode == static_cast<uint8_t>(SwMode::AB) ? SwMode::AB : SwMode::BypassTap;
    bypass_.store(mode_ == SwMode::BypassTap && restore.bypass != 0);
    bypass_gain_ = bypass_.load() ? 1.f : 0.f;
    tempo_ms_ = restore.tempo_ms;
    tap_.Set(tempo_ms_);
    // Restore the persisted map, but only entries that still make sense.
    KnobMap m[kMaxKnobs];
    for(int k = 0; k < kMaxKnobs; k++)
    {
        m[k] = restore.map[k];
        if(m[k].slot < 0 || m[k].slot >= kNumSlots || m[k].param < 0
           || m[k].param >= Ctl(m[k].slot)->NumParams())
            m[k] = KnobMap{-1, -1};
    }
    GraphInstance* ctl[kNumSlots] = {Ctl(0), Ctl(1)};
    knobs_.SetMap(m, ctl);
    dirty_ = false;
}

// ---------------------------------------------------------------------------
// State changes shared by protocol commands and on-pedal controls.
bool Pedal::SlotRuns(int fx_id) const
{
    for(const Slot& s : slots_)
        if(s.fx_id == fx_id || (s.pending_swap.load(std::memory_order_acquire) && s.pending_fx_id == fx_id))
            return true;
    return false;
}

bool Pedal::LoadSlot(int slot, int fx_id, bool emit)
{
    Slot& s = slots_[slot];
    if(s.pending_swap.load(std::memory_order_acquire))
        return false;
    GraphInstance& staging = s.inst[1 - s.active.load(std::memory_order_acquire)];
    if(fx_id == 0)
        staging.CompileEmpty(sr_);
    else
    {
        const GraphDesc* d = bank_.Desc(fx_id);
        if(!d || !staging.Compile(*d, sr_))
            return false;
    }
    s.pending_fx_id = fx_id;
    s.fx_id         = fx_id; // control-plane view switches immediately
    // Release: the compiled graph is complete before the flag becomes visible,
    // on the M7 (interrupt on the same core) and on a real second thread.
    s.pending_swap.store(true, std::memory_order_release); // audio fades out, swaps, fades in
    Touch();
    if(emit)
        Event("EV FX %d %d", slot, fx_id);
    ApplyDefaultMap(emit);
    return true;
}

void Pedal::ApplyDefaultMap(bool emit)
{
    KnobMap m[kMaxKnobs];
    KnobMapper::DefaultMap(Ctl(0)->NumParams(), Ctl(1)->NumParams(), m);
    const bool exp_was_assigned = knobs_.MapOf(kExpKnob).Assigned();
    GraphInstance* ctl[kNumSlots] = {Ctl(0), Ctl(1)};
    knobs_.SetMap(m, ctl);
    if(emit)
    {
        for(int k = 0; k < kKnobCount; k++)
        {
            char buf[8];
            FormatMap(k, buf, sizeof buf);
            Event("EV MAP %d %s", k + 1, buf);
        }
        // The default map never assigns the expression pedal; report the
        // reset only when it actually changed something.
        if(exp_was_assigned)
            Event("EV MAP %d -", kExpKnob + 1);
    }
}

void Pedal::SetSlotOn(int slot, bool on, bool emit)
{
    if(slots_[slot].on.load(std::memory_order_relaxed) == on)
        return;
    slots_[slot].on.store(on, std::memory_order_relaxed);
    Touch();
    if(emit)
        Event("EV ON %d %d", slot, on ? 1 : 0);
}

void Pedal::SetBypass(bool on, bool emit)
{
    if(bypass_.load() == on)
        return;
    bypass_.store(on);
    Touch();
    if(emit)
        Event("EV BYP %d", on ? 1 : 0);
}

void Pedal::SetMode(SwMode m, bool emit)
{
    if(mode_ == m)
        return;
    mode_ = m;
    Touch();
    if(emit)
        Event("EV SWMODE %s", SwModeName(m));
    if(m == SwMode::AB)
        SetBypass(false, emit); // forced off in AB (PROTOCOL.md)
}

void Pedal::SetTempo(float ms, bool emit, bool from_tap)
{
    tempo_ms_ = ms;
    if(!from_tap)
        tap_.Set(ms); // an external tempo restarts the tap series
    for(int s = 0; s < kNumSlots; s++)
        Ctl(s)->SetTempoMs(ms);
    Touch();
    if(emit)
        Event("EV TAP %d", static_cast<int>(ms + 0.5f));
}

// ---------------------------------------------------------------------------
// On-pedal controls
void Pedal::FootLeft(uint32_t now_ms)
{
    now_ms_ = now_ms;
    if(tuner_)
    {
        tuner_ = false;
        return;
    }
    if(mode_ == SwMode::BypassTap)
        SetBypass(!bypass_, true);
    else
        SetSlotOn(0, !SlotOn(0), true);
}
void Pedal::FootLeftHold(uint32_t now_ms)
{
    now_ms_ = now_ms;
    tuner_  = true; // tuner placeholder: UI shows the tuner screen, audio unchanged
}
void Pedal::FootRight(uint32_t now_ms)
{
    now_ms_ = now_ms;
    if(mode_ == SwMode::BypassTap)
        Tap(now_ms);
    else
        SetSlotOn(1, !SlotOn(1), true);
}
void Pedal::FootRightHold(uint32_t now_ms)
{
    now_ms_ = now_ms;
    if(mode_ == SwMode::BypassTap)
        SetSlotOn(1, !SlotOn(1), true);
}
void Pedal::Tap(uint32_t now_ms)
{
    now_ms_ = now_ms;
    if(tap_.Tap(now_ms))
        SetTempo(tap_.TempoMs(), true, true);
}
bool Pedal::SelectEffect(int slot, int fx_id)
{
    if(slot < 0 || slot >= kNumSlots || !bank_.Exists(fx_id))
        return false;
    return LoadSlot(slot, fx_id, true);
}
void Pedal::ToggleSlot(int slot)
{
    if(slot >= 0 && slot < kNumSlots)
        SetSlotOn(slot, !SlotOn(slot), true);
}
void Pedal::ToggleBypass()
{
    if(mode_ == SwMode::BypassTap)
        SetBypass(!bypass_, true);
}

bool Pedal::LedLeft() const
{
    return mode_ == SwMode::BypassTap ? !bypass_ : SlotOn(0);
}
bool Pedal::LedRight(uint32_t now_ms) const
{
    if(mode_ == SwMode::AB)
        return SlotOn(1);
    if(tempo_ms_ <= 0.f)
        return false;
    // Blink at tempo: on for the first 15 % of each period (min 40 ms).
    const uint32_t period = static_cast<uint32_t>(tempo_ms_);
    uint32_t       on_ms  = period * 15 / 100;
    if(on_ms < 40)
        on_ms = 40;
    return (now_ms % period) < on_ms;
}

// ---------------------------------------------------------------------------
// Knobs
void Pedal::UpdateKnobs(const float* raw)
{
    GraphInstance* ctl[kNumSlots] = {Ctl(0), Ctl(1)};
    const uint32_t changed        = knobs_.Update(raw, ctl);
    // The first update only primes the smoothers; that is not a knob move.
    // A phone that connects later asks KNOBS? for the positions.
    if(knobs_primed_)
        knob_dirty_ |= changed;
    knobs_primed_ = true;
}

void Pedal::SetKnobValue(int knob, int wire)
{
    GraphInstance* ctl[kNumSlots] = {Ctl(0), Ctl(1)};
    const bool     was_plugged    = knobs_.ExpressionPlugged();
    knobs_.SetValue(knob, wire, ctl);
    knobs_primed_ = true;
    if(knob == kExpKnob && !was_plugged)
        OnExpressionChanged(false, true);
}

void Pedal::UpdateExpression(float raw01, bool plugged)
{
    GraphInstance* ctl[kNumSlots] = {Ctl(0), Ctl(1)};
    const bool     was_plugged    = knobs_.ExpressionPlugged();
    const int      was_value      = knobs_.Value(kExpKnob);
    if(!knobs_.UpdateExpression(raw01, plugged, ctl))
        return;
    OnExpressionChanged(knobs_.Value(kExpKnob) != was_value, plugged != was_plugged);
}

void Pedal::SetExpressionUnplugged()
{
    UpdateExpression(0.f, false);
}

void Pedal::OnExpressionChanged(bool value_changed, bool plug_changed)
{
    if(plug_changed)
    {
        Event("EV EXP %d", knobs_.ExpressionPlugged() ? 1 : 0);
        if(!knobs_.ExpressionPlugged())
            knob_dirty_ &= ~(1u << kExpKnob);
    }
    if(value_changed && knobs_.ExpressionPlugged())
        knob_dirty_ |= 1u << kExpKnob;
}

void Pedal::FlushPendingSwaps()
{
    for(Slot& s : slots_)
        if(s.pending_swap.load(std::memory_order_acquire))
        {
            s.active.store(1 - s.active.load(std::memory_order_relaxed), std::memory_order_release);
            s.pending_swap.store(false, std::memory_order_release);
            s.gain = s.on.load(std::memory_order_relaxed) ? 1.f : 0.f;
        }
}

void Pedal::Tick(uint32_t now_ms)
{
    now_ms_ = now_ms;
    // EV KNOB: at most one every kKnobEventIntervalMs, round-robin over the
    // knobs that changed, always carrying the latest value.
    if(knob_dirty_ && link_ && now_ms - last_knob_event_ms_ >= kKnobEventIntervalMs)
    {
        for(int i = 0; i < kMaxKnobs; i++)
        {
            const int k = (knob_rr_ + i) % kMaxKnobs;
            if(knob_dirty_ & (1u << k))
            {
                knob_dirty_ &= ~(1u << k);
                knob_rr_ = (k + 1) % kMaxKnobs;
                last_knob_event_ms_ = now_ms;
                Event("EV KNOB %d %d", k + 1, knobs_.Value(k));
                break;
            }
        }
    }
    if(!link_)
        knob_dirty_ = 0; // nobody listening; a fresh KNOBS? gets current values anyway
}

// ---------------------------------------------------------------------------
// Persistence
PedalSettings Pedal::Settings() const
{
    PedalSettings s{};
    for(int i = 0; i < kNumSlots; i++)
    {
        s.fx[i] = static_cast<uint8_t>(slots_[i].fx_id);
        s.on[i] = SlotOn(i) ? 1 : 0;
    }
    s.bypass   = bypass_ ? 1 : 0;
    s.swmode   = static_cast<uint8_t>(mode_);
    s.tempo_ms = static_cast<uint16_t>(tempo_ms_ + 0.5f);
    for(int k = 0; k < kMaxKnobs; k++)
        s.map[k] = knobs_.MapOf(k);
    return s;
}

bool Pedal::PollSave(uint32_t now_ms, PedalSettings* out)
{
    if(!dirty_ || now_ms - last_change_ms_ < kSaveDelayMs)
        return false;
    dirty_ = false;
    *out   = Settings();
    return true;
}

// ---------------------------------------------------------------------------
// Audio thread
void Pedal::ProcessSlot(Slot& s, const float* in, float* out, size_t n)
{
    // Target wet amount: 0 while a swap is pending (fade through dry), else on/off.
    float target = s.on.load(std::memory_order_relaxed) ? 1.f : 0.f;
    if(s.pending_swap.load(std::memory_order_acquire)) // acquire: see the compiled staging graph
    {
        if(s.gain <= 0.f)
        {
            s.active.store(1 - s.active.load(std::memory_order_relaxed), std::memory_order_release);
            s.pending_swap.store(false, std::memory_order_release); // control side may reuse the old side
        }
        else
            target = 0.f;
    }
    GraphInstance& g = s.inst[s.active.load(std::memory_order_relaxed)];
    g.Process(in, s.wet, n);
    const float step = 1.f / static_cast<float>(kFadeSamples);
    float       gain = s.gain;
    if(gain == target && (gain == 1.f || gain == 0.f))
    {
        // Settled: copy exactly (keeps the host library bit-identical to a
        // bare GraphInstance; in + (wet - in) * 1 is not always == wet).
        const float* src = gain == 1.f ? s.wet : in;
        for(size_t i = 0; i < n; i++)
            out[i] = src[i];
        return;
    }
    for(size_t i = 0; i < n; i++)
    {
        if(gain < target)
            gain = gain + step > target ? target : gain + step;
        else if(gain > target)
            gain = gain - step < target ? target : gain - step;
        out[i] = in[i] + (s.wet[i] - in[i]) * gain;
    }
    s.gain = gain;
}

void Pedal::ProcessAudio(const float* in, float* out, size_t n)
{
    if(n > kBlock)
        n = kBlock;
    ProcessSlot(slots_[0], in, chain_, n);
    ProcessSlot(slots_[1], chain_, out, n);
    // Global bypass: ramp between the chain output and dry.
    const float target = bypass_.load(std::memory_order_relaxed) ? 1.f : 0.f;
    const float step   = 1.f / static_cast<float>(kFadeSamples);
    float       g      = bypass_gain_;
    if(g == target && g == 0.f)
        return; // settled on the chain: out already holds it exactly
    if(g == target && g == 1.f)
    {
        for(size_t i = 0; i < n; i++)
            out[i] = in[i];
        return;
    }
    for(size_t i = 0; i < n; i++)
    {
        if(g < target)
            g = g + step > target ? target : g + step;
        else if(g > target)
            g = g - step < target ? target : g - step;
        out[i] = out[i] + (in[i] - out[i]) * g;
    }
    bypass_gain_ = g;
}

} // namespace btp
