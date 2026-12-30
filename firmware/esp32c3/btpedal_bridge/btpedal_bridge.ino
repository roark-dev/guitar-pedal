// BT-Pedal ESP32-C3 Super Mini: transparent BLE (Nordic UART Service) <-> UART
// bridge to the Daisy Seed3. All protocol behaviour lives in bridge_core.h,
// which is unit-tested on the host; this sketch only owns the radio, the
// serial port and the LED.
//
// Pins (hardware/PINMAP.md v1): UART1 RX = GPIO4 (from Seed3 D13 TX),
// UART1 TX = GPIO5 (to Seed3 D14 RX), 115200 8N1. GPIO20/21 (UART0, the ROM
// boot console) are deliberately NOT used so boot-log garbage never reaches
// the Seed3. GPIO8 = on-board LED, active low = link indicator.
//
// Build: bash firmware/tools/build-esp32.sh  (arduino-cli, esp32 core 3.3.x,
// NimBLE-Arduino 2.3.x vendored into esp32c3/lib by the script).
#include <NimBLEDevice.h>
#include "bridge_core.h"

#ifndef BTPEDAL_ESP_VERSION
#define BTPEDAL_ESP_VERSION "0.1.0"
#endif

namespace
{
constexpr int      kPinUartRx  = 4;
constexpr int      kPinUartTx  = 5;
constexpr int      kPinLed     = 8;     // active low
constexpr uint32_t kUartBaud   = 115200;
constexpr uint16_t kMtuRequest = 128;   // PROTOCOL.md
constexpr uint32_t kRssiPollMs = 1000;

const char* kNusService = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E";
const char* kNusRx      = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"; // phone writes
const char* kNusTx      = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"; // phone subscribes

HardwareSerial& Link = Serial1;

class Io : public btp::BridgeCore::Io
{
  public:
    NimBLECharacteristic* tx = nullptr;
    void                  BleTx(const uint8_t* data, size_t len) override
    {
        if(tx)
        {
            tx->setValue(data, len);
            tx->notify();
        }
    }
    void UartTx(const uint8_t* data, size_t len) override { Link.write(data, len); }
} g_io;

btp::BridgeCore g_core;
NimBLEServer*   g_server      = nullptr;
volatile bool   g_connected   = false;
uint16_t        g_conn_handle = 0;
uint32_t        g_last_rssi_ms = 0;

int ReadRssi()
{
    int8_t rssi = 0;
    if(g_connected && ble_gap_conn_rssi(g_conn_handle, &rssi) == 0)
        return rssi;
    return 0;
}

class ServerCallbacks : public NimBLEServerCallbacks
{
    void onConnect(NimBLEServer*, NimBLEConnInfo& info) override
    {
        g_conn_handle = info.getConnHandle();
        g_connected   = true;
        digitalWrite(kPinLed, LOW); // on
        g_core.SetConnected(true, ReadRssi(), millis());
        // One central at a time: do not keep advertising while connected.
    }
    void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int) override
    {
        g_connected = false;
        digitalWrite(kPinLed, HIGH); // off
        g_core.SetConnected(false);
        NimBLEDevice::startAdvertising();
    }
    void onMTUChange(uint16_t mtu, NimBLEConnInfo&) override { g_core.SetMtu(mtu); }
} g_server_cb;

class RxCallbacks : public NimBLECharacteristicCallbacks
{
    void onWrite(NimBLECharacteristic* c, NimBLEConnInfo&) override
    {
        NimBLEAttValue v = c->getValue();
        g_core.FeedBle(v.data(), v.length());
    }
} g_rx_cb;

String DeviceName()
{
    // "BTPedal-xxxx": last 4 hex digits of the MAC (PROTOCOL.md).
    const uint8_t* mac = NimBLEDevice::getAddress().getVal();
    char           name[16];
    // NimBLE stores the address little-endian; the printed MAC ends with mac[1] mac[0].
    snprintf(name, sizeof name, "BTPedal-%02X%02X", mac[1], mac[0]);
    return String(name);
}
} // namespace

void setup()
{
    pinMode(kPinLed, OUTPUT);
    digitalWrite(kPinLed, HIGH); // off until a phone connects
    Link.begin(kUartBaud, SERIAL_8N1, kPinUartRx, kPinUartTx);
    Link.setRxBufferSize(1024);

    g_core.Init(&g_io, BTPEDAL_ESP_VERSION);

    NimBLEDevice::init("BTPedal");
    NimBLEDevice::setMTU(kMtuRequest);
    NimBLEDevice::setPower(3); // dBm; the pedal sits next to the phone, no need for +9

    g_server = NimBLEDevice::createServer();
    g_server->setCallbacks(&g_server_cb);
    NimBLEService*        svc = g_server->createService(kNusService);
    NimBLECharacteristic* rx  = svc->createCharacteristic(kNusRx, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
    NimBLECharacteristic* tx  = svc->createCharacteristic(kNusTx, NIMBLE_PROPERTY::NOTIFY);
    rx->setCallbacks(&g_rx_cb);
    g_io.tx = tx;
    svc->start();

    const String name = DeviceName();
    NimBLEDevice::setDeviceName(name.c_str());
    NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
    adv->setName(name.c_str());
    adv->addServiceUUID(svc->getUUID());
    adv->enableScanResponse(true);
    adv->start();
}

void loop()
{
    // Pedal -> phone: whatever arrives on UART1 goes through the core
    // (line reassembly, VER augmentation, MTU chunking).
    uint8_t buf[64];
    while(Link.available())
    {
        const size_t n = Link.read(buf, sizeof buf);
        if(n == 0)
            break;
        g_core.FeedUart(buf, n);
    }
    // Keep the RSSI fresh for ESP? replies; EV LINK keepalive every 2 s.
    const uint32_t now = millis();
    if(g_connected && now - g_last_rssi_ms >= kRssiPollMs)
    {
        g_last_rssi_ms = now;
        g_core.SetRssi(ReadRssi());
    }
    g_core.Tick(now);
    delay(1);
}
