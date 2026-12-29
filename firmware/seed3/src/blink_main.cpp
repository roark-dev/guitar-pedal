// Chunk-0 prove-out firmware: audio pass-through + heartbeat blink.
//
// Purpose: confirm the toolchain, the Seed3 codec bring-up (TAC5242 needs
// libDaisy >= 9.0) and the DFU flashing path before any pedal logic exists.
// Expected on hardware: the Seed's on-board LED blinks at 1 Hz and whatever is
// on AUDIO IN L/R appears unchanged on AUDIO OUT L/R.
#include "daisy_seed.h"

using namespace daisy;

static DaisySeed hw;

static void AudioCallback(AudioHandle::InputBuffer  in,
                          AudioHandle::OutputBuffer out,
                          size_t                    size)
{
    for(size_t i = 0; i < size; i++)
    {
        out[0][i] = in[0][i];
        out[1][i] = in[1][i];
    }
}

int main(void)
{
    hw.Init();
    // Same audio configuration the real firmware uses, so timing issues show up here.
    hw.SetAudioSampleRate(SaiHandle::Config::SampleRate::SAI_48KHZ);
    hw.SetAudioBlockSize(48);
    hw.StartAudio(AudioCallback);

    bool led = false;
    while(1)
    {
        led = !led;
        hw.SetLed(led);
        System::Delay(500);
    }
}
