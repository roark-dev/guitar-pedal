// Scenario tests: the virtual pedal runs in-process (its own threads), a
// client socket plays the phone. Replays the request vectors through the TCP
// path (bridge included) and a multi-step bring-up scenario.
#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include "doctest.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

#include <chrono>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#include "mini_json.h"
#include "virtual_pedal.h"

using namespace btp;

namespace
{
void SleepMs(int ms)
{
    std::this_thread::sleep_for(std::chrono::milliseconds(ms));
}

struct Client
{
    int fd = -1;
    ~Client() { Close(); }
    bool Connect(int port)
    {
        for(int attempt = 0; attempt < 50; attempt++)
        {
            fd = ::socket(AF_INET, SOCK_STREAM, 0);
            sockaddr_in a{};
            a.sin_family      = AF_INET;
            a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            a.sin_port        = htons(static_cast<uint16_t>(port));
            if(::connect(fd, reinterpret_cast<sockaddr*>(&a), sizeof a) == 0)
            {
                int one = 1;
                setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
                // The server refuses a second client with one line and closes;
                // right after a reconnect it may not have noticed the old
                // socket yet, so retry in that case.
                std::string greeting = Read(60);
                if(greeting.empty())
                    return true;
                Close();
            }
            else
                Close();
            SleepMs(20);
        }
        return false;
    }
    void Close()
    {
        if(fd >= 0)
            ::close(fd);
        fd = -1;
    }
    void Send(const std::string& s)
    {
        size_t off = 0;
        while(off < s.size())
        {
            ssize_t w = ::send(fd, s.data() + off, s.size() - off, 0);
            if(w <= 0)
                break;
            off += static_cast<size_t>(w);
        }
    }
    // Reads until no byte has arrived for quiet_ms (max total_ms).
    std::string Read(int quiet_ms, int total_ms = 2500)
    {
        std::string out;
        auto        start = std::chrono::steady_clock::now();
        while(true)
        {
            pollfd p{fd, POLLIN, 0};
            int    r = poll(&p, 1, quiet_ms);
            if(r > 0 && (p.revents & POLLIN))
            {
                char    buf[1024];
                ssize_t n = ::recv(fd, buf, sizeof buf, 0);
                if(n <= 0)
                    break;
                out.append(buf, static_cast<size_t>(n));
            }
            else
                break;
            if(std::chrono::steady_clock::now() - start > std::chrono::milliseconds(total_ms))
                break;
        }
        return out;
    }
    std::string Ask(const std::string& line, int quiet_ms = 70)
    {
        Send(line + "\n");
        return Read(quiet_ms);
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

// What the BLE side sees for a Seed3 reply (vectors are UART-side).
std::string ViaBridge(const std::string& in, const std::string& expected)
{
    if(in == "ESP?\n")
        return "ESP 0.1.0 -50\n";
    if(expected.rfind("VER ", 0) == 0)
        return expected.substr(0, expected.size() - 1) + " esp32 0.1.0\n";
    return expected;
}

struct Rig
{
    VirtualOptions opt;
    VirtualPedal*  vp = nullptr;
    std::string    dir;
    Rig()
    {
        dir = "/tmp/btpedal-virtual-test-" + std::to_string(getpid());
        opt.port         = 0; // ephemeral
        opt.state_dir    = dir;
        opt.factory      = true;
        opt.oled_png     = dir + "/oled.png";
        opt.use_stdin    = false;
        opt.diag         = false;
        opt.quiet        = true;
        vp               = new VirtualPedal(opt);
        REQUIRE(vp->Start());
    }
    ~Rig()
    {
        vp->Stop();
        delete vp;
    }
    void Factory()
    {
        vp->Command("factory");
        SleepMs(150);
    }
};
} // namespace

TEST_CASE("connect: silence until the phone talks; PING/PONG; VER augmented; ESP? answered by the bridge")
{
    Rig    rig;
    Client c;
    REQUIRE(c.Connect(rig.vp->Port()));
    CHECK(c.Read(80).empty()); // no hello line, like BLE
    CHECK(c.Ask("PING") == "PONG\n");
    CHECK(c.Ask("VER?") == "VER seed3 0.1.0 esp32 0.1.0\n");
    CHECK(c.Ask("ESP?") == "ESP 0.1.0 -50\n");
    CHECK(c.Ask("STATE?") == "ST 1 1 0 1 0 BYPASS_TAP 0 0:0 0:1 0:2 0:3\n");
    // split packets and CRLF are fine
    c.Send("PI");
    SleepMs(5);
    c.Send("NG\r\n");
    CHECK(c.Read(40) == "PONG\n");
    // a second client is refused with one line
    Client d;
    d.fd = ::socket(AF_INET, SOCK_STREAM, 0);
    sockaddr_in a{};
    a.sin_family      = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    a.sin_port        = htons(static_cast<uint16_t>(rig.vp->Port()));
    REQUIRE(::connect(d.fd, reinterpret_cast<sockaddr*>(&a), sizeof a) == 0);
    CHECK(d.Read(100) == "ERR BUSY another-client-is-connected\n");
    d.Close();
    CHECK(c.Ask("PING") == "PONG\n"); // first client unaffected
    // disconnect + reconnect works
    c.Close();
    SleepMs(30);
    Client e;
    REQUIRE(e.Connect(rig.vp->Port()));
    CHECK(e.Ask("PING") == "PONG\n");
}

TEST_CASE("request vectors replay through the TCP path (bridge + UART framing + pedal)")
{
    Rig              rig;
    mj::Value        v    = LoadVectors();
    const mj::Value& reqs = v["requests"];
    const mj::Value& ex   = v["upload_example"];
    int              replayed = 0, skipped = 0;
    for(size_t i = 0; i < reqs.Size(); i++)
    {
        const mj::Value& r    = reqs[i];
        std::string      name = r["name"].Str();
        CAPTURE(name);
        if(r["no_audio_after_setup"].Bool(false))
        {
            skipped++; // needs two commands inside one audio block: not reproducible with a real audio thread
            continue;
        }
        rig.Factory(); // power cycle to factory; the link is lost like on hardware...
        rig.vp->Command("exp unplug"); // vectors start with nothing in the jack (v1.1: reads 0, not toe-down)
        Client c;
        REQUIRE(c.Connect(rig.vp->Port())); // ...and comes back with the (re)connect
        c.Read(50);
        if(r.Has("link") && r["link"].Num() == 0)
        {
            // no vector uses link=0 today; a disconnected phone cannot send anyway
            skipped++;
            continue;
        }
        const mj::Value& setup = r["setup"];
        for(size_t k = 0; k < setup.Size(); k++)
        {
            std::string l = setup[k].Str();
            if(l.rfind("@upload ", 0) == 0)
            {
                const int        id    = std::atoi(l.c_str() + 8);
                const mj::Value& lines = ex["lines"];
                for(size_t j = 0; j < lines.Size(); j++)
                {
                    std::string ul = lines[j].Str();
                    if(j == 0)
                    {
                        size_t p1 = ul.find(' '), p2 = ul.find(' ', p1 + 1);
                        ul        = "UPLOAD " + std::to_string(id) + ul.substr(p2);
                    }
                    c.Send(ul + "\n");
                }
                c.Read(120);
            }
            else
                c.Ask(l, 70);
        }
        // The pots are physical: a factory reset does not move them. Put them
        // back to the vectors' 500 after a vector that turned them.
        static bool knobs_moved = false;
        if(r.Has("knobs"))
        {
            for(int k = 0; k < 4; k++)
                rig.vp->Command("knob " + std::to_string(k + 1) + " " + std::to_string(r["knobs"][k].Num() / 1000.0));
            SleepMs(400); // smoothing + settle-snap + EV KNOB flush
            knobs_moved = true;
        }
        else if(knobs_moved)
        {
            for(int k = 0; k < 4; k++)
                rig.vp->Command("knob " + std::to_string(k + 1) + " 0.5");
            SleepMs(400);
            knobs_moved = false;
        }
        if(r.Has("exp"))
        {
            // 'exp' = a pedal plugged in at that value: the jack seeds knob 5
            // at once and EV EXP 1 / EV KNOB 5 follow; drained below.
            rig.vp->Command("exp " + std::to_string(r["exp"].Num() / 1000.0));
            SleepMs(120);
        }
        c.Read(60);
        std::string in       = r["in"].Str();
        std::string expected = r["out"].Str();
        for(size_t e = 0; e < r["events"].Size(); e++)
            expected += r["events"][e].Str();
        expected = ViaBridge(in, expected);
        c.Send(in);
        std::string got = c.Read(80);
        CHECK(got == expected);
        replayed++;
    }
    MESSAGE("replayed " << replayed << " vectors over TCP, skipped " << skipped);
    CHECK(replayed >= 90);
}

TEST_CASE("bring-up scenario: effects, map, knobs, upload, slots, bypass, OLED, controls, power cycle")
{
    Rig    rig;
    Client c;
    REQUIRE(c.Connect(rig.vp->Port()));
    SleepMs(120); // first frame rendered
    const uint64_t frame0 = rig.vp->FrameHash();
    CHECK(rig.vp->CurrentScreen() == Screen::Home);

    // Load Reverb into B: reply, EV FX, four EV MAP
    CHECK(c.Ask("FX 1 3") == "OK FX 1 3\nEV FX 1 3\nEV MAP 1 0:0\nEV MAP 2 0:1\nEV MAP 3 0:2\nEV MAP 4 1:0\n");
    SleepMs(120);
    CHECK(rig.vp->FrameHash() != frame0); // Home shows B now

    // Map knob 1 to A Mix, then turn it: EV KNOB events (throttled), value lands exactly
    CHECK(c.Ask("MAP 1 0 2") == "OK MAP 1 0:2\nEV MAP 1 0:2\n");
    rig.vp->Command("knob 1 0.25");
    SleepMs(300);
    std::string ev = c.Read(30);
    CHECK(ev.find("EV KNOB 1 ") != std::string::npos);
    CHECK(ev.find("EV KNOB 1 250\n") != std::string::npos); // final position delivered
    CHECK(c.Ask("KNOBS?") == "KN 250 500 500 500 0\n"); // nothing plugged: tip = ring = pull-up -> "no expression", 0
    CHECK(c.Ask("EXP?") == "EXP 0 0 -\n");

    // Upload the spec example and load it into B
    mj::Value        v     = LoadVectors();
    const mj::Value& lines = v["upload_example"]["lines"];
    const mj::Value& exps  = v["upload_example"]["expected"];
    for(size_t j = 0; j < lines.Size(); j++)
        CHECK(c.Ask(lines[j].Str()) == exps[j].Str() + "\n");
    CHECK(c.Ask("FX 1 100") == "OK FX 1 100\nEV FX 1 100\nEV MAP 1 0:0\nEV MAP 2 0:1\nEV MAP 3 0:2\nEV MAP 4 1:0\n");
    CHECK(c.Ask("FX?") == "FX 1 100\n");
    CHECK(c.Ask("PARAMS 100") == "PRM 0 Rate Hz 0.1 8 log\nPRM 1 Depth ms 0 10 lin\nPRM 2 Mix % 0 100 lin\nEND\n");

    // Bypass from the phone and from the footswitch
    CHECK(c.Ask("BYP 1") == "OK BYP 1\nEV BYP 1\n");
    rig.vp->Command("fs1 press");
    SleepMs(150);
    CHECK(c.Read(30) == "EV BYP 0\n");
    // Tap tempo on the right switch: 3 taps 500 ms apart
    rig.vp->Command("fs2 press");
    SleepMs(500);
    rig.vp->Command("fs2 press");
    SleepMs(500);
    rig.vp->Command("fs2 press");
    SleepMs(150);
    std::string taps = c.Read(30);
    CHECK(taps.find("EV TAP ") != std::string::npos);
    CHECK(c.Ask("STATE?").rfind("ST 1 1 100 1 0 BYPASS_TAP 5", 0) == 0); // ~500 ms tempo
    // Hold right = toggle B
    rig.vp->Command("fs2 hold");
    SleepMs(1200);
    std::string hold = c.Read(30);
    CHECK(hold.find("EV ON 1 0\n") != std::string::npos);
    // Encoder: long push -> effect list page, push selects, idle returns home
    rig.vp->Command("enc hold");
    SleepMs(800);
    CHECK(rig.vp->CurrentScreen() == Screen::EffectList);
    rig.vp->Command("enc +2");
    rig.vp->Command("enc push");
    SleepMs(200);
    CHECK(rig.vp->CurrentScreen() == Screen::Home);
    std::string sel = c.Read(30);
    CHECK(sel.find("EV FX 0 3\n") != std::string::npos); // Delay(1) + 2 -> Reverb(3) in A
    // Expression pedal (v1.1: knob 5) and TS switch
    CHECK(c.Ask("MAP 5 0 2") == "OK MAP 5 0:2\nEV MAP 5 0:2\n"); // Reverb Mix on the pedal
    rig.vp->Command("exp 0.5");
    SleepMs(120);
    std::string plug = c.Read(30);
    CHECK(plug.find("EV EXP 1\n") == 0);
    CHECK(plug.find("EV KNOB 5 500\n") != std::string::npos);
    CHECK(c.Ask("KNOBS?") == "KN 250 500 500 500 500\n");
    CHECK(c.Ask("EXP?") == "EXP 1 500 0:2\n");
    CHECK(c.Ask("STATE?").find(" 0:2\n") != std::string::npos); // fifth map token while assigned
    rig.vp->Command("exp 0.9");
    SleepMs(400);
    std::string sweep = c.Read(30);
    CHECK(sweep.find("EV KNOB 5 900\n") != std::string::npos);
    rig.vp->Command("exp unplug");
    SleepMs(1300); // 1 s release before the jack counts as empty
    CHECK(c.Read(30).find("EV EXP 0\n") != std::string::npos);
    CHECK(c.Ask("KNOBS?") == "KN 250 500 500 500 0\n");
    CHECK(c.Ask("MAP 5 -") == "OK MAP 5 -\nEV MAP 5 -\n");
    rig.vp->Command("ext press");
    SleepMs(50);
    rig.vp->Command("ext release");
    SleepMs(50);
    // AB mode: the switches toggle slots, bypass refused
    CHECK(c.Ask("SWMODE AB") == "OK SWMODE AB\nEV SWMODE AB\n");
    rig.vp->Command("fs1 press");
    SleepMs(150);
    CHECK(c.Read(30) == "EV ON 0 0\n");
    CHECK(c.Ask("BYP 1") == "ERR BADARG bypass-forced-off-in-AB-mode\n");

    // Power cycle: settings survive; the phone link is re-learned from the bridge keepalive
    rig.vp->Command("reset");
    SleepMs(150);
    CHECK(c.Ask("STATE?").rfind("ST 3 0 100 0 0 AB", 0) == 0);
    rig.vp->Command("knob 2 0.9");
    SleepMs(300);
    c.Read(30); // link may still be down right after the reboot: no events yet
    SleepMs(2100); // keepalive <= 2 s
    rig.vp->Command("knob 2 0.1");
    SleepMs(300);
    std::string after = c.Read(30);
    CHECK(after.find("EV KNOB 2 ") != std::string::npos);
    // OLED PNG exists and is a PNG
    std::ifstream png(rig.opt.oled_png, std::ios::binary);
    char          sig[4] = {};
    png.read(sig, 4);
    CHECK((sig[1] == 'P' && sig[2] == 'N' && sig[3] == 'G'));
}

TEST_CASE("notify-split delivers the same bytes in small sends")
{
    Rig rig;
    rig.vp->Stop();
    delete rig.vp;
    rig.opt.notify_split = 20;
    rig.vp               = new VirtualPedal(rig.opt);
    REQUIRE(rig.vp->Start());
    Client c;
    REQUIRE(c.Connect(rig.vp->Port()));
    CHECK(c.Ask("STATE?") == "ST 1 1 0 1 0 BYPASS_TAP 0 0:0 0:1 0:2 0:3\n");
    std::string fx = c.Ask("FXLIST", 60);
    CHECK(fx.rfind("FXL 0 None 0 0\n", 0) == 0);
    CHECK(fx.substr(fx.size() - 4) == "END\n");
}
