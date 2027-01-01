#pragma once
// ESP32-C3 BLE <-> UART bridge logic, with no Arduino/NimBLE dependency so it
// can be unit-tested on the host (esp32c3/tests). The sketch owns the radio
// and the serial port and calls into this class byte by byte.
//
// Behaviour (PROTOCOL.md "Transport details", vectors.json "bridge"):
//  * Lines are forwarded whole, which also reassembles BLE packet splits.
//  * "ESP?" is answered here: "ESP <version> <rssi>".
//  * A "VER ..." reply from the Seed3 gets " esp32 <version>" appended.
//  * Connect/disconnect sends "EV LINK 1/0" to the Seed3.
//  * Notifications are chunked to MTU-3 bytes.
//  * A line longer than the 64-byte frame is passed through raw (the Seed3
//    answers ERR BADCMD line-too-long); the bridge never drops bytes.
//  * While a phone is connected, "EV LINK 1" is repeated every 2 s (Tick()):
//    if the Seed3 reboots while the phone stays connected it would otherwise
//    believe nobody is listening (and not send EV KNOB) until the next
//    reconnect. The Seed3 treats EV LINK as idempotent.
#include <cstddef>
#include <cstdint>
#include <cstring>

namespace btp
{

class BridgeCore
{
  public:
    struct Io
    {
        virtual ~Io()                                           = default;
        virtual void BleTx(const uint8_t* data, size_t len)    = 0; // one notification
        virtual void UartTx(const uint8_t* data, size_t len)   = 0;
    };

    static constexpr size_t   kMaxLine        = 64;
    static constexpr size_t   kDefaultMtu     = 23;
    static constexpr uint32_t kLinkKeepaliveMs = 2000;

    void Init(Io* io, const char* version)
    {
        io_ = io;
        std::strncpy(version_, version, sizeof version_ - 1);
        version_[sizeof version_ - 1] = 0;
        ble_.Reset();
        uart_.Reset();
        connected_ = false;
        rssi_      = 0;
        mtu_       = kDefaultMtu;
    }

    void SetMtu(size_t mtu) { mtu_ = mtu < 23 ? 23 : mtu; }
    void SetRssi(int rssi) { rssi_ = rssi; }
    bool Connected() const { return connected_; }
    int  Rssi() const { return rssi_; }
    size_t Mtu() const { return mtu_; }

    // Passive counters for the sketch's status line (never affect behaviour).
    struct Stats
    {
        uint32_t lines_from_phone = 0; // complete lines received over BLE
        uint32_t lines_from_pedal = 0; // complete lines received over UART
        uint32_t notifications    = 0; // BLE notifications sent (chunks)
    };
    const Stats& GetStats() const { return stats_; }

    void SetConnected(bool on, int rssi = 0, uint32_t now_ms = 0)
    {
        connected_     = on;
        rssi_          = rssi;
        last_link_ms_  = now_ms;
        ble_.Reset();
        const char* ev = on ? "EV LINK 1\n" : "EV LINK 0\n";
        io_->UartTx(reinterpret_cast<const uint8_t*>(ev), std::strlen(ev));
    }

    // Call regularly (the sketch's loop()); re-sends EV LINK 1 while connected.
    void Tick(uint32_t now_ms)
    {
        if(connected_ && now_ms - last_link_ms_ >= kLinkKeepaliveMs)
        {
            last_link_ms_  = now_ms;
            const char* ev = "EV LINK 1\n";
            io_->UartTx(reinterpret_cast<const uint8_t*>(ev), std::strlen(ev));
        }
    }

    // Phone -> pedal
    void FeedBle(const uint8_t* data, size_t len)
    {
        for(size_t i = 0; i < len; i++)
        {
            const uint8_t b = data[i];
            if(ble_.passthrough)
            {
                io_->UartTx(&b, 1);
                if(b == '\n')
                    ble_.passthrough = false;
                continue;
            }
            ble_.buf[ble_.len++] = b;
            if(b == '\n')
            {
                stats_.lines_from_phone++;
                if(IsEspQuery(ble_.buf, ble_.len))
                    AnswerEsp();
                else
                    io_->UartTx(ble_.buf, ble_.len);
                ble_.len = 0;
            }
            else if(ble_.len >= kMaxLine)
            {
                io_->UartTx(ble_.buf, ble_.len); // flush raw, stay transparent
                ble_.len         = 0;
                ble_.passthrough = true;
            }
        }
    }

    // Pedal -> phone
    void FeedUart(const uint8_t* data, size_t len)
    {
        for(size_t i = 0; i < len; i++)
        {
            const uint8_t b = data[i];
            if(uart_.passthrough)
            {
                Notify(&b, 1);
                if(b == '\n')
                    uart_.passthrough = false;
                continue;
            }
            uart_.buf[uart_.len++] = b;
            if(b == '\n')
            {
                stats_.lines_from_pedal++;
                if(uart_.len >= 4 && std::memcmp(uart_.buf, "VER ", 4) == 0)
                    SendAugmentedVersion();
                else
                    Notify(uart_.buf, uart_.len);
                uart_.len = 0;
            }
            else if(uart_.len >= kMaxLine)
            {
                Notify(uart_.buf, uart_.len);
                uart_.len         = 0;
                uart_.passthrough = true;
            }
        }
    }

  private:
    struct Line
    {
        uint8_t buf[kMaxLine];
        size_t  len;
        bool    passthrough;
        void    Reset()
        {
            len         = 0;
            passthrough = false;
        }
    };

    static bool IsEspQuery(const uint8_t* b, size_t n)
    {
        // "ESP?" followed by optional '\r' then '\n'
        while(n > 0 && (b[n - 1] == '\n' || b[n - 1] == '\r'))
            n--;
        return n == 4 && std::memcmp(b, "ESP?", 4) == 0;
    }

    void AnswerEsp()
    {
        char out[48];
        int  n = FormatEsp(out, sizeof out);
        Notify(reinterpret_cast<const uint8_t*>(out), static_cast<size_t>(n));
    }

    int FormatEsp(char* out, size_t cap) const
    {
        // "ESP <ver> <rssi>\n" without snprintf's locale/float baggage
        size_t      w = 0;
        const char* p = "ESP ";
        while(*p && w < cap - 1)
            out[w++] = *p++;
        p = version_;
        while(*p && w < cap - 1)
            out[w++] = *p++;
        if(w < cap - 1)
            out[w++] = ' ';
        int r = rssi_;
        if(r < 0 && w < cap - 1)
        {
            out[w++] = '-';
            r        = -r;
        }
        char digits[12];
        int  nd = 0;
        do
        {
            digits[nd++] = static_cast<char>('0' + r % 10);
            r /= 10;
        } while(r > 0 && nd < 11);
        while(nd > 0 && w < cap - 1)
            out[w++] = digits[--nd];
        if(w < cap - 1)
            out[w++] = '\n';
        return static_cast<int>(w);
    }

    void SendAugmentedVersion()
    {
        uint8_t out[kMaxLine + 24];
        size_t  n = uart_.len;
        while(n > 0 && (uart_.buf[n - 1] == '\n' || uart_.buf[n - 1] == '\r'))
            n--;
        std::memcpy(out, uart_.buf, n);
        const char* tag = " esp32 ";
        std::memcpy(out + n, tag, std::strlen(tag));
        n += std::strlen(tag);
        const size_t vl = std::strlen(version_);
        std::memcpy(out + n, version_, vl);
        n += vl;
        out[n++] = '\n';
        Notify(out, n);
    }

    // Split into MTU-3 byte notifications; drop silently with no central.
    void Notify(const uint8_t* data, size_t len)
    {
        if(!connected_)
            return;
        const size_t chunk = mtu_ - 3;
        for(size_t off = 0; off < len; off += chunk)
        {
            const size_t n = len - off < chunk ? len - off : chunk;
            stats_.notifications++;
            io_->BleTx(data + off, n);
        }
    }

    Io*    io_ = nullptr;
    char   version_[16] = "0.0.0";
    Line   ble_{};
    Line   uart_{};
    bool     connected_    = false;
    int      rssi_         = 0;
    size_t   mtu_          = kDefaultMtu;
    uint32_t last_link_ms_ = 0;
    Stats    stats_{};
};

} // namespace btp
