#include "virtual_pedal.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <deque>
#include <fstream>
#include <functional>
#include <sstream>

#include "host_pools.h"
#include "png_writer.h"
#include "wav_io.h"

#ifndef BTPEDAL_FW_VERSION
#define BTPEDAL_FW_VERSION "0.1.0"
#endif
#ifndef BTPEDAL_ESP_VERSION
#define BTPEDAL_ESP_VERSION "0.1.0"
#endif

namespace btp
{

namespace
{
using Clock = std::chrono::steady_clock;

// ---- persistence: settings + custom graphs as plain files ------------------
struct SettingsFile
{
    static constexpr uint32_t kMagic = 0x53545042u; // "BPTS"
    uint32_t                  magic;
    uint32_t                  size;
    PedalSettings             settings;
};

class FileGraphStore : public GraphStore
{
  public:
    void Init(const std::string& path)
    {
        path_ = path;
        std::memset(recs_, 0, sizeof recs_);
        if(path_.empty())
            return;
        std::ifstream f(path_, std::ios::binary);
        if(f)
            f.read(reinterpret_cast<char*>(recs_), sizeof recs_);
    }
    void Wipe()
    {
        std::memset(recs_, 0, sizeof recs_);
        Flush();
    }
    bool Read(int idx, StoredGraphHeader* h, char* json, size_t cap) override
    {
        if(idx < 0 || idx >= 16 || recs_[idx].h.magic != StoredGraphHeader::kMagic)
            return false;
        if(h)
            *h = recs_[idx].h;
        if(json)
        {
            if(cap < recs_[idx].h.len)
                return false;
            std::memcpy(json, recs_[idx].json, recs_[idx].h.len);
        }
        return true;
    }
    bool Write(int idx, const StoredGraphHeader& h, const char* json, size_t len) override
    {
        if(idx < 0 || idx >= 16 || len > kMaxGraphJson)
            return false;
        recs_[idx].h = h;
        std::memcpy(recs_[idx].json, json, len);
        Flush();
        return true;
    }
    bool Erase(int idx) override
    {
        if(idx < 0 || idx >= 16)
            return false;
        std::memset(&recs_[idx], 0, sizeof recs_[idx]);
        Flush();
        return true;
    }

  private:
    void Flush()
    {
        if(path_.empty())
            return;
        std::ofstream f(path_, std::ios::binary | std::ios::trunc);
        f.write(reinterpret_cast<const char*>(recs_), sizeof recs_);
    }
    struct Rec
    {
        StoredGraphHeader h;
        char              json[kMaxGraphJson];
    } recs_[16];
    std::string path_;
};

uint64_t Fnv1a(const uint8_t* d, size_t n)
{
    uint64_t h = 1469598103934665603ull;
    for(size_t i = 0; i < n; i++)
        h = (h ^ d[i]) * 1099511628211ull;
    return h;
}

const char* ScreenName(Screen s)
{
    switch(s)
    {
        case Screen::Home: return "Home";
        case Screen::EffectList: return "EffectList";
        case Screen::Settings: return "Settings";
        case Screen::Tuner: return "Tuner";
    }
    return "?";
}

std::vector<std::string> Split(const std::string& s)
{
    std::vector<std::string> out;
    std::stringstream        ss(s);
    std::string              t;
    while(ss >> t)
        out.push_back(t);
    return out;
}
} // namespace

// ---------------------------------------------------------------------------
struct VirtualPedal::Impl
{
    VirtualPedal&  self;
    VirtualOptions opt;

    // ---- the firmware core ----
    FileGraphStore store;
    EffectBank     bank;
    HostPedalPools pools;
    struct UartSink : LineSink // Pedal replies/events -> "UART" -> bridge
    {
        Impl* impl = nullptr;
        void  Write(const char* t, size_t n) override { impl->bridge.FeedUart(reinterpret_cast<const uint8_t*>(t), n); }
    } sink;
    Pedal         pedal;
    Ui            ui;
    Framebuffer   fb;
    uint8_t       last_frame[Framebuffer::kBytes];
    ControlsLogic logic;
    LineBuffer    seed_rx; // UART line assembly on the Seed3 side

    // ---- the bridge ----
    struct BridgeIo : BridgeCore::Io
    {
        Impl* impl = nullptr;
        void  BleTx(const uint8_t* d, size_t n) override { impl->ClientSend(d, n); }
        void  UartTx(const uint8_t* d, size_t n) override { impl->SeedRx(d, n); }
    } bridge_io;
    BridgeCore bridge;

    // ---- sockets ----
    int         listen_fd = -1;
    std::string tx_pending; // client bytes not yet accepted by the socket

    // ---- virtual hardware state (main thread) ----
    float    knob_raw[kMaxKnobs] = {0.5f, 0.5f, 0.5f, 0.5f};
    bool     fs1 = false, fs2 = false, encp = false;
    int      enc_delta = 0;
    float    exp_tip = 1.f, exp_ring = 1.f; // nothing plugged
    bool     led_l = false, led_r = false;
    float    led_r_tempo = -1.f;
    struct Timer
    {
        uint32_t              at_ms;
        std::function<void()> fn;
    };
    std::vector<Timer> timers;

    // ---- commands / script ----
    std::mutex              cmd_mu;
    std::deque<std::string> cmds;
    std::vector<std::string> script;
    size_t                  script_pos        = 0;
    uint32_t                script_wait_until = 0;
    std::string             stdin_buf;
    std::atomic<bool>       quit{false};

    // ---- audio thread ----
    std::thread        audio_thread;
    std::atomic<bool>  running{false};
    std::atomic<bool>  audio_paused{false};
    std::atomic<bool>  audio_idle{true};
    std::atomic<float> in_peak{0.f};
    std::atomic<float> cpu_avg{0.f}, cpu_max{0.f};
    std::vector<float> wav_in;
    size_t             wav_pos = 0;
    std::vector<float> wav_out;
    std::mutex         wav_out_mu;
    uint32_t           wav_rate = 48000;

    // ---- clock / cadence ----
    Clock::time_point t0;
    uint32_t          last_tick_ms = 0, last_frame_ms = 0, last_diag_ms = 0;
    float             log_peak      = 0.f;
    uint32_t          clip_until    = 0;
    std::thread       loop_thread;
    mutable std::mutex note_mu;
    std::string        last_note;

    Impl(VirtualPedal& s, const VirtualOptions& o) : self(s), opt(o), pedal(bank, sink), ui(pedal)
    {
        sink.impl      = this;
        bridge_io.impl = this;
    }

    uint32_t NowMs() const
    {
        return static_cast<uint32_t>(std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - t0).count());
    }

    void Note(const std::string& s)
    {
        {
            std::lock_guard<std::mutex> lk(note_mu);
            last_note = s;
        }
        if(!opt.quiet)
        {
            std::printf("[virtual] %s\n", s.c_str());
            std::fflush(stdout);
        }
    }

    // ---- persistence ----
    std::string SettingsPath() const { return opt.state_dir.empty() ? "" : opt.state_dir + "/settings.bin"; }
    std::string GraphsPath() const { return opt.state_dir.empty() ? "" : opt.state_dir + "/graphs.bin"; }

    PedalSettings LoadSettings()
    {
        PedalSettings s = PedalSettings::Factory();
        if(opt.factory || SettingsPath().empty())
            return s;
        std::ifstream f(SettingsPath(), std::ios::binary);
        SettingsFile  sf{};
        if(f && f.read(reinterpret_cast<char*>(&sf), sizeof sf) && sf.magic == SettingsFile::kMagic && sf.size == sizeof(PedalSettings))
            return sf.settings;
        return s;
    }
    void SaveSettings(const PedalSettings& s)
    {
        if(SettingsPath().empty())
            return;
        SettingsFile sf{SettingsFile::kMagic, sizeof(PedalSettings), s};
        std::ofstream f(SettingsPath(), std::ios::binary | std::ios::trunc);
        f.write(reinterpret_cast<const char*>(&sf), sizeof sf);
    }

    // ---- boot (= what main() does on the Seed3) ----
    bool Boot(bool first)
    {
        if(!opt.state_dir.empty())
            mkdir(opt.state_dir.c_str(), 0755);
        if(first)
        {
            store.Init(GraphsPath());
            if(opt.factory)
                store.Wipe();
            if(!bank.Init(&store))
                return false;
        }
        else
            bank.Init(&store);
        audio_paused.store(true);
        while(running.load() && !audio_idle.load())
            std::this_thread::sleep_for(std::chrono::milliseconds(1));
        seed_rx.Reset();
        pedal.Init(pools.pools, 48000.f, LoadSettings());
        opt.factory = false; // --factory applies to the first boot only; later power cycles restore saved state
        ui.Reset();
        ui.SetFirmwareVersion(BTPEDAL_FW_VERSION);
        std::memset(last_frame, 0xA5, sizeof last_frame);
        audio_paused.store(false);
        return true;
    }

    // ---- sockets ----
    bool Listen()
    {
        listen_fd = ::socket(AF_INET, SOCK_STREAM, 0);
        if(listen_fd < 0)
            return false;
        int one = 1;
        setsockopt(listen_fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
        sockaddr_in addr{};
        addr.sin_family      = AF_INET;
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        addr.sin_port        = htons(static_cast<uint16_t>(opt.port));
        if(bind(listen_fd, reinterpret_cast<sockaddr*>(&addr), sizeof addr) < 0 || listen(listen_fd, 4) < 0)
        {
            close(listen_fd);
            listen_fd = -1;
            return false;
        }
        socklen_t len = sizeof addr;
        getsockname(listen_fd, reinterpret_cast<sockaddr*>(&addr), &len);
        self.port_ = ntohs(addr.sin_port);
        fcntl(listen_fd, F_SETFL, fcntl(listen_fd, F_GETFL) | O_NONBLOCK);
        return true;
    }

    void Accept()
    {
        sockaddr_in a{};
        socklen_t   l  = sizeof a;
        int         fd = accept(listen_fd, reinterpret_cast<sockaddr*>(&a), &l);
        if(fd < 0)
            return;
        if(self.client_fd_ >= 0)
        {
            // One central at a time, like BLE: a second client is refused.
            const char* msg = "ERR BUSY another-client-is-connected\n";
            (void)!write(fd, msg, std::strlen(msg));
            close(fd);
            Note("refused a second client (one at a time)");
            return;
        }
        int one = 1;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
#ifdef SO_NOSIGPIPE // macOS: no MSG_NOSIGNAL, suppress SIGPIPE per socket instead
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
#endif
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
        self.client_fd_ = fd;
        tx_pending.clear();
        bridge.SetConnected(true, opt.rssi, NowMs()); // -> "EV LINK 1" to the Seed3
        Note("client connected (phone link up); nothing is sent until it talks, as over BLE");
    }

    void Disconnect()
    {
        if(self.client_fd_ < 0)
            return;
        close(self.client_fd_);
        self.client_fd_ = -1;
        tx_pending.clear();
        bridge.SetConnected(false, 0, NowMs()); // -> "EV LINK 0"
        Note("client disconnected (phone link down)");
    }

    void ClientSend(const uint8_t* d, size_t n)
    {
        if(self.client_fd_ < 0)
            return;
        tx_pending.append(reinterpret_cast<const char*>(d), n);
        FlushClient();
    }

    void FlushClient()
    {
        while(self.client_fd_ >= 0 && !tx_pending.empty())
        {
            size_t n = tx_pending.size();
            if(opt.notify_split > 0 && n > static_cast<size_t>(opt.notify_split))
                n = static_cast<size_t>(opt.notify_split);
#ifdef MSG_NOSIGNAL
            const int flags = MSG_NOSIGNAL;
#else
            const int flags = 0;
#endif
            const ssize_t w = send(self.client_fd_, tx_pending.data(), n, flags);
            if(w > 0)
                tx_pending.erase(0, static_cast<size_t>(w));
            else if(w < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
                break;
            else
            {
                Disconnect();
                break;
            }
        }
    }

    void ClientRead()
    {
        uint8_t buf[512];
        const ssize_t n = recv(self.client_fd_, buf, sizeof buf, 0);
        if(n > 0)
            bridge.FeedBle(buf, static_cast<size_t>(n)); // -> UART -> Seed3
        else if(n == 0 || (errno != EAGAIN && errno != EWOULDBLOCK))
            Disconnect();
    }

    // Bytes the bridge writes to the Seed3's UART.
    void SeedRx(const uint8_t* d, size_t n)
    {
        for(size_t i = 0; i < n; i++)
            switch(seed_rx.Push(d[i]))
            {
                case LineBuffer::Result::Line: pedal.HandleLine(seed_rx.Line(), seed_rx.Length()); break;
                case LineBuffer::Result::TooLong: pedal.HandleLineTooLong(); break;
                default: break;
            }
    }

    // ---- commands ----
    void Enqueue(const std::string& line)
    {
        std::lock_guard<std::mutex> lk(cmd_mu);
        cmds.push_back(line);
    }

    void After(uint32_t ms, std::function<void()> fn) { timers.push_back({NowMs() + ms, std::move(fn)}); }

    bool Execute(const std::string& raw, uint32_t now)
    {
        std::string line = raw;
        const size_t hash = line.find('#');
        if(hash != std::string::npos)
            line.erase(hash);
        auto a = Split(line);
        if(a.empty())
            return true;
        const std::string& c = a[0];
        auto arg_f = [&](size_t i, float def) { return i < a.size() ? std::strtof(a[i].c_str(), nullptr) : def; };
        if(c == "help")
        {
            std::puts("knob <1-4> <0..1> | fs1|fs2 press|hold|down|up | enc +N|-N|push|hold | exp <0..1>|unplug |\n"
                      "ext press|release | reset | factory | oled | state | sleep <s> (scripts) | quit");
            return true;
        }
        if(c == "quit" || c == "exit")
        {
            quit.store(true);
            return true;
        }
        if(c == "knob" && a.size() == 3)
        {
            const int k = std::atoi(a[1].c_str());
            if(k < 1 || k > kKnobCount)
                return false;
            knob_raw[k - 1] = std::min(1.f, std::max(0.f, arg_f(2, 0.5f)));
            return true;
        }
        if((c == "fs1" || c == "fs2") && a.size() == 2)
        {
            bool& sw = c == "fs1" ? fs1 : fs2;
            if(a[1] == "down")
                sw = true;
            else if(a[1] == "up")
                sw = false;
            else if(a[1] == "press")
            {
                sw = true;
                After(60, [&sw] { sw = false; });
            }
            else if(a[1] == "hold")
            {
                sw = true;
                After(kFootHoldMs + 50, [&sw] { sw = false; });
            }
            else
                return false;
            return true;
        }
        if(c == "enc" && a.size() == 2)
        {
            if(a[1] == "push")
            {
                encp = true;
                After(60, [this] { encp = false; });
            }
            else if(a[1] == "hold")
            {
                encp = true;
                After(kEncLongPushMs + 50, [this] { encp = false; });
            }
            else if(a[1] == "down")
                encp = true;
            else if(a[1] == "up")
                encp = false;
            else
            {
                char* end = nullptr;
                long  d   = std::strtol(a[1].c_str(), &end, 10);
                if(end == a[1].c_str())
                    return false;
                enc_delta += static_cast<int>(d);
            }
            return true;
        }
        if(c == "exp" && a.size() == 2)
        {
            if(a[1] == "unplug")
                exp_tip = exp_ring = 1.f;
            else
            {
                exp_ring = 0.95f; // 10 k pedal on the 1 k feed, per PINMAP's table
                exp_tip  = exp_ring * std::min(1.f, std::max(0.f, arg_f(1, 0.f)));
            }
            return true;
        }
        if(c == "ext" && a.size() == 2)
        {
            exp_ring = 0.f; // TS plug shorts the ring
            if(a[1] == "press")
                exp_tip = 0.f;
            else if(a[1] == "release")
                exp_tip = 1.f;
            else
                return false;
            return true;
        }
        if(c == "reset")
        {
            SaveSettings(pedal.Settings());
            Note("power cycle: settings saved, rebooting the core (phone link is re-learned from the bridge keepalive)");
            Boot(false);
            return true;
        }
        if(c == "factory")
        {
            SaveSettings(PedalSettings::Factory());
            store.Wipe();
            Note("factory state: settings reset, custom graphs erased, rebooting");
            Boot(false);
            return true;
        }
        if(c == "oled")
        {
            PrintAscii();
            return true;
        }
        if(c == "state")
        {
            std::printf("fx %d/%d on %d/%d byp %d mode %s tempo %d link %d screen %s knobs %d %d %d %d exp %d\n",
                        pedal.SlotFx(0), pedal.SlotFx(1), pedal.SlotOn(0), pedal.SlotOn(1), pedal.Bypassed(),
                        SwModeName(pedal.Mode()), static_cast<int>(pedal.TempoMs() + 0.5f), pedal.LinkUp(),
                        ScreenName(ui.Current()), pedal.Knobs().Value(0), pedal.Knobs().Value(1), pedal.Knobs().Value(2),
                        pedal.Knobs().Value(3), pedal.Expression());
            std::fflush(stdout);
            return true;
        }
        if(c == "sleep" && a.size() == 2)
        {
            script_wait_until = now + static_cast<uint32_t>(arg_f(1, 0.f) * 1000.f);
            return true;
        }
        return false;
    }

    void RunCommands(uint32_t now)
    {
        std::deque<std::string> local;
        {
            std::lock_guard<std::mutex> lk(cmd_mu);
            local.swap(cmds);
        }
        for(const std::string& l : local)
            if(!Execute(l, now))
                Note("unknown command: " + l + " (try: help)");
        // script: one command per tick, honouring sleep
        while(script_pos < script.size() && static_cast<int32_t>(script_wait_until - now) <= 0)
        {
            const std::string l = script[script_pos++];
            if(!Execute(l, now))
                Note("script: unknown command: " + l);
            if(static_cast<int32_t>(script_wait_until - now) > 0)
                break;
        }
    }

    void FireTimers(uint32_t now)
    {
        for(size_t i = 0; i < timers.size();)
        {
            if(static_cast<int32_t>(now - timers[i].at_ms) >= 0)
            {
                auto fn = std::move(timers[i].fn);
                timers.erase(timers.begin() + static_cast<long>(i));
                fn();
            }
            else
                i++;
        }
    }

    // ---- OLED ----
    void RenderFrame(uint32_t now)
    {
        ui.Render(fb, now);
        if(std::memcmp(fb.Data(), last_frame, sizeof last_frame) == 0)
            return;
        std::memcpy(last_frame, fb.Data(), sizeof last_frame);
        self.frame_hash_.store(Fnv1a(fb.Data(), Framebuffer::kBytes));
        self.screen_.store(ui.Current());
        if(!opt.oled_png.empty())
        {
            const int            S = opt.oled_scale;
            std::vector<uint8_t> g(Framebuffer::kW * S * Framebuffer::kH * S);
            for(int y = 0; y < Framebuffer::kH * S; y++)
                for(int x = 0; x < Framebuffer::kW * S; x++)
                {
                    const bool on  = fb.Get(x / S, y / S);
                    const bool gap = S >= 3 && ((x % S == S - 1) || (y % S == S - 1));
                    g[y * Framebuffer::kW * S + x] = on ? (gap ? 150 : 255) : 10;
                }
            const std::string tmp = opt.oled_png + ".tmp";
            if(pngw::WriteGray(tmp, Framebuffer::kW * S, Framebuffer::kH * S, g))
                std::rename(tmp.c_str(), opt.oled_png.c_str());
        }
        if(opt.oled_ascii)
            PrintAscii();
        Note(std::string("oled: ") + ScreenName(ui.Current()) + (opt.oled_png.empty() ? "" : " -> " + opt.oled_png));
    }

    void PrintAscii()
    {
        // two pixel rows per text row with half blocks
        std::string out;
        out.reserve(64 * 130 * 3);
        for(int y = 0; y < Framebuffer::kH; y += 2)
        {
            for(int x = 0; x < Framebuffer::kW; x++)
            {
                const bool t = fb.Get(x, y), b = fb.Get(x, y + 1);
                out += t && b ? "\xE2\x96\x88" : (t ? "\xE2\x96\x80" : (b ? "\xE2\x96\x84" : " "));
            }
            out += '\n';
        }
        std::fputs(out.c_str(), stdout);
        std::fflush(stdout);
    }

    // ---- DIAG line, same format as src/main.cpp ----
    void Diag(uint32_t now)
    {
        const float pkl  = log_peak;
        log_peak         = 0.f;
        const int   db10 = pkl > 1e-5f ? static_cast<int>(20.f * std::log10(pkl) * 10.f) : -999;
        std::printf("in_peak %d.%ddBFS clip %d | adc %d %d %d %d tip %d ring %d | cpu avg %d%% max %d%% | fx %d/%d byp %d mode %s link %d\n",
                    db10 / 10, (db10 < 0 ? -db10 : db10) % 10, static_cast<int32_t>(clip_until - now) > 0 ? 1 : 0,
                    static_cast<int>(knob_raw[0] * 1000.f), static_cast<int>(knob_raw[1] * 1000.f),
                    static_cast<int>(knob_raw[2] * 1000.f), static_cast<int>(knob_raw[3] * 1000.f),
                    static_cast<int>(exp_tip * 1000.f), static_cast<int>(exp_ring * 1000.f),
                    static_cast<int>(cpu_avg.load() * 100.f), static_cast<int>(cpu_max.load() * 100.f), pedal.SlotFx(0),
                    pedal.SlotFx(1), pedal.Bypassed() ? 1 : 0, SwModeName(pedal.Mode()), pedal.LinkUp() ? 1 : 0);
        std::fflush(stdout);
    }

    // ---- the 1 kHz control tick (= Seed3 main loop) ----
    void Tick(uint32_t now)
    {
        RunCommands(now);
        FireTimers(now);

        pedal.UpdateKnobs(knob_raw); // ADC through the real smoothing/hysteresis
        ControlsLogic::Inputs in;
        in.foot_left  = fs1;
        in.foot_right = fs2;
        in.enc_push   = encp;
        in.enc_delta  = enc_delta;
        enc_delta     = 0;
        in.exp_tip    = exp_tip;
        in.exp_ring   = exp_ring;
        logic.Tick(in, now, pedal, ui);

        pedal.Tick(now);
        bridge.Tick(now); // EV LINK keepalive, as on the ESP32

        const float pk = in_peak.exchange(0.f);
        if(pk > log_peak)
            log_peak = pk;
        if(pk >= 0.98f)
            clip_until = now + 500;
        ui.SetClip(static_cast<int32_t>(clip_until - now) > 0);
        ui.SetCpuLoad(cpu_avg.load(), cpu_max.load());
        ui.Tick(now);
        if(ui.TakeBootloaderRequest())
        {
            SaveSettings(pedal.Settings());
            Note("USB UPDATE MODE requested (System::ResetToBootloader on hardware); virtual pedal keeps running");
        }
        PedalSettings s;
        if(pedal.PollSave(now, &s))
        {
            SaveSettings(s);
            Note("settings saved" + (opt.state_dir.empty() ? std::string(" (volatile)") : " -> " + SettingsPath()));
        }
        // LEDs: left on change; right on change unless it is blinking at tempo
        const bool l = pedal.LedLeft();
        if(l != led_l)
        {
            led_l = l;
            Note(std::string("LED left ") + (l ? "ON" : "off"));
        }
        if(pedal.Mode() == SwMode::BypassTap && pedal.TempoMs() > 0.f)
        {
            if(pedal.TempoMs() != led_r_tempo)
            {
                led_r_tempo = pedal.TempoMs();
                Note("LED right blinking at " + std::to_string(static_cast<int>(led_r_tempo)) + " ms");
            }
        }
        else
        {
            led_r_tempo  = -1.f;
            const bool r = pedal.LedRight(now);
            if(r != led_r)
            {
                led_r = r;
                Note(std::string("LED right ") + (r ? "ON" : "off"));
            }
        }
        FlushClient();
    }

    // ---- audio thread: 1 ms blocks in real time ----
    void AudioLoop()
    {
        float in[kBlock], out[kBlock];
        auto  next  = Clock::now();
        float avg   = 0.f;
        const float a = 1.f - std::exp(-1.f / 1000.f); // ~1 s smoothing like CpuLoadMeter at 1 Hz
        while(running.load())
        {
            next += std::chrono::milliseconds(1);
            if(audio_paused.load())
            {
                audio_idle.store(true);
                std::this_thread::sleep_until(next);
                continue;
            }
            audio_idle.store(false);
            // input: silence or the looped WAV
            if(wav_in.empty())
                std::memset(in, 0, sizeof in);
            else
                for(size_t i = 0; i < kBlock; i++)
                {
                    in[i] = wav_in[wav_pos++];
                    if(wav_pos >= wav_in.size())
                        wav_pos = 0;
                }
            float pk = in_peak.load();
            for(size_t i = 0; i < kBlock; i++)
                pk = std::max(pk, std::fabs(in[i]));
            in_peak.store(pk);

            const auto t_start = Clock::now();
            pedal.ProcessAudio(in, out, kBlock);
            const float load = std::chrono::duration<float, std::micro>(Clock::now() - t_start).count() / 1000.f;
            avg += a * (load - avg);
            cpu_avg.store(avg);
            if(load > cpu_max.load())
                cpu_max.store(load);

            if(!opt.wav_out.empty())
            {
                std::lock_guard<std::mutex> lk(wav_out_mu);
                if(wav_out.size() < 48000u * 600u) // cap at 10 minutes
                    wav_out.insert(wav_out.end(), out, out + kBlock);
            }
            // real time; if we fell far behind (debugger, laptop sleep) skip ahead
            if(Clock::now() - next > std::chrono::milliseconds(50))
                next = Clock::now();
            std::this_thread::sleep_until(next);
        }
        audio_idle.store(true);
    }

    // ---- main loop ----
    void ReadStdin()
    {
        char          buf[256];
        const ssize_t n = read(0, buf, sizeof buf);
        if(n <= 0)
        {
            opt.use_stdin = false; // EOF: keep running (scripts / TCP), no more stdin polling
            return;
        }
        stdin_buf.append(buf, static_cast<size_t>(n));
        size_t nl;
        while((nl = stdin_buf.find('\n')) != std::string::npos)
        {
            Enqueue(stdin_buf.substr(0, nl));
            stdin_buf.erase(0, nl + 1);
        }
    }

    void Loop()
    {
        uint32_t next_tick = NowMs() + 1;
        while(running.load() && !quit.load())
        {
            pollfd fds[3];
            int    n  = 0;
            fds[n++]  = {listen_fd, POLLIN, 0};
            if(self.client_fd_ >= 0)
                fds[n++] = {self.client_fd_, POLLIN, 0};
            if(opt.use_stdin)
                fds[n++] = {0, POLLIN, 0};
            const int32_t wait = static_cast<int32_t>(next_tick - NowMs());
            poll(fds, static_cast<nfds_t>(n), wait > 0 ? wait : 0);
            for(int i = 0; i < n; i++)
            {
                if(!(fds[i].revents & (POLLIN | POLLHUP | POLLERR)))
                    continue;
                if(fds[i].fd == listen_fd)
                    Accept();
                else if(fds[i].fd == 0)
                    ReadStdin();
                else
                    ClientRead();
            }
            const uint32_t now = NowMs();
            if(static_cast<int32_t>(now - next_tick) > 200) // way behind (debugger, sleep): drop the backlog
                next_tick = now;
            while(static_cast<int32_t>(now - next_tick) >= 0)
            {
                Tick(next_tick);
                next_tick++;
            }
            if(now - last_frame_ms >= 50)
            {
                last_frame_ms = now;
                RenderFrame(now);
            }
            if(opt.diag && now - last_diag_ms >= 1000)
            {
                last_diag_ms = now;
                Diag(now);
            }
        }
    }
};

// ---------------------------------------------------------------------------
VirtualPedal::VirtualPedal(const VirtualOptions& opt) : impl_(new Impl(*this, opt)) {}

VirtualPedal::~VirtualPedal()
{
    Stop();
}

bool VirtualPedal::Start()
{
    Impl& I = *impl_;
    I.t0    = Clock::now();
    if(!I.Listen())
    {
        std::fprintf(stderr, "cannot listen on 127.0.0.1:%d\n", I.opt.port);
        return false;
    }
    I.bridge.Init(&I.bridge_io, BTPEDAL_ESP_VERSION);
    I.bridge.SetMtu(128);
    if(!I.opt.wav_in.empty())
    {
        wavio::Wav w;
        if(!wavio::ReadWav(I.opt.wav_in, w))
        {
            std::fprintf(stderr, "cannot read %s\n", I.opt.wav_in.c_str());
            return false;
        }
        I.wav_in   = std::move(w.mono);
        I.wav_rate = w.rate;
    }
    if(!I.opt.script.empty())
    {
        std::ifstream f(I.opt.script);
        std::string   l;
        while(std::getline(f, l))
            I.script.push_back(l);
        I.opt.use_stdin = false;
    }
    if(!I.Boot(true))
        return false;
    I.running.store(true);
    I.audio_thread = std::thread([this] { impl_->AudioLoop(); });
    I.loop_thread  = std::thread([this] { impl_->Loop(); });
    I.Note("listening on 127.0.0.1:" + std::to_string(port_) + " (firmware " BTPEDAL_FW_VERSION ", bridge " BTPEDAL_ESP_VERSION ")");
    return true;
}

void VirtualPedal::Stop()
{
    Impl& I = *impl_;
    if(!I.running.load())
        return;
    I.running.store(false);
    if(I.loop_thread.joinable())
        I.loop_thread.join();
    if(I.audio_thread.joinable())
        I.audio_thread.join();
    I.Disconnect();
    if(I.listen_fd >= 0)
    {
        close(I.listen_fd);
        I.listen_fd = -1;
    }
    I.SaveSettings(I.pedal.Settings());
    if(!I.opt.wav_out.empty())
    {
        std::lock_guard<std::mutex> lk(I.wav_out_mu);
        wavio::WriteWav16(I.opt.wav_out, I.wav_out, 48000);
        I.Note("wrote " + I.opt.wav_out);
    }
}

int VirtualPedal::Run()
{
    if(!Start())
        return 1;
    while(impl_->running.load() && !impl_->quit.load())
        std::this_thread::sleep_for(std::chrono::milliseconds(20));
    Stop();
    return 0;
}

bool VirtualPedal::Command(const std::string& line)
{
    auto a = Split(line);
    if(a.empty())
        return false;
    static const char* known[] = {"knob", "fs1", "fs2", "enc", "exp", "ext", "reset", "factory", "oled", "state", "help", "quit", "exit", "sleep"};
    bool ok = false;
    for(const char* k : known)
        if(a[0] == k)
            ok = true;
    if(ok)
        impl_->Enqueue(line);
    return ok;
}

std::string VirtualPedal::LastNote() const
{
    std::lock_guard<std::mutex> lk(impl_->note_mu);
    return impl_->last_note;
}

std::string VirtualPedal::HomeText() const
{
    return ScreenName(screen_.load());
}

} // namespace btp
