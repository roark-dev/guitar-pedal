// Renders demo WAVs so Ben can hear the effects before any hardware exists.
//
//   render_demo <out-dir>
//
// 1. Synthesises a 6 s dry clip: seven Karplus–Strong plucked notes followed
//    by a strummed E-minor chord, 48 kHz mono, normalised to -6 dBFS peak.
// 2. Runs it through every effect (same block size as the pedal) at two
//    settings each and writes 16-bit PCM WAVs.
// 3. Prints peak/RMS per file and exits non-zero if any file would clip
//    (peak > -0.5 dBFS) — the chunk-2 acceptance criterion.
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include "effect_bank.h"
#include "graph.h"
#include "host_pools.h"
#include <fstream>
#include <sstream>

using namespace btp;

namespace
{
constexpr float  kSr      = kSampleRate;
constexpr double kSeconds = 6.0;

struct Rng
{
    uint32_t s = 0x9E3779B9u;
    float    Next()
    {
        s ^= s << 13;
        s ^= s >> 17;
        s ^= s << 5;
        return (static_cast<float>(s & 0xFFFFFF) / 8388608.f) - 1.f;
    }
};

// Minimal Karplus–Strong string: noise burst -> fractional delay loop with a
// two-point average (loss + lowpass) and a one-pole "pick brightness" filter
// on the excitation. Good enough to sound like a plucked string.
struct KsString
{
    std::vector<float> storage;
    DelayBuffer        line;
    float              delay_samples = 100.f;
    float              loss          = 0.996f;
    float              prev          = 0.f;
    bool               active        = false;

    void Pluck(float hz, float brightness, float amp, Rng& rng)
    {
        delay_samples = kSr / hz;
        storage.assign(static_cast<size_t>(delay_samples) + 8, 0.f);
        line.Init(storage.data(), storage.size());
        // Longer strings decay slower in real guitars; scale loss with pitch.
        loss = 0.9985f - 0.0025f * (hz / 660.f);
        // Excitation = plucked-string initial displacement (a triangle with its
        // apex at the pick position, harmonics fall as 1/n^2 so the fundamental
        // dominates and the note sounds like a fingered pluck) plus a little
        // low-passed noise for pick "chiff". Pure white noise makes every
        // harmonic equally loud and sounds like a harpsichord.
        const size_t n    = static_cast<size_t>(delay_samples);
        const size_t pick = n / 6 + static_cast<size_t>(n * 0.15f * brightness);
        OnePole      lp;
        lp.Reset();
        lp.SetCutoff(hz * 6.f, kSr);
        for(size_t i = 0; i < n; i++)
        {
            float tri = i < pick ? static_cast<float>(i) / pick
                                 : static_cast<float>(n - i) / (n - pick);
            tri = tri * 2.f - 1.f; // zero-mean so the loop carries no DC
            const float noise = lp.Process(rng.Next());
            line.Write((tri * 0.8f + noise * (0.2f + 0.3f * brightness)) * amp);
        }
        prev   = 0.f;
        active = true;
    }
    float Tick()
    {
        if(!active)
            return 0.f;
        float y   = line.Read(delay_samples);
        float out = 0.5f * (y + prev) * loss;
        prev      = y;
        line.Write(out);
        return out;
    }
};

std::vector<float> SynthDry(Rng& rng)
{
    const size_t       n = static_cast<size_t>(kSeconds * kSr);
    std::vector<float> buf(n, 0.f);
    struct Event
    {
        double t;
        float  hz;
        float  bright;
        float  amp;
    };
    // E minor pentatonic phrase, then an Em chord strummed low to high.
    const Event events[] = {
        {0.00, 164.81f, 0.6f, 0.9f}, // E3
        {0.45, 196.00f, 0.6f, 0.8f}, // G3
        {0.90, 220.00f, 0.7f, 0.8f}, // A3
        {1.35, 246.94f, 0.7f, 0.8f}, // B3
        {1.80, 293.66f, 0.8f, 0.8f}, // D4
        {2.25, 329.63f, 0.8f, 0.9f}, // E4
        {2.70, 246.94f, 0.6f, 0.7f}, // B3
        // strum: 22 ms between strings
        {3.600, 82.41f, 0.5f, 0.8f},  // E2
        {3.622, 123.47f, 0.5f, 0.8f}, // B2
        {3.644, 164.81f, 0.6f, 0.8f}, // E3
        {3.666, 196.00f, 0.6f, 0.8f}, // G3
        {3.688, 246.94f, 0.7f, 0.8f}, // B3
        {3.710, 329.63f, 0.7f, 0.8f}, // E4
    };
    const size_t         nv = sizeof(events) / sizeof(events[0]);
    std::vector<KsString> voices(nv);
    for(size_t v = 0; v < nv; v++)
    {
        voices[v].Pluck(events[v].hz, events[v].bright, events[v].amp, rng);
        const size_t start = static_cast<size_t>(events[v].t * kSr);
        for(size_t i = start; i < n; i++)
            buf[i] += voices[v].Tick();
    }
    // Gentle high-pass to remove the KS DC wobble, then normalise to -6 dBFS.
    OnePoleHp hp;
    hp.Reset();
    hp.SetCutoff(30.f, kSr);
    float peak = 0.f;
    for(auto& s : buf)
    {
        s    = hp.Process(s);
        peak = std::max(peak, std::fabs(s));
    }
    const float target = std::pow(10.f, -6.f / 20.f);
    if(peak > 0.f)
        for(auto& s : buf)
            s *= target / peak;
    // Quantize to 16 bits here, so the effects process exactly what dry.wav
    // holds: render_graph reading dry.wav must produce bit-identical output.
    for(auto& s : buf)
        s = std::lrint(std::max(-1.f, std::min(1.f, s)) * 32767.f) / 32767.f;
    return buf;
}

std::vector<float> Render(GraphInstance& fx, const std::vector<float>& dry)
{
    std::vector<float> out(dry.size(), 0.f);
    float              o[kBlock], in[kBlock];
    for(size_t pos = 0; pos < dry.size(); pos += kBlock)
    {
        const size_t n = std::min(kBlock, dry.size() - pos);
        std::memset(in, 0, sizeof in);
        std::memcpy(in, dry.data() + pos, n * sizeof(float));
        fx.Process(in, o, kBlock);
        std::memcpy(out.data() + pos, o, n * sizeof(float));
    }
    return out;
}

bool WriteWav16(const std::string& path, const std::vector<float>& x, uint32_t sr)
{
    FILE* f = std::fopen(path.c_str(), "wb");
    if(!f)
        return false;
    auto u32 = [&](uint32_t v) { std::fwrite(&v, 4, 1, f); };
    auto u16 = [&](uint16_t v) { std::fwrite(&v, 2, 1, f); };
    const uint32_t data_bytes = static_cast<uint32_t>(x.size() * 2);
    std::fwrite("RIFF", 1, 4, f);
    u32(36 + data_bytes);
    std::fwrite("WAVE", 1, 4, f);
    std::fwrite("fmt ", 1, 4, f);
    u32(16);
    u16(1); // PCM
    u16(1); // mono
    u32(sr);
    u32(sr * 2);
    u16(2);
    u16(16);
    std::fwrite("data", 1, 4, f);
    u32(data_bytes);
    for(float s : x)
    {
        float c = s > 1.f ? 1.f : (s < -1.f ? -1.f : s);
        int   v = static_cast<int>(std::lrint(c * 32767.f));
        u16(static_cast<uint16_t>(static_cast<int16_t>(v)));
    }
    std::fclose(f);
    return true;
}

struct Stats
{
    float peak_db, rms_db;
};
Stats Measure(const std::vector<float>& x)
{
    float  peak = 0.f;
    double ss   = 0.0;
    for(float s : x)
    {
        peak = std::max(peak, std::fabs(s));
        ss += double(s) * s;
    }
    const float rms = x.empty() ? 0.f : static_cast<float>(std::sqrt(ss / x.size()));
    auto db = [](float v) { return v > 0.f ? 20.f * std::log10(v) : -120.f; };
    return {db(peak), db(rms)};
}

struct Job
{
    const char* file;
    int         fx_id;         // built-in id, or 0 = the custom graph `json_file`
    const char* json_file;     // relative to the repo root, for fx_id 0
    float       p[kMaxParams]; // normalized; use -1 to keep the default
    float       tempo_ms;      // >0: apply via SetTempoMs after params
};

std::string ReadFile(const std::string& path)
{
    std::ifstream f(path);
    std::stringstream ss;
    ss << f.rdbuf();
    return ss.str();
}
} // namespace

int main(int argc, char** argv)
{
    if(argc < 2)
    {
        std::fprintf(stderr, "usage: render_demo <out-dir>\n");
        return 2;
    }
    const std::string out_dir = argv[1];
    Rng               rng;
    RamGraphStore     store;
    EffectBank        bank;
    if(!bank.Init(&store))
    {
        std::fprintf(stderr, "a built-in graph failed to validate\n");
        return 1;
    }
    HostPools pools;

    const std::vector<float> dry = SynthDry(rng);

    // Built-in param order: Delay Time/Feedback/Mix/Tone, Tremolo Rate/Depth/Shape/Level,
    // Reverb Size/Damp/Mix/PreDelay, Overdrive Drive/Tone/Level/Shape, Chorus Rate/Depth/Mix/Feedback.
    const Job jobs[] = {
        {"delay-slap.wav",     1, nullptr, {-1.f, 0.21f, 0.35f, 0.7f, -1, -1}, 110.f},
        {"delay-long.wav",     1, nullptr, {-1.f, 0.58f, 0.45f, 0.6f, -1, -1}, 450.f},
        {"tremolo.wav",        2, nullptr, {0.62f, 0.75f, 0.0f, 0.5f, -1, -1}, 0.f},
        {"tremolo-square.wav", 2, nullptr, {0.55f, 0.9f, 1.0f, 0.5f, -1, -1}, 0.f},
        {"reverb-room.wav",    3, nullptr, {0.25f, 0.55f, 0.30f, 0.1f, -1, -1}, 0.f},
        {"reverb-hall.wav",    3, nullptr, {0.95f, 0.25f, 0.50f, 0.3f, -1, -1}, 0.f},
        {"overdrive.wav",      4, nullptr, {0.67f, 0.5f, 0.60f, 0.0f, -1, -1}, 0.f},
        {"overdrive-hot.wav",  4, nullptr, {0.97f, 0.7f, 0.50f, 1.0f, -1, -1}, 0.f},
        {"chorus.wav",         5, nullptr, {-1.f, 0.4f, 0.50f, 0.0f, -1, -1}, 0.f},
        {"chorus-deep.wav",    5, nullptr, {0.35f, 0.9f, 0.60f, 0.3f, -1, -1}, 0.f},
        {"wobbleverb.wav",     0, "protocol/examples/wobbleverb.json", {-1.f, -1.f, -1.f, -1, -1, -1}, 0.f},
        // v1.1 built-ins: Phaser Rate/Depth/Regen/Stages, EQ Low/Mid/High/Level/MidFreq,
        // Comp Threshold/Ratio/Release/Makeup/Attack, Boost Gain/Tilt/Level.
        {"phaser.wav",         6, nullptr, {0.367f, 0.6f, 0.444f, 0.0f, -1, -1}, 0.f},   // 0.5 Hz, 60 %, regen 40 %, 4 stages
        {"phaser-8stage.wav",  6, nullptr, {0.209f, 0.8f, 0.556f, 1.0f, -1, -1}, 0.f},   // 0.25 Hz, 80 %, regen 50 %, 8 stages
        {"eq-scoop.wav",       7, nullptr, {0.7f, 0.2f, 0.7f, 0.4f, -1, -1}, 0.f},       // +6 / -9 / +6 dB, level 80 %
        {"comp-squash.wav",    8, nullptr, {0.5f, 0.694f, 0.65f, 0.125f, 0.333f, -1}, 0.f}, // -30 dB, 8:1, 200 ms, +3 dB, 1 ms
        {"boost-bright.wav",   9, nullptr, {0.15f, 0.75f, 0.7f, -1, -1, -1}, 0.f},       // +3 dB, tilt +50 %, level 70 %
    };

    bool ok = true;
    std::printf("| file | effect | settings | peak dBFS | RMS dBFS |\n|---|---|---|---|---|\n");
    auto report = [&](const char* file, const char* fxname, const std::string& settings,
                      const std::vector<float>& x) {
        Stats st = Measure(x);
        std::printf("| %s | %s | %s | %.2f | %.2f |\n", file, fxname, settings.c_str(),
                    (double)st.peak_db, (double)st.rms_db);
        if(st.peak_db > -0.5f)
        {
            std::fprintf(stderr, "CLIP: %s peaks at %.2f dBFS\n", file, (double)st.peak_db);
            ok = false;
        }
    };

    WriteWav16(out_dir + "/dry.wav", dry, static_cast<uint32_t>(kSr));
    report("dry.wav", "-", "Karplus-Strong, -6 dBFS", dry);

    GraphDesc custom;
    for(const Job& j : jobs)
    {
        const GraphDesc* d = nullptr;
        if(j.fx_id > 0)
            d = bank.Desc(j.fx_id);
        else
        {
            const std::string json = ReadFile(std::string(BTP_REPO_ROOT) + "/" + j.json_file);
            GraphErrorInfo    info;
            if(ParseGraph(json.c_str(), json.size(), &custom, &info) != GraphError::Ok)
            {
                char t[64];
                info.Format(t, sizeof t);
                std::fprintf(stderr, "%s: ERR GRAPH %s\n", j.json_file, t);
                return 1;
            }
            d = &custom;
        }
        GraphInstance fx;
        fx.BindPools(pools.pools);
        if(!fx.Compile(*d, kSr))
        {
            std::fprintf(stderr, "compile failed for %s\n", j.file);
            return 1;
        }
        for(int i = 0; i < fx.NumParams(); i++)
            if(j.p[i] >= 0.f)
                fx.SetParam(i, j.p[i]);
        if(j.tempo_ms > 0.f)
        {
            fx.SetTempoMs(j.tempo_ms);
            // Let the delay-time slew reach the tapped value before audio starts,
            // exactly what happens on the pedal between a tap and the next note.
            std::vector<float> silence(static_cast<size_t>(kSr), 0.f);
            Render(fx, silence);
        }
        std::string settings;
        for(int i = 0; i < fx.NumParams(); i++)
        {
            char buf[24];
            fx.ParamAt(i).Format(fx.GetParam(i), buf, sizeof buf);
            settings += std::string(fx.ParamAt(i).name) + "=" + buf + " ";
        }
        if(j.tempo_ms > 0.f)
        {
            char buf[32];
            std::snprintf(buf, sizeof buf, "(tap %d ms)", (int)j.tempo_ms);
            settings += buf;
        }
        std::vector<float> out = Render(fx, dry);
        WriteWav16(out_dir + "/" + j.file, out, static_cast<uint32_t>(kSr));
        report(j.file, d->name, settings, out);
    }
    if(!ok)
    {
        std::fprintf(stderr, "FAILED: clipping detected\n");
        return 1;
    }
    std::printf("\nAll files written to %s, no clipping (peak <= -0.5 dBFS).\n", out_dir.c_str());
    return 0;
}
