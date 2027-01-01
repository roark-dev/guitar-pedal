#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN
#include "doctest.h"
#include "bridge_core.h"
#include "mini_json.h"
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

using namespace btp;

namespace
{
struct FakeIo : BridgeCore::Io
{
    std::string              uart, ble;
    std::vector<std::string> packets;
    void                     BleTx(const uint8_t* d, size_t n) override
    {
        ble.append(reinterpret_cast<const char*>(d), n);
        packets.emplace_back(reinterpret_cast<const char*>(d), n);
    }
    void UartTx(const uint8_t* d, size_t n) override { uart.append(reinterpret_cast<const char*>(d), n); }
};

mj::Value LoadVectors()
{
    std::ifstream f(std::string(BTP_REPO_ROOT) + "/protocol/vectors.json");
    REQUIRE(f.good());
    std::stringstream ss;
    ss << f.rdbuf();
    std::string s = ss.str();
    mj::Value   v;
    mj::Parser  p(s);
    REQUIRE(p.Parse(v));
    return v;
}
} // namespace

TEST_CASE("bridge vectors")
{
    mj::Value   v   = LoadVectors();
    std::string ver = v["versions"]["esp32"].Str();
    const mj::Value& br = v["bridge"];
    REQUIRE(br.Size() > 5);
    for(size_t i = 0; i < br.Size(); i++)
    {
        const mj::Value& c    = br[i];
        std::string      name = c["name"].Str();
        CAPTURE(name);
        FakeIo     io;
        BridgeCore core;
        core.Init(&io, ver.c_str());
        const bool connected = c.Has("connected") ? c["connected"].Bool(true) : true;
        std::string dir      = c["dir"].Str();
        if(dir == "link")
        {
            core.SetConnected(connected, -60);
            CHECK(io.uart == c["uart_out"].Str());
            CHECK(io.ble == c["ble_out"].Str());
            continue;
        }
        core.SetConnected(connected, c.Has("rssi") ? static_cast<int>(c["rssi"].Num()) : -60);
        io.uart.clear();
        io.ble.clear();
        io.packets.clear();
        if(c.Has("mtu"))
            core.SetMtu(static_cast<size_t>(c["mtu"].Num()));
        else
            core.SetMtu(128);
        std::vector<std::string> chunks;
        if(c.Has("in_chunks"))
            for(size_t k = 0; k < c["in_chunks"].Size(); k++)
                chunks.push_back(c["in_chunks"][k].Str());
        else
            chunks.push_back(c["in"].Str());
        for(const std::string& ch : chunks)
        {
            const uint8_t* d = reinterpret_cast<const uint8_t*>(ch.data());
            if(dir == "uart->ble")
                core.FeedUart(d, ch.size());
            else
                core.FeedBle(d, ch.size());
        }
        CHECK(io.uart == c["uart_out"].Str());
        CHECK(io.ble == c["ble_out"].Str());
        if(c.Has("ble_packets"))
        {
            REQUIRE(io.packets.size() == c["ble_packets"].Size());
            for(size_t k = 0; k < io.packets.size(); k++)
                CHECK(io.packets[k] == c["ble_packets"][k].Str());
        }
    }
}

TEST_CASE("byte-at-a-time feeding behaves like whole packets")
{
    FakeIo     io;
    BridgeCore core;
    core.Init(&io, "0.1.0");
    core.SetConnected(true, -50);
    core.SetMtu(128);
    io.uart.clear();
    const std::string in = "FX 0 3\r\nESP?\nSTATE?\n";
    for(char ch : in)
        core.FeedBle(reinterpret_cast<const uint8_t*>(&ch), 1);
    CHECK(io.uart == "FX 0 3\r\nSTATE?\n");
    CHECK(io.ble == "ESP 0.1.0 -50\n");
    // ESP? with trailing garbage is not ESP?
    io.ble.clear();
    const std::string in2 = "ESP?X\n";
    core.FeedBle(reinterpret_cast<const uint8_t*>(in2.data()), in2.size());
    CHECK(io.ble.empty());
    CHECK(io.uart == "FX 0 3\r\nSTATE?\nESP?X\n");
}

TEST_CASE("disconnect drops pending partial lines and stops notifications")
{
    FakeIo     io;
    BridgeCore core;
    core.Init(&io, "0.1.0");
    core.SetConnected(true, -50);
    io.uart.clear();
    const std::string half = "PIN";
    core.FeedBle(reinterpret_cast<const uint8_t*>(half.data()), half.size());
    core.SetConnected(false);
    CHECK(io.uart == "EV LINK 0\n");
    core.SetConnected(true, -40);
    io.uart.clear();
    const std::string rest = "G\n";
    core.FeedBle(reinterpret_cast<const uint8_t*>(rest.data()), rest.size());
    CHECK(io.uart == "G\n"); // the stale "PIN" was discarded on disconnect
}

TEST_CASE("EV LINK 1 is repeated every 2 s while connected (Seed3 reboot safety)")
{
    FakeIo     io;
    BridgeCore core;
    core.Init(&io, "0.1.0");
    core.SetConnected(true, -50, 1000);
    CHECK(io.uart == "EV LINK 1\n");
    core.Tick(2999);
    CHECK(io.uart == "EV LINK 1\n");
    core.Tick(3000);
    CHECK(io.uart == "EV LINK 1\nEV LINK 1\n");
    core.Tick(4999);
    core.Tick(5000);
    CHECK(io.uart == "EV LINK 1\nEV LINK 1\nEV LINK 1\n");
    core.SetConnected(false, 0, 5100);
    io.uart.clear();
    core.Tick(9000);
    CHECK(io.uart.empty()); // nothing while disconnected
}

TEST_CASE("status counters count whole lines and notification chunks, never change behaviour")
{
    FakeIo     io;
    BridgeCore core;
    core.Init(&io, "0.1.0");
    CHECK(core.GetStats().lines_from_phone == 0);
    core.SetConnected(true, -50, 0);
    core.SetMtu(23); // 20-byte chunks
    const std::string req = "FX A 3\nESP?\n";
    core.FeedBle(reinterpret_cast<const uint8_t*>(req.data()), req.size());
    CHECK(core.GetStats().lines_from_phone == 2);
    CHECK(io.uart.find("FX A 3\n") != std::string::npos);
    const std::string rep = "OK\nPRM 1 3 Size % 0 1000 700\n"; // 27-char line -> 2 chunks
    core.FeedUart(reinterpret_cast<const uint8_t*>(rep.data()), rep.size());
    CHECK(core.GetStats().lines_from_pedal == 2);
    CHECK(core.GetStats().notifications == 1 /*ESP reply*/ + 1 /*OK*/ + 2 /*PRM*/);
    CHECK(core.Rssi() == -50);
    CHECK(core.Mtu() == 23);
}
