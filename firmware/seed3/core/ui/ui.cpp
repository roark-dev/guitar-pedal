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

int Ui::TargetCount() const
{
    return 1 + pedal_.Ctl(0)->NumParams() + pedal_.Ctl(1)->NumParams();
}

KnobMap Ui::TargetAt(int index) const
{
    if(index <= 0)
        return KnobMap{-1, -1};
    index--;
    const int na = pedal_.Ctl(0)->NumParams();
    if(index < na)
        return KnobMap{0, static_cast<int8_t>(index)};
    index -= na;
    if(index < pedal_.Ctl(1)->NumParams())
        return KnobMap{1, static_cast<int8_t>(index)};
    return KnobMap{-1, -1};
}

int Ui::TargetIndexOf(KnobMap m) const
{
    if(!m.Assigned())
        return 0;
    return m.slot == 0 ? 1 + m.param : 1 + pedal_.Ctl(0)->NumParams() + m.param;
}

void Ui::GoHome()
{
    screen_      = Screen::Home;
    editing_     = false;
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
        case Screen::Mapping:
            if(editing_)
            {
                const int n  = TargetCount();
                edit_target_ = (edit_target_ + delta % n + n) % n;
            }
            else
                cursor_ = (cursor_ + delta % kKnobCount + kKnobCount) % kKnobCount;
            break;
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
            {
                screen_    = Screen::EffectList;
                list_slot_ = 0;
                // cursor on the effect currently loaded
                const int n = ListCount();
                cursor_     = 0;
                for(int i = 0; i < n; i++)
                    if(ListIdAt(i) == pedal_.SlotFx(0))
                        cursor_ = i;
                scroll_ = cursor_ >= kListRows ? cursor_ - kListRows + 1 : 0;
            }
            break;
        case Screen::EffectList:
            pedal_.SelectEffect(list_slot_, ListIdAt(cursor_));
            GoHome();
            break;
        case Screen::Mapping:
            if(!editing_)
            {
                editing_     = true;
                edit_target_ = TargetIndexOf(pedal_.Knobs().MapOf(cursor_));
            }
            else
            {
                GraphInstance* ctl[kNumSlots] = {pedal_.Ctl(0), pedal_.Ctl(1)};
                pedal_.Knobs().Map(cursor_, TargetAt(edit_target_), ctl);
                editing_ = false;
            }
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
    editing_ = false;
    switch(screen_)
    {
        case Screen::Home:
            screen_    = Screen::EffectList;
            list_slot_ = 0;
            cursor_ = scroll_ = 0;
            break;
        case Screen::EffectList:
            if(list_slot_ == 0)
            {
                list_slot_ = 1;
                cursor_ = scroll_ = 0;
            }
            else
            {
                screen_ = Screen::Mapping;
                cursor_ = 0;
            }
            break;
        case Screen::Mapping:
            screen_ = Screen::Settings;
            cursor_ = 0;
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
        case Screen::Mapping: RenderMapping(fb); break;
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

    // Four knob cells, 2 x 2: label row + bar/value row.
    for(int k = 0; k < kKnobCount && k < 4; k++)
    {
        const int     cx = (k % 2) * 64;
        const int     cy = 24 + (k / 2) * 20;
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
        std::snprintf(label, sizeof label, "%c %.7s", 'A' + m.slot, p.name);
        fb.Text(cx + 8, cy, label);
        const float norm = g->GetParam(m.param);
        fb.Bar(cx + 1, cy + 10, 24, 7, norm);
        char val[12];
        p.Format(norm, val, sizeof val);
        fb.TextRight(cx + 62, cy + 10, val);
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

void Ui::RenderMapping(Framebuffer& fb)
{
    fb.FillRect(0, 0, 128, 9, true);
    fb.Text(0, 1, " KNOB MAP", 1, false);
    for(int k = 0; k < kKnobCount; k++)
    {
        const int y = 12 + k * 12;
        char      line[40];
        KnobMap   m = (editing_ && k == cursor_) ? TargetAt(edit_target_) : pedal_.Knobs().MapOf(k);
        if(!m.Assigned())
            std::snprintf(line, sizeof line, "%d  -", k + 1);
        else
            std::snprintf(line, sizeof line, "%d  %c:%s", k + 1, 'A' + m.slot, pedal_.Ctl(m.slot)->ParamAt(m.param).name);
        fb.Text(8, y, line);
        if(k == cursor_)
        {
            if(editing_)
            {
                fb.Text(0, y, ">");
                fb.Rect(6, y - 2, 120, 11, true);
            }
            else
                fb.InvertRect(0, y - 2, 128, 11);
        }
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
