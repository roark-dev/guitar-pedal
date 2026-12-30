#pragma once
// The virtual pedal: the real firmware core (Pedal, Ui, protocol, graph
// engine) plus the real ESP32 bridge logic (BridgeCore), driven by a host
// main loop with the target's cadence and a real-time audio thread. A TCP
// client on 127.0.0.1:7331 plays the phone: the bytes it sends and receives
// are exactly what the BLE link would carry.
//
//   TCP client  <-- BleTx/FeedBle -->  BridgeCore  <-- UART bytes -->  LineBuffer -> Pedal
//
// Everything that is hardware on the Seed3 is a stdin/script command here:
// knobs, footswitches, encoder, expression jack, power cycle.
#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "bridge_core.h"
#include "controls_logic.h"
#include "effect_bank.h"
#include "line_buffer.h"
#include "pedal.h"
#include "ui/framebuffer.h"
#include "ui/ui.h"

namespace btp
{

struct VirtualOptions
{
    int         port         = 7331;
    std::string oled_png     = "/tmp/btpedal-oled.png"; // "" = none
    bool        oled_ascii   = false;
    int         oled_scale   = 4;
    std::string state_dir    = "/tmp/btpedal-virtual"; // settings + custom graphs ("" = volatile)
    std::string wav_in;                                 // loop this file through the graph
    std::string wav_out;                                // record the output (written at Stop)
    std::string script;                                 // command file replayed from stdin's place
    bool        use_stdin    = true;
    bool        diag         = true;                     // DIAG line once a second on stdout
    bool        quiet        = false;                    // no [virtual] notes
    int         notify_split = 0;                        // >0: split BLE->client writes into N-byte sends
    int         rssi         = -50;
    bool        factory      = false;                    // ignore saved state at start
};

class VirtualPedal
{
  public:
    explicit VirtualPedal(const VirtualOptions& opt);
    ~VirtualPedal();

    // Blocking: runs until Stop() (from another thread), `quit` on stdin/script,
    // or SIGINT handled by the caller. Returns the exit code.
    int Run();
    // Non-blocking: Start() runs the loops on background threads (tests).
    bool Start();
    void Stop();

    // Physical controls, same syntax as stdin ("knob 1 0.5", "fs1 press", ...).
    // Thread-safe; executed on the main loop at the next tick. Returns false
    // for an unknown command.
    bool Command(const std::string& line);

    // Inspection for tests (read on the caller's thread; values are snapshots).
    int         ClientCount() const { return client_fd_ >= 0 ? 1 : 0; }
    int         Port() const { return port_; }
    std::string LastNote() const;
    uint64_t    FrameHash() const { return frame_hash_.load(); }
    Screen      CurrentScreen() const { return screen_.load(); }
    std::string HomeText() const; // crude text dump of the last frame for assertions

  private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
    int                   client_fd_ = -1;
    int                   port_      = 0;
    std::atomic<uint64_t> frame_hash_{0};
    std::atomic<Screen>   screen_{Screen::Home};
    friend struct Impl;
};

} // namespace btp
