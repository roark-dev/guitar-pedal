// virtual_pedal — the BT-Pedal firmware core running on a Mac/Linux host,
// reachable over TCP exactly like the real pedal over BLE. See README.md.
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include "virtual_pedal.h"

namespace
{
btp::VirtualPedal* g_vp = nullptr;
void               OnSignal(int)
{
    if(g_vp)
        g_vp->Command("quit");
}

void Usage()
{
    std::puts(
        "usage: virtual_pedal [options]\n"
        "  --port N            TCP port on 127.0.0.1 (default 7331)\n"
        "  --oled-png PATH     write the OLED as PNG on every change (default /tmp/btpedal-oled.png; 'none' to disable)\n"
        "  --oled ascii        also print the OLED as text on every change\n"
        "  --oled-scale N      PNG upscale factor (default 4)\n"
        "  --state-dir DIR     where settings/custom graphs persist (default /tmp/btpedal-virtual; 'none' = volatile)\n"
        "  --factory           start from factory settings, erase custom graphs\n"
        "  --wav in.wav        loop this file through the effect chain instead of silence\n"
        "  --out out.wav       record the output (written on exit, max 10 min)\n"
        "  --script FILE       replay control commands from FILE (with 'sleep <s>' lines) instead of stdin\n"
        "  --no-stdin          do not read control commands from stdin\n"
        "  --no-diag           no DIAG line on stdout\n"
        "  --quiet             no [virtual] notes\n"
        "  --notify-split N    split every write to the client into N-byte sends (simulates BLE notifications)\n"
        "  --rssi N            RSSI reported by ESP? (default -50)\n"
        "stdin / script commands: type 'help' once running.");
}
} // namespace

int main(int argc, char** argv)
{
    btp::VirtualOptions opt;
    for(int i = 1; i < argc; i++)
    {
        const std::string a = argv[i];
        auto              next = [&](const char* what) -> const char* {
            if(i + 1 >= argc)
            {
                std::fprintf(stderr, "%s needs a value\n", what);
                std::exit(1);
            }
            return argv[++i];
        };
        if(a == "--port")
            opt.port = std::atoi(next("--port"));
        else if(a == "--oled-png")
        {
            opt.oled_png = next("--oled-png");
            if(opt.oled_png == "none")
                opt.oled_png.clear();
        }
        else if(a == "--oled")
            opt.oled_ascii = std::string(next("--oled")) == "ascii";
        else if(a == "--oled-scale")
            opt.oled_scale = std::max(1, std::atoi(next("--oled-scale")));
        else if(a == "--state-dir")
        {
            opt.state_dir = next("--state-dir");
            if(opt.state_dir == "none")
                opt.state_dir.clear();
        }
        else if(a == "--factory")
            opt.factory = true;
        else if(a == "--wav")
            opt.wav_in = next("--wav");
        else if(a == "--out")
            opt.wav_out = next("--out");
        else if(a == "--script")
            opt.script = next("--script");
        else if(a == "--no-stdin")
            opt.use_stdin = false;
        else if(a == "--no-diag")
            opt.diag = false;
        else if(a == "--quiet")
            opt.quiet = true;
        else if(a == "--notify-split")
            opt.notify_split = std::atoi(next("--notify-split"));
        else if(a == "--rssi")
            opt.rssi = std::atoi(next("--rssi"));
        else if(a == "-h" || a == "--help")
        {
            Usage();
            return 0;
        }
        else
        {
            std::fprintf(stderr, "unknown option %s\n", a.c_str());
            Usage();
            return 1;
        }
    }
    btp::VirtualPedal vp(opt);
    g_vp = &vp;
    std::signal(SIGINT, OnSignal);
    std::signal(SIGTERM, OnSignal);
    return vp.Run();
}
