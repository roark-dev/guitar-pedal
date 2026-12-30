#include "doctest.h"
#include "param.h"
#include <cstring>
#include <initializer_list>
#include <string>

using namespace btp;

TEST_SUITE_BEGIN("param");

TEST_CASE("lin/log/exp/enum curves round-trip")
{
    Param lin = MakeParam("Lin", "dB", -12.f, 12.f, 0.f, Curve::Lin);
    CHECK(lin.ToDisplay(0.f) == doctest::Approx(-12.f));
    CHECK(lin.ToDisplay(1.f) == doctest::Approx(12.f));
    CHECK(lin.def == doctest::Approx(0.5f));

    Param lg = MakeParam("Time", "ms", 20.f, 2000.f, 350.f, Curve::Log);
    CHECK(lg.ToDisplay(0.f) == doctest::Approx(20.f));
    CHECK(lg.ToDisplay(1.f) == doctest::Approx(2000.f));
    CHECK(lg.ToDisplay(0.5f) == doctest::Approx(200.f)); // geometric midpoint
    for(float ms : {20.f, 50.f, 350.f, 1000.f, 2000.f})
        CHECK(lg.ToDisplay(lg.FromDisplay(ms)) == doctest::Approx(ms).epsilon(1e-4));

    Param ex = MakeParam("Drive", "%", 0.f, 100.f, 25.f, Curve::Exp);
    CHECK(ex.ToDisplay(0.5f) == doctest::Approx(25.f));
    CHECK(ex.def == doctest::Approx(0.5f));
    CHECK(ex.ToDisplay(ex.FromDisplay(81.f)) == doctest::Approx(81.f));

    static const char* const names[] = {"Sine", "Tri", "Square"};
    Param                    en = MakeEnumParam("Shape", names, 3, 1);
    CHECK(en.ToDisplay(0.f) == 0.f);
    CHECK(en.ToDisplay(0.49f) == 1.f);
    CHECK(en.ToDisplay(1.f) == 2.f);
    CHECK(en.FromDisplay(2.f) == doctest::Approx(1.f));
    CHECK(en.ToDisplay(en.def) == 1.f);
}

TEST_CASE("out-of-range input is clamped")
{
    Param lg = MakeParam("Time", "ms", 20.f, 2000.f, 350.f, Curve::Log);
    CHECK(lg.ToDisplay(-1.f) == doctest::Approx(20.f));
    CHECK(lg.ToDisplay(2.f) == doctest::Approx(2000.f));
    CHECK(lg.FromDisplay(1.f) == 0.f);
    CHECK(lg.FromDisplay(1e9f) == 1.f);
    CHECK(NormToWire(-0.5f) == 0);
    CHECK(NormToWire(7.f) == 1000);
    CHECK(WireToNorm(1500) == 1.f);
    CHECK(WireToNorm(-3) == 0.f);
}

TEST_CASE("wire fixed point is exact at the 0.001 grid")
{
    for(int v = 0; v <= 1000; v++)
        CHECK(NormToWire(WireToNorm(v)) == v);
}

TEST_CASE("Format produces short OLED-friendly strings without float printf")
{
    char  buf[16];
    Param lg = MakeParam("Time", "ms", 20.f, 2000.f, 350.f, Curve::Log);
    lg.Format(lg.FromDisplay(350.f), buf, sizeof buf);
    CHECK(std::string(buf) == "350ms");

    Param hz = MakeParam("Rate", "Hz", 0.5f, 15.f, 2.5f, Curve::Log);
    hz.Format(hz.FromDisplay(2.5f), buf, sizeof buf);
    CHECK(std::string(buf) == "2.5Hz");
    hz.Format(1.f, buf, sizeof buf);
    CHECK(std::string(buf) == "15Hz");

    Param pc = MakeParam("Mix", "%", 0.f, 100.f, 30.f, Curve::Lin);
    pc.Format(0.456f, buf, sizeof buf);
    CHECK(std::string(buf) == "46%");

    Param db = MakeParam("Bass", "dB", -12.f, 12.f, 0.f, Curve::Lin);
    db.Format(0.f, buf, sizeof buf);
    CHECK(std::string(buf) == "-12dB");
    db.Format(0.4f, buf, sizeof buf);
    CHECK(std::string(buf) == "-2.4dB");

    Param none = MakeParam("Q", "none", 0.3f, 10.f, 0.7f, Curve::Log);
    none.Format(none.def, buf, sizeof buf);
    CHECK(std::string(buf) == "0.7");

    Param big = MakeParam("Tone", "Hz", 700.f, 8000.f, 2400.f, Curve::Log);
    big.Format(big.def, buf, sizeof buf);
    CHECK(std::string(buf) == "2.4kHz");

    static const char* const names[] = {"Sine", "Tri", "Square"};
    Param                    en = MakeEnumParam("Shape", names, 3, 0);
    en.Format(1.f, buf, sizeof buf);
    CHECK(std::string(buf) == "Square");
    en.Format(1.f, buf, 4); // truncation is safe
    CHECK(std::strlen(buf) == 3);
}

TEST_CASE("OLED short names: dictionary first, then vowel-dropping, never over 7 chars")
{
    char b[8];
    ShortDisplayName("Feedback", b, sizeof b);
    CHECK(std::string(b) == "Fdbk");
    ShortDisplayName("PreDelay", b, sizeof b);
    CHECK(std::string(b) == "PreDly");
    ShortDisplayName("Depth", b, sizeof b);
    CHECK(std::string(b) == "Depth");
    ShortDisplayName("Mix", b, sizeof b);
    CHECK(std::string(b) == "Mix");
    ShortDisplayName("Wobbliness", b, sizeof b); // not in the table: drop vowels from the right
    CHECK(std::strlen(b) <= 7);
    CHECK(b[0] == 'W');
    ShortDisplayName("ABCDEFGHIJKLMNOP", b, sizeof b); // no vowels to drop: hard cut
    CHECK(std::string(b) == "ABCDEFG");
    Param p = MakeParam("Feedback", "%", 0.f, 95.f, 35.f, Curve::Lin);
    CHECK(std::string(p.short_name) == "Fdbk");
    CHECK(std::string(p.name) == "Feedback"); // protocol name untouched
}

TEST_SUITE_END();
