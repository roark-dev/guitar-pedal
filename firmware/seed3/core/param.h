#pragma once
// Exposed-parameter descriptor: how a normalized 0..1 knob value maps to a
// physical value a human (OLED, phone app) can read. Values on the wire are
// 0..1000 fixed point (PROTOCOL.md); internally everything is float 0..1.
//
// Curves follow EFFECT_GRAPH.md (`lin`, `log`, `exp`) plus `enum` for
// discrete choices (a firmware extension: an exposed param may carry a
// `values` list; see primitives.json "curves").
#include <cstddef>
#include <cstdint>

namespace btp
{

constexpr int kMaxParams     = 6;  // exposed params per effect (EFFECT_GRAPH.md)
constexpr int kMaxKnobs      = 5;  // 4 pots (3 fitted minimum) + the expression pedal as knob 5
constexpr int kNameLen       = 16; // protocol name token length
constexpr int kShortNameLen  = 7;  // OLED knob label (64 px cell: "A " + 7 chars)
constexpr int kMaxEnumValues = 6;

enum class Curve : uint8_t
{
    Lin,  // display = min + x * (max - min)
    Log,  // display = min * (max/min)^x        (min > 0): time, frequency
    Exp,  // display = min + x^2 * (max - min)  : fine control near min
    Enum, // display = round(x * (count-1)), shown as values[i]
    Db,   // display = min + x * (max - min) in dB; node targets receive 10^(dB/20)
          // (linear amplitude) before scale/offset. v1.1 firmware extension.
};

struct Param
{
    char  name[kNameLen + 1];
    char  short_name[kShortNameLen + 1]; // OLED only; the protocol always uses `name`
    char  unit[8]; // protocol token: "ms" "Hz" "%" "dB" "none" ...
    float min, max;
    float def; // normalized 0..1
    Curve curve;
    int   enum_count;
    char  values[kMaxEnumValues][8];

    float ToDisplay(float norm) const;
    float FromDisplay(float display) const; // inverse, clamped to 0..1
    // Human-readable "350ms" / "45%" / "2.5Hz" / "Tri", NUL-terminated,
    // truncates. Returns characters written. Kept short: the OLED home screen
    // has ~6 characters per knob column.
    int Format(float norm, char* out, size_t n) const;
    // Fills short_name from name: a dictionary of usual abbreviations
    // (Feedback -> Fdbk, PreDelay -> PreDly, Resonance -> Reso ...), otherwise
    // lowercase vowels are dropped from the right until it fits 7 characters.
    void ComputeShortName();
};

// Exposed for tests: the abbreviation rule on its own.
void ShortDisplayName(const char* name, char* out, size_t out_len);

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

// Builders used by tests and built-in descriptions.
Param MakeParam(const char* name, const char* unit, float min, float max, float def_display, Curve curve);
Param MakeEnumParam(const char* name, const char* const* values, int count, int def_index);

} // namespace btp
