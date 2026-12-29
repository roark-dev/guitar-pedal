#pragma once
// Footswitches (debounce + 1 s hold), encoder (rotation, push, long push),
// knobs/expression ADC, LEDs, and the UART link. All libDaisy-specific.
#include "daisy_seed.h"
#include "line_buffer.h"
#include "pedal.h"
#include "ui/ui.h"

namespace btp
{

class HwControls
{
  public:
    void Init(daisy::DaisySeed& hw);
    // Call once per millisecond from the main loop.
    void Tick(uint32_t now_ms, Pedal& pedal, Ui& ui);

    // Raw knob values 0..1 (kKnobCount) and expression wire value.
    const float* KnobRaw() const { return knob_raw_; }
    int          ExpressionWire() const { return exp_wire_; }
    float        ExpTipRaw() const { return tip_raw_; }
    float        ExpRingRaw() const { return ring_raw_; }

  private:
    struct FootState
    {
        bool hold_fired = false;
    };
    daisy::DaisySeed* hw_ = nullptr;
    daisy::Switch     foot_l_, foot_r_;
    daisy::Encoder    enc_;
    daisy::GPIO       led_l_, led_r_;
    FootState         fl_, fr_;
    bool              enc_long_fired_ = false;
    float             knob_raw_[kMaxKnobs] = {};
    int               exp_wire_            = 0;
    float             tip_raw_             = 0.f;
    float             ring_raw_            = 0.f;
    bool              ext_sw_pressed_      = false;
    uint8_t           ext_sw_debounce_     = 0;
};

// UART1 <-> ESP32-C3. RX via circular DMA into a ring buffer drained by the
// main loop; TX via a FIFO fed by the Pedal's LineSink and pumped out with
// DMA transfers so the main loop never blocks on the serial port.
class HwUart : public LineSink
{
  public:
    void Init();
    void Write(const char* text, size_t len) override; // LineSink (main loop)
    // Main loop: deliver complete lines to the pedal, push pending TX.
    void Pump(Pedal& pedal);

  private:
    static void RxCallback(uint8_t* data, size_t size, void* ctx, daisy::UartHandler::Result res);
    static void TxDone(void* ctx, daisy::UartHandler::Result res);

    daisy::UartHandler              uart_;
    daisy::RingBuffer<uint8_t, 1024> rx_fifo_;
    daisy::RingBuffer<uint8_t, 4096> tx_fifo_;
    LineBuffer                      line_;
    volatile bool                   tx_busy_ = false;
};

} // namespace btp
