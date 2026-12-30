#include "hw_controls.h"
#include <cstring>
#include "hw_config.h"

using namespace daisy;

namespace btp
{

// ---------------------------------------------------------------------------
void HwControls::Init(DaisySeed& hw)
{
    hw_ = &hw;
    // Switch::Init(pin, update_rate, type, polarity, pull): momentary, active
    // low, internal pull-up — PINMAP.md "SPST momentary to GND".
    foot_l_.Init(hwcfg::kFootLeft, 1000.f, Switch::TYPE_MOMENTARY, Switch::POLARITY_INVERTED, GPIO::Pull::PULLUP);
    foot_r_.Init(hwcfg::kFootRight, 1000.f, Switch::TYPE_MOMENTARY, Switch::POLARITY_INVERTED, GPIO::Pull::PULLUP);
    enc_.Init(hwcfg::kEncA, hwcfg::kEncB, hwcfg::kEncPush, 1000.f);
    led_l_.Init(hwcfg::kLedLeft, GPIO::Mode::OUTPUT);
    led_r_.Init(hwcfg::kLedRight, GPIO::Mode::OUTPUT);

    // ADC: 4 knobs + expression tip + ring. PINMAP.md asks for a slower
    // sample time than libDaisy's default because of the 100 nF wiper caps.
    AdcChannelConfig cfg[6];
    cfg[0].InitSingle(hwcfg::kKnob1, AdcChannelConfig::SPEED_64CYCLES_5);
    cfg[1].InitSingle(hwcfg::kKnob2, AdcChannelConfig::SPEED_64CYCLES_5);
    cfg[2].InitSingle(hwcfg::kKnob3, AdcChannelConfig::SPEED_64CYCLES_5);
    cfg[3].InitSingle(hwcfg::kKnob4, AdcChannelConfig::SPEED_64CYCLES_5);
    cfg[4].InitSingle(hwcfg::kExpTip, AdcChannelConfig::SPEED_64CYCLES_5);
    cfg[5].InitSingle(hwcfg::kExpRing, AdcChannelConfig::SPEED_64CYCLES_5);
    hw.adc.Init(cfg, 6);
    hw.adc.Start();
}

void HwControls::Tick(uint32_t now_ms, Pedal& pedal, Ui& ui)
{
    foot_l_.Debounce();
    foot_r_.Debounce();
    enc_.Debounce();

    // Knobs: raw ADC through the pedal's smoothing/hysteresis.
    for(int k = 0; k < kKnobCount; k++)
        knob_raw_[k] = hw_->adc.GetFloat(k);
    pedal.UpdateKnobs(knob_raw_);

    tip_raw_  = hw_->adc.GetFloat(4);
    ring_raw_ = hw_->adc.GetFloat(5);

    // Gestures and the expression jack: core logic, identical on the virtual pedal.
    ControlsLogic::Inputs in;
    in.foot_left  = foot_l_.Pressed();
    in.foot_right = foot_r_.Pressed();
    in.enc_push   = enc_.Pressed();
    in.enc_delta  = static_cast<int>(enc_.Increment());
    in.exp_tip    = tip_raw_;
    in.exp_ring   = ring_raw_;
    logic_.Tick(in, now_ms, pedal, ui);

    // LEDs (PROTOCOL.md table): left = not bypassed / A on, right = tempo blink / B on.
    led_l_.Write(pedal.LedLeft());
    led_r_.Write(pedal.LedRight(now_ms));
}

// ---------------------------------------------------------------------------
// DMA buffers must live in D2 SRAM (not DTCM) and be cache-aligned.
static uint8_t DMA_BUFFER_MEM_SECTION g_uart_rx_dma[256];
static uint8_t DMA_BUFFER_MEM_SECTION g_uart_tx_dma[256];

void HwUart::Init()
{
    UartHandler::Config cfg;
    cfg.periph        = UartHandler::Config::Peripheral::USART_1;
    cfg.mode          = UartHandler::Config::Mode::TX_RX;
    cfg.baudrate      = 115200;
    cfg.stopbits      = UartHandler::Config::StopBits::BITS_1;
    cfg.parity        = UartHandler::Config::Parity::NONE;
    cfg.wordlength    = UartHandler::Config::WordLength::BITS_8;
    cfg.pin_config.tx = hwcfg::kUartTx;
    cfg.pin_config.rx = hwcfg::kUartRx;
    uart_.Init(cfg);
    rx_fifo_.Init();
    tx_fifo_.Init();
    line_.Reset();
    uart_.DmaListenStart(g_uart_rx_dma, sizeof g_uart_rx_dma, RxCallback, this);
}

void HwUart::RxCallback(uint8_t* data, size_t size, void* ctx, UartHandler::Result)
{
    // Interrupt context: just stash the bytes; drop on overflow rather than block.
    HwUart* self = static_cast<HwUart*>(ctx);
    for(size_t i = 0; i < size; i++)
        if(self->rx_fifo_.writable())
            self->rx_fifo_.Write(data[i]);
}

void HwUart::TxDone(void* ctx, UartHandler::Result)
{
    static_cast<HwUart*>(ctx)->tx_busy_ = false;
}

void HwUart::Write(const char* text, size_t len)
{
    for(size_t i = 0; i < len; i++)
        if(tx_fifo_.writable())
            tx_fifo_.Write(static_cast<uint8_t>(text[i]));
    // else: 4 KB of unread replies means the link is dead; dropping is the
    // least bad option (the phone re-queries STATE? on reconnect).
}

void HwUart::Pump(Pedal& pedal)
{
    while(rx_fifo_.readable())
    {
        switch(line_.Push(rx_fifo_.Read()))
        {
            case LineBuffer::Result::Line: pedal.HandleLine(line_.Line(), line_.Length()); break;
            case LineBuffer::Result::TooLong: pedal.HandleLineTooLong(); break;
            default: break;
        }
    }
    if(!tx_busy_ && tx_fifo_.readable())
    {
        size_t n = 0;
        while(n < sizeof g_uart_tx_dma && tx_fifo_.readable())
            g_uart_tx_dma[n++] = tx_fifo_.Read();
        tx_busy_ = true;
        if(uart_.DmaTransmit(g_uart_tx_dma, n, nullptr, TxDone, this) != UartHandler::Result::OK)
            tx_busy_ = false;
    }
}

} // namespace btp
