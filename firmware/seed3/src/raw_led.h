// The Seed's on-board user LED, driven with bare registers so it can be lit
// before libDaisy's hw.Init() runs (and therefore survives a hang inside it).
// PC7 on every Daisy Seed so far, Seed3 included (libDaisy's daisy_seed.cpp
// uses the same pin for all board versions, and the Daisy bootloader breathes
// it on the Seed3).
#pragma once
#include "stm32h7xx.h"

namespace btp
{
inline void RawLedInit()
{
    RCC->AHB4ENR |= RCC_AHB4ENR_GPIOCEN;
    (void)RCC->AHB4ENR; // read back: the clock enable needs a cycle to settle
    GPIOC->MODER   = (GPIOC->MODER & ~(3u << (7 * 2))) | (1u << (7 * 2)); // output
    GPIOC->OTYPER &= ~(1u << 7);                                           // push-pull
    GPIOC->OSPEEDR &= ~(3u << (7 * 2));                                    // low speed
    GPIOC->PUPDR &= ~(3u << (7 * 2));                                      // no pull
}

inline void RawLedWrite(bool on)
{
    GPIOC->BSRR = on ? (1u << 7) : (1u << (7 + 16));
}
} // namespace btp
