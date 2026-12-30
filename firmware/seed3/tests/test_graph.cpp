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
    const char* names[] = {"None", "Delay", "Tremolo", "Reverb", "Overdrive", "Chorus"};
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
            CHECK(d->n_params == 4); // four knobs, four params on every built-in
        }
    }
    EffectBank::Info list[32];
    CHECK(bank.List(list, 32) == 6);
    CHECK(bank.Exists(5));
    CHECK_FALSE(bank.Exists(6));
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
        {"node param out of range", Mini(R"([{"id":"g","type":"gain","params":{"gain":9}}])", "[]"), GraphError::BadParam, "BAD_PARAM g.gain"},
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
    for(int id = 1; id < EffectBank::kBuiltinCount; id++)
    {
        const GraphDesc* d = bank.Desc(id);
        std::string      name(d->name);
        CAPTURE(name);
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
            CHECK(a.peak < 2.5f);
            CHECK(b.peak < 2.5f);
            CHECK(c.peak < 1.5f);
            CHECK(e.Rms() <= c.Rms() + 1e-6f); // never grows in silence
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

TEST_SUITE_END();
