#pragma once
// 128x64 monochrome framebuffer in SSD1306/SSD1309 page layout (byte = 8
// vertical pixels, 8 pages of 128 bytes) so the target can copy it straight
// into libDaisy's display buffer. Host tests render it to PNG.
#include <cstddef>
#include <cstdint>

namespace btp
{

class Framebuffer
{
  public:
    static constexpr int    kW     = 128;
    static constexpr int    kH     = 64;
    static constexpr size_t kBytes = kW * kH / 8;

    void Clear(bool on = false);
    void Pixel(int x, int y, bool on = true);
    bool Get(int x, int y) const;
    void HLine(int x, int y, int w, bool on = true);
    void VLine(int x, int y, int h, bool on = true);
    void Rect(int x, int y, int w, int h, bool on = true);
    void FillRect(int x, int y, int w, int h, bool on = true);
    // Invert a rectangle (used for selection bars).
    void InvertRect(int x, int y, int w, int h);

    // 5x7 font with 1 px spacing (6 px pitch), scaled by `scale` (1 or 2).
    // Returns the x after the last character. `on=false` draws dark text.
    int  Text(int x, int y, const char* s, int scale = 1, bool on = true);
    static int TextWidth(const char* s, int scale = 1);
    // Right-aligned helper: right edge at x_right.
    int  TextRight(int x_right, int y, const char* s, int scale = 1, bool on = true);
    // Horizontal bar: outline + fill proportional to value 0..1.
    void Bar(int x, int y, int w, int h, float value);

    const uint8_t* Data() const { return buf_; }
    uint8_t*       Data() { return buf_; }

  private:
    uint8_t buf_[kBytes] = {};
};

} // namespace btp
