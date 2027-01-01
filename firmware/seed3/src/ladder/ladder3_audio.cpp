// Bring-up ladder, rung 3 — also built as `btpedal-blink.bin`, the step-0
// prove-out: audio pass-through + heartbeat blink, exactly the init sequence
// the pedal firmware uses (hw.Init → 48 kHz / 48-sample blocks → StartAudio),
// with the LED lit BEFORE StartAudio so a silent hang cannot look like a dead
// board, and a USB serial log of each step.
//
// Expected on hardware: user LED blinks at 1 Hz and whatever is on AUDIO IN
// L/R appears unchanged on AUDIO OUT L/R. Serial (115200, USB-C): a banner,
// "audio start", "audio running", then one "alive" line per second with the
// audio-callback count climbing by 1000/s.
//
//   LED dark          -> hw.Init() hung (rung 1/0 tell clocks vs LED)
//   LED steady        -> stuck in SetAudioSampleRate/StartAudio (serial says which)
//   LED blinking      -> good; callbacks not climbing = DMA/SAI not running
#include "daisy_seed.h"
#include "boot_probe.h"

using namespace daisy;

static DaisySeed         hw;
static volatile uint32_t g_callbacks = 0;

static void AudioCallback(AudioHandle::InputBuffer  in,
                          AudioHandle::OutputBuffer out,
                          size_t                    size)
{
    g_callbacks = g_callbacks + 1;
    for(size_t i = 0; i < size; i++)
    {
        out[0][i] = in[0][i];
        out[1][i] = in[1][i];
    }
}

int main(void)
{
    hw.Init();
    hw.SetLed(true); // steady until audio runs
    hw.StartLog(false);
    hw.PrintLine("btpedal-blink: init ok | board: %s | running from: %s",
                 btp::BoardVersionName(hw.CheckBoardVersion()),
                 btp::MemoryRegionName(System::GetProgramMemoryRegion()));

    // Same audio configuration the real firmware uses, so timing issues show up here.
    hw.SetAudioSampleRate(SaiHandle::Config::SampleRate::SAI_48KHZ);
    hw.SetAudioBlockSize(48);
    hw.PrintLine("audio start");
    hw.StartAudio(AudioCallback);
    hw.PrintLine("audio running");

    bool     on = true;
    uint32_t last_ms = System::GetNow(), last_line = last_ms;
    while(true)
    {
        const uint32_t now = System::GetNow();
        if(now - last_ms >= 500)
        {
            last_ms = now;
            on      = !on;
            hw.SetLed(on);
        }
        if(now - last_line >= 1000)
        {
            last_line = now;
            hw.PrintLine("alive %lu s | audio callbacks %lu", now / 1000, (unsigned long)g_callbacks);
        }
    }
}
