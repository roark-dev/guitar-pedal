// Render a WAV through an effect graph using the host DSP library — what the
// app does, from the command line.
//
//   render_graph <graph.json|builtin:N> <in.wav> <out.wav>
//                [k1 k2 k3 k4 (0..1000)] [--tempo ms] [--slotB graph.json|builtin:N]
//
// Exit codes: 0 ok, 1 clipping (peak > -0.5 dBFS) or I/O error, 2 bad graph
// (prints "ERR GRAPH <reason>"). Input: RIFF WAV, PCM 16/24/32-bit or float32,
// mono or multichannel (channel 0 is used), any sample rate (the engine runs at
// the file's rate). Output: 16-bit mono at the same rate. Audio is pushed in
// 480-frame calls (10 x BTP_BLOCK) so block boundaries match render_demo's.
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>
#include "btp_dsp.h"

namespace
{
struct Wav
{
    uint32_t           rate = 48000;
    std::vector<float> mono;
};

bool ReadWav(const std::string& path, Wav& w)
{
    std::ifstream f(path, std::ios::binary);
    if(!f)
        return false;
    std::vector<uint8_t> d((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
    if(d.size() < 12 || std::memcmp(d.data(), "RIFF", 4) != 0 || std::memcmp(d.data() + 8, "WAVE", 4) != 0)
        return false;
    auto u16 = [&](size_t o) { return static_cast<uint32_t>(d[o] | (d[o + 1] << 8)); };
    auto u32 = [&](size_t o) { return u16(o) | (u16(o + 2) << 16); };
    uint16_t fmt = 0, channels = 0, bits = 0;
    size_t   data_off = 0, data_len = 0;
    for(size_t p = 12; p + 8 <= d.size();)
    {
        const uint32_t len = u32(p + 4);
        if(std::memcmp(d.data() + p, "fmt ", 4) == 0 && len >= 16)
        {
            fmt      = static_cast<uint16_t>(u16(p + 8));
            channels = static_cast<uint16_t>(u16(p + 10));
            w.rate   = u32(p + 12);
            bits     = static_cast<uint16_t>(u16(p + 22));
            if(fmt == 0xFFFE && len >= 40) // WAVE_FORMAT_EXTENSIBLE: sub-format GUID's first 2 bytes
                fmt = static_cast<uint16_t>(u16(p + 32));
        }
        else if(std::memcmp(d.data() + p, "data", 4) == 0)
        {
            data_off = p + 8;
            data_len = std::min<size_t>(len, d.size() - data_off);
        }
        p += 8 + len + (len & 1);
    }
    if(!data_off || channels == 0 || bits == 0)
        return false;
    const size_t frame_bytes = channels * bits / 8;
    const size_t frames      = data_len / frame_bytes;
    w.mono.resize(frames);
    for(size_t i = 0; i < frames; i++)
    {
        const uint8_t* s = d.data() + data_off + i * frame_bytes; // channel 0
        float          v = 0.f;
        if(fmt == 3 && bits == 32)
        {
            std::memcpy(&v, s, 4);
        }
        // Symmetric scaling (full scale = +/-32767), the same convention the
        // writer uses, so a 16-bit file round-trips bit-exactly.
        else if(fmt == 1 && bits == 16)
            v = static_cast<int16_t>(s[0] | (s[1] << 8)) / 32767.f;
        else if(fmt == 1 && bits == 24)
            v = (static_cast<int32_t>((s[0] << 8) | (s[1] << 16) | (s[2] << 24)) >> 8) / 8388607.f;
        else if(fmt == 1 && bits == 32)
            v = static_cast<int32_t>(s[0] | (s[1] << 8) | (s[2] << 16) | (static_cast<uint32_t>(s[3]) << 24)) / 2147483647.f;
        else
            return false;
        w.mono[i] = v;
    }
    return true;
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
    std::fwrite("WAVEfmt ", 1, 8, f);
    u32(16);
    u16(1);
    u16(1);
    u32(sr);
    u32(sr * 2);
    u16(2);
    u16(16);
    std::fwrite("data", 1, 4, f);
    u32(data_bytes);
    for(float s : x)
    {
        const float c = s > 1.f ? 1.f : (s < -1.f ? -1.f : s);
        u16(static_cast<uint16_t>(static_cast<int16_t>(std::lrint(c * 32767.f))));
    }
    std::fclose(f);
    return true;
}

std::string ReadFile(const std::string& path)
{
    std::ifstream     f(path);
    std::stringstream ss;
    ss << f.rdbuf();
    return ss.str();
}

// "builtin:N" or a JSON path. Returns 0 ok, 2 bad graph (message printed).
int LoadSpec(btp_engine* e, int slot, const std::string& spec)
{
    char err[96];
    if(spec.rfind("builtin:", 0) == 0)
    {
        const int id = std::atoi(spec.c_str() + 8);
        if(btp_engine_load_builtin(e, slot, id) != BTP_OK)
        {
            std::fprintf(stderr, "ERR NOFX no-such-builtin %d (0..5)\n", id);
            return 2;
        }
        return 0;
    }
    const std::string json = ReadFile(spec);
    if(json.empty())
    {
        std::fprintf(stderr, "cannot read %s\n", spec.c_str());
        return 1;
    }
    if(btp_engine_load_graph(e, slot, json.c_str(), json.size(), err, sizeof err) != BTP_OK)
    {
        std::fprintf(stderr, "ERR %s\n", err);
        return 2;
    }
    return 0;
}
} // namespace

int main(int argc, char** argv)
{
    if(argc < 4)
    {
        std::fprintf(stderr, "usage: render_graph <graph.json|builtin:N> <in.wav> <out.wav> [k1 k2 k3 k4] [--tempo ms] [--slotB spec]\n");
        return 1;
    }
    const std::string spec_a = argv[1], in_path = argv[2], out_path = argv[3];
    int               knobs[4] = {-1, -1, -1, -1};
    int               nk       = 0;
    int               tempo    = 0;
    std::string       spec_b;
    for(int i = 4; i < argc; i++)
    {
        const std::string a = argv[i];
        if(a == "--tempo" && i + 1 < argc)
            tempo = std::atoi(argv[++i]);
        else if(a == "--slotB" && i + 1 < argc)
            spec_b = argv[++i];
        else if(nk < 4 && !a.empty() && (std::isdigit(static_cast<unsigned char>(a[0]))))
            knobs[nk++] = std::atoi(a.c_str());
        else
        {
            std::fprintf(stderr, "unknown argument %s\n", a.c_str());
            return 1;
        }
    }

    Wav wav;
    if(!ReadWav(in_path, wav))
    {
        std::fprintf(stderr, "cannot read %s (need RIFF WAV, PCM 16/24/32 or float32)\n", in_path.c_str());
        return 1;
    }
    btp_engine* e = btp_engine_create(static_cast<float>(wav.rate), 480);
    if(!e)
    {
        std::fprintf(stderr, "engine create failed (rate %u)\n", wav.rate);
        return 1;
    }
    int rc = LoadSpec(e, 0, spec_a);
    if(rc == 0 && !spec_b.empty())
        rc = LoadSpec(e, 1, spec_b);
    if(rc != 0)
    {
        btp_engine_destroy(e);
        return rc;
    }
    for(int k = 0; k < 4; k++)
        if(knobs[k] >= 0)
            btp_engine_set_knob(e, k, knobs[k]);
    if(tempo > 0)
        btp_engine_set_tempo_ms(e, tempo);

    std::vector<float> out(wav.mono.size());
    for(size_t off = 0; off < wav.mono.size(); off += 480)
    {
        const int n = static_cast<int>(std::min<size_t>(480, wav.mono.size() - off));
        btp_engine_process(e, wav.mono.data() + off, out.data() + off, n);
    }
    float peak = 0.f;
    bool  finite = true;
    for(float s : out)
    {
        if(!std::isfinite(s))
            finite = false;
        peak = std::max(peak, std::fabs(s));
    }
    if(!WriteWav16(out_path, out, wav.rate))
    {
        std::fprintf(stderr, "cannot write %s\n", out_path.c_str());
        btp_engine_destroy(e);
        return 1;
    }
    const float peak_db = peak > 0.f ? 20.f * std::log10(peak) : -120.f;
    char        a_name[24] = "", b_name[24] = "";
    btp_engine_slot_name(e, 0, a_name, sizeof a_name);
    btp_engine_slot_name(e, 1, b_name, sizeof b_name);
    std::printf("%s: A=%s B=%s %zu frames @ %u Hz, peak %.2f dBFS%s\n", out_path.c_str(), a_name, b_name, out.size(),
                wav.rate, static_cast<double>(peak_db), finite ? "" : " (NaN!)");
    btp_engine_destroy(e);
    if(!finite || peak_db > -0.5f)
    {
        std::fprintf(stderr, "FAILED: %s\n", finite ? "clipping (peak > -0.5 dBFS)" : "non-finite samples");
        return 1;
    }
    return 0;
}
