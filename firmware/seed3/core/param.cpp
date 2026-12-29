#include "param.h"
#include <cmath>
#include <cstdio>

namespace btp
{

float Param::ToDisplay(float norm) const
{
    norm = Clamp01(norm);
    switch(scale)
    {
        case Scale::Linear: return min + norm * (max - min);
        case Scale::Log: return min * std::pow(max / min, norm);
        case Scale::Percent: return norm * 100.f;
        case Scale::Enum:
            return static_cast<float>(
                static_cast<int>(norm * (enum_count - 1) + 0.5f));
    }
    return norm;
}

float Param::FromDisplay(float d) const
{
    switch(scale)
    {
        case Scale::Linear: return Clamp01((d - min) / (max - min));
        case Scale::Log:
            if(d <= min)
                return 0.f;
            return Clamp01(std::log(d / min) / std::log(max / min));
        case Scale::Percent: return Clamp01(d * 0.01f);
        case Scale::Enum:
            return enum_count > 1 ? Clamp01(d / (enum_count - 1)) : 0.f;
    }
    return 0.f;
}

int Param::Format(float norm, char* out, size_t n) const
{
    if(n == 0)
        return 0;
    float d = ToDisplay(norm);
    int   w = 0;
    switch(scale)
    {
        case Scale::Enum:
        {
            int idx = static_cast<int>(d);
            if(idx < 0)
                idx = 0;
            if(idx >= enum_count)
                idx = enum_count - 1;
            w = std::snprintf(out, n, "%s", enum_names[idx]);
            break;
        }
        case Scale::Percent: w = std::snprintf(out, n, "%d%%", (int)(d + 0.5f)); break;
        default:
            // One decimal below 10 (e.g. "2.5Hz"), integers above ("350ms"):
            // the OLED column is six characters wide. No "%f": newlib-nano on
            // the target has no float printf unless linked with -u _printf_float.
            if(d < 10.f && (max - min) < 100.f)
            {
                int tenths = static_cast<int>(d * 10.f + 0.5f);
                w = std::snprintf(out, n, "%d.%d%s", tenths / 10, tenths % 10, unit);
            }
            else
                w = std::snprintf(out, n, "%d%s", (int)(d + 0.5f), unit);
            break;
    }
    if(w < 0)
    {
        out[0] = 0;
        return 0;
    }
    return w >= (int)n ? (int)n - 1 : w;
}

} // namespace btp
