#include "codec_util.h"

namespace btp
{

namespace
{
int B64Val(char c)
{
    if(c >= 'A' && c <= 'Z')
        return c - 'A';
    if(c >= 'a' && c <= 'z')
        return c - 'a' + 26;
    if(c >= '0' && c <= '9')
        return c - '0' + 52;
    if(c == '+')
        return 62;
    if(c == '/')
        return 63;
    return -1;
}
const char kB64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
} // namespace

int Base64Decode(const char* in, size_t len, uint8_t* out, size_t out_cap)
{
    while(len > 0 && in[len - 1] == '=')
        len--;
    if(len % 4 == 1)
        return -1;
    size_t   w   = 0;
    uint32_t acc = 0;
    int      bits = 0;
    for(size_t i = 0; i < len; i++)
    {
        const int v = B64Val(in[i]);
        if(v < 0)
            return -1;
        acc = (acc << 6) | static_cast<uint32_t>(v);
        bits += 6;
        if(bits >= 8)
        {
            bits -= 8;
            if(w >= out_cap)
                return -1;
            out[w++] = static_cast<uint8_t>((acc >> bits) & 0xFF);
        }
    }
    return static_cast<int>(w);
}

int Base64Encode(const uint8_t* in, size_t len, char* out, size_t out_cap)
{
    const size_t need = ((len + 2) / 3) * 4;
    if(out_cap < need + 1)
        return -1;
    size_t w = 0;
    for(size_t i = 0; i < len; i += 3)
    {
        const uint32_t b0 = in[i];
        const uint32_t b1 = i + 1 < len ? in[i + 1] : 0;
        const uint32_t b2 = i + 2 < len ? in[i + 2] : 0;
        const uint32_t v  = (b0 << 16) | (b1 << 8) | b2;
        out[w++]          = kB64[(v >> 18) & 63];
        out[w++]          = kB64[(v >> 12) & 63];
        out[w++]          = i + 1 < len ? kB64[(v >> 6) & 63] : '=';
        out[w++]          = i + 2 < len ? kB64[v & 63] : '=';
    }
    out[w] = 0;
    return static_cast<int>(w);
}

uint32_t Crc32(uint32_t crc, const uint8_t* data, size_t len)
{
    // Bitwise form: 8 iterations per byte is plenty for 4 KB uploads and
    // needs no 1 KB table in flash.
    crc = ~crc;
    for(size_t i = 0; i < len; i++)
    {
        crc ^= data[i];
        for(int k = 0; k < 8; k++)
            crc = (crc >> 1) ^ (0xEDB88320u & (0u - (crc & 1u)));
    }
    return ~crc;
}

} // namespace btp
