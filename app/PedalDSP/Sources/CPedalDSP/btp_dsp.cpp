// C interface over the pedal core (see btp_dsp.h). The engine *is* a Pedal
// object with heap-allocated pools and a sink that discards protocol events,
// so every semantic detail (default map, fades, tempo, bypass) is the
// firmware's own code.
#include "btp_dsp.h"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <memory>
#include <thread>
#include <vector>

#include "Effects/reverbsc.h"
#include "effect_bank.h"
#include "graph.h"
#include "pedal.h"

#ifndef BTPEDAL_FW_VERSION
#define BTPEDAL_FW_VERSION "0.1.0"
#endif

namespace
{
struct NullSink : btp::LineSink
{
    void Write(const char*, size_t) override {}
};

// One set of engine pools on the heap (the target uses SDRAM arrays).
struct HeapPools
{
    std::vector<float>             delay[btp::kDelayPool];
    std::vector<float>             moddelay[btp::kModDelayPool];
    std::vector<float>             predelay[btp::kReverbPool];
    std::vector<daisysp::ReverbSc> reverbs;
    btp::EnginePools               pools{};
    HeapPools()
    {
        reverbs.resize(btp::kReverbPool);
        for(int i = 0; i < btp::kDelayPool; i++)
        {
            delay[i].assign(btp::kDelayLineLen, 0.f);
            pools.delay[i] = delay[i].data();
        }
        for(int i = 0; i < btp::kModDelayPool; i++)
        {
            moddelay[i].assign(btp::kModDelayLineLen, 0.f);
            pools.moddelay[i] = moddelay[i].data();
        }
        for(int i = 0; i < btp::kReverbPool; i++)
        {
            predelay[i].assign(btp::kPredelayLen, 0.f);
            pools.predelay[i] = predelay[i].data();
            pools.reverb[i]   = &reverbs[i];
        }
    }
};

void CopyOut(const char* src, char* out, size_t n)
{
    if(!out || n == 0)
        return;
    std::strncpy(out, src, n - 1);
    out[n - 1] = 0;
}

void SetErr(char* err, size_t err_len, const btp::GraphErrorInfo& info)
{
    if(!err || err_len == 0)
        return;
    char text[64];
    info.Format(text, sizeof text);
    std::snprintf(err, err_len, "GRAPH %s", text);
}
} // namespace

struct btp_engine
{
    btp::RamGraphStore store;
    btp::EffectBank    bank;
    NullSink           sink;
    HeapPools          pools[btp::kNumSlots][2];
    btp::EnginePools   pool_table[btp::kNumSlots][2];
    btp::Pedal         pedal;
    float              sample_rate;
    int                max_block;
    // Lock-free guard between process() and a control-thread swap flush:
    // 0 = free, 1 = process() inside, 2 = control thread flushing. process()
    // only ever try-acquires; if it loses (a flush is in progress, which only
    // happens when no audio has run for 200 ms) it passes one block through dry.
    std::atomic<int>       guard{0};
    std::atomic<long long> last_process_ns{0};

    btp_engine() : pedal(bank, sink) {}

    static long long NowNs()
    {
        return std::chrono::duration_cast<std::chrono::nanoseconds>(
                   std::chrono::steady_clock::now().time_since_epoch())
            .count();
    }

    bool AudioLive() const { return NowNs() - last_process_ns.load() < 200LL * 1000 * 1000; }

    // A load needs the slot's staging side free. If an audio thread is
    // running (process() was called recently) wait for it to take the
    // pending swap; otherwise complete it here. Returns false if still busy.
    bool EnsureSlotFree()
    {
        if(!pedal.HasPendingSwap())
            return true;
        const bool audio_live = AudioLive();
        if(audio_live)
        {
            for(int i = 0; i < 50 && pedal.HasPendingSwap(); i++)
                std::this_thread::sleep_for(std::chrono::milliseconds(1));
            return !pedal.HasPendingSwap();
        }
        // No audio thread: swap on this thread, mutually excluded from a late
        // process() call by the guard.
        return FlushNow();
    }

    bool FlushNow()
    {
        int expected = 0;
        if(!guard.compare_exchange_strong(expected, 2, std::memory_order_acq_rel))
            return false; // process() is inside right now; it will do the swap
        pedal.FlushPendingSwaps();
        guard.store(0, std::memory_order_release);
        return true;
    }

    // After a load: while audio is running the audio thread fades through
    // dry and swaps (pedal semantics); when nothing is playing yet, make the
    // new graph active at once so the first processed sample already goes
    // through it (offline rendering, app before playback; bit-exact with a
    // bare GraphInstance).
    void FinishLoad()
    {
        if(!AudioLive())
            FlushNow();
    }
};

extern "C" {

const char* btp_dsp_version(void)
{
    return BTPEDAL_FW_VERSION;
}

int btp_dsp_budget(void)
{
    return btp::kBudget;
}

btp_engine* btp_engine_create(float sample_rate, int max_block)
{
    if(sample_rate < 8000.f || sample_rate > 192000.f)
        return nullptr;
    std::unique_ptr<btp_engine> e(new btp_engine());
    e->sample_rate = sample_rate;
    e->max_block   = max_block < 1 ? 1 : max_block;
    if(!e->bank.Init(&e->store))
        return nullptr;
    for(int s = 0; s < btp::kNumSlots; s++)
        for(int k = 0; k < 2; k++)
            e->pool_table[s][k] = e->pools[s][k].pools;
    btp::PedalSettings st{};
    st.fx[0] = st.fx[1] = 0;
    st.on[0] = st.on[1] = 1;
    st.bypass   = 0;
    st.swmode   = static_cast<uint8_t>(btp::SwMode::BypassTap);
    st.tempo_ms = 0;
    for(int k = 0; k < btp::kMaxKnobs; k++)
        st.map[k] = btp::KnobMap{-1, -1};
    e->pedal.Init(e->pool_table, sample_rate, st);
    return e.release();
}

void btp_engine_destroy(btp_engine* e)
{
    delete e;
}

int btp_engine_load_builtin(btp_engine* e, int slot, int fx_id)
{
    if(!e || slot < 0 || slot >= btp::kNumSlots)
        return BTP_ERR_ARG;
    if(fx_id < 0 || fx_id >= btp::EffectBank::kBuiltinCount)
        return BTP_ERR_ARG;
    if(!e->EnsureSlotFree())
        return BTP_ERR_BUSY;
    if(!e->pedal.SelectEffect(slot, fx_id))
        return BTP_ERR_BUSY;
    e->FinishLoad();
    return BTP_OK;
}

int btp_engine_load_graph(btp_engine* e, int slot, const char* json, size_t len, char* err, size_t err_len)
{
    if(err && err_len)
        err[0] = 0;
    if(!e || slot < 0 || slot >= btp::kNumSlots || !json)
        return BTP_ERR_ARG;
    // Each slot owns one custom id (100 + slot) in the engine's RAM store.
    const int          id = btp::EffectBank::kCustomBase + slot;
    btp::GraphErrorInfo info;
    int                 cost = 0;
    if(e->bank.StoreCustom(id, json, len, 0, &info, &cost) != btp::GraphError::Ok)
    {
        SetErr(err, err_len, info);
        return BTP_ERR_GRAPH;
    }
    if(!e->EnsureSlotFree())
        return BTP_ERR_BUSY;
    if(!e->pedal.SelectEffect(slot, id))
        return BTP_ERR_BUSY;
    e->FinishLoad();
    return BTP_OK;
}

int btp_engine_graph_cost(const char* json, size_t len, int* cost, int* budget, char* err, size_t err_len)
{
    if(err && err_len)
        err[0] = 0;
    if(budget)
        *budget = btp::kBudget;
    if(!json)
        return BTP_ERR_ARG;
    // ~2 KB; parsed on the caller's thread, never from process().
    std::unique_ptr<btp::GraphDesc> d(new btp::GraphDesc());
    btp::GraphErrorInfo             info;
    if(btp::ParseGraph(json, len, d.get(), &info) != btp::GraphError::Ok)
    {
        SetErr(err, err_len, info);
        return BTP_ERR_GRAPH;
    }
    if(cost)
        *cost = d->cost;
    return BTP_OK;
}

void btp_engine_set_on(btp_engine* e, int slot, int on)
{
    if(e)
        e->pedal.SetSlotEnabled(slot, on != 0);
}

void btp_engine_set_bypass(btp_engine* e, int bypass)
{
    if(e)
        e->pedal.SetBypassed(bypass != 0);
}

static bool IsKnobIndex(int knob)
{
    return (knob >= 0 && knob < btp::kKnobCount) || knob == btp::kExpKnob;
}

void btp_engine_set_knob(btp_engine* e, int knob, int value)
{
    if(e && IsKnobIndex(knob))
        e->pedal.SetKnobValue(knob, value);
}

void btp_engine_set_expression_plugged(btp_engine* e, int plugged)
{
    if(!e)
        return;
    if(plugged)
        e->pedal.UpdateExpression(e->pedal.Knobs().Value(btp::kExpKnob) * 0.001f, true);
    else
        e->pedal.SetExpressionUnplugged();
}

int btp_engine_set_map(btp_engine* e, int knob, int slot, int param)
{
    if(!e || !IsKnobIndex(knob))
        return BTP_ERR_ARG;
    btp::GraphInstance* ctl[btp::kNumSlots] = {e->pedal.Ctl(0), e->pedal.Ctl(1)};
    if(slot < 0)
    {
        e->pedal.Knobs().Map(knob, btp::KnobMap{-1, -1}, ctl);
        return BTP_OK;
    }
    if(slot >= btp::kNumSlots || param < 0 || param >= e->pedal.Ctl(slot)->NumParams())
        return BTP_ERR_ARG;
    e->pedal.Knobs().Map(knob, btp::KnobMap{static_cast<int8_t>(slot), static_cast<int8_t>(param)}, ctl);
    return BTP_OK;
}

void btp_engine_set_tempo_ms(btp_engine* e, int ms)
{
    if(!e || ms <= 0)
        return;
    if(ms < static_cast<int>(btp::TapTempo::kMinMs))
        ms = static_cast<int>(btp::TapTempo::kMinMs);
    if(ms > static_cast<int>(btp::TapTempo::kMaxMs))
        ms = static_cast<int>(btp::TapTempo::kMaxMs);
    e->pedal.SetTempoMs(static_cast<float>(ms));
}

int btp_engine_param_count(btp_engine* e, int slot)
{
    if(!e || slot < 0 || slot >= btp::kNumSlots)
        return 0;
    return e->pedal.Ctl(slot)->NumParams();
}

int btp_engine_param_name(btp_engine* e, int slot, int idx, char* out, size_t out_len)
{
    if(!e || slot < 0 || slot >= btp::kNumSlots || idx < 0 || idx >= e->pedal.Ctl(slot)->NumParams())
        return -1;
    const char* n = e->pedal.Ctl(slot)->ParamAt(idx).name;
    CopyOut(n, out, out_len);
    return static_cast<int>(std::strlen(n));
}

int btp_engine_param_unit(btp_engine* e, int slot, int idx, char* out, size_t out_len)
{
    if(!e || slot < 0 || slot >= btp::kNumSlots || idx < 0 || idx >= e->pedal.Ctl(slot)->NumParams())
        return -1;
    const char* u = e->pedal.Ctl(slot)->ParamAt(idx).unit;
    CopyOut(u, out, out_len);
    return static_cast<int>(std::strlen(u));
}

float btp_engine_param_value(btp_engine* e, int slot, int idx)
{
    if(!e || slot < 0 || slot >= btp::kNumSlots || idx < 0 || idx >= e->pedal.Ctl(slot)->NumParams())
        return -1.f;
    return e->pedal.Ctl(slot)->GetParam(idx);
}

int btp_engine_param_display(btp_engine* e, int slot, int idx, char* out, size_t out_len)
{
    if(!e || slot < 0 || slot >= btp::kNumSlots || idx < 0 || idx >= e->pedal.Ctl(slot)->NumParams() || !out)
        return -1;
    const btp::GraphInstance* g = e->pedal.Ctl(slot);
    return g->ParamAt(idx).Format(g->GetParam(idx), out, out_len);
}

int btp_engine_slot_name(btp_engine* e, int slot, char* out, size_t out_len)
{
    if(!e || slot < 0 || slot >= btp::kNumSlots)
        return -1;
    const char* n = e->pedal.SlotName(slot);
    CopyOut(n, out, out_len);
    return static_cast<int>(std::strlen(n));
}

int btp_engine_get_map(btp_engine* e, int knob, int* slot, int* param)
{
    if(!e || !IsKnobIndex(knob))
        return BTP_ERR_ARG;
    const btp::KnobMap m = e->pedal.Knobs().MapOf(knob);
    if(slot)
        *slot = m.slot;
    if(param)
        *param = m.param;
    return BTP_OK;
}

int btp_dsp_builtin_name(int fx_id, char* out, size_t out_len)
{
    static btp::RamGraphStore store;
    static btp::EffectBank    bank;
    static bool               init = false;
    if(!init)
    {
        bank.Init(&store);
        init = true;
    }
    btp::EffectBank::Info info;
    if(fx_id < 0 || fx_id >= btp::EffectBank::kBuiltinCount || !bank.GetInfo(fx_id, &info))
        return -1;
    CopyOut(info.name, out, out_len);
    return static_cast<int>(std::strlen(info.name));
}

void btp_engine_process(btp_engine* e, const float* in, float* out, int frames)
{
    if(!e || !in || !out || frames <= 0)
        return;
    int expected = 0;
    if(!e->guard.compare_exchange_strong(expected, 1, std::memory_order_acq_rel))
    {
        // A control-thread flush is in progress (only when audio looked idle):
        // never block the render thread, pass this block through dry.
        std::memcpy(out, in, sizeof(float) * static_cast<size_t>(frames));
        e->last_process_ns.store(btp_engine::NowNs());
        return;
    }
    for(int off = 0; off < frames; off += static_cast<int>(btp::kBlock))
    {
        const int n = frames - off < static_cast<int>(btp::kBlock) ? frames - off : static_cast<int>(btp::kBlock);
        e->pedal.ProcessAudio(in + off, out + off, static_cast<size_t>(n));
    }
    e->last_process_ns.store(btp_engine::NowNs());
    e->guard.store(0, std::memory_order_release);
}

} // extern "C"
