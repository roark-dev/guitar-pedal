#pragma once
// Tap tempo: average of the last three intervals, 2 s timeout between taps.
// Hardware-independent so it can be unit tested; the footswitch layer feeds
// it timestamps in milliseconds.
#include <cstdint>

namespace btp
{

class TapTempo
{
  public:
    static constexpr uint32_t kTimeoutMs = 2000;
    static constexpr float    kMinMs = 100.f, kMaxMs = 2000.f; // TEMPO command range
    static constexpr int      kAverage = 3;

    // Returns true when a new tempo is available (needs >= 2 taps).
    bool Tap(uint32_t now_ms)
    {
        if(have_last_ && now_ms - last_ms_ <= kTimeoutMs)
        {
            intervals_[n_ % kAverage] = static_cast<float>(now_ms - last_ms_);
            n_++;
            last_ms_  = now_ms;
            int   cnt = n_ < kAverage ? n_ : kAverage;
            float sum = 0.f;
            for(int i = 0; i < cnt; i++)
                sum += intervals_[i];
            float avg = sum / cnt;
            if(avg < kMinMs)
                avg = kMinMs;
            if(avg > kMaxMs)
                avg = kMaxMs;
            tempo_ms_ = avg;
            return true;
        }
        // first tap, or a tap after the timeout: start a new series
        have_last_ = true;
        last_ms_   = now_ms;
        n_         = 0;
        return false;
    }
    float TempoMs() const { return tempo_ms_; }
    void  Set(float ms)
    {
        tempo_ms_  = ms;
        have_last_ = false;
        n_         = 0;
    }

  private:
    bool     have_last_ = false;
    uint32_t last_ms_   = 0;
    int      n_         = 0;
    float    intervals_[kAverage] = {};
    float    tempo_ms_  = 0.f;
};

} // namespace btp
