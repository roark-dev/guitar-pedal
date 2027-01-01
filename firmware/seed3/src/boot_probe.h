// Names for the things a boot banner wants to print: which Seed libDaisy
// detected and where the program is running from. Shared by the main firmware
// and the bring-up ladder images.
#pragma once
#include "daisy_seed.h"

namespace btp
{
inline const char* BoardVersionName(daisy::DaisySeed::BoardVersion v)
{
    using BV = daisy::DaisySeed::BoardVersion;
    switch(v)
    {
        case BV::DAISY_SEED: return "Seed rev4 (no ID pin low)";
        case BV::DAISY_SEED_1_1: return "Seed 1.1 (WM8731)";
        case BV::DAISY_SEED_1_2: return "Seed 1.2";
        case BV::DAISY_SEED_2_DFM: return "Seed2 DFM";
        case BV::DAISY_SEED_3: return "Seed3";
        default: return "unknown";
    }
}

inline const char* MemoryRegionName(daisy::System::MemoryRegion r)
{
    using MR = daisy::System::MemoryRegion;
    switch(r)
    {
        case MR::INTERNAL_FLASH: return "internal flash (BOOT_NONE)";
        case MR::SRAM_D1: return "SRAM (BOOT_SRAM via bootloader)";
        case MR::QSPI: return "QSPI (BOOT_QSPI via bootloader)";
        case MR::ITCMRAM: return "ITCM";
        case MR::DTCMRAM: return "DTCM";
        case MR::SRAM_D2: return "SRAM D2";
        case MR::SRAM_D3: return "SRAM D3";
        case MR::SDRAM: return "SDRAM";
        default: return "unknown";
    }
}
} // namespace btp
