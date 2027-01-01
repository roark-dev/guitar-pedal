#include "param.h"
#include <cmath>
#include <cstdio>
#include <cstring>

namespace btp
{

static void CopyStr(char* dst, size_t n, const char* src)
{
    std::strncpy(dst, src ? src : "", n - 1);
    dst[n - 1] = 0;
}

// Common parameter words and their pedal-world abbreviations (<= 7 chars).
// Matched case-insensitively against the whole name.
static const struct
{
    const char* name;
    const char* abbr;
} kShortNames[] = {
    {"Feedback", "Fdbk"},   {"PreDelay", "PreDly"}, {"Predelay", "PreDly"}, {"Resonance", "Reso"},
    {"Threshold", "Thresh"}, {"Attack", "Atk"},     {"Release", "Rel"},     {"Sustain", "Sus"},
    {"Frequency", "Freq"},  {"Cutoff", "Cutoff"},   {"Intensity", "Intens"}, {"Saturation", "Sat"},
    {"Presence", "Pres"},   {"Character", "Char"},  {"Modulation", "Mod"},  {"Regen", "Regen"},
    {"Diffusion", "Diffus"}, {"Brightness", "Bright"}, {"Treble", "Treble"}, {"Volume", "Vol"},
    {"Balance", "Bal"},     {"Spread", "Spread"},   {"Density", "Dens"},    {"Smoothing", "Smooth"},
};

static bool IEquals(const char* a, const char* b)
{
    for(; *a && *b; a++, b++)
    {
        char ca = *a, cb = *b;
        if(ca >= 'A' && ca <= 'Z')
            ca = static_cast<char>(ca - 'A' + 'a');
        if(cb >= 'A' && cb <= 'Z')
            cb = static_cast<char>(cb - 'A' + 'a');
        if(ca != cb)
            return false;
    }
    return *a == 0 && *b == 0;
}

void ShortDisplayName(const char* name, char* out, size_t out_len)
{
    if(out_len == 0)
        return;
    for(const auto& e : kShortNames)
        if(IEquals(name, e.name))
        {
            CopyStr(out, out_len, e.abbr);
            return;
        }
    char buf[kNameLen + 1];
    CopyStr(buf, sizeof buf, name);
    size_t len = std::strlen(buf);
    // Drop lowercase vowels from the right (never the first character) until it fits.
    for(size_t i = len; i > 1 && len > static_cast<size_t>(kShortNameLen);)
    {
        i--;
        const char c = buf[i];
        if(c == 'a' || c == 'e' || c == 'i' || c == 'o' || c == 'u')
        {
            std::memmove(buf + i, buf + i + 1, len - i); // includes the NUL
            len--;
        }
    }
    if(len > static_cast<size_t>(kShortNameLen))
        buf[kShortNameLen] = 0;
    CopyStr(out, out_len, buf);
}

void Param::ComputeShortName()
{
    ShortDisplayName(name, short_name, sizeof short_name);
}

Param MakeParam(const char* name, const char* unit, float min, float max, float def_display, Curve curve)
{
    Param p{};
    CopyStr(p.name, sizeof p.name, name);
    p.ComputeShortName();
    CopyStr(p.unit, sizeof p.unit, unit);
    p.min        = min;
    p.max        = max;
    p.curve      = curve;
    p.enum_count = 0;
    p.def        = p.FromDisplay(def_display);
    return p;
}

Param MakeEnumParam(const char* name, const char* const* values, int count, int def_index)
{
    Param p{};
    CopyStr(p.name, sizeof p.name, name);
    p.ComputeShortName();
    CopyStr(p.unit, sizeof p.unit, "none");
    p.curve      = Curve::Enum;
    p.enum_count = count > kMaxEnumValues ? kMaxEnumValues : count;
    for(int i = 0; i < p.enum_count; i++)
        CopyStr(p.values[i], sizeof p.values[i], values[i]);
    p.min = 0.f;
    p.max = static_cast<float>(p.enum_count - 1);
    p.def = p.FromDisplay(static_cast<float>(def_index));
    return p;
}

float Param::ToDisplay(float norm) const
{
    norm = Clamp01(norm);
    switch(curve)
    {
        case Curve::Lin:
        case Curve::Db: return min + norm * (max - min); // Db: the display is in dB, linear
        case Curve::Log: return min * std::pow(max / min, norm);
        case Curve::Exp: return min + norm * norm * (max - min);
        case Curve::Enum:
            return static_cast<float>(
                static_cast<int>(norm * (enum_count - 1) + 0.5f));
    }
    return norm;
}

float Param::FromDisplay(float d) const
{
    switch(curve)
    {
        case Curve::Lin:
        case Curve::Db: return (max == min) ? 0.f : Clamp01((d - min) / (max - min));
        case Curve::Log:
            if(d <= min || min <= 0.f || max <= min)
                return 0.f;
            return Clamp01(std::log(d / min) / std::log(max / min));
        case Curve::Exp:
            if(max == min)
                return 0.f;
            return Clamp01(std::sqrt(Clamp01((d - min) / (max - min))));
        case Curve::Enum:
            return enum_count > 1 ? Clamp01(d / (enum_count - 1)) : 0.f;
    }
    return 0.f;
}

int Param::Format(float norm, char* out, size_t n) const
{
    if(n == 0)
        return 0;
    const float d = ToDisplay(norm);
    int         w = 0;
    if(curve == Curve::Enum)
    {
        int idx = static_cast<int>(d);
        if(idx < 0)
            idx = 0;
        if(idx >= enum_count)
            idx = enum_count > 0 ? enum_count - 1 : 0;
        w = std::snprintf(out, n, "%s", enum_count > 0 ? values[idx] : "?");
    }
    else
    {
        const bool  pct   = unit[0] == '%' && unit[1] == 0;
        const bool  none  = std::strcmp(unit, "none") == 0;
        const char* u     = (pct || none) ? (pct ? "%" : "") : unit;
        const float range = max > min ? max - min : min - max;
        // One decimal below 10 (e.g. "2.5Hz") when the range is small,
        // integers otherwise ("350ms"). No "%f": newlib-nano on the target
        // has no float printf unless linked with -u _printf_float.
        if(std::fabs(d) < 10.f && range < 100.f && !pct)
        {
            const int   tenths = static_cast<int>(std::fabs(d) * 10.f + 0.5f);
            const char* sign   = d < -0.05f ? "-" : "";
            w = std::snprintf(out, n, "%s%d.%d%s", sign, tenths / 10, tenths % 10, u);
        }
        else if(std::fabs(d) >= 1000.f && !pct)
        {
            // "2.4kHz" instead of "2366Hz": keeps the OLED column to 6 chars.
            const int tenths = static_cast<int>(std::fabs(d) / 100.f + 0.5f);
            w = std::snprintf(out, n, "%s%d.%dk%s", d < 0.f ? "-" : "", tenths / 10, tenths % 10, u);
        }
        else
        {
            const int v = static_cast<int>(d < 0.f ? d - 0.5f : d + 0.5f);
            w           = std::snprintf(out, n, "%d%s", v, u);
        }
    }
    if(w < 0)
    {
        out[0] = 0;
        return 0;
    }
    return w >= static_cast<int>(n) ? static_cast<int>(n) - 1 : w;
}

} // namespace btp
