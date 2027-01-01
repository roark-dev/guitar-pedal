// BT-Pedal Seed3 firmware entry point: wires the hardware-independent core
// (seed3/core) to libDaisy. Everything timing-critical for audio happens in
// AudioCallback; the main loop runs a 1 kHz control tick, the UART link and
// the OLED.
#include "daisy_seed.h"
#include "dev/oled_ssd130x.h"
#include "util/CpuLoadMeter.h"
#include "Effects/reverbsc.h"
#include <cmath>
#include "effect_bank.h"
#include "pedal.h"
#include "ui/ui.h"
#include "hw_config.h"
#include "hw_controls.h"
#include "hw_persist.h"
#include "raw_led.h"
#include "boot_probe.h"

using namespace daisy;
using namespace btp;

namespace
{
DaisySeed hw;

// --- SDRAM pools: two slots x (active, staging) ---------------------------
// POD arrays only: SDRAM is initialised in hw.Init(), after static ctors.
float BTP_BIG_BSS g_delay_lines[kNumSlots][2][kDelayPool][kDelayLineLen];
float BTP_BIG_BSS g_moddelay_lines[kNumSlots][2][kModDelayPool][kModDelayLineLen];
float BTP_BIG_BSS g_predelay[kNumSlots][2][kReverbPool][kPredelayLen];
daisysp::ReverbSc BTP_BIG_BSS g_reverbs[kNumSlots][2][kReverbPool];

EnginePools g_pools[kNumSlots][2];

void BuildPools()
{
    for(int s = 0; s < kNumSlots; s++)
        for(int k = 0; k < 2; k++)
        {
            EnginePools& p = g_pools[s][k];
            for(int i = 0; i < kDelayPool; i++)
                p.delay[i] = g_delay_lines[s][k][i];
            for(int i = 0; i < kModDelayPool; i++)
                p.moddelay[i] = g_moddelay_lines[s][k][i];
            for(int i = 0; i < kReverbPool; i++)
            {
                p.reverb[i]   = &g_reverbs[s][k][i];
                p.predelay[i] = g_predelay[s][k][i];
            }
        }
}

// --- OLED: libDaisy's SSD130x driver with a direct framebuffer blit ---------
class OledDriver : public SSD130x4WireSpi128x64Driver
{
  public:
    void Blit(const uint8_t* fb) { std::memcpy(buffer_, fb, sizeof buffer_); }
};

HwUart       g_uart;
HwPersist    g_persist;
EffectBank   g_bank;
Pedal        g_pedal(g_bank, g_uart);
Ui           g_ui(g_pedal);
HwControls   g_controls;
OledDriver   g_oled;
Framebuffer  g_fb;
uint8_t      g_last_frame[Framebuffer::kBytes];
CpuLoadMeter g_load;
float        g_tmp[kBlock];
// Input peak meter for the DIAG log and the CLIP marker. Written in the audio
// callback, read + reset from the main loop (single float, no tearing).
volatile float g_in_peak      = 0.f;
uint32_t       g_clip_until   = 0;
float          g_log_peak     = 0.f; // max since the last log line
constexpr float kClipLevel    = 0.98f;
constexpr uint32_t kClipHoldMs = 500;

void AudioCallback(AudioHandle::InputBuffer in, AudioHandle::OutputBuffer out, size_t size)
{
    g_load.OnBlockStart();
    float peak = g_in_peak;
    for(size_t i = 0; i < size; i++)
    {
        const float a = in[0][i] < 0.f ? -in[0][i] : in[0][i];
        if(a > peak)
            peak = a;
    }
    g_in_peak = peak;
    // Mono: process IN L; IN R is tied to AGND (PINMAP v1). Same signal to both outputs.
    g_pedal.ProcessAudio(in[0], g_tmp, size);
    for(size_t i = 0; i < size; i++)
    {
        const float v = hwcfg::kInvertOutput ? -g_tmp[i] : g_tmp[i];
        out[0][i]     = v;
        out[1][i]     = v;
    }
    g_load.OnBlockEnd();
}

// "Update firmware (USB)" from the Settings page. With the Daisy bootloader
// (APP_TYPE=BOOT_SRAM, the default build) we jump into it and have it wait
// forever for dfu-util; an internal-flash build jumps to the STM32 ROM DFU
// instead. Either way Ben never has to reach the BOOT/RESET buttons.
void EnterBootloader()
{
    g_fb.Clear();
    g_fb.Text(4, 10, "USB UPDATE MODE", 1);
    g_fb.Text(4, 24, "run: make program-dfu");
    g_fb.Text(4, 34, "(or Daisy Web Programmer)");
    g_fb.Text(4, 50, "power-cycle to cancel");
    g_oled.Blit(g_fb.Data());
    g_oled.Update();
    PedalSettings s = g_pedal.Settings();
    g_persist.Save(s);
    hw.StopAudio();
    System::Delay(50);
#ifdef BOOT_APP
    System::ResetToBootloader(System::BootloaderMode::DAISY_INFINITE_TIMEOUT);
#else
    System::ResetToBootloader(System::BootloaderMode::STM);
#endif
}

void InitOled()
{
    OledDriver::Config cfg;
    cfg.transport_config.spi_config.periph          = SpiHandle::Config::Peripheral::SPI_1;
    cfg.transport_config.spi_config.baud_prescaler  = SpiHandle::Config::BaudPrescaler::PS_8;
    cfg.transport_config.spi_config.pin_config.sclk = hwcfg::kOledSck;
    cfg.transport_config.spi_config.pin_config.miso = Pin();
    cfg.transport_config.spi_config.pin_config.mosi = hwcfg::kOledMosi;
    cfg.transport_config.spi_config.pin_config.nss  = hwcfg::kOledCs;
    cfg.transport_config.pin_config.dc              = hwcfg::kOledDc;
    cfg.transport_config.pin_config.reset           = hwcfg::kOledRes;
    g_oled.Init(cfg);
    g_oled.Fill(false);
    g_oled.Update();
}
} // namespace

// Boot-progress log lines (USB serial). Compiled out with BTP_DEBUG_LOG=0.
#if BTP_DEBUG_LOG
#define BOOT_LOG(...) hw.PrintLine(__VA_ARGS__)
#else
#define BOOT_LOG(...) (void)0
#endif

int main(void)
{
    // Seed user LED ON from the very first instruction, with bare registers so
    // it does not depend on anything below working. It stays on through init
    // and becomes a 1 Hz heartbeat once audio runs. Read it as:
    //   dark     = no power / nothing flashed / not booting
    //   steady   = alive but stuck in init (the USB log says where)
    //   blinking = firmware running
    RawLedInit();
    RawLedWrite(true);

    hw.Init();
    // Flush-to-zero on the FPU: recursive filters never grind through
    // subnormals (host tests cover the explicit flushes in feedback paths).
    __set_FPSCR(__get_FPSCR() | (1u << 24));

#if BTP_DEBUG_LOG
    hw.StartLog(false); // USB serial first, so an audio-start failure is logged, not silent
#endif
    BOOT_LOG("btpedal %s | board: %s | running from: %s", BTPEDAL_FW_VERSION,
             BoardVersionName(hw.CheckBoardVersion()),
             MemoryRegionName(System::GetProgramMemoryRegion()));

    BOOT_LOG("sai config 48 kHz / %d", (int)kBlock);
    hw.SetAudioSampleRate(SaiHandle::Config::SampleRate::SAI_48KHZ);
    hw.SetAudioBlockSize(kBlock);

    BuildPools();
    g_persist.Init(hw);
    g_uart.Init();
    g_bank.Init(&g_persist.Graphs());
    g_pedal.Init(g_pools, hw.AudioSampleRate(), g_persist.Load());
    g_controls.Init(hw);
    InitOled();
    g_load.Init(hw.AudioSampleRate(), kBlock);
    g_ui.SetFirmwareVersion(BTPEDAL_FW_VERSION);
    std::memset(g_last_frame, 0xA5, sizeof g_last_frame); // force the first frame

    BOOT_LOG("audio start");
    hw.StartAudio(AudioCallback);
    BOOT_LOG("audio running");

    uint32_t last_ms = System::GetNow(), last_frame_ms = 0, last_log_ms = 0;
    while(true)
    {
        const uint32_t now = System::GetNow();
        if(now != last_ms) // 1 kHz control tick (catches up if a frame blit took longer)
        {
            last_ms = now;
            hw.SetLed((now / 500) & 1); // heartbeat
            g_controls.Tick(now, g_pedal, g_ui);
            g_pedal.Tick(now);
            // Input meter: take the peak since the last tick, hold CLIP for 500 ms.
            const float pk = g_in_peak;
            g_in_peak      = 0.f;
            if(pk > g_log_peak)
                g_log_peak = pk;
            if(pk >= kClipLevel)
                g_clip_until = now + kClipHoldMs;
            g_ui.SetClip(static_cast<int32_t>(g_clip_until - now) > 0);
            g_ui.SetCpuLoad(g_load.GetAvgCpuLoad(), g_load.GetMaxCpuLoad());
            g_ui.Tick(now);
            if(g_ui.TakeBootloaderRequest())
                EnterBootloader();
            PedalSettings s;
            if(g_pedal.PollSave(now, &s))
                g_persist.Save(s);
        }
        g_uart.Pump(g_pedal);

        if(now - last_frame_ms >= hwcfg::kFrameMs)
        {
            last_frame_ms = now;
            g_ui.Render(g_fb, now);
            // Only push a frame that changed: a full SPI update blocks ~1 ms.
            if(std::memcmp(g_fb.Data(), g_last_frame, sizeof g_last_frame) != 0)
            {
                std::memcpy(g_last_frame, g_fb.Data(), sizeof g_last_frame);
                g_oled.Blit(g_fb.Data());
                g_oled.Update();
            }
        }
#if BTP_DEBUG_LOG
        if(now - last_log_ms >= hwcfg::kLogPeriodMs)
        {
            last_log_ms = now;
            // DIAG line, once a second (no float printf on newlib-nano):
            //   in_peak in dBFS x10 (-999 = silence), clip flag, raw ADC 0..1000 for
            //   knobs 1-4, expression tip and ring sense, then CPU and state.
            const float pkl   = g_log_peak;
            g_log_peak        = 0.f;
            const int   db10  = pkl > 1e-5f ? static_cast<int>(20.f * std::log10(pkl) * 10.f) : -999;
            const float* raw  = g_controls.KnobRaw();
            hw.PrintLine("in_peak %d.%ddBFS clip %d | adc %d %d %d %d tip %d ring %d | cpu avg %d%% max %d%% | fx %d/%d byp %d mode %s link %d",
                         db10 / 10, (db10 < 0 ? -db10 : db10) % 10,
                         static_cast<int32_t>(g_clip_until - now) > 0 ? 1 : 0,
                         static_cast<int>(raw[0] * 1000.f), static_cast<int>(raw[1] * 1000.f),
                         static_cast<int>(raw[2] * 1000.f), static_cast<int>(raw[3] * 1000.f),
                         static_cast<int>(g_controls.ExpTipRaw() * 1000.f),
                         static_cast<int>(g_controls.ExpRingRaw() * 1000.f),
                         static_cast<int>(g_load.GetAvgCpuLoad() * 100.f),
                         static_cast<int>(g_load.GetMaxCpuLoad() * 100.f), g_pedal.SlotFx(0), g_pedal.SlotFx(1),
                         g_pedal.Bypassed() ? 1 : 0, SwModeName(g_pedal.Mode()), g_pedal.LinkUp() ? 1 : 0);
        }
#endif
    }
}
