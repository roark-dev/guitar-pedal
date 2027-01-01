// BT-Pedal ESP32-C3 Super Mini: transparent BLE (Nordic UART Service) <-> UART
// bridge to the Daisy Seed3. All protocol behaviour lives in bridge_core.h,
// which is unit-tested on the host; this sketch only owns the radio, the
// serial port, the LED and the USB debug console.
//
// Pins (hardware/PINMAP.md v1): UART1 RX = GPIO4 (from Seed3 D13 TX),
// UART1 TX = GPIO5 (to Seed3 D14 RX), 115200 8N1. GPIO20/21 (UART0, the ROM
// boot console) are deliberately NOT used so boot-log garbage never reaches
// the Seed3. GPIO8 = on-board LED, active low = link indicator.
//
// USB: the board's USB-C is the C3's native USB-JTAG/serial port. With
// CDCOnBoot=cdc `Serial` is that port (115200 is ignored, it is USB). It prints
// a boot banner and a status line every 5 s; nothing else. The port drops on
// every reset (the USB device itself restarts): reconnect the terminal, do
// not press RESET again.
//
// Build: bash firmware/tools/build-esp32.sh  (arduino-cli, esp32 core 3.3.x,
// NimBLE-Arduino >= 2.3.8 vendored into esp32c3/lib by the script — older
// NimBLE-Arduino releases crash at init on core 3.3.7+, see
// TEST-WITH-NRF-CONNECT.md "Crash-loop signature").
#include <NimBLEDevice.h>
#include <esp_arduino_version.h>
#include "bridge_core.h"

#ifndef BTPEDAL_ESP_VERSION
#define BTPEDAL_ESP_VERSION "0.1.0"
#endif
// Diagnostic variant (tools/build-esp32.sh maxpower → esp32c3/build-maxpower/):
// radio at BTPEDAL_TX_DBM (default +20 dBm, the C3's maximum), advertisement and
// scan-response payloads built explicitly and hex-dumped in the banner, adv
// interval pinned to 20–40 ms, "adv active" in every status line. The normal
// image has none of this compiled in.
#ifndef BTPEDAL_MAXPOWER
#define BTPEDAL_MAXPOWER 0
#endif
#ifndef BTPEDAL_TX_DBM
#define BTPEDAL_TX_DBM 20
#endif

#define STR_(x) #x
#define STR(x) STR_(x)
#define NIMBLE_VERSION_STRING \
    STR(NIMBLE_CPP_VERSION_MAJOR) "." STR(NIMBLE_CPP_VERSION_MINOR) "." STR(NIMBLE_CPP_VERSION_PATCH)

namespace
{
constexpr int      kPinUartRx   = 4;
constexpr int      kPinUartTx   = 5;
constexpr int      kPinLed      = 8;     // active low
constexpr uint32_t kUartBaud    = 115200;
constexpr uint16_t kMtuRequest  = 128;   // PROTOCOL.md (NimBLE accepts 23..517)
constexpr uint32_t kRssiPollMs  = 1000;
constexpr uint32_t kStatusMs    = 5000;  // USB console heartbeat

const char* kNusService = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E";
const char* kNusRx      = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"; // phone writes
const char* kNusTx      = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"; // phone subscribes

HardwareSerial& Link = Serial1;
// `Serial` = USB CDC (CDCOnBoot=cdc). Never Serial0: that is UART0 on GPIO20/21.
#define Console Serial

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
NimBLEServer*   g_server       = nullptr;
volatile bool   g_connected    = false;
uint16_t        g_conn_handle  = 0;
uint32_t        g_last_rssi_ms = 0;
uint32_t        g_last_status  = 0;
bool            g_advertising  = false;
char            g_name[16]     = "BTPedal-????";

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
        g_advertising = false; // NimBLE stops advertising on connect
        digitalWrite(kPinLed, LOW); // on
        g_core.SetConnected(true, ReadRssi(), millis());
        Console.printf("connected: %s\n", info.getAddress().toString().c_str());
        // One central at a time: do not keep advertising while connected.
    }
    void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int reason) override
    {
        g_connected = false;
        digitalWrite(kPinLed, HIGH); // off
        g_core.SetConnected(false);
        g_advertising = NimBLEDevice::startAdvertising();
        Console.printf("disconnected (reason %d), advertising %s\n", reason, g_advertising ? "restarted" : "FAILED");
    }
    void onMTUChange(uint16_t mtu, NimBLEConnInfo&) override
    {
        g_core.SetMtu(mtu);
        Console.printf("mtu %u\n", (unsigned)mtu);
    }
} g_server_cb;

class RxCallbacks : public NimBLECharacteristicCallbacks
{
    void onWrite(NimBLECharacteristic* c, NimBLEConnInfo&) override
    {
        NimBLEAttValue v = c->getValue();
        g_core.FeedBle(v.data(), v.length());
    }
} g_rx_cb;

void MakeDeviceName()
{
    // "BTPedal-xxxx": last 4 hex digits of the MAC (PROTOCOL.md).
    // NimBLE stores the address little-endian; the printed MAC ends with mac[1] mac[0].
    const uint8_t* mac = NimBLEDevice::getAddress().getVal();
    snprintf(g_name, sizeof g_name, "BTPedal-%02X%02X", mac[1], mac[0]);
}

void PrintStatus(uint32_t now)
{
    const btp::BridgeCore::Stats& st = g_core.GetStats();
    Console.printf("[%lu s] %s | rssi %d | mtu %u | lines phone->pedal %lu, pedal->phone %lu, notifications %lu | heap %lu free",
                   (unsigned long)(now / 1000),
                   g_connected ? "connected" : (g_advertising ? "advertising" : "IDLE (not advertising!)"),
                   g_connected ? g_core.Rssi() : 0, (unsigned)g_core.Mtu(),
                   (unsigned long)st.lines_from_phone, (unsigned long)st.lines_from_pedal,
                   (unsigned long)st.notifications, (unsigned long)ESP.getFreeHeap());
    // ble_gap_adv_active(): what the host believes the controller is doing right now.
    Console.printf(" | adv active %d | tx adv %d dBm\n", NimBLEDevice::getAdvertising()->isAdvertising() ? 1 : 0,
                   NimBLEDevice::getPower(NimBLETxPowerType::Advertise));
}

void DumpPayload(const char* label, const std::vector<uint8_t>& p)
{
    Console.printf("%s (%u bytes):", label, (unsigned)p.size());
    for(uint8_t b : p)
        Console.printf(" %02X", b);
    Console.print("  =");
    // Decode the AD structures: len, type, data
    for(size_t i = 0; i + 1 < p.size();)
    {
        const uint8_t len = p[i], type = p[i + 1];
        if(len == 0 || i + 1 + len > p.size())
            break;
        switch(type)
        {
            case 0x01: Console.printf(" [flags 0x%02X]", p[i + 2]); break;
            case 0x07: Console.printf(" [128-bit UUID x%u]", (unsigned)((len - 1) / 16)); break;
            case 0x09: Console.printf(" [name \"%.*s\"]", (int)(len - 1), reinterpret_cast<const char*>(&p[i + 2])); break;
            case 0x08: Console.printf(" [short name \"%.*s\"]", (int)(len - 1), reinterpret_cast<const char*>(&p[i + 2])); break;
            default: Console.printf(" [type 0x%02X len %u]", type, (unsigned)(len - 1)); break;
        }
        i += 1 + len;
    }
    Console.print("\n");
}
} // namespace

void setup()
{
    pinMode(kPinLed, OUTPUT);
    digitalWrite(kPinLed, HIGH); // off until a phone connects
    Console.begin(115200); // USB CDC; returns at once, no host needed
#if ARDUINO_USB_CDC_ON_BOOT && ARDUINO_USB_MODE
    // Never let a console write stall the bridge: with a terminal attached but
    // not reading, HWCDC would otherwise block up to 20 x 100 ms per write.
    Console.setTxTimeoutMs(0);
#endif
    // RX buffer must be sized before begin() (core 3.x ignores it afterwards;
    // the default is 256 B). 4 KB rides out any loop stall at 115200 baud.
    Link.setRxBufferSize(4096);
    Link.begin(kUartBaud, SERIAL_8N1, kPinUartRx, kPinUartTx);

    g_core.Init(&g_io, BTPEDAL_ESP_VERSION);

    Console.printf("\nbtpedal bridge %s | arduino-esp32 %s | NimBLE-Arduino %s | ESP-IDF %s | %s rev %u, %lu KB flash\n",
                   BTPEDAL_ESP_VERSION, ESP_ARDUINO_VERSION_STR, NIMBLE_VERSION_STRING, esp_get_idf_version(),
                   ESP.getChipModel(), (unsigned)ESP.getChipRevision(), (unsigned long)(ESP.getFlashChipSize() / 1024));

    if(!NimBLEDevice::init("BTPedal"))
    {
        Console.println("NimBLEDevice::init FAILED");
    }
    NimBLEDevice::setMTU(kMtuRequest);
#if BTPEDAL_MAXPOWER
    // ESP_PWR_LVL_N24..P20 on the C3 in 3 dB steps; setPower() rounds 20 -> P20 (esp_bt.h).
    if(!NimBLEDevice::setPower(BTPEDAL_TX_DBM))
        Console.printf("setPower(%d) FAILED\n", (int)BTPEDAL_TX_DBM);
#endif
    // Otherwise the radio stays at the core's default, +9 dBm
    // (CONFIG_BT_CTRL_DFT_TX_POWER_LEVEL_P9) — the setting NimBLE's own server
    // example runs with and the one Ben's phone saw immediately. The first
    // bridge image set +3 dBm here and was never seen; on a Super Mini's
    // antenna 6 dB is not a luxury.

    g_server = NimBLEDevice::createServer();
    g_server->setCallbacks(&g_server_cb);
    NimBLEService*        svc = g_server->createService(kNusService);
    NimBLECharacteristic* rx  = svc->createCharacteristic(kNusRx, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
    NimBLECharacteristic* tx  = svc->createCharacteristic(kNusTx, NIMBLE_PROPERTY::NOTIFY);
    rx->setCallbacks(&g_rx_cb);
    g_io.tx = tx;
    // No explicit g_server->start(): NimBLEAdvertising::start() starts the GATT
    // server first (NimBLEAdvertising.cpp:201), exactly as in the library example.

    MakeDeviceName();
    NimBLEDevice::setDeviceName(g_name);
    NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
#if BTPEDAL_MAXPOWER
    // Explicit payloads. Flags + 128-bit UUID cannot share the 31-byte ADV
    // packet with a 12-char name (3 + 18 + 14 = 35), so: ADV = flags (LE General
    // Discoverable | BR/EDR not supported) + complete 128-bit UUID list,
    // SCAN_RSP = complete local name. Same layout NimBLE builds implicitly.
    NimBLEAdvertisementData adv_data, rsp_data;
    bool ok = adv_data.setFlags(BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP);
    ok &= adv_data.addServiceUUID(svc->getUUID());
    ok &= rsp_data.setName(g_name, true);
    adv->enableScanResponse(true);
    ok &= adv->setAdvertisementData(adv_data); // ble_gap_adv_set_data now, checked
    ok &= adv->setScanResponseData(rsp_data);  // ble_gap_adv_rsp_set_data now, checked
    adv->setMinInterval(32);                   // 20 ms (0.625 ms units)
    adv->setMaxInterval(64);                   // 40 ms
    if(!ok)
        Console.println("advertisement payload build FAILED");
    g_advertising = adv->start();
#else
    // Same call order as NimBLE-Arduino's NimBLE_Server example (proven on
    // Ben's board) and the same packet layout as Nordic's own ble_app_uart:
    // setName() before enableScanResponse() puts the complete local name in
    // the ADV packet (flags 3 + name 14 = 17 bytes), addServiceUUID() then
    // finds no room for the 18-byte 128-bit NUS UUID in ADV and places it in
    // the scan response (NimBLEAdvertising.cpp:410-418). Every scanner shows
    // the name from the first packet; iOS merges the UUID from the scan
    // response for service filtering. (The previous image had name-only-in-
    // SCAN_RSP + UUID-in-ADV, +3 dBm, and was not seen by any scanner.)
    adv->setName(g_name);
    adv->addServiceUUID(svc->getUUID());
    adv->enableScanResponse(true);
    g_advertising = adv->start();
#endif

    Console.printf("name %s | address %s | %s\n", g_name, NimBLEDevice::getAddress().toString().c_str(),
                   g_advertising ? "advertising" : "advertising FAILED (see NimBLE log)");
    Console.printf("tx power: adv %d dBm, scan %d dBm, conn %d dBm | legacy ADV_IND, public address%s\n",
                   NimBLEDevice::getPower(NimBLETxPowerType::Advertise), NimBLEDevice::getPower(NimBLETxPowerType::Scan),
                   NimBLEDevice::getPower(NimBLETxPowerType::Connection),
                   BTPEDAL_MAXPOWER ? ", interval 20-40 ms (maxpower variant)" : ", default interval 30-60 ms");
    DumpPayload("ADV     ", adv->getAdvertisementData().getPayload());
    DumpPayload("SCAN_RSP", adv->getScanData().getPayload());
    g_last_status = millis();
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
    if(now - g_last_status >= kStatusMs)
    {
        g_last_status = now;
        PrintStatus(now);
    }
    delay(1);
}
