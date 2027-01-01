// Bring-up ladder, rung 0: toggle the user LED with bare registers.
//
// No libDaisy call at all (only the startup code and SystemInit that every
// image shares), so this proves exactly three things: the image in internal
// flash runs, the CPU is alive, and the LED is on PC7. If this rung fails the
// problem is flashing/boot/LED, not our init code.
//
// Expected: user LED blinks at ~1 Hz (SysTick timed from the 64 MHz HSI the
// chip wakes up on).
#include "raw_led.h"

static void DelayMs(uint32_t ms)
{
    SysTick->LOAD = 64000u - 1u; // 1 ms at the reset clock (HSI 64 MHz)
    SysTick->VAL  = 0;
    SysTick->CTRL = SysTick_CTRL_CLKSOURCE_Msk | SysTick_CTRL_ENABLE_Msk;
    while(ms--)
        while(!(SysTick->CTRL & SysTick_CTRL_COUNTFLAG_Msk)) {}
    SysTick->CTRL = 0;
}

int main(void)
{
    btp::RawLedInit();
    bool on = false;
    while(true)
    {
        on = !on;
        btp::RawLedWrite(on);
        DelayMs(500);
    }
}
