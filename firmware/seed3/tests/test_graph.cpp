#include "doctest.h"
#include "graph.h"
#include "effect_bank.h"
#include "test_util.h"
#include <cmath>
#include <cstring>
#include <fstream>
#include <functional>
#include <sstream>
#include <string>
#include <vector>

using namespace btp;

TEST_SUITE_BEGIN("graph");

namespace
{
std::string LoadExample()
{
    std::ifstream f(std::string(BTP_REPO_ROOT) + "/protocol/examples/wobbleverb.json");
    REQUIRE(f.good());
    std::stringstream ss;
    ss << f.rdbuf();
    return ss.str();
}

std::string ErrText(const GraphErrorInfo& info)
{
    char buf[64];
    info.Format(buf, sizeof buf);
    return buf;
}

GraphError ParseStr(const std::string& s, GraphDesc& g, GraphErrorInfo& info)
{
    return ParseGraph(s.c_str(), s.size(), &g, &info);
}

// Minimal valid graph with one substitution point.
std::string Mini(const std::string& nodes, const std::string& conns, const std::string& params = "[]",
                 const std::string& extra = "")
{
    return R"({"schema":1,"name":"T","nodes":)" + nodes + R"(,"connections":)" + conns + R"(,"params":)" + params
           + extra + "}";
}
} // namespace

TEST_CASE("the spec's WobbleVerb example parses, orders and costs as expected")
{
    GraphDesc      g;
    GraphErrorInfo info;
    REQUIRE(ParseStr(LoadExample(), g, info) == GraphError::Ok);
    CHECK(std::string(g.name) == "WobbleVerb");
    CHECK(g.n_nodes == 4);
    CHECK(g.n_conns == 6);
    CHECK(g.n_params == 3);
    CHECK(g.cost == 10 + 1 + 45 + 2);
    CHECK(g.tempo_param == 0);
    CHECK(g.n_div == 3);
    // lfo must run before ch, ch before rv, rv before mix
    int pos[4];
    for(int i = 0; i < 4; i++)
        pos[g.order[i]] = i;
    auto idx = [&](const char* id) {
        for(int i = 0; i < g.n_nodes; i++)
            if(std::strcmp(g.nodes[i].id, id) == 0)
                return i;
        return -1;
    };
    CHECK(pos[idx("lfo")] < pos[idx("ch")]);
    CHECK(pos[idx("ch")] < pos[idx("rv")]);
    CHECK(pos[idx("rv")] < pos[idx("mix")]);
    // node params: given values and defaults
    CHECK(g.nodes[idx("ch")].params[0] == 12.f);
    CHECK(g.nodes[idx("ch")].params[1] == 4.f);
    CHECK(g.nodes[idx("ch")].params[2] == 0.f); // feedback default
    CHECK(g.nodes[idx("rv")].params[2] == 0.f); // predelay default
    // exposed param mapping (+ OLED short names derived, wire names intact)
    CHECK(std::string(g.params[2].param.unit) == "%");
    CHECK(std::string(g.params[1].param.name) == "Depth");
    CHECK(std::string(g.params[1].param.short_name) == "Depth");
    CHECK(g.params[2].targets[0].scale == doctest::Approx(0.01f));
    CHECK(g.params[0].param.curve == Curve::Log);
    CHECK(g.params[0].param.ToDisplay(g.params[0].param.def) == doctest::Approx(0.8f));
}

TEST_CASE("all built-in graphs validate")
{
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    const char* names[] = {"None", "Delay", "Tremolo", "Reverb", "Overdrive", "Chorus", "Phaser", "EQ", "Comp", "Boost"};
    static_assert(sizeof(names) / sizeof(names[0]) == EffectBank::kBuiltinCount, "names");
    // Knobs 1-4 take params 0-3; a fifth param (EQ MidFreq, Comp Attack) is
    // reachable through MAP / the expression pedal; Boost has three.
    const int nparams[] = {0, 4, 4, 4, 4, 4, 4, 5, 5, 3};
    for(int id = 0; id < EffectBank::kBuiltinCount; id++)
    {
        EffectBank::Info info;
        REQUIRE(bank.GetInfo(id, &info));
        CHECK(std::string(info.name) == names[id]);
        if(id > 0)
        {
            const GraphDesc* d = bank.Desc(id);
            REQUIRE(d != nullptr);
            CHECK(d->cost <= kBudget);
            CHECK(d->n_params == nparams[id]);
            CHECK(std::strcmp(d->name, "Broken") != 0);
        }
    }
    EffectBank::Info list[32];
    CHECK(bank.List(list, 32) == EffectBank::kBuiltinCount);
    CHECK(bank.Exists(9));
    CHECK_FALSE(bank.Exists(10));
    CHECK_FALSE(bank.Exists(100));
}

TEST_CASE("each malformed graph is rejected with the exact ERR GRAPH reason")
{
    GraphDesc      g;
    GraphErrorInfo info;
    struct Case
    {
        const char* what;
        std::string json;
        GraphError  err;
        std::string text; // expected `Format()` prefix
    };
    const std::string ok_nodes = R"([{"id":"g","type":"gain"}])";
    const std::string ok_conns = R"([{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}])";
    std::string       many_nodes = "[";
    for(int i = 0; i < 13; i++)
        many_nodes += std::string(i ? "," : "") + R"({"id":"n)" + std::to_string(i) + R"(","type":"gain"})";
    many_nodes += "]";
    std::vector<Case> cases = {
        {"syntax", R"({"schema":1,"name":"T","nodes":[}])", GraphError::Parse, "PARSE at-"},
        {"schema version", Mini(ok_nodes, ok_conns).replace(10, 1, "2"), GraphError::Schema, "SCHEMA schema"},
        {"root not object", "[1]", GraphError::Schema, "SCHEMA root"},
        {"bad name", R"({"schema":1,"name":"has space","nodes":[],"connections":[]})", GraphError::Schema, "SCHEMA name"},
        {"nodes missing", R"({"schema":1,"name":"T","connections":[]})", GraphError::Schema, "SCHEMA nodes"},
        {"unknown node", Mini(R"([{"id":"g","type":"warp"}])", "[]"), GraphError::UnknownNode, "UNKNOWN_NODE warp"},
        {"duplicate node id", Mini(R"([{"id":"g","type":"gain"},{"id":"g","type":"gain"}])", "[]"), GraphError::Schema, "SCHEMA duplicate-node g"},
        {"unknown port", Mini(ok_nodes, R"([{"from":"in","to":"g.sidechain"}])"), GraphError::UnknownPort, "UNKNOWN_PORT g.sidechain"},
        {"unknown node in connection", Mini(ok_nodes, R"([{"from":"zz.out","to":"g.in"}])"), GraphError::UnknownPort, "UNKNOWN_PORT zz.out"},
        {"kind mismatch audio->control", Mini(ok_nodes, R"([{"from":"in","to":"g.mod"}])"), GraphError::KindMismatch, "KIND_MISMATCH in g.mod"},
        {"kind mismatch control->out", Mini(R"([{"id":"l","type":"lfo"}])", R"([{"from":"l.out","to":"out"}])"), GraphError::KindMismatch, "KIND_MISMATCH l.out out"},
        {"cycle", Mini(R"([{"id":"a","type":"gain"},{"id":"b","type":"gain"}])",
                       R"([{"from":"a.out","to":"b.in"},{"from":"b.out","to":"a.in"}])"), GraphError::Cycle, "CYCLE"},
        {"self loop", Mini(ok_nodes, R"([{"from":"g.out","to":"g.in"}])"), GraphError::Cycle, "CYCLE"},
        {"too many nodes", Mini(many_nodes, "[]"), GraphError::TooManyNodes, "TOO_MANY_NODES"},
        {"budget", Mini(R"([{"id":"r1","type":"reverb"},{"id":"r2","type":"reverb"},{"id":"d","type":"delay"}])", "[]"),
         GraphError::Budget, "BUDGET 110 100"},
        {"bad node param name", Mini(R"([{"id":"g","type":"gain","params":{"gian":1}}])", "[]"), GraphError::BadParam, "BAD_PARAM g.gian"},
        {"node param out of range", Mini(R"([{"id":"g","type":"gain","params":{"gain":11}}])", "[]"), GraphError::BadParam, "BAD_PARAM g.gain"},
        {"bad enum value", Mini(R"([{"id":"l","type":"lfo","params":{"shape":"blob"}}])", "[]"), GraphError::BadParam, "BAD_PARAM l.shape"},
        {"exposed target unknown param", Mini(ok_nodes, ok_conns,
             R"([{"name":"X","min":0,"max":1,"targets":[{"node":"g","param":"nope"}]}])"), GraphError::BadParam, "BAD_PARAM g.nope"},
        {"exposed log with min 0", Mini(ok_nodes, ok_conns,
             R"([{"name":"X","min":0,"max":1,"curve":"log","targets":[{"node":"g","param":"gain"}]}])"), GraphError::BadParam, "BAD_PARAM X log-min"},
        {"exposed no targets", Mini(ok_nodes, ok_conns, R"([{"name":"X","min":0,"max":1,"targets":[]}])"), GraphError::BadParam, "BAD_PARAM X targets"},
        {"too many params", Mini(ok_nodes, ok_conns,
             R"([{"name":"A","min":0,"max":1,"targets":[{"node":"g","param":"gain"}]},{"name":"B","min":0,"max":1,"targets":[{"node":"g","param":"gain"}]},{"name":"C","min":0,"max":1,"targets":[{"node":"g","param":"gain"}]},{"name":"D","min":0,"max":1,"targets":[{"node":"g","param":"gain"}]},{"name":"E","min":0,"max":1,"targets":[{"node":"g","param":"gain"}]},{"name":"F","min":0,"max":1,"targets":[{"node":"g","param":"gain"}]},{"name":"G","min":0,"max":1,"targets":[{"node":"g","param":"gain"}]}])"),
         GraphError::Schema, "SCHEMA too-many-params"},
        {"tempo param unknown", Mini(ok_nodes, ok_conns, "[]", R"(,"tempo":{"param":"Nope"})"), GraphError::BadParam, "BAD_PARAM tempo.param"},
        {"duplicate connection", Mini(ok_nodes, R"([{"from":"in","to":"g.in"},{"from":"in","to":"g.in"}])"), GraphError::Schema, "SCHEMA duplicate-connection"},
        {"too long", std::string(R"({"schema":1,"name":"T","nodes":[],"connections":[],"notes":")") + std::string(4100, 'x') + "\"}", GraphError::Schema, "SCHEMA too-long"},
    };
    for(const Case& c : cases)
    {
        CAPTURE(c.what);
        GraphError e = ParseStr(c.json, g, info);
        CHECK(e == c.err);
        std::string t = ErrText(info);
        CAPTURE(t);
        CHECK(t.compare(0, c.text.size(), c.text) == 0);
        // Every reason fits the 64-byte line with "ERR GRAPH " in front.
        CHECK(t.size() + 10 + 1 <= 64);
    }
}

TEST_CASE("empty graph (no nodes, in->out) is a valid passthrough")
{
    GraphDesc      g;
    GraphErrorInfo info;
    REQUIRE(ParseStr(Mini("[]", R"([{"from":"in","to":"out"}])"), g, info) == GraphError::Ok);
    GraphInstance inst;
    TestPools     pools;
    inst.BindPools(pools.pools);
    REQUIRE(inst.Compile(g, kSampleRate));
    float in[kBlock], out[kBlock];
    for(size_t i = 0; i < kBlock; i++)
        in[i] = 0.01f * i;
    inst.Process(in, out, kBlock);
    for(size_t i = 0; i < kBlock; i++)
        CHECK(out[i] == in[i]);
}

TEST_CASE("audio runs through the WobbleVerb example and stays bounded")
{
    GraphDesc      g;
    GraphErrorInfo info;
    REQUIRE(ParseStr(LoadExample(), g, info) == GraphError::Ok);
    GraphInstance inst;
    TestPools     pools;
    inst.BindPools(pools.pools);
    REQUIRE(inst.Compile(g, kSampleRate));
    Rng   rng;
    Stats a = RunSignal(inst, 2.f, [&](size_t) { return rng.Next(); });
    Stats b = RunSignal(inst, 4.f, [](size_t) { return 0.f; });
    CHECK(a.finite);
    CHECK(b.finite);
    CHECK_FALSE(b.subnormal);
    CHECK(a.peak < 2.5f);
    CHECK(a.Rms() > 0.1f);  // something came out
    CHECK(b.Rms() < a.Rms()); // and it decays
    // Tempo drives Rate: 500 ms -> 2 Hz
    inst.SetTempoMs(500.f);
    CHECK(inst.ParamAt(0).ToDisplay(inst.GetParam(0)) == doctest::Approx(2.f));
}

TEST_CASE("every built-in is stable for full-scale input at extreme settings")
{
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    TestPools pools;
    // Output ceiling per built-in for full-scale input at the extreme
    // settings: the modulation/time effects never exceed 2.5; the gain
    // effects have a known maximum: Phaser regen 0.9 on a unity allpass loop
    // (<= 1/(1-0.9) = 10), EQ three bands at +15 dB overlapping + Level 200 %
    // (< 30), Comp makeup +24 dB (< 16), Boost +20 dB plus a +6 dB treble tilt
    // (20x, with the shelf's step overshoot on a square wave < 32).
    const float bound[EffectBank::kBuiltinCount] = {0.f, 2.5f, 2.5f, 2.5f, 2.5f, 2.5f, 10.f, 30.f, 16.f, 32.f};
    for(int id = 1; id < EffectBank::kBuiltinCount; id++)
    {
        const GraphDesc* d = bank.Desc(id);
        std::string      name(d->name);
        CAPTURE(name);
        const float lim = bound[id];
        for(float setting : {0.f, 0.5f, 1.f})
        {
            CAPTURE(setting);
            GraphInstance inst;
            inst.BindPools(pools.pools);
            REQUIRE(inst.Compile(*d, kSampleRate));
            for(int p = 0; p < inst.NumParams(); p++)
                inst.SetParam(p, setting);
            Rng   rng;
            Stats a = RunSignal(inst, 2.f, [&](size_t) { return rng.Next(); });
            Stats b = RunSignal(inst, 2.f, [](size_t i) { return ((i / 218) & 1) ? 1.f : -1.f; });
            Stats c = RunSignal(inst, 3.f, [](size_t) { return 0.f; });
            Stats e = RunSignal(inst, 3.f, [](size_t) { return 0.f; });
            CHECK(a.finite);
            CHECK(b.finite);
            CHECK(c.finite);
            CHECK(e.finite);
            CHECK_FALSE(c.subnormal);
            CHECK_FALSE(e.subnormal);
            CHECK(a.peak < lim);
            CHECK(b.peak < lim);
            CHECK(c.peak < (lim < 2.5f ? 1.5f : lim)); // the tail of a boosted signal, then silence
            CHECK(e.Rms() <= c.Rms() + 1e-6f);         // never grows in silence
        }
    }
}

TEST_CASE("Delay: echo time follows tap tempo")
{
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    TestPools     pools;
    GraphInstance inst;
    inst.BindPools(pools.pools);
    REQUIRE(inst.Compile(*bank.Desc(1), kSampleRate));
    inst.SetParam(1, 0.f); // feedback 0
    inst.SetParam(2, 1.f); // mix 100 % wet
    for(float tempo_ms : {120.f, 500.f, 1234.f})
    {
        CAPTURE(tempo_ms);
        inst.SetTempoMs(tempo_ms);
        CHECK(inst.ParamAt(0).ToDisplay(inst.GetParam(0)) == doctest::Approx(tempo_ms).epsilon(0.002));
        RunSignal(inst, 1.5f, [](size_t) { return 0.f; }); // let the 50 ms slew settle
        std::vector<float> out = Capture(inst, 2.5f, [](size_t i) { return i == 0 ? 1.f : 0.f; });
        size_t             am  = 0;
        for(size_t i = 1; i < out.size(); i++)
            if(out[i] > out[am])
                am = i;
        CHECK(am * 1000.f / kSampleRate == doctest::Approx(tempo_ms).epsilon(0.005));
    }
    inst.SetTempoMs(5.f); // clamps into the param's range
    CHECK(inst.ParamAt(0).ToDisplay(inst.GetParam(0)) == doctest::Approx(20.f));
    inst.SetTempoMs(9999.f);
    CHECK(inst.ParamAt(0).ToDisplay(inst.GetParam(0)) == doctest::Approx(2000.f));
}

TEST_CASE("Reverb: tail decays and a larger size decays slower")
{
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    TestPools pools;
    auto      tail = [&](float size, float t_after) {
        GraphInstance inst;
        inst.BindPools(pools.pools);
        REQUIRE(inst.Compile(*bank.Desc(3), kSampleRate));
        inst.SetParam(0, size);
        inst.SetParam(1, 0.3f);
        inst.SetParam(2, 1.f);
        Rng rng;
        RunSignal(inst, 0.5f, [&](size_t) { return 0.5f * rng.Next(); });
        RunSignal(inst, t_after, [](size_t) { return 0.f; });
        return RunSignal(inst, 0.25f, [](size_t) { return 0.f; }).Rms();
    };
    float se = tail(0.2f, 0.25f), sl = tail(0.2f, 3.f), le = tail(1.f, 0.25f), ll = tail(1.f, 3.f);
    CAPTURE(se);
    CAPTURE(sl);
    CAPTURE(le);
    CAPTURE(ll);
    CHECK(se > 0.f);
    CHECK(sl < se * 0.1f);
    CHECK(ll < le);
    CHECK(ll / le > sl / se);
    CHECK(tail(1.f, 10.f) < 1e-3f);
}

TEST_CASE("Tremolo: modulates at the requested rate and depth, tap tempo sets rate")
{
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    TestPools     pools;
    GraphInstance inst;
    inst.BindPools(pools.pools);
    REQUIRE(inst.Compile(*bank.Desc(2), kSampleRate));
    inst.SetParam(0, inst.ParamAt(0).FromDisplay(4.f)); // 4 Hz
    inst.SetParam(1, 1.f);                                // depth 100 %
    inst.SetParam(2, 0.f);                                // sine
    std::vector<float> g = Capture(inst, 2.f, [](size_t) { return 1.f; });
    int                crossings = 0;
    float              mn = 1.f, mx = 0.f;
    for(size_t i = kSampleRate + 1; i < g.size(); i++)
    {
        if(g[i - 1] < 0.5f && g[i] >= 0.5f)
            crossings++;
        mn = std::min(mn, g[i]);
        mx = std::max(mx, g[i]);
    }
    CHECK(crossings == 4);
    CHECK(mx == doctest::Approx(1.f).epsilon(0.02));
    CHECK(mn == doctest::Approx(0.f).epsilon(0.02).scale(1.f));
    inst.SetTempoMs(250.f);
    CHECK(inst.ParamAt(0).ToDisplay(inst.GetParam(0)) == doctest::Approx(4.f).epsilon(0.01));
    // Square shape: step is spread over a block, never a one-sample jump.
    inst.SetParam(2, 1.f);
    g              = Capture(inst, 1.f, [](size_t) { return 1.f; });
    float max_step = 0.f;
    for(size_t i = 1; i < g.size(); i++)
        max_step = std::max(max_step, std::fabs(g[i] - g[i - 1]));
    CHECK(max_step < 0.05f);
}

TEST_CASE("Overdrive: level caps the output and drive adds harmonics")
{
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    TestPools     pools;
    GraphInstance inst;
    inst.BindPools(pools.pools);
    REQUIRE(inst.Compile(*bank.Desc(4), kSampleRate));
    inst.SetParam(0, 1.f); // drive max
    inst.SetParam(1, 1.f); // tone open
    for(float level : {0.25f, 0.6f, 1.f})
    {
        inst.SetParam(2, level);
        RunSignal(inst, 0.2f, [](size_t) { return 0.f; });
        Stats s = RunSignal(inst, 1.f, [](size_t i) { return std::sin(i * 2.f * kPi * 220.f / kSampleRate); });
        CAPTURE(level);
        CHECK(s.peak <= level * 1.12f); // DC blocker droop on a near-square wave allows ~10 %
        CHECK(s.peak > level * 0.7f);
    }
    inst.SetParam(2, 1.f);
    inst.SetParam(0, 0.f);
    RunSignal(inst, 0.3f, [](size_t) { return 0.f; });
    float clean = RunSignal(inst, 1.f, [](size_t i) { return 0.3f * std::sin(i * 0.03f); }).Rms();
    inst.SetParam(0, 1.f);
    RunSignal(inst, 0.3f, [](size_t) { return 0.f; });
    float dirty = RunSignal(inst, 1.f, [](size_t i) { return 0.3f * std::sin(i * 0.03f); }).Rms();
    CHECK(dirty > clean * 2.f);
}

TEST_CASE("Chorus: unity at mix 0; wet-only is a ~7 ms delayed copy at depth 0")
{
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    TestPools     pools;
    GraphInstance inst;
    inst.BindPools(pools.pools);
    REQUIRE(inst.Compile(*bank.Desc(5), kSampleRate));
    inst.SetParam(2, 0.f);
    float in[kBlock], out[kBlock];
    for(size_t i = 0; i < kBlock; i++)
        in[i] = std::sin(i * 0.2f);
    RunSignal(inst, 0.1f, [](size_t) { return 0.f; }); // mix ramp settles
    inst.Process(in, out, kBlock);
    for(size_t i = 0; i < kBlock; i++)
        CHECK(out[i] == doctest::Approx(in[i]).epsilon(1e-4));
    inst.SetParam(2, 1.f);
    inst.SetParam(1, 0.f);
    RunSignal(inst, 0.1f, [](size_t) { return 0.f; });
    std::vector<float> o  = Capture(inst, 0.05f, [](size_t i) { return i == 0 ? 1.f : 0.f; });
    size_t             am = 0;
    for(size_t i = 1; i < o.size(); i++)
        if(o[i] > o[am])
            am = i;
    CHECK(am == doctest::Approx(0.007f * kSampleRate).epsilon(0.01));
}

TEST_CASE("primitive catalogue lines fit the 64-byte frame and costs sum sensibly")
{
    int total = 0;
    for(int i = 0; i < static_cast<int>(PrimType::Count); i++)
    {
        const PrimDef& p = PrimAt(static_cast<PrimType>(i));
        CHECK(p.cost >= 1);
        CHECK(p.cost <= kBudget);
        total += p.cost;
        CHECK(FindPrim(p.type, std::strlen(p.type)) == &p);
    }
    CHECK(total <= 2 * kBudget);
    // The budget is a real constraint: two reverbs leave no room for a delay.
    CHECK(2 * PrimAt(PrimType::Reverb).cost + PrimAt(PrimType::Delay).cost > kBudget);
    CHECK(FindPrim("pitch", 5) == nullptr); // deferred, must not be advertised
}



// ---------------------------------------------------------------------------
// v1.1 (chunk 10) primitives: phaser, peq, shelf, comp, gate, filter allpass,
// gain to 10, the "db" curve and the four new built-ins.
namespace
{
// Compile a one-node graph "in -> n -> out" with the given node JSON.
bool OneNode(GraphInstance& inst, TestPools& pools, const std::string& node_json, GraphDesc& g)
{
    GraphErrorInfo info;
    const std::string json = Mini("[" + node_json + "]", R"([{"from":"in","to":"n.in"},{"from":"n.out","to":"out"}])");
    if(ParseStr(json, g, info) != GraphError::Ok)
    {
        CAPTURE(ErrText(info));
        return false;
    }
    inst.BindPools(pools.pools);
    return inst.Compile(g, kSampleRate);
}

// Steady-state RMS of the output for a sine: run `settle` seconds, measure `measure` seconds.
float SineGain(GraphInstance& inst, float hz, float amp, float settle, float measure)
{
    const float w = 2.f * kPi * hz / kSampleRate;
    RunSignal(inst, settle, [&](size_t i) { return amp * std::sin(w * static_cast<float>(i)); });
    const size_t off = static_cast<size_t>(settle * kSampleRate);
    Stats        st  = RunSignal(inst, measure, [&](size_t i) { return amp * std::sin(w * static_cast<float>(off + i)); });
    REQUIRE(st.finite);
    return st.Rms() / (amp * 0.70710678f);
}
float Db(float ratio)
{
    return 20.f * std::log10(ratio);
}
} // namespace

TEST_CASE("filter allpass and the phaser: unity magnitude, notches where the phase says")
{
    TestPools pools;
    GraphDesc g;
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, R"({"id":"n","type":"filter","params":{"type":"allpass","cutoff_hz":1000,"q":0.707}})", g));
        for(float hz : {100.f, 1000.f, 8000.f})
        {
            GraphInstance fresh;
            fresh.BindPools(pools.pools);
            REQUIRE(fresh.Compile(g, kSampleRate));
            CHECK(std::fabs(Db(SineGain(fresh, hz, 0.5f, 0.2f, 0.2f))) < 0.2f);
        }
    }
    // 4 first-order stages at fc, no sweep (mod unconnected = 0), 50/50 mix:
    // notch where 4 * phase = -pi, i.e. at fc * tan(pi/8) = 0.414 fc, and a
    // second one at fc / tan(pi/8); full level at fc itself (phase -2 pi).
    const std::string ph = R"({"id":"n","type":"phaser","params":{"stages":4,"centre_hz":800,"depth_oct":0,"feedback":0,"mix":0.5}})";
    auto gain_at = [&](float hz) {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, ph, g));
        return Db(SineGain(inst, hz, 0.5f, 0.3f, 0.3f));
    };
    CHECK(gain_at(800.f) > -0.5f);
    CHECK(gain_at(800.f * 0.4142f) < -20.f);
    CHECK(gain_at(800.f / 0.4142f) < -20.f);
    CHECK(gain_at(100.f) > -1.5f); // far below: 4 x -14 deg -> cos(28.5 deg) = -1.1 dB
    // Regeneration stays bounded at its maximum (unity allpass loop, fb 0.9 -> <= 10x).
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, R"({"id":"n","type":"phaser","params":{"stages":8,"centre_hz":800,"depth_oct":0,"feedback":0.9,"mix":0.5}})", g));
        Rng   rng;
        Stats st = RunSignal(inst, 2.f, [&](size_t) { return rng.Next(); });
        CHECK(st.finite);
        CHECK(st.peak < 10.f);
    }
}

TEST_CASE("peq and shelf: RBJ responses hit their gains, stable at the 48 kHz extremes")
{
    TestPools pools;
    GraphDesc g;
    struct Case
    {
        const char* node;
        float       at_hz, expect_db, tol_db, settle;
    };
    const Case cases[] = {
        {R"({"id":"n","type":"peq","params":{"freq_hz":800,"q":1,"gain_db":12}})", 800.f, 12.f, 0.3f, 0.2f},
        {R"({"id":"n","type":"peq","params":{"freq_hz":800,"q":1,"gain_db":-12}})", 800.f, -12.f, 0.3f, 0.2f},
        {R"({"id":"n","type":"peq","params":{"freq_hz":800,"q":1,"gain_db":12}})", 50.f, 0.f, 0.5f, 0.2f}, // far away: flat
        {R"({"id":"n","type":"peq","params":{"freq_hz":20,"q":10,"gain_db":15}})", 20.f, 15.f, 1.f, 3.f},    // worst pole radius
        {R"({"id":"n","type":"peq","params":{"freq_hz":20,"q":10,"gain_db":-15}})", 20.f, -15.f, 1.f, 3.f},
        {R"({"id":"n","type":"peq","params":{"freq_hz":20,"q":0.3,"gain_db":-15}})", 20.f, -15.f, 1.f, 1.f},
        {R"({"id":"n","type":"peq","params":{"freq_hz":15000,"q":10,"gain_db":15}})", 15000.f, 15.f, 1.f, 0.5f},
        {R"({"id":"n","type":"peq","params":{"freq_hz":20000,"q":10,"gain_db":15}})", 1000.f, 0.f, 0.5f, 0.5f}, // clamped to 0.45 fs, still flat below
        {R"({"id":"n","type":"shelf","params":{"type":"low","freq_hz":200,"gain_db":15}})", 30.f, 15.f, 0.7f, 1.f},
        {R"({"id":"n","type":"shelf","params":{"type":"low","freq_hz":200,"gain_db":15}})", 5000.f, 0.f, 0.3f, 0.2f},
        {R"({"id":"n","type":"shelf","params":{"type":"low","freq_hz":200,"gain_db":-15}})", 30.f, -15.f, 0.7f, 1.f},
        {R"({"id":"n","type":"shelf","params":{"type":"high","freq_hz":3000,"gain_db":15}})", 15000.f, 15.f, 0.7f, 0.3f},
        {R"({"id":"n","type":"shelf","params":{"type":"high","freq_hz":3000,"gain_db":15}})", 100.f, 0.f, 0.3f, 0.3f},
        {R"({"id":"n","type":"shelf","params":{"type":"high","freq_hz":20,"gain_db":-15}})", 5000.f, -15.f, 0.7f, 1.f},
        {R"({"id":"n","type":"shelf","params":{"type":"low","freq_hz":20000,"gain_db":15}})", 1000.f, 15.f, 1.f, 0.3f},
    };
    for(const Case& c : cases)
    {
        CAPTURE(c.node);
        CAPTURE(c.at_hz);
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, c.node, g));
        const float db = Db(SineGain(inst, c.at_hz, 0.1f, c.settle, 0.5f));
        CHECK(std::fabs(db - c.expect_db) < c.tol_db);
        // impulse response decays: silence after the tone leaves nothing behind
        Stats tail = RunSignal(inst, 4.f, [](size_t) { return 0.f; });
        CHECK(tail.finite);
        CHECK_FALSE(tail.subnormal);
        Stats last = RunSignal(inst, 0.5f, [](size_t) { return 0.f; });
        CHECK(last.peak < 1e-4f);
    }
}

TEST_CASE("comp: static curve with ratio and threshold, unity below threshold, makeup")
{
    TestPools pools;
    GraphDesc g;
    // -6 dBFS sine, threshold -20, ratio 4, soft knee 6 dB (over = 14 dB >> knee):
    // out level = -20 + 14/4 = -16.5 dB -> gain -10.5 dB
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, R"({"id":"n","type":"comp","params":{"threshold_db":-20,"ratio":4,"attack_ms":1,"release_ms":50,"makeup_db":0}})", g));
        const float db = Db(SineGain(inst, 440.f, 0.5f, 1.f, 0.5f));
        CHECK(db == doctest::Approx(-10.5f).epsilon(0.08));
    }
    // -40 dBFS: 20 dB below threshold -> untouched; makeup 6 dB adds 6 dB
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, R"({"id":"n","type":"comp","params":{"threshold_db":-20,"ratio":4,"attack_ms":1,"release_ms":50,"makeup_db":6}})", g));
        const float db = Db(SineGain(inst, 440.f, 0.01f, 1.f, 0.5f));
        CHECK(db == doctest::Approx(6.f).epsilon(0.03));
    }
    // ratio 20 at the top: -6 dBFS in -> -20 + 14/20 = -19.3 dB out
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, R"({"id":"n","type":"comp","params":{"threshold_db":-20,"ratio":20,"attack_ms":0.1,"release_ms":10,"makeup_db":0}})", g));
        const float db = Db(SineGain(inst, 440.f, 0.5f, 1.f, 0.5f));
        CHECK(db == doctest::Approx(-13.3f).epsilon(0.08));
    }
    // attack: gain reaches most of its reduction within a few time constants
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, R"({"id":"n","type":"comp","params":{"threshold_db":-20,"ratio":4,"attack_ms":5,"release_ms":100,"makeup_db":0}})", g));
        const float        w   = 2.f * kPi * 440.f / kSampleRate;
        std::vector<float> out = Capture(inst, 0.1f, [&](size_t i) { return 0.5f * std::sin(w * static_cast<float>(i)); });
        float early = 0.f, late = 0.f;
        for(size_t i = 0; i < 96; i++)
            early = std::max(early, std::fabs(out[i])); // first 2 ms
        for(size_t i = out.size() - 960; i < out.size(); i++)
            late = std::max(late, std::fabs(out[i])); // last 20 ms
        CHECK(early > 0.35f); // not yet compressed
        CHECK(late < 0.2f);   // compressed (0.5 * -10.5 dB = 0.149)
    }
}

TEST_CASE("gate: closed below threshold with hysteresis, open above, range respected")
{
    TestPools pools;
    GraphDesc g;
    const std::string gate = R"({"id":"n","type":"gate","params":{"threshold_db":-50,"attack_ms":1,"release_ms":50,"range_db":-60}})";
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, gate, g));
        const float db = Db(SineGain(inst, 440.f, 0.001f, 1.f, 0.5f)); // -60 dBFS: closed
        CHECK(db < -55.f);
    }
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, gate, g));
        const float db = Db(SineGain(inst, 440.f, 0.01f, 1.f, 0.5f)); // -40 dBFS: open, unity
        CHECK(std::fabs(db) < 0.1f);
    }
    {
        // hysteresis: opened at -40, a -52 dBFS signal (2 dB under the threshold,
        // inside the 4 dB window) keeps it open; -58 closes it
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, gate, g));
        SineGain(inst, 440.f, 0.01f, 0.5f, 0.1f);
        CHECK(std::fabs(Db(SineGain(inst, 440.f, 0.00251f, 0.5f, 0.5f))) < 0.5f);
        CHECK(Db(SineGain(inst, 440.f, 0.00126f, 0.5f, 0.5f)) < -50.f);
    }
}

TEST_CASE("gain to 10, the db curve and the Boost/EQ/Comp/Phaser built-ins")
{
    TestPools pools;
    GraphDesc g;
    // gain node at 10 = +20 dB
    {
        GraphInstance inst;
        REQUIRE(OneNode(inst, pools, R"({"id":"n","type":"gain","params":{"gain":10}})", g));
        CHECK(Db(SineGain(inst, 440.f, 0.05f, 0.1f, 0.1f)) == doctest::Approx(20.f).epsilon(0.01));
    }
    // "db" curve: shown in dB, delivered as linear amplitude
    {
        GraphErrorInfo info;
        const std::string json = Mini(R"([{"id":"g","type":"gain"}])", R"([{"from":"in","to":"g.in"},{"from":"g.out","to":"out"}])",
                                      R"([{"name":"Gain","unit":"dB","min":-20,"max":20,"curve":"db","default":0,"targets":[{"node":"g","param":"gain"}]}])");
        REQUIRE(ParseStr(json, g, info) == GraphError::Ok);
        CHECK(g.params[0].param.curve == Curve::Db);
        CHECK(g.params[0].param.ToDisplay(0.5f) == doctest::Approx(0.f));
        CHECK(g.params[0].param.ToDisplay(1.f) == doctest::Approx(20.f));
        CHECK(g.params[0].param.FromDisplay(-20.f) == doctest::Approx(0.f));
        char txt[16];
        g.params[0].param.Format(0.75f, txt, sizeof txt);
        CHECK(std::string(txt) == "10dB");
        GraphInstance inst;
        inst.BindPools(pools.pools);
        REQUIRE(inst.Compile(g, kSampleRate));
        inst.SetParam(0, 1.f); // +20 dB
        CHECK(Db(SineGain(inst, 440.f, 0.05f, 0.1f, 0.1f)) == doctest::Approx(20.f).epsilon(0.01));
        inst.SetParam(0, 0.25f); // -10 dB
        CHECK(Db(SineGain(inst, 440.f, 0.05f, 0.1f, 0.1f)) == doctest::Approx(-10.f).epsilon(0.01));
    }
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    // Boost: Gain knob in dB, default +6 dB; at max +20 dB; Tilt brightens
    {
        GraphInstance inst;
        inst.BindPools(pools.pools);
        REQUIRE(inst.Compile(*bank.Desc(9), kSampleRate));
        CHECK(std::string(inst.ParamAt(0).unit) == "dB");
        CHECK(inst.ParamAt(0).ToDisplay(inst.GetParam(0)) == doctest::Approx(6.f));
        CHECK(Db(SineGain(inst, 440.f, 0.05f, 0.1f, 0.1f)) == doctest::Approx(6.f).epsilon(0.02));
        inst.SetParam(0, 1.f);
        CHECK(Db(SineGain(inst, 440.f, 0.05f, 0.1f, 0.1f)) == doctest::Approx(20.f).epsilon(0.02));
        inst.SetParam(0, 0.f);
        inst.SetParam(1, 1.f); // tilt +100 %: treble up, bass down
        CHECK(Db(SineGain(inst, 8000.f, 0.05f, 0.2f, 0.1f)) > 4.f);
        CHECK(Db(SineGain(inst, 80.f, 0.05f, 0.2f, 0.2f)) < -4.f);
    }
    // EQ: Low/Mid/High at +12 dB each lift their own band; MidFreq is the fifth param
    {
        GraphInstance inst;
        inst.BindPools(pools.pools);
        REQUIRE(inst.Compile(*bank.Desc(7), kSampleRate));
        CHECK(inst.NumParams() == 5);
        CHECK(std::string(inst.ParamAt(4).name) == "MidFreq");
        CHECK(std::fabs(Db(SineGain(inst, 800.f, 0.05f, 0.2f, 0.2f))) < 0.2f); // flat at defaults
        inst.SetParam(1, 0.9f); // Mid +12 dB at 800 Hz
        CHECK(Db(SineGain(inst, 800.f, 0.05f, 0.3f, 0.2f)) == doctest::Approx(12.f).epsilon(0.05));
        inst.SetParam(1, 0.5f);
        inst.SetParam(0, 0.9f); // Low +12 dB
        CHECK(Db(SineGain(inst, 40.f, 0.05f, 0.5f, 0.5f)) == doctest::Approx(12.f).epsilon(0.08));
        CHECK(std::fabs(Db(SineGain(inst, 4000.f, 0.05f, 0.2f, 0.2f))) < 0.5f);
    }
    // Comp built-in: knobs Thresh/Ratio/Release/Makeup, Attack fifth; short names fit
    {
        GraphInstance inst;
        inst.BindPools(pools.pools);
        REQUIRE(inst.Compile(*bank.Desc(8), kSampleRate));
        CHECK(inst.NumParams() == 5);
        CHECK(std::string(inst.ParamAt(0).short_name) == "Thresh");
        CHECK(std::string(inst.ParamAt(4).name) == "Attack");
        CHECK(Db(SineGain(inst, 440.f, 0.5f, 1.f, 0.5f)) == doctest::Approx(-10.5f).epsilon(0.08));
    }
    // Phaser built-in: tempo-synced Rate, 4 params, Stages enum -> 4/6/8
    {
        GraphInstance inst;
        inst.BindPools(pools.pools);
        REQUIRE(inst.Compile(*bank.Desc(6), kSampleRate));
        CHECK(inst.UsesTempo());
        CHECK(inst.NumParams() == 4);
        CHECK(inst.ParamAt(3).curve == Curve::Enum);
        inst.SetParam(3, 1.f); // "8"
        char txt[16];
        inst.ParamAt(3).Format(inst.GetParam(3), txt, sizeof txt);
        CHECK(std::string(txt) == "8");
        Rng   rng;
        Stats st = RunSignal(inst, 1.f, [&](size_t) { return 0.5f * rng.Next(); });
        CHECK(st.finite);
        CHECK(st.Rms() > 0.05f);
    }
}

TEST_SUITE_END();
