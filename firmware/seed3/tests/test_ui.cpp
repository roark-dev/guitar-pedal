// Renders every OLED screen to seed3/tests/out/*.png (3x scale, with the
// OLED's blue-on-black look) so the orchestrator can show them to Ben, and
// checks the UI state machine.
#include "doctest.h"
#include "ui/ui.h"
#include "png_writer.h"
#include "test_util.h"
#include <string>
#include <sys/stat.h>
#include <cstring>
#include <vector>

using namespace btp;

TEST_SUITE_BEGIN("ui");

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
struct Rig
{
    RamGraphStore store;
    EffectBank    bank;
    Collect       sink;
    PedalPools    pools;
    Pedal         pedal;
    Ui            ui;
    Framebuffer   fb;
    uint32_t      now = 5000;
    Rig() : pedal(bank, sink), ui(pedal)
    {
        REQUIRE(bank.Init(&store));
        pedal.Init(pools.pools, kSampleRate, PedalSettings::Factory());
        float raw[kMaxKnobs] = {0.62f, 0.35f, 0.4f, 0.7f};
        pedal.UpdateKnobs(raw);
        pedal.UpdateKnobs(raw);
    }
    void Line(const char* l) { pedal.HandleLine(l, std::strlen(l)); }
    void Audio(int ms)
    {
        float in[kBlock] = {}, out[kBlock];
        for(int i = 0; i < ms; i++)
            pedal.ProcessAudio(in, out, kBlock);
    }
    void Save(const char* name)
    {
        ui.Render(fb, now);
        const int            S = 3;
        std::vector<uint8_t> g(Framebuffer::kW * S * Framebuffer::kH * S);
        for(int y = 0; y < Framebuffer::kH * S; y++)
            for(int x = 0; x < Framebuffer::kW * S; x++)
            {
                const bool on = fb.Get(x / S, y / S);
                // leave a 1-px dark gap between pixels for the real OLED look
                const bool gap = (x % S == S - 1) || (y % S == S - 1);
                g[y * Framebuffer::kW * S + x] = on ? (gap ? 150 : 255) : 10;
            }
        mkdir(BTP_TEST_OUT_DIR, 0755);
        REQUIRE(pngw::WriteGray(std::string(BTP_TEST_OUT_DIR) + "/" + name + ".png", Framebuffer::kW * S,
                                Framebuffer::kH * S, g));
    }
    int LitPixels()
    {
        int n = 0;
        for(int y = 0; y < Framebuffer::kH; y++)
            for(int x = 0; x < Framebuffer::kW; x++)
                n += fb.Get(x, y);
        return n;
    }
};
} // namespace

TEST_CASE("framebuffer primitives and text")
{
    Framebuffer fb;
    fb.Clear();
    fb.Text(0, 0, "A");
    // 'A' is 0x7E,0x11,0x11,0x11,0x7E: column 0 rows 1..6 set, row 0 clear
    CHECK_FALSE(fb.Get(0, 0));
    CHECK(fb.Get(0, 1));
    CHECK(fb.Get(0, 6));
    CHECK(fb.Get(1, 0));
    CHECK(fb.Get(1, 4));
    CHECK_FALSE(fb.Get(1, 1));
    CHECK(Framebuffer::TextWidth("ABC") == 17);
    CHECK(Framebuffer::TextWidth("ABC", 2) == 34);
    fb.Clear();
    fb.Text(10, 10, "A", 2);
    CHECK(fb.Get(10, 12));
    CHECK(fb.Get(11, 13));
    CHECK_FALSE(fb.Get(10, 10));
    fb.Clear();
    fb.Bar(0, 0, 22, 5, 0.5f);
    CHECK(fb.Get(0, 0));
    CHECK(fb.Get(21, 4));
    CHECK(fb.Get(5, 2));       // filled half
    CHECK_FALSE(fb.Get(18, 2)); // empty half
    fb.InvertRect(0, 0, 2, 2);
    CHECK_FALSE(fb.Get(0, 0));
    // page layout matches SSD1306: pixel (x, y) lives in byte (y/8)*128 + x, bit y%8
    fb.Clear();
    fb.Pixel(5, 13);
    CHECK(fb.Data()[1 * 128 + 5] == (1 << 5));
    // out-of-range writes are ignored
    fb.Pixel(-1, 0);
    fb.Pixel(128, 70);
}

TEST_CASE("renders every screen to PNG")
{
    Rig rig;
    // Home, factory: Delay in A, nothing in B, link up, tempo set.
    rig.Line("EV LINK 1");
    rig.Line("TEMPO 500");
    rig.Save("home-delay-only");
    CHECK(rig.ui.Current() == Screen::Home);
    CHECK(rig.LitPixels() > 300);

    // Home with the input CLIP marker (held 500 ms by the main loop)
    rig.ui.SetClip(true);
    rig.Save("home-clip");
    CHECK(rig.fb.Get(89, 1)); // the inverse tag is lit
    rig.ui.SetClip(false);

    // Home with both slots, B off, bypassed, custom-looking names
    rig.Line("FX 1 3");
    rig.Audio(30);
    rig.Line("ON 1 0");
    rig.Line("BYP 1");
    rig.Save("home-two-slots-bypassed");

    // Home in AB mode with A on, B on, Overdrive in A (kHz value, enum)
    rig.Line("SWMODE AB");
    rig.Line("ON 1 1");
    rig.Line("FX 0 4");
    rig.Audio(30);
    rig.Line("MAP 4 0 3");
    rig.Save("home-ab-mode");

    // Home with an expression pedal plugged in (v1.1): the cells tighten and a
    // fifth row "E" shows what knob 5 drives; it disappears when unplugged.
    CHECK_FALSE(rig.fb.Get(0, 55)); // nothing at the "E" position yet (cell 3's bar starts at x = 1)
    rig.Line("MAP 5 0 2");           // Overdrive Level on the pedal
    rig.pedal.SetExpression(700);
    rig.Save("home-expression");
    CHECK(rig.fb.Get(0, 55));         // the "E" glyph
    CHECK(rig.fb.Get(62, 58));        // the bar, 70 % filled (x 61..81)
    CHECK(rig.pedal.Ctl(0)->GetParam(2) == doctest::Approx(0.7f));
    rig.pedal.SetExpressionUnplugged();
    rig.Save("home-expression-unplugged");
    CHECK_FALSE(rig.fb.Get(0, 55));

    // Effect list for slot A
    rig.Line("SWMODE BYPASS_TAP");
    rig.ui.OnPush(rig.now);
    CHECK(rig.ui.Current() == Screen::EffectList);
    CHECK(rig.ui.ListSlot() == 0);
    CHECK(rig.ui.Cursor() == 4); // cursor sits on the loaded Overdrive
    rig.ui.OnEncoder(1, rig.now);
    rig.Save("effect-list-a");

    // Effect list for slot B via long push
    rig.ui.OnLongPush(rig.now);
    CHECK(rig.ui.Current() == Screen::EffectList);
    CHECK(rig.ui.ListSlot() == 1);
    rig.ui.OnEncoder(2, rig.now);
    rig.Save("effect-list-b");

    // Settings page: mode toggle, CPU readout, firmware update confirm flow
    rig.ui.OnLongPush(rig.now);
    CHECK(rig.ui.Current() == Screen::Settings);
    rig.ui.SetCpuLoad(0.12f, 0.17f);
    rig.ui.SetFirmwareVersion("0.1.0");
    rig.ui.OnEncoder(1, rig.now); // cursor on "Update firmware"
    rig.ui.OnPush(rig.now);       // arm
    CHECK_FALSE(rig.ui.TakeBootloaderRequest());
    rig.Save("settings-confirm-update");
    rig.ui.OnEncoder(1, rig.now); // moving away disarms
    rig.ui.OnEncoder(-1, rig.now);
    rig.ui.OnPush(rig.now);
    CHECK_FALSE(rig.ui.TakeBootloaderRequest());
    rig.ui.OnPush(rig.now); // second push confirms
    CHECK(rig.ui.TakeBootloaderRequest());
    CHECK_FALSE(rig.ui.TakeBootloaderRequest()); // one-shot
    rig.ui.OnEncoder(-1, rig.now); // back to the mode row
    const SwMode before = rig.pedal.Mode();
    rig.ui.OnPush(rig.now);
    CHECK(rig.pedal.Mode() != before);
    rig.ui.OnPush(rig.now);
    CHECK(rig.pedal.Mode() == before);
    rig.Save("settings");
    rig.ui.OnLongPush(rig.now);
    CHECK(rig.ui.Current() == Screen::Home);

    // Tuner placeholder (hold left footswitch)
    rig.pedal.FootLeftHold(rig.now);
    rig.ui.Tick(rig.now);
    CHECK(rig.ui.Current() == Screen::Tuner);
    rig.Save("tuner");
    rig.ui.OnEncoder(1, rig.now);
    CHECK_FALSE(rig.pedal.TunerMode());
    CHECK(rig.ui.Current() == Screen::Home);
}

TEST_CASE("encoder navigation: select an effect, page cycle, idle timeout")
{
    Rig rig;
    rig.ui.OnPush(rig.now); // list A, cursor on Delay (index 1)
    CHECK(rig.ui.Cursor() == 1);
    rig.ui.OnEncoder(2, rig.now); // -> Reverb
    rig.ui.OnPush(rig.now);
    CHECK(rig.ui.Current() == Screen::Home);
    CHECK(rig.pedal.SlotFx(0) == 3);
    CHECK(rig.sink.out.find("EV FX 0 3\n") != std::string::npos);

    // wrap-around scrolling
    rig.ui.OnPush(rig.now);
    rig.ui.OnEncoder(-4, rig.now); // 3 - 4 = -1 -> wraps to last built-in (9: Boost)
    CHECK(rig.ui.Cursor() == EffectBank::kBuiltinCount - 1);
    rig.ui.OnEncoder(1, rig.now);
    CHECK(rig.ui.Cursor() == 0);
    // idle timeout returns Home without selecting
    rig.ui.Tick(rig.now + Ui::kIdleMs + 1);
    CHECK(rig.ui.Current() == Screen::Home);
    CHECK(rig.pedal.SlotFx(0) == 3);

    // long-push page cycle: Home -> List A -> List B -> Settings -> Home
    // (no knob-map editor: mapping is configured from the phone app)
    rig.ui.OnLongPush(rig.now);
    CHECK(rig.ui.Current() == Screen::EffectList);
    CHECK(rig.ui.ListSlot() == 0);
    rig.ui.OnLongPush(rig.now);
    CHECK(rig.ui.Current() == Screen::EffectList);
    CHECK(rig.ui.ListSlot() == 1);
    rig.ui.OnLongPush(rig.now);
    CHECK(rig.ui.Current() == Screen::Settings);
    rig.ui.OnLongPush(rig.now);
    CHECK(rig.ui.Current() == Screen::Home);
    // the map set over the protocol is what the Home screen shows
    rig.Line("MAP 1 0 2");
    CHECK(rig.pedal.Knobs().MapOf(0).param == 2);

    // AB mode: push on Home taps tempo instead of opening the list
    CHECK(rig.ui.Current() == Screen::Home);
    rig.Line("SWMODE AB");
    rig.sink.out.clear();
    rig.ui.OnPush(10000);
    rig.ui.OnPush(10600);
    CHECK(rig.ui.Current() == Screen::Home);
    CHECK(rig.sink.out == "EV TAP 600\n");
}

TEST_SUITE_END();
