// Bring-up ladder, rung 2: USB serial log, one line per init step, 500 ms apart.
//
// The LED goes ON (steady) right after hw.Init() and stays on until audio is
// running, then blinks. So at a glance:
//   LED dark            -> hw.Init() never returned (see rung 1)
//   LED steady, no blink -> alive but stuck in one of the audio steps; the last
//                           line on the serial monitor names the step
//   LED blinking        -> everything up; "alive" lines show the callback count
//
// Open a serial monitor at 115200 (any baud; it is USB CDC) on the Seed's
// USB-C port. Lines printed before the monitor was opened are lost, which is
// why the periodic "alive" line repeats the stage reached.
#include "daisy_seed.h"
#include "boot_probe.h"

using namespace daisy;

static DaisySeed        hw;
static volatile uint32_t g_callbacks = 0;
static volatile int      g_stage     = 0;
static const char* const kStageName[]
    = {"init ok", "sai config", "sai config done", "audio start", "audio running"};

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

static void Step(int stage)
{
    g_stage = stage;
    hw.PrintLine("[%lu ms] %s", System::GetNow(), kStageName[stage]);
    System::Delay(500);
}

int main(void)
{
    hw.Init();
    hw.SetLed(true);
    hw.StartLog(false); // don't wait for a terminal

    Step(0); // "init ok"
    hw.PrintLine("board: %s | running from: %s | libDaisy SAI %lu Hz block %u",
                 btp::BoardVersionName(hw.CheckBoardVersion()),
                 btp::MemoryRegionName(System::GetProgramMemoryRegion()),
                 (unsigned long)hw.AudioSampleRate(), (unsigned)hw.AudioBlockSize());

    Step(1); // "sai config"
    hw.SetAudioSampleRate(SaiHandle::Config::SampleRate::SAI_48KHZ);
    hw.SetAudioBlockSize(48);
    Step(2); // "sai config done"

    Step(3); // "audio start"
    hw.StartAudio(AudioCallback);
    Step(4); // "audio running"

    bool     on      = true;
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
            hw.PrintLine("alive %lu s | stage %d (%s) | audio callbacks %lu",
                         now / 1000, (int)g_stage, kStageName[g_stage], (unsigned long)g_callbacks);
        }
    }
}
