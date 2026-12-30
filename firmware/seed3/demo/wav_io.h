#pragma once
// Minimal WAV reader/writer shared by render_graph and the virtual pedal.
// Reader: RIFF PCM 16/24/32-bit or float32, channel 0, any rate. Writer:
// 16-bit mono. Symmetric scaling (full scale = +/-32767) both ways so a
// 16-bit file round-trips bit-exactly.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

namespace wavio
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

} // namespace wavio
