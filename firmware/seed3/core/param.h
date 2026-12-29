#pragma once
// Parameter descriptor: how a normalized 0..1 value maps to something a human
// (OLED, phone app) can read. Values on the wire are 0..1000 fixed point
// (PROTOCOL.md); internally everything is float 0..1 so effects never see units.
#include <cstddef>
#include <cstdint>

namespace btp
{

constexpr int kMaxParams = 6; // per effect; keeps Effect storage static
constexpr int kMaxKnobs  = 4; // 3 fitted + optional 4th (PINMAP A4)

enum class Scale : uint8_t
{
    Linear,  // display = min + norm * (max - min)
    Log,     // display = min * (max/min)^norm   (time, frequency: equal ratios per knob degree)
    Percent, // display = norm * 100
    Enum,    // display = enum_names[round(norm * (count-1))]
};

struct Param
{
    const char*        name;  // [A-Za-z0-9_-]{1,16}, no spaces (protocol token)
    const char*        unit;  // protocol token: "ms" "Hz" "%" "dB" or "none"
    float              def;   // default, normalized 0..1
    Scale              scale;
    float              min; // display range for Linear/Log
    float              max;
    const char* const* enum_names; // Enum only
    int                enum_count; // Enum only

    float ToDisplay(float norm) const;
    float FromDisplay(float display) const; // inverse, clamped to 0..1
    // Human-readable "350ms" / "45%" / "2.0Hz" / "Tri", NUL-terminated, truncates.
    // Returns characters written (excluding NUL). Kept short: the OLED home
    // screen has ~6 characters per knob column.
    int Format(float norm, char* out, size_t n) const;
};

// Helpers shared by firmware + tests.
inline float Clamp01(float v)
{
    return v < 0.f ? 0.f : (v > 1.f ? 1.f : v);
}
inline int NormToWire(float norm)
{
    return static_cast<int>(Clamp01(norm) * 1000.f + 0.5f);
}
inline float WireToNorm(int v)
{
    return Clamp01(static_cast<float>(v) * 0.001f);
}

// Convenience constructors so effect tables stay readable.
constexpr Param LinearParam(const char* name, const char* unit, float min, float max, float def)
{
    return Param{name, unit, def, Scale::Linear, min, max, nullptr, 0};
}
constexpr Param LogParam(const char* name, const char* unit, float min, float max, float def)
{
    return Param{name, unit, def, Scale::Log, min, max, nullptr, 0};
}
constexpr Param PercentParam(const char* name, float def)
{
    return Param{name, "%", def, Scale::Percent, 0.f, 100.f, nullptr, 0};
}
constexpr Param EnumParam(const char* name, const char* const* names, int count, float def)
{
    return Param{name, "none", def, Scale::Enum, 0.f, 0.f, names, count};
}

} // namespace btp
