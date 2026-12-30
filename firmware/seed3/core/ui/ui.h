#pragma once
// OLED user interface: screens + the encoder-driven state machine. Reads the
// Pedal for state and calls back into it for selections. Hardware-free: the
// target blits the Framebuffer to the SSD1309, the tests render it to PNG.
//
// Navigation (the phone is primary, this is the fallback):
//   Home        short push: BYPASS_TAP mode -> effect list for slot A;
//                           AB mode         -> tap tempo (PROTOCOL.md)
//               long push : next page (Home -> List A -> List B -> Settings -> Home)
//   Effect list rotate: move cursor; short push: load it and return Home
//   (Knob mapping is configured from the phone app only — Ben's decision
//    2026-12-28; the Home screen shows the current map read-only.)
//   Settings    rotate: choose row; push: toggle footswitch mode / request
//               "Update firmware (USB)" (push twice: the second push confirms);
//               rows also show CPU load, link and firmware version
//   Tuner       shown while the pedal is in tuner mode (hold left switch);
//               any encoder action exits
//   10 s without input returns to Home (Settings excepted while confirming).
#include <cstdint>
#include "framebuffer.h"
#include "../pedal.h"

namespace btp
{

enum class Screen : uint8_t
{
    Home,
    EffectList,
    Settings,
    Tuner,
};

class Ui
{
  public:
    static constexpr uint32_t kIdleMs = 10000;

    explicit Ui(Pedal& pedal) : pedal_(pedal) {}

    // Back to the power-up state (used when the core is re-initialised).
    void Reset()
    {
        GoHome();
        bootloader_request_ = false;
        clip_               = false;
    }
    void OnEncoder(int delta, uint32_t now_ms);
    void OnPush(uint32_t now_ms);
    void OnLongPush(uint32_t now_ms);
    void Tick(uint32_t now_ms);
    void Render(Framebuffer& fb, uint32_t now_ms);

    Screen Current() const { return screen_; }
    // Provided by the main loop for the Settings page.
    void SetCpuLoad(float avg, float max) { cpu_avg_ = avg; cpu_max_ = max; }
    void SetFirmwareVersion(const char* v) { fw_version_ = v; }
    // Input clip indicator (|in| >= 0.98 FS in the last 500 ms), shown on Home.
    void SetClip(bool clip) { clip_ = clip; }
    // True once after the user confirmed "Update firmware"; the main loop then
    // calls System::ResetToBootloader(). Hardware-free here.
    bool TakeBootloaderRequest()
    {
        const bool r      = bootloader_request_;
        bootloader_request_ = false;
        return r;
    }
    int    ListSlot() const { return list_slot_; }
    int    Cursor() const { return cursor_; }

  private:
    void RenderHome(Framebuffer& fb, uint32_t now_ms);
    void RenderList(Framebuffer& fb);
    void RenderSettings(Framebuffer& fb);
    void RenderTuner(Framebuffer& fb);
    void GoHome();
    void OpenList(int slot);
    int  ListCount() const;                      // effects available (built-ins + customs)
    int  ListIdAt(int index) const;              // effect id at list index
    void Touch(uint32_t now_ms) { last_input_ms_ = now_ms; }

    Pedal&   pedal_;
    Screen   screen_        = Screen::Home;
    int      list_slot_     = 0;
    int      cursor_        = 0;
    int      scroll_        = 0;
    uint32_t last_input_ms_ = 0;
    bool     confirm_dfu_   = false;
    bool     bootloader_request_ = false;
    float    cpu_avg_ = 0.f, cpu_max_ = 0.f;
    bool     clip_    = false;
    const char* fw_version_ = "?";
};

} // namespace btp
