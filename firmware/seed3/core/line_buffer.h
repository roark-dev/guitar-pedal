#pragma once
// Line assembly for the text protocol: bytes arrive in arbitrary chunks (BLE
// packets, UART DMA pieces), lines end in '\n', '\r' is ignored, 64 bytes
// max including the '\n'. An over-long line is discarded up to its '\n' and
// reported once so the pedal can answer ERR BADCMD line-too-long.
#include <cstddef>
#include <cstdint>

namespace btp
{

constexpr size_t kMaxLine = 64; // bytes including '\n'

class LineBuffer
{
  public:
    enum class Result
    {
        None,     // need more bytes
        Line,     // a complete line is available via Line()/Length()
        TooLong,  // an over-long line was dropped (reported at its '\n')
    };

    // Feed one byte.
    Result Push(uint8_t b)
    {
        if(b == '\r')
            return Result::None;
        if(b == '\n')
        {
            if(overflow_)
            {
                overflow_ = false;
                len_      = 0;
                return Result::TooLong;
            }
            buf_[len_] = 0;
            ready_len_ = len_;
            len_       = 0;
            return ready_len_ > 0 ? Result::Line : Result::None; // empty lines are ignored
        }
        if(overflow_)
            return Result::None;
        if(len_ >= kMaxLine - 1)
        {
            overflow_ = true;
            len_      = 0;
            return Result::None;
        }
        buf_[len_++] = static_cast<char>(b);
        return Result::None;
    }

    // Valid after Push() returned Line, until the next Push.
    const char* Line() const { return buf_; }
    size_t      Length() const { return ready_len_; }
    void        Reset()
    {
        len_      = 0;
        overflow_ = false;
    }

  private:
    char   buf_[kMaxLine];
    size_t len_       = 0;
    size_t ready_len_ = 0;
    bool   overflow_  = false;
};

} // namespace btp
