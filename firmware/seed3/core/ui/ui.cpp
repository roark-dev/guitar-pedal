#include "ui.h"
#include <cstdio>
#include <cstring>

namespace btp
{

namespace
{
constexpr int kListRows     = 6; // 8 px rows under a 9 px title
constexpr int kSettingsRows = 5; // mode, update, cpu, link, version
enum SettingsRow
{
    kRowMode,
    kRowUpdate,
    kRowCpu,
    kRowLink,
    kRowVersion
};

// 9x8 Bluetooth rune, column bytes (bit 0 = top).
const uint8_t kBleIcon[7] = {0x22, 0x14, 0x7F, 0x49, 0x2A, 0x1C, 0x08};

void DrawIcon(Framebuffer& fb, int x, int y, const uint8_t* cols, int w)
{
    for(int c = 0; c < w; c++)
        for(int r = 0; r < 8; r++)
            if((cols[c] >> r) & 1)
                fb.Pixel(x + c, y + r);
}

void Truncate(char* dst, size_t n, const char* src)
{
    std::snprintf(dst, n, "%s", src);
}
} // namespace

// ---------------------------------------------------------------------------
int Ui::ListCount() const
{
    EffectBank::Info tmp[EffectBank::kBuiltinCount + EffectBank::kCustomCount];
    return pedal_.Bank().List(tmp, static_cast<int>(sizeof tmp / sizeof tmp[0]));
}

int Ui::ListIdAt(int index) const
{
    EffectBank::Info tmp[EffectBank::kBuiltinCount + EffectBank::kCustomCount];
    const int        n = pedal_.Bank().List(tmp, static_cast<int>(sizeof tmp / sizeof tmp[0]));
    return (index >= 0 && index < n) ? tmp[index].id : 0;
}

// Effect list for a slot with the cursor on the effect currently loaded there.
void Ui::OpenList(int slot)
{
    screen_     = Screen::EffectList;
    list_slot_  = slot;
    const int n = ListCount();
    cursor_     = 0;
    for(int i = 0; i < n; i++)
        if(ListIdAt(i) == pedal_.SlotFx(slot))
            cursor_ = i;
    scroll_ = cursor_ >= kListRows ? cursor_ - kListRows + 1 : 0;
}

void Ui::GoHome()
{
    screen_      = Screen::Home;
    confirm_dfu_ = false;
    cursor_      = 0;
    scroll_      = 0;
}

// ---------------------------------------------------------------------------
void Ui::OnEncoder(int delta, uint32_t now_ms)
{
    Touch(now_ms);
    if(pedal_.TunerMode())
    {
        pedal_.ExitTuner();
        GoHome();
        return;
    }
    switch(screen_)
    {
        case Screen::Home: break; // rotation on Home does nothing: knobs are the values
        case Screen::EffectList:
        {
            const int n = ListCount();
            cursor_     = (cursor_ + delta % n + n) % n;
            if(cursor_ < scroll_)
                scroll_ = cursor_;
            if(cursor_ >= scroll_ + kListRows)
                scroll_ = cursor_ - kListRows + 1;
            break;
        }
        case Screen::Settings:
            confirm_dfu_ = false;
            cursor_      = (cursor_ + delta % kSettingsRows + kSettingsRows) % kSettingsRows;
            break;
        case Screen::Tuner: break;
    }
}

void Ui::OnPush(uint32_t now_ms)
{
    Touch(now_ms);
    if(pedal_.TunerMode())
    {
        pedal_.ExitTuner();
        GoHome();
        return;
    }
    switch(screen_)
    {
        case Screen::Home:
            if(pedal_.Mode() == SwMode::AB)
                pedal_.Tap(now_ms);
            else
                OpenList(0);
            break;
        case Screen::EffectList:
            pedal_.SelectEffect(list_slot_, ListIdAt(cursor_));
            GoHome();
            break;
        case Screen::Settings:
            if(cursor_ == kRowMode)
                pedal_.SetSwMode(pedal_.Mode() == SwMode::AB ? SwMode::BypassTap : SwMode::AB);
            else if(cursor_ == kRowUpdate)
            {
                // Two pushes: the first arms, the second reboots into DFU.
                if(confirm_dfu_)
                    bootloader_request_ = true;
                confirm_dfu_ = !confirm_dfu_;
            }
            break;
        case Screen::Tuner: break;
    }
}

void Ui::OnLongPush(uint32_t now_ms)
{
    Touch(now_ms);
    confirm_dfu_ = false;
    switch(screen_)
    {
        case Screen::Home: OpenList(0); break;
        case Screen::EffectList:
            if(list_slot_ == 0)
                OpenList(1);
            else
            {
                screen_ = Screen::Settings;
                cursor_ = 0;
            }
            break;
        case Screen::Settings: GoHome(); break;
        case Screen::Tuner: break;
    }
}

void Ui::Tick(uint32_t now_ms)
{
    if(pedal_.TunerMode())
        screen_ = Screen::Tuner;
    else if(screen_ == Screen::Tuner)
        GoHome();
    else if(screen_ != Screen::Home && now_ms - last_input_ms_ > kIdleMs && !confirm_dfu_)
        GoHome();
}

// ---------------------------------------------------------------------------
void Ui::Render(Framebuffer& fb, uint32_t now_ms)
{
    fb.Clear();
    switch(screen_)
    {
        case Screen::Home: RenderHome(fb, now_ms); break;
        case Screen::EffectList: RenderList(fb); break;
        case Screen::Settings: RenderSettings(fb); break;
        case Screen::Tuner: RenderTuner(fb); break;
    }
}

void Ui::RenderHome(Framebuffer& fb, uint32_t now_ms)
{
    // Slot rows: "A" badge (filled when on) + name. Status icons at the right.
    for(int s = 0; s < kNumSlots; s++)
    {
        const int  y  = s * 10;
        const bool on = pedal_.SlotOn(s) && pedal_.SlotFx(s) != 0;
        fb.FillRect(0, y, 9, 9, on);
        fb.Rect(0, y, 9, 9, true);
        char letter[2] = {static_cast<char>('A' + s), 0};
        fb.Text(2, y + 1, letter, 1, !on);
        char name[18];
        Truncate(name, sizeof name, pedal_.SlotFx(s) == 0 ? "-" : pedal_.SlotName(s));
        fb.Text(12, y + 1, name);
    }
    if(pedal_.LinkUp())
        DrawIcon(fb, 120, 0, kBleIcon, 7);
    if(clip_)
    {
        // Input clipping: inverse "CLIP" tag between the slot-A name and the BLE icon.
        fb.FillRect(88, 0, 28, 9, true);
        fb.Text(90, 1, "CLIP", 1, false);
    }
    if(pedal_.Bypassed())
    {
        fb.FillRect(104, 10, 24, 9, true);
        fb.Text(106, 11, "BYP", 1, false);
    }
    else if(pedal_.TempoMs() > 0.f)
    {
        char t[12];
        std::snprintf(t, sizeof t, "%dms", static_cast<int>(pedal_.TempoMs() + 0.5f));
        fb.TextRight(127, 11, t);
        // tempo dot blinks with the right LED
        if(pedal_.LedRight(now_ms))
            fb.FillRect(99 - 6, 12, 4, 4, true);
    }
    fb.HLine(0, 21, 128);

    // Four knob cells, 2 x 2: label row + bar/value row. With an expression
    // pedal plugged in the cells tighten by 4 px each and a fifth row "E"
    // appears at the bottom (hidden otherwise: an empty jack is not a knob).
    const bool exp    = pedal_.ExpressionPlugged();
    const int  cell_h = exp ? 16 : 20;
    const int  top    = exp ? 23 : 24;
    const int  bar_dy = exp ? 8 : 10;
    for(int k = 0; k < kKnobCount && k < 4; k++)
    {
        const int     cx = (k % 2) * 64;
        const int     cy = top + (k / 2) * cell_h;
        const KnobMap m  = pedal_.Knobs().MapOf(k);
        char          num[2] = {static_cast<char>('1' + k), 0};
        fb.Text(cx, cy, num);
        if(!m.Assigned() || m.slot >= kNumSlots || m.param >= pedal_.Ctl(m.slot)->NumParams())
        {
            fb.Text(cx + 8, cy, "-");
            continue;
        }
        const GraphInstance* g = pedal_.Ctl(m.slot);
        const Param&         p = g->ParamAt(m.param);
        char                 label[12];
        std::snprintf(label, sizeof label, "%c %s", 'A' + m.slot, p.short_name); // <= 7 chars, fits the 64 px cell
        fb.Text(cx + 8, cy, label);
        const float norm = g->GetParam(m.param);
        fb.Bar(cx + 1, cy + bar_dy, 24, 7, norm);
        char val[12];
        p.Format(norm, val, sizeof val);
        fb.TextRight(cx + 62, cy + bar_dy, val);
    }
    if(exp)
    {
        const int     ey = 55;
        const KnobMap m  = pedal_.Knobs().MapOf(kExpKnob);
        fb.Text(0, ey, "E");
        const float pos = pedal_.Expression() * 0.001f;
        if(!m.Assigned() || m.slot >= kNumSlots || m.param >= pedal_.Ctl(m.slot)->NumParams())
        {
            fb.Text(8, ey, "-"); // plugged, not mapped: the app assigns knob 5
            fb.Bar(60, ey, 30, 7, pos);
            return;
        }
        const GraphInstance* g = pedal_.Ctl(m.slot);
        const Param&         p = g->ParamAt(m.param);
        char                 label[12];
        std::snprintf(label, sizeof label, "%c %s", 'A' + m.slot, p.short_name);
        fb.Text(8, ey, label);
        fb.Bar(60, ey, 30, 7, pos);
        char val[12];
        p.Format(g->GetParam(m.param), val, sizeof val);
        fb.TextRight(127, ey, val);
    }
}

void Ui::RenderList(Framebuffer& fb)
{
    char title[24];
    std::snprintf(title, sizeof title, " SLOT %c: EFFECT", 'A' + list_slot_);
    fb.FillRect(0, 0, 128, 9, true);
    fb.Text(0, 1, title, 1, false);
    const int n = ListCount();
    for(int row = 0; row < kListRows; row++)
    {
        const int idx = scroll_ + row;
        if(idx >= n)
            break;
        const int        y  = 10 + row * 9;
        const int        id = ListIdAt(idx);
        EffectBank::Info info;
        pedal_.Bank().GetInfo(id, &info);
        char line[32];
        std::snprintf(line, sizeof line, "%c%s%s", id == pedal_.SlotFx(list_slot_) ? '*' : ' ', info.name,
                      id >= EffectBank::kCustomBase ? " ~" : "");
        fb.Text(8, y, line);
        if(idx == cursor_)
            fb.InvertRect(0, y - 1, 128, 9);
    }
    if(n > kListRows) // scrollbar
    {
        fb.VLine(127, 10, 54);
        const int h = 54 * kListRows / n;
        const int y = 10 + (54 - h) * scroll_ / (n - kListRows);
        fb.FillRect(125, y, 3, h < 4 ? 4 : h, true);
    }
}

void Ui::RenderSettings(Framebuffer& fb)
{
    fb.FillRect(0, 0, 128, 9, true);
    fb.Text(0, 1, " SETTINGS", 1, false);
    char rows[kSettingsRows][32];
    std::snprintf(rows[kRowMode], 32, "Switches: %s", SwModeName(pedal_.Mode()));
    std::snprintf(rows[kRowUpdate], 32, confirm_dfu_ ? "Update FW? push=yes" : "Update firmware (USB)");
    std::snprintf(rows[kRowCpu], 32, "CPU %d%% (max %d%%)", static_cast<int>(cpu_avg_ * 100.f + 0.5f),
                  static_cast<int>(cpu_max_ * 100.f + 0.5f));
    std::snprintf(rows[kRowLink], 32, "Phone: %s", pedal_.LinkUp() ? "connected" : "-");
    std::snprintf(rows[kRowVersion], 32, "Firmware %s", fw_version_);
    for(int r = 0; r < kSettingsRows; r++)
    {
        const int y = 12 + r * 10;
        fb.Text(6, y, rows[r]);
        if(r == cursor_)
            fb.InvertRect(0, y - 1, 128, 9);
    }
}

void Ui::RenderTuner(Framebuffer& fb)
{
    fb.Text(34, 4, "TUNER", 2);
    fb.Text(10, 26, "coming in a later", 1);
    fb.Text(10, 36, "firmware", 1);
    fb.HLine(0, 50, 128);
    fb.Text(4, 54, "press L or turn to exit");
}

} // namespace btp
