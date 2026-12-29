#pragma once
// Minimal PNG writer for the screen tests: 8-bit grayscale, zlib "stored"
// (uncompressed) deflate blocks, so no zlib dependency. Host only.
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

namespace pngw
{

inline uint32_t Crc32(const uint8_t* d, size_t n, uint32_t crc = 0)
{
    crc = ~crc;
    for(size_t i = 0; i < n; i++)
    {
        crc ^= d[i];
        for(int k = 0; k < 8; k++)
            crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
    }
    return ~crc;
}

inline void Put32(std::vector<uint8_t>& v, uint32_t x)
{
    v.push_back(x >> 24);
    v.push_back(x >> 16);
    v.push_back(x >> 8);
    v.push_back(x);
}

inline void Chunk(std::vector<uint8_t>& out, const char* type, const std::vector<uint8_t>& data)
{
    Put32(out, static_cast<uint32_t>(data.size()));
    std::vector<uint8_t> td(type, type + 4);
    td.insert(td.end(), data.begin(), data.end());
    out.insert(out.end(), td.begin(), td.end());
    Put32(out, Crc32(td.data(), td.size()));
}

// gray: width*height bytes, 0 = black, 255 = white.
inline bool WriteGray(const std::string& path, int width, int height, const std::vector<uint8_t>& gray)
{
    std::vector<uint8_t> raw;
    raw.reserve((width + 1) * height);
    for(int y = 0; y < height; y++)
    {
        raw.push_back(0); // filter: none
        raw.insert(raw.end(), gray.begin() + y * width, gray.begin() + (y + 1) * width);
    }
    // zlib stream: header, stored blocks, adler32
    std::vector<uint8_t> z;
    z.push_back(0x78);
    z.push_back(0x01);
    size_t pos = 0;
    while(pos < raw.size())
    {
        size_t n = raw.size() - pos;
        if(n > 65535)
            n = 65535;
        const bool last = pos + n == raw.size();
        z.push_back(last ? 1 : 0);
        z.push_back(n & 0xFF);
        z.push_back(n >> 8);
        z.push_back(~n & 0xFF);
        z.push_back((~n >> 8) & 0xFF);
        z.insert(z.end(), raw.begin() + pos, raw.begin() + pos + n);
        pos += n;
    }
    uint32_t a = 1, b = 0;
    for(uint8_t c : raw)
    {
        a = (a + c) % 65521;
        b = (b + a) % 65521;
    }
    Put32(z, (b << 16) | a);

    std::vector<uint8_t> out = {0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A};
    std::vector<uint8_t> ihdr;
    Put32(ihdr, width);
    Put32(ihdr, height);
    ihdr.push_back(8); // bit depth
    ihdr.push_back(0); // grayscale
    ihdr.push_back(0);
    ihdr.push_back(0);
    ihdr.push_back(0);
    Chunk(out, "IHDR", ihdr);
    Chunk(out, "IDAT", z);
    Chunk(out, "IEND", {});
    FILE* f = std::fopen(path.c_str(), "wb");
    if(!f)
        return false;
    std::fwrite(out.data(), 1, out.size(), f);
    std::fclose(f);
    return true;
}

} // namespace pngw
