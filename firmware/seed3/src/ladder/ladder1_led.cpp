// Bring-up ladder, rung 1: libDaisy's hw.Init(), then blink. No audio calls.
//
// hw.Init() configures clocks (HSE → PLL), QSPI, SDRAM, the SAI peripheral and
// the codec reset line, but does not start audio. This is what libDaisy's own
// Blink example does.
//
// Expected: user LED blinks at 1 Hz. LED dark forever = hw.Init() hung or
// faulted (clock/QSPI/SDRAM/SAI init) — compare with rung 0.
#include "daisy_seed.h"

static daisy::DaisySeed hw;

int main(void)
{
    hw.Init();
    bool on = false;
    while(true)
    {
        on = !on;
        hw.SetLed(on);
        daisy::System::Delay(500);
    }
}
