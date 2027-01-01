// Replays every vector in protocol/vectors.json against the real Pedal, plus
// behaviours vectors cannot express (throttling, click-free swaps, modes,
// tap averaging, persistence round trip).
#include "doctest.h"
#include "controls_logic.h"
#include "pedal.h"
#include "line_buffer.h"
#include "mini_json.h"
#include "test_util.h"
#include <cmath>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

using namespace btp;

TEST_SUITE_BEGIN("protocol");

namespace
{
struct Collect : LineSink
{
    std::string out;
    void        Write(const char* t, size_t n) override { out.append(t, n); }
};

struct PedalPools
{
    TestPools   sets[kNumSlots][2];
    EnginePools pools[kNumSlots][2];
    PedalPools()
    {
        for(int s = 0; s < kNumSlots; s++)
            for(int k = 0; k < 2; k++)
                pools[s][k] = sets[s][k].pools;
    }
};

// A pedal in factory state with a simulated audio thread.
struct Rig
{
    RamGraphStore store;
    EffectBank    bank;
    Collect       sink;
    PedalPools    pools;
    Pedal         pedal;
    uint32_t      now_ms = 1000;
    float         knob_raw[kMaxKnobs] = {0.5f, 0.5f, 0.5f, 0.5f};

    Rig() : pedal(bank, sink)
    {
        REQUIRE(bank.Init(&store));
        pedal.Init(pools.pools, kSampleRate, PedalSettings::Factory());
        Line("EV LINK 1");
        pedal.UpdateKnobs(knob_raw);
        pedal.UpdateKnobs(knob_raw);
        sink.out.clear();
    }
    void Line(const std::string& l) { pedal.HandleLine(l.c_str(), l.size()); }
    // Run the audio callback for `ms` milliseconds of silence (1 block = 1 ms).
    Stats Audio(int ms, float (*gen)(size_t) = nullptr)
    {
        Stats st;
        float in[kBlock], out[kBlock];
        for(int b = 0; b < ms; b++)
        {
            for(size_t i = 0; i < kBlock; i++)
                in[i] = gen ? gen(b * kBlock + i) : 0.f;
            pedal.ProcessAudio(in, out, kBlock);
            for(size_t i = 0; i < kBlock; i++)
                st.Add(out[i]);
            now_ms++;
            pedal.Tick(now_ms);
        }
        return st;
    }
    std::string Take()
    {
        std::string s = sink.out;
        sink.out.clear();
        return s;
    }
};

mj::Value LoadVectors()
{
    std::ifstream f(std::string(BTP_REPO_ROOT) + "/protocol/vectors.json");
    REQUIRE(f.good());
    std::stringstream ss;
    ss << f.rdbuf();
    std::string s = ss.str();
    mj::Value   v;
    mj::Parser  p(s);
    REQUIRE(p.Parse(v));
    return v;
}

void DoUpload(Rig& rig, const mj::Value& ex, int id)
{
    const mj::Value& lines = ex["lines"];
    for(size_t i = 0; i < lines.Size(); i++)
    {
        std::string l = lines[i].Str();
        if(i == 0) // "UPLOAD 100 Name bytes" -> requested id
        {
            size_t p1 = l.find(' '), p2 = l.find(' ', p1 + 1);
            l         = "UPLOAD " + std::to_string(id) + l.substr(p2);
        }
        rig.Line(l);
    }
}
} // namespace

TEST_CASE("every request vector replays against the real parser")
{
    mj::Value        v    = LoadVectors();
    const mj::Value& reqs = v["requests"];
    REQUIRE(reqs.Size() > 50);
    int checked = 0;
    for(size_t i = 0; i < reqs.Size(); i++)
    {
        const mj::Value& r = reqs[i];
        std::string      name = r["name"].Str();
        CAPTURE(name);
        Rig rig;
        if(r.Has("link"))
            rig.Line(std::string("EV LINK ") + (r["link"].Num() != 0 ? "1" : "0"));
        const mj::Value& setup = r["setup"];
        for(size_t k = 0; k < setup.Size(); k++)
        {
            std::string l = setup[k].Str();
            if(l.rfind("@upload ", 0) == 0)
                DoUpload(rig, v["upload_example"], std::atoi(l.c_str() + 8));
            else
                rig.Line(l);
            if(!r["no_audio_after_setup"].Bool(false))
                rig.Audio(30);
        }
        if(r.Has("knobs"))
        {
            for(int k = 0; k < kKnobCount; k++)
                rig.knob_raw[k] = static_cast<float>(r["knobs"][k].Num()) / 1000.f;
            for(int n = 0; n < 200; n++)
                rig.pedal.UpdateKnobs(rig.knob_raw);
        }
        if(r.Has("exp"))
            rig.pedal.SetExpression(static_cast<int>(r["exp"].Num()));
        rig.Take();
        std::string in = r["in"].Str();
        REQUIRE(!in.empty());
        REQUIRE(in.back() == '\n');
        in.pop_back();
        rig.Line(in);
        std::string expected = r["out"].Str();
        for(size_t e = 0; e < r["events"].Size(); e++)
            expected += r["events"][e].Str();
        std::string got = rig.Take();
        CHECK(got == expected);
        // Every emitted line respects the frame.
        size_t start = 0;
        while(start < got.size())
        {
            size_t nl = got.find('\n', start);
            REQUIRE(nl != std::string::npos);
            CHECK(nl - start + 1 <= kMaxLine);
            start = nl + 1;
        }
        checked++;
    }
    MESSAGE("replayed " << checked << " request vectors");
}

TEST_CASE("the upload example round-trips exactly as documented")
{
    mj::Value        v  = LoadVectors();
    const mj::Value& ex = v["upload_example"];
    Rig              rig;
    for(size_t i = 0; i < ex["lines"].Size(); i++)
    {
        rig.Line(ex["lines"][i].Str());
        CHECK(rig.Take() == ex["expected"][i].Str() + "\n");
    }
    rig.Line("GRAPH? 100");
    CHECK(rig.Take() == "GRAPH 100 " + std::to_string(static_cast<int>(ex["bytes"].Num())) + " " + ex["crc32"].Str() + "\n");
    // and it runs: load into B behind the factory Delay, play noise
    rig.Line("FX 1 100");
    rig.Take();
    Stats s = rig.Audio(500, [](size_t i) { return std::sin(i * 0.05f) * 0.5f; });
    CHECK(s.finite);
    CHECK(s.peak > 0.1f);
    CHECK(s.peak < 2.f);
}

TEST_CASE("framing vectors: split packets, CRLF, empty and over-long lines")
{
    mj::Value        v  = LoadVectors();
    const mj::Value& fr = v["framing"];
    for(size_t i = 0; i < fr.Size(); i++)
    {
        std::string name = fr[i]["name"].Str();
        CAPTURE(name);
        Rig        rig;
        LineBuffer lb;
        for(size_t c = 0; c < fr[i]["chunks"].Size(); c++)
        {
            std::string chunk = fr[i]["chunks"][c].Str();
            for(char ch : chunk)
            {
                switch(lb.Push(static_cast<uint8_t>(ch)))
                {
                    case LineBuffer::Result::Line: rig.pedal.HandleLine(lb.Line(), lb.Length()); break;
                    case LineBuffer::Result::TooLong: rig.pedal.HandleLineTooLong(); break;
                    default: break;
                }
            }
        }
        CHECK(rig.Take() == fr[i]["out"].Str());
    }
}

TEST_CASE("EV KNOB is throttled to 20/s, carries the latest value, and is gated by the link")
{
    Rig rig;
    // Sweep knob 1 continuously for 1 s while ticking at 1 kHz.
    int events = 0;
    for(int ms = 0; ms < 1000; ms++)
    {
        rig.knob_raw[0] = ms / 1000.f;
        rig.pedal.UpdateKnobs(rig.knob_raw);
        rig.Audio(1);
        std::string out = rig.Take();
        if(!out.empty())
        {
            CHECK(out.rfind("EV KNOB 1 ", 0) == 0);
            events++;
        }
    }
    CHECK(events <= 20);
    CHECK(events >= 15);
    // After the knob stops, the final position is still delivered.
    for(int n = 0; n < 100; n++)
        rig.pedal.UpdateKnobs(rig.knob_raw);
    rig.Audio(100);
    std::string tail = rig.Take();
    CHECK(tail.find("EV KNOB 1 999\n") != std::string::npos);
    CHECK(rig.pedal.Knobs().Value(0) == 999);

    // Two knobs moving: both get events, total rate still <= 20/s.
    events = 0;
    for(int ms = 0; ms < 1000; ms++)
    {
        rig.knob_raw[1] = ms / 1000.f;
        rig.knob_raw[2] = 1.f - ms / 1000.f;
        rig.pedal.UpdateKnobs(rig.knob_raw);
        rig.Audio(1);
        std::string out = rig.Take();
        if(!out.empty())
            events++;
    }
    CHECK(events <= 20);

    // No phone: nothing is sent.
    rig.Line("EV LINK 0");
    rig.Take();
    for(int ms = 0; ms < 500; ms++)
    {
        rig.knob_raw[0] = 1.f - ms / 500.f;
        rig.pedal.UpdateKnobs(rig.knob_raw);
        rig.Audio(1);
    }
    CHECK(rig.Take().empty());
    // but KNOBS? still answers with live values
    rig.Line("KNOBS?");
    CHECK(rig.Take().rfind("KN ", 0) == 0);
}

TEST_CASE("switching a slot's effect is click-free (fade through dry)")
{
    Rig rig;
    rig.Line("FX 0 4"); // overdrive: a loud, obviously different signal
    rig.Take();
    rig.Audio(100, [](size_t i) { return 0.5f * std::sin(i * 0.1f); });
    // Capture audio across a switch to Reverb while playing a steady tone.
    std::vector<float> cap;
    float              in[kBlock], out[kBlock];
    size_t             pos = 0;
    auto               run = [&](int blocks) {
        for(int b = 0; b < blocks; b++)
        {
            for(size_t i = 0; i < kBlock; i++)
                in[i] = 0.5f * std::sin((pos + i) * 0.1f);
            rig.pedal.ProcessAudio(in, out, kBlock);
            cap.insert(cap.end(), out, out + kBlock);
            pos += kBlock;
        }
    };
    run(20);
    rig.Line("FX 0 3");
    CHECK(rig.Take().rfind("OK FX 0 3\n", 0) == 0);
    run(40);
    CHECK(rig.pedal.SlotFx(0) == 3);
    float max_step = 0.f;
    for(size_t i = 1; i < cap.size(); i++)
        max_step = std::max(max_step, std::fabs(cap[i] - cap[i - 1]));
    // The tone itself moves at most 0.05/sample; a hard cut from a clipped
    // overdrive to a reverb would jump by ~0.5. 5 ms fades keep it near the
    // signal's own slew.
    CHECK(max_step < 0.12f);
    // The swap really happened on the audio thread.
    rig.Line("FX?");
    CHECK(rig.Take() == "FX 3 0\n");
}

TEST_CASE("global bypass and slot on/off are ramped, not stepped")
{
    Rig rig;
    rig.Line("FX 0 4");
    rig.Take();
    rig.Audio(100, [](size_t i) { return 0.5f * std::sin(i * 0.1f); });
    std::vector<float> cap;
    float              in[kBlock], out[kBlock];
    size_t             pos = 0;
    auto               run = [&](int blocks) {
        for(int b = 0; b < blocks; b++)
        {
            for(size_t i = 0; i < kBlock; i++)
                in[i] = 0.5f * std::sin((pos + i) * 0.1f);
            rig.pedal.ProcessAudio(in, out, kBlock);
            cap.insert(cap.end(), out, out + kBlock);
            pos += kBlock;
        }
    };
    run(10);
    rig.Line("BYP 1");
    run(20);
    rig.Line("BYP 0");
    run(20);
    rig.Line("ON 0 0");
    run(20);
    rig.Line("ON 0 1");
    run(20);
    float max_step = 0.f;
    for(size_t i = 1; i < cap.size(); i++)
        max_step = std::max(max_step, std::fabs(cap[i] - cap[i - 1]));
    CHECK(max_step < 0.12f);
    // Bypassed output equals the input exactly once the ramp is done.
    rig.Line("BYP 1");
    rig.Take();
    run(10);
    cap.clear();
    run(5);
    pos -= 5 * kBlock;
    for(size_t i = 0; i < cap.size(); i++)
        CHECK(cap[i] == doctest::Approx(0.5f * std::sin((pos + i) * 0.1f)).epsilon(1e-5));
}

TEST_CASE("footswitch semantics follow the mode")
{
    Rig rig;
    // BYPASS_TAP: left toggles bypass
    rig.pedal.FootLeft(rig.now_ms);
    CHECK(rig.Take() == "EV BYP 1\n");
    CHECK(rig.pedal.Bypassed());
    CHECK_FALSE(rig.pedal.LedLeft());
    rig.pedal.FootLeft(rig.now_ms);
    CHECK(rig.Take() == "EV BYP 0\n");
    CHECK(rig.pedal.LedLeft());
    // right taps: three taps 500 ms apart -> tempo 500 after the second tap
    rig.pedal.FootRight(10000);
    CHECK(rig.Take().empty());
    rig.pedal.FootRight(10500);
    CHECK(rig.Take() == "EV TAP 500\n");
    rig.pedal.FootRight(11000);
    CHECK(rig.Take() == "EV TAP 500\n");
    // average of the last three: 500, 500, 560 -> 520
    rig.pedal.FootRight(11560);
    CHECK(rig.Take() == "EV TAP 520\n");
    // a tap after the 2 s timeout starts over (no event)
    rig.pedal.FootRight(20000);
    CHECK(rig.Take().empty());
    // right LED blinks at tempo in BYPASS_TAP
    CHECK(rig.pedal.TempoMs() == doctest::Approx(520.f));
    CHECK(rig.pedal.LedRight(0));
    CHECK_FALSE(rig.pedal.LedRight(260));
    // hold right toggles slot B
    rig.pedal.FootRightHold(rig.now_ms);
    CHECK(rig.Take() == "EV ON 1 0\n");
    CHECK_FALSE(rig.pedal.SlotOn(1));
    // hold left = tuner placeholder; next left press exits it without toggling
    rig.pedal.FootLeftHold(rig.now_ms);
    CHECK(rig.pedal.TunerMode());
    rig.pedal.FootLeft(rig.now_ms);
    CHECK_FALSE(rig.pedal.TunerMode());
    CHECK(rig.Take().empty());
    CHECK_FALSE(rig.pedal.Bypassed());

    // AB mode: left = A, right = B, bypass forced off
    rig.Line("BYP 1");
    rig.Line("SWMODE AB");
    CHECK(rig.Take() == "OK BYP 1\nEV BYP 1\nOK SWMODE AB\nEV SWMODE AB\nEV BYP 0\n");
    rig.pedal.FootLeft(rig.now_ms);
    CHECK(rig.Take() == "EV ON 0 0\n");
    CHECK_FALSE(rig.pedal.LedLeft());
    rig.pedal.FootRight(rig.now_ms);
    CHECK(rig.Take() == "EV ON 1 1\n");
    CHECK(rig.pedal.LedRight(rig.now_ms));
    // tempo in AB comes from Tap() (encoder / ext switch)
    rig.pedal.Tap(30000);
    rig.pedal.Tap(30400);
    CHECK(rig.Take() == "EV TAP 400\n");
    // the Delay in A follows the tempo
    CHECK(rig.pedal.Ctl(0)->ParamAt(0).ToDisplay(rig.pedal.Ctl(0)->GetParam(0)) == doctest::Approx(400.f));
}

TEST_CASE("knob positions drive the mapped parameters, no soft takeover")
{
    Rig rig;
    rig.knob_raw[0] = 0.25f;
    for(int n = 0; n < 100; n++)
        rig.pedal.UpdateKnobs(rig.knob_raw);
    CHECK(rig.pedal.Ctl(0)->GetParam(0) == doctest::Approx(0.25f));
    // Remap knob 1 to Mix: Mix jumps to the knob's position immediately.
    rig.Line("MAP 1 0 2");
    CHECK(rig.pedal.Ctl(0)->GetParam(2) == doctest::Approx(0.25f));
    // Load Reverb into B: knob 4 (0.5) now drives B Size.
    rig.Line("FX 1 3");
    rig.Audio(30);
    CHECK(rig.pedal.Ctl(1)->GetParam(0) == doctest::Approx(0.5f));
    // A tempo overrides the Time param until the knob moves again.
    rig.Line("TEMPO 1000");
    CHECK(rig.pedal.Ctl(0)->ParamAt(0).ToDisplay(rig.pedal.Ctl(0)->GetParam(0)) == doctest::Approx(1000.f));
}

TEST_CASE("settings survive a power cycle (Settings -> Init)")
{
    PedalSettings saved;
    {
        Rig rig;
        rig.Line("FX 1 5");
        rig.Audio(30);
        rig.Line("ON 1 0");
        rig.Line("TEMPO 750");
        rig.Line("MAP 2 1 1");
        rig.Line("SWMODE AB");
        rig.Take();
        // save fires 2 s after the last change
        CHECK_FALSE(rig.pedal.PollSave(rig.now_ms + 100, &saved));
        CHECK(rig.pedal.PollSave(rig.now_ms + 2100, &saved));
        CHECK_FALSE(rig.pedal.PollSave(rig.now_ms + 2200, &saved)); // only once
        CHECK(saved.fx[1] == 5);
        CHECK(saved.on[1] == 0);
        CHECK(saved.tempo_ms == 750);
        CHECK(saved.swmode == 1);
        CHECK(saved.map[1].slot == 1);
        CHECK(saved.map[1].param == 1);
    }
    RamGraphStore store;
    EffectBank    bank;
    REQUIRE(bank.Init(&store));
    Collect    sink;
    PedalPools pools;
    Pedal      pedal(bank, sink);
    pedal.Init(pools.pools, kSampleRate, saved);
    pedal.HandleLine("STATE?", 6);
    CHECK(sink.out == "ST 1 1 5 0 0 AB 750 0:0 1:1 0:2 1:0\n");
    // A persisted map entry that no longer fits is dropped, not applied blindly.
    saved.map[0] = KnobMap{1, 3}; // Chorus has 4 params: valid
    saved.map[3] = KnobMap{0, 9}; // invalid index
    Pedal pedal2(bank, sink);
    pedal2.Init(pools.pools, kSampleRate, saved);
    sink.out.clear();
    pedal2.HandleLine("MAP?", 4);
    CHECK(sink.out == "MAPS 1:3 1:1 0:2 -\n");
}

TEST_CASE("Reverb + Delay in the chain at once run within one block budget on the host")
{
    Rig rig;
    rig.Line("FX 1 3"); // Delay (A) -> Reverb (B)
    rig.Audio(30);
    rig.Take();
    Stats s = rig.Audio(2000, [](size_t i) { return 0.3f * std::sin(i * 0.07f); });
    CHECK(s.finite);
    CHECK(s.peak < 1.5f);
}

TEST_CASE("expression pedal over the protocol: MAP 5, EV KNOB 5, EV EXP, EXP?, KNOBS?, STATE?")
{
    Rig rig;
    // Nothing plugged: KNOBS? ends with 0, EXP? says unplugged, MAP?/STATE? have four tokens.
    rig.Line("KNOBS?");
    CHECK(rig.Take() == "KN 500 500 500 500 0\n");
    rig.Line("EXP?");
    CHECK(rig.Take() == "EXP 0 0 -\n");
    rig.Line("MAP?");
    CHECK(rig.Take() == "MAPS 0:0 0:1 0:2 0:3\n");
    // Map knob 5 to A Mix: accepted, reported; the fifth token now appears.
    rig.Line("MAP 5 0 2");
    CHECK(rig.Take() == "OK MAP 5 0:2\nEV MAP 5 0:2\n");
    rig.Line("MAP?");
    CHECK(rig.Take() == "MAPS 0:0 0:1 0:2 0:3 0:2\n");
    rig.Line("STATE?");
    CHECK(rig.Take() == "ST 1 1 0 1 0 BYPASS_TAP 0 0:0 0:1 0:2 0:3 0:2\n");
    const float mix_before = rig.pedal.Ctl(0)->GetParam(2);
    // Plug in (jack logic feeds raw ratio + plugged): EV EXP 1, then values.
    rig.pedal.UpdateExpression(0.3f, true);
    rig.Audio(60);
    std::string out = rig.Take();
    CHECK(out.find("EV EXP 1\n") == 0);
    CHECK(out.find("EV KNOB 5 300\n") != std::string::npos);
    CHECK(rig.pedal.Ctl(0)->GetParam(2) == doctest::Approx(0.3f));
    rig.Line("KNOBS?");
    CHECK(rig.Take() == "KN 500 500 500 500 300\n");
    rig.Line("EXP?");
    CHECK(rig.Take() == "EXP 1 300 0:2\n");
    // Sweep: throttled like the other knobs, latest value wins.
    int events = 0;
    for(int ms = 0; ms < 500; ms++)
    {
        rig.pedal.UpdateExpression(0.3f + 0.7f * ms / 500.f, true);
        rig.Audio(1);
        std::string o = rig.Take();
        if(!o.empty())
        {
            CHECK(o.rfind("EV KNOB 5 ", 0) == 0);
            events++;
        }
    }
    CHECK(events <= 11);
    CHECK(events >= 5);
    // Unplug: EV EXP 0, the parameter stays where the pedal left it, KNOBS? shows 0.
    rig.pedal.UpdateExpression(1.f, false);
    rig.Audio(60);
    out = rig.Take();
    CHECK(out.find("EV EXP 0\n") != std::string::npos);
    CHECK(rig.pedal.Ctl(0)->GetParam(2) > 0.9f);
    rig.Line("KNOBS?");
    CHECK(rig.Take() == "KN 500 500 500 500 0\n");
    rig.Line("EXP?");
    CHECK(rig.Take() == "EXP 0 0 0:2\n");
    // FX resets the default map and, because knob 5 was assigned, reports EV MAP 5 -.
    rig.Line("FX 1 3");
    out = rig.Take();
    CHECK(out == "OK FX 1 3\nEV FX 1 3\nEV MAP 1 0:0\nEV MAP 2 0:1\nEV MAP 3 0:2\nEV MAP 4 1:0\nEV MAP 5 -\n");
    rig.Audio(30);
    rig.Take();
    rig.Line("FX 1 0"); // knob 5 unassigned already: no EV MAP 5 line
    out = rig.Take();
    CHECK(out.find("EV MAP 5") == std::string::npos);
    // Unassign / bad knob numbers
    rig.Line("MAP 5 -");
    CHECK(rig.Take() == "OK MAP 5 -\nEV MAP 5 -\n");
    rig.Line("MAP 6 0 0");
    CHECK(rig.Take() == "ERR BADARG knob-must-be-1-to-5\n");
    (void)mix_before;
}

TEST_CASE("expression map survives a power cycle and a 5-param effect exposes its fifth param to it")
{
    Rig rig;
    rig.Line("FX 0 7"); // EQ: Low Mid High Level MidFreq
    rig.Audio(30);
    rig.Line("MAP 5 0 4");
    rig.Take();
    PedalSettings s = rig.pedal.Settings();
    CHECK((s.map[kExpKnob].slot == 0 && s.map[kExpKnob].param == 4));
    Rig again;
    again.pedal.Init(again.pools.pools, kSampleRate, s);
    CHECK(again.pedal.Knobs().MapOf(kExpKnob).param == 4);
    again.pedal.SetExpression(1000);
    CHECK(again.pedal.Ctl(0)->GetParam(4) == 1.f);
    CHECK(again.pedal.Ctl(0)->ParamAt(4).ToDisplay(1.f) == doctest::Approx(3000.f));
}

TEST_CASE("jack plug detection (ControlsLogic): empty jack is not toe-down, pedals are, TS plug is a switch")
{
    Rig rig;
    Ui  ui(rig.pedal);
    ControlsLogic cl;
    ControlsLogic::Inputs in{};
    auto tick = [&](float tip, float ring, int ms) {
        in.exp_tip  = tip;
        in.exp_ring = ring;
        for(int i = 0; i < ms; i++)
        {
            rig.now_ms++;
            cl.Tick(in, rig.now_ms, rig.pedal, ui);
        }
    };
    rig.Line("MAP 5 0 2");
    rig.Take();
    const float mix0 = rig.pedal.Ctl(0)->GetParam(2);
    tick(1.f, 1.f, 200); // empty jack: both at the rail
    CHECK_FALSE(rig.pedal.ExpressionPlugged());
    CHECK(rig.pedal.Expression() == 0);
    CHECK(rig.pedal.Ctl(0)->GetParam(2) == mix0); // not driven to toe-down
    tick(0.909f * 0.5f, 0.909f, 300); // 10 k pedal at half travel
    CHECK(rig.pedal.ExpressionPlugged());
    CHECK(rig.pedal.Expression() >= 497);
    CHECK(rig.pedal.Expression() <= 503);
    tick(0.909f, 0.909f, 1500); // toe-down on a 10 k pedal: ring still loaded -> stays plugged
    CHECK(rig.pedal.ExpressionPlugged());
    CHECK(rig.pedal.Expression() == 1000);
    tick(1.f, 1.f, 500); // pulled out: after 1 s it is gone
    CHECK(rig.pedal.ExpressionPlugged());
    tick(1.f, 1.f, 600);
    CHECK_FALSE(rig.pedal.ExpressionPlugged());
    CHECK(rig.pedal.Ctl(0)->GetParam(2) == 1.f); // last value stays
    tick(0.99f * 0.2f, 0.99f, 300); // 100 k pedal: ring barely loaded, but the wiper is off the toe stop
    CHECK(rig.pedal.ExpressionPlugged());
    CHECK(rig.pedal.Expression() >= 197);
    CHECK(rig.pedal.Expression() <= 203);
    rig.Take();
    tick(0.f, 0.f, 50); // TS plug, switch pressed: tap, not expression
    CHECK_FALSE(rig.pedal.ExpressionPlugged());
    tick(1.f, 0.f, 50);
    tick(0.f, 0.f, 50);
    tick(1.f, 0.f, 50);
    CHECK(rig.Take().find("EV TAP ") != std::string::npos);
}

TEST_SUITE_END();
