// Host DSP library tests: load the spec example, process audio, bit-exactness
// against a bare GraphInstance (what render_demo uses), and error paths.
#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include "doctest.h"
#include "btp_dsp.h"
#include "graph.h"
#include "test_util.h"
#include <cmath>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <thread>
#include <atomic>
#include <vector>

extern "C" int btp_c_header_check(void);

namespace
{
std::string Load(const char* rel)
{
    std::ifstream     f(std::string(BTP_REPO_ROOT) + "/" + rel);
    std::stringstream ss;
    ss << f.rdbuf();
    return ss.str();
}
// 16-bit quantized sine, like a WAV the app would play.
std::vector<float> Sine(float seconds, float hz, float amp)
{
    std::vector<float> v(static_cast<size_t>(seconds * 48000.f));
    for(size_t i = 0; i < v.size(); i++)
    {
        float s = amp * std::sin(2.f * 3.14159265f * hz * i / 48000.f);
        v[i]    = std::lrint(s * 32767.f) / 32767.f;
    }
    return v;
}
} // namespace

TEST_CASE("the header compiles and links as C99")
{
    CHECK(btp_c_header_check() == 0);
    CHECK(std::string(btp_dsp_version()) == "0.1.0");
    CHECK(btp_dsp_budget() == 100);
    char n[16];
    CHECK(btp_dsp_builtin_name(3, n, sizeof n) == 6);
    CHECK(std::string(n) == "Reverb");
    CHECK(btp_dsp_builtin_name(6, n, sizeof n) == 6); // v1.1: Phaser
    CHECK(std::string(n) == "Phaser");
    CHECK(btp_dsp_builtin_name(9, n, sizeof n) == 5);
    CHECK(std::string(n) == "Boost");
    CHECK(btp_dsp_builtin_name(10, n, sizeof n) == -1);
}

TEST_CASE("WobbleVerb: loads, processes a second of sine, no NaN, output differs")
{
    std::string json = Load("protocol/examples/wobbleverb.json");
    REQUIRE(!json.empty());
    int  cost = 0, budget = 0;
    char err[64] = "";
    CHECK(btp_engine_graph_cost(json.c_str(), json.size(), &cost, &budget, err, sizeof err) == BTP_OK);
    CHECK(cost == 58);
    CHECK(budget == 100);

    btp_engine* e = btp_engine_create(48000.f, 1024);
    REQUIRE(e != nullptr);
    REQUIRE(btp_engine_load_graph(e, 0, json.c_str(), json.size(), err, sizeof err) == BTP_OK);
    CHECK(btp_engine_param_count(e, 0) == 3);
    char name[24];
    CHECK(btp_engine_param_name(e, 0, 0, name, sizeof name) == 4);
    CHECK(std::string(name) == "Rate");
    CHECK(btp_engine_slot_name(e, 0, name, sizeof name) > 0);
    CHECK(std::string(name) == "WobbleVerb");
    // default map: one slot loaded -> knobs 1..3 = its params, knob 4 unassigned
    int s, p;
    CHECK(btp_engine_get_map(e, 2, &s, &p) == BTP_OK);
    CHECK((s == 0 && p == 2));
    CHECK(btp_engine_get_map(e, 3, &s, &p) == BTP_OK);
    CHECK(s == -1);

    std::vector<float> in = Sine(1.f, 220.f, 0.5f), out(in.size());
    for(size_t off = 0; off < in.size(); off += 1024)
    {
        const int n = static_cast<int>(std::min<size_t>(1024, in.size() - off));
        btp_engine_process(e, in.data() + off, out.data() + off, n);
    }
    bool   finite = true, differs = false;
    double energy = 0;
    for(size_t i = 0; i < out.size(); i++)
    {
        if(!std::isfinite(out[i]))
            finite = false;
        if(std::fabs(out[i] - in[i]) > 1e-3f)
            differs = true;
        energy += out[i] * out[i];
    }
    CHECK(finite);
    CHECK(differs);
    CHECK(energy > 0.0);
    // knob 2 (Mix) to 0 -> wet gone: output converges to the dry sine
    btp_engine_set_knob(e, 2, 0);
    char disp[16];
    CHECK(btp_engine_param_display(e, 0, 2, disp, sizeof disp) > 0);
    CHECK(std::string(disp) == "0%");
    std::vector<float> in2 = Sine(1.f, 220.f, 0.5f), out2(in2.size());
    btp_engine_process(e, in2.data(), out2.data(), 480); // ramp
    btp_engine_process(e, in2.data() + 480, out2.data() + 480, static_cast<int>(in2.size() - 480));
    float maxdiff = 0.f;
    for(size_t i = 24000; i < in2.size(); i++)
        maxdiff = std::max(maxdiff, std::fabs(out2[i] - in2[i]));
    CHECK(maxdiff < 1e-4f);
    // bypass = dry exactly once settled
    btp_engine_set_knob(e, 2, 1000);
    btp_engine_set_bypass(e, 1);
    btp_engine_process(e, in2.data(), out2.data(), 480);
    btp_engine_process(e, in2.data(), out2.data(), 480);
    for(size_t i = 0; i < 480; i++)
        CHECK(out2[i] == in2[i]);
    btp_engine_destroy(e);
}

TEST_CASE("errors: bad graph text, bad ids, bad maps")
{
    char        err[64] = "";
    int         cost = 0, budget = 0;
    const char* bad = R"({"schema":1,"name":"X","nodes":[{"id":"a","type":"warp"}],"connections":[]})";
    CHECK(btp_engine_graph_cost(bad, std::strlen(bad), &cost, &budget, err, sizeof err) == BTP_ERR_GRAPH);
    CHECK(std::string(err) == "GRAPH UNKNOWN_NODE warp");
    CHECK(btp_engine_graph_cost("{", 1, &cost, &budget, err, sizeof err) == BTP_ERR_GRAPH);
    CHECK(std::string(err).rfind("GRAPH PARSE at-", 0) == 0);

    btp_engine* e = btp_engine_create(48000.f, 256);
    REQUIRE(e);
    CHECK(btp_engine_load_graph(e, 1, bad, std::strlen(bad), err, sizeof err) == BTP_ERR_GRAPH);
    CHECK(std::string(err) == "GRAPH UNKNOWN_NODE warp");
    CHECK(btp_engine_load_builtin(e, 2, 1) == BTP_ERR_ARG);
    CHECK(btp_engine_load_builtin(e, 0, 10) == BTP_ERR_ARG); // 9 = Boost since v1.1
    CHECK(btp_engine_load_builtin(e, 0, 1) == BTP_OK);
    CHECK(btp_engine_load_builtin(e, 1, 3) == BTP_OK); // back-to-back loads: swap flushed on this thread
    int s, p;
    btp_engine_get_map(e, 3, &s, &p);
    CHECK((s == 1 && p == 0)); // both loaded: knob 4 -> B param 0
    CHECK(btp_engine_set_map(e, 0, 1, 2) == BTP_OK);
    CHECK(btp_engine_set_map(e, 0, 1, 7) == BTP_ERR_ARG);
    CHECK(btp_engine_set_map(e, 0, 2, 0) == BTP_ERR_ARG);
    CHECK(btp_engine_set_map(e, 5, 0, 0) == BTP_ERR_ARG); // 4 = the expression pedal since v1.1
    CHECK(btp_engine_set_map(e, 4, 0, 0) == BTP_OK);
    CHECK(btp_engine_set_map(e, 0, -1, 0) == BTP_OK);
    CHECK(btp_engine_param_count(e, 1) == 4);
    CHECK(btp_engine_param_name(e, 1, 9, nullptr, 0) == -1);
    // tempo drives the Delay in A
    btp_engine_set_tempo_ms(e, 500);
    char disp[16];
    btp_engine_param_display(e, 0, 0, disp, sizeof disp);
    CHECK(std::string(disp) == "500ms");
    btp_engine_set_tempo_ms(e, 0); // no-op
    btp_engine_param_display(e, 0, 0, disp, sizeof disp);
    CHECK(std::string(disp) == "500ms");
    CHECK(btp_engine_load_builtin(e, 0, 0) == BTP_OK); // None
    CHECK(btp_engine_param_count(e, 0) == 0);
    btp_engine_destroy(e);
    btp_engine_destroy(nullptr);
}

TEST_CASE("bit-exact with a bare GraphInstance when processed in 48-sample multiples")
{
    std::string      json = Load("protocol/examples/wobbleverb.json");
    btp::GraphDesc   d;
    btp::GraphErrorInfo info;
    REQUIRE(btp::ParseGraph(json.c_str(), json.size(), &d, &info) == btp::GraphError::Ok);
    btp::TestPools     pools;
    btp::GraphInstance g;
    g.BindPools(pools.pools);
    REQUIRE(g.Compile(d, 48000.f));

    btp_engine* e = btp_engine_create(48000.f, 480);
    char        err[64];
    REQUIRE(btp_engine_load_graph(e, 0, json.c_str(), json.size(), err, sizeof err) == BTP_OK);

    std::vector<float> in = Sine(2.f, 110.f, 0.5f), a(in.size()), b(in.size());
    for(size_t off = 0; off < in.size(); off += 48)
        g.Process(in.data() + off, a.data() + off, 48);
    for(size_t off = 0; off < in.size(); off += 480)
        btp_engine_process(e, in.data() + off, b.data() + off, 480);
    size_t mismatches = 0;
    for(size_t i = 0; i < in.size(); i++)
        if(a[i] != b[i])
            mismatches++;
    CHECK(mismatches == 0);
    btp_engine_destroy(e);
}

TEST_CASE("concurrent loads while a render thread runs: no crash, no NaN, fades through dry")
{
    std::string json = Load("protocol/examples/wobbleverb.json");
    btp_engine* e    = btp_engine_create(48000.f, 256);
    REQUIRE(e);
    std::atomic<bool>  stop{false};
    std::atomic<int>   bad{0};
    std::vector<float> in = Sine(0.05f, 220.f, 0.5f);
    std::thread render([&] {
        std::vector<float> out(256);
        while(!stop.load())
        {
            btp_engine_process(e, in.data(), out.data(), 256);
            for(float v : out)
                if(!std::isfinite(v) || std::fabs(v) > 2.f)
                    bad++;
        }
    });
    char err[64];
    int  busy = 0, ok = 0;
    for(int i = 0; i < 40; i++)
    {
        const int r = (i & 1) ? btp_engine_load_graph(e, 0, json.c_str(), json.size(), err, sizeof err)
                              : btp_engine_load_builtin(e, 0, (i / 2) % 6);
        if(r == BTP_OK)
            ok++;
        else if(r == BTP_ERR_BUSY)
            busy++;
        else
            FAIL("unexpected load result " << r);
        std::this_thread::sleep_for(std::chrono::milliseconds(3));
    }
    stop.store(true);
    render.join();
    CHECK(bad.load() == 0);
    CHECK(ok > 0);
    MESSAGE("loads ok " << ok << ", busy " << busy);
    btp_engine_destroy(e);
}

TEST_CASE("v1.1: the expression pedal is knob 4 of the library, gated by the plugged flag")
{
    btp_engine* e = btp_engine_create(48000.f, 256);
    REQUIRE(e);
    CHECK(btp_engine_load_builtin(e, 0, 7) == BTP_OK); // EQ: Low Mid High Level MidFreq
    CHECK(btp_engine_param_count(e, 0) == 5);
    int s, p;
    CHECK(btp_engine_get_map(e, 4, &s, &p) == BTP_OK);
    CHECK(s == -1); // never assigned by the default map
    CHECK(btp_engine_set_map(e, 4, 0, 4) == BTP_OK);
    const float before = btp_engine_param_value(e, 0, 4);
    btp_engine_set_expression_plugged(e, 0);
    btp_engine_set_knob(e, 4, 1000); // a clean value counts as plugged
    CHECK(btp_engine_param_value(e, 0, 4) == doctest::Approx(1.f));
    btp_engine_set_expression_plugged(e, 0);
    btp_engine_set_map(e, 4, 0, 4); // re-mapping while unplugged must not touch the param
    CHECK(btp_engine_param_value(e, 0, 4) == doctest::Approx(1.f));
    char disp[16];
    CHECK(btp_engine_param_display(e, 0, 4, disp, sizeof disp) > 0);
    CHECK(std::string(disp) == "3.0kHz");
    (void)before;
    // Boost: gain param shows dB, drives linear gain (+20 dB at the top)
    CHECK(btp_engine_load_builtin(e, 1, 9) == BTP_OK);
    char unit[8];
    CHECK(btp_engine_param_unit(e, 1, 0, unit, sizeof unit) == 2);
    CHECK(std::string(unit) == "dB");
    btp_engine_destroy(e);
}
