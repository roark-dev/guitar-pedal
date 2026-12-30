#pragma once
// Heap-backed engine pools for host programs (the target uses SDRAM arrays).
#include <vector>
#include "graph.h"
#include "knob_mapper.h"
#include "Effects/reverbsc.h"

namespace btp
{
struct HostPools
{
    std::vector<float>             delay[kDelayPool];
    std::vector<float>             moddelay[kModDelayPool];
    std::vector<float>             predelay[kReverbPool];
    std::vector<daisysp::ReverbSc> reverbs;
    EnginePools                    pools{};
    HostPools()
    {
        reverbs.resize(kReverbPool);
        for(int i = 0; i < kDelayPool; i++)
        {
            delay[i].assign(kDelayLineLen, 0.f);
            pools.delay[i] = delay[i].data();
        }
        for(int i = 0; i < kModDelayPool; i++)
        {
            moddelay[i].assign(kModDelayLineLen, 0.f);
            pools.moddelay[i] = moddelay[i].data();
        }
        for(int i = 0; i < kReverbPool; i++)
        {
            predelay[i].assign(kPredelayLen, 0.f);
            pools.predelay[i] = predelay[i].data();
            pools.reverb[i]   = &reverbs[i];
        }
    }
};

// Four pool sets = two slots x (active, staging), as the Pedal needs.
struct HostPedalPools
{
    HostPools   sets[kNumSlots][2];
    EnginePools pools[kNumSlots][2];
    HostPedalPools()
    {
        for(int s = 0; s < kNumSlots; s++)
            for(int k = 0; k < 2; k++)
                pools[s][k] = sets[s][k].pools;
    }
};
} // namespace btp
