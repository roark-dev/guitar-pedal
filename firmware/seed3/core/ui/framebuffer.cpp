#include "framebuffer.h"
#include <cstring>
#include "font5x7.h"

namespace btp
{

void Framebuffer::Clear(bool on)
{
    std::memset(buf_, on ? 0xFF : 0x00, sizeof buf_);
}

void Framebuffer::Pixel(int x, int y, bool on)
{
    if(x < 0 || x >= kW || y < 0 || y >= kH)
        return;
    uint8_t& b = buf_[(y >> 3) * kW + x];
    if(on)
        b |= static_cast<uint8_t>(1u << (y & 7));
    else
        b &= static_cast<uint8_t>(~(1u << (y & 7)));
}

bool Framebuffer::Get(int x, int y) const
{
    if(x < 0 || x >= kW || y < 0 || y >= kH)
        return false;
    return (buf_[(y >> 3) * kW + x] >> (y & 7)) & 1;
}

void Framebuffer::HLine(int x, int y, int w, bool on)
{
    for(int i = 0; i < w; i++)
        Pixel(x + i, y, on);
}

void Framebuffer::VLine(int x, int y, int h, bool on)
{
    for(int i = 0; i < h; i++)
        Pixel(x, y + i, on);
}

void Framebuffer::Rect(int x, int y, int w, int h, bool on)
{
    if(w <= 0 || h <= 0)
        return;
    HLine(x, y, w, on);
    HLine(x, y + h - 1, w, on);
    VLine(x, y, h, on);
    VLine(x + w - 1, y, h, on);
}

void Framebuffer::FillRect(int x, int y, int w, int h, bool on)
{
    for(int j = 0; j < h; j++)
        HLine(x, y + j, w, on);
}

void Framebuffer::InvertRect(int x, int y, int w, int h)
{
    for(int j = 0; j < h; j++)
        for(int i = 0; i < w; i++)
            Pixel(x + i, y + j, !Get(x + i, y + j));
}

int Framebuffer::Text(int x, int y, const char* s, int scale, bool on)
{
    if(scale < 1)
        scale = 1;
    for(; *s; s++)
    {
        unsigned char c = static_cast<unsigned char>(*s);
        if(c < 0x20 || c > 0x7E)
            c = '?';
        const uint8_t* g = kFont5x7[c - 0x20];
        for(int col = 0; col < 5; col++)
            for(int row = 0; row < 7; row++)
                if((g[col] >> row) & 1)
                    FillRect(x + col * scale, y + row * scale, scale, scale, on);
        x += 6 * scale;
    }
    return x;
}

int Framebuffer::TextWidth(const char* s, int scale)
{
    int n = 0;
    while(s[n])
        n++;
    return n == 0 ? 0 : n * 6 * scale - scale;
}

int Framebuffer::TextRight(int x_right, int y, const char* s, int scale, bool on)
{
    return Text(x_right - TextWidth(s, scale), y, s, scale, on);
}

void Framebuffer::Bar(int x, int y, int w, int h, float value)
{
    if(value < 0.f)
        value = 0.f;
    if(value > 1.f)
        value = 1.f;
    Rect(x, y, w, h, true);
    const int inner = w - 2;
    const int fill  = static_cast<int>(inner * value + 0.5f);
    if(fill > 0 && h > 2)
        FillRect(x + 1, y + 1, fill, h - 2, true);
}

} // namespace btp
