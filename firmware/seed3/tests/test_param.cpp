#include "doctest.h"
#include "param.h"
#include "effects.h"
#include <cstring>
#include <initializer_list>

using namespace btp;

TEST_SUITE_BEGIN("param");

TEST_CASE("linear/log/percent/enum mappings round-trip")
{
    Param lin = LinearParam("Lin", "dB", -12.f, 12.f, 0.5f);
    CHECK(lin.ToDisplay(0.f) == doctest::Approx(-12.f));
    CHECK(lin.ToDisplay(1.f) == doctest::Approx(12.f));
    CHECK(lin.FromDisplay(0.f) == doctest::Approx(0.5f));

    Param lg = LogParam("Time", "ms", 20.f, 2000.f, 0.5f);
    CHECK(lg.ToDisplay(0.f) == doctest::Approx(20.f));
    CHECK(lg.ToDisplay(1.f) == doctest::Approx(2000.f));
    CHECK(lg.ToDisplay(0.5f) == doctest::Approx(200.f)); // geometric midpoint
    for(float ms : {20.f, 50.f, 350.f, 1000.f, 2000.f})
        CHECK(lg.ToDisplay(lg.FromDisplay(ms)) == doctest::Approx(ms).epsilon(1e-4));

    Param pc = PercentParam("Mix", 0.3f);
    CHECK(pc.ToDisplay(0.25f) == doctest::Approx(25.f));
    CHECK(pc.FromDisplay(25.f) == doctest::Approx(0.25f));

    static const char* const names[] = {"Sine", "Tri", "Square"};
    Param en = EnumParam("Shape", names, 3, 0.f);
    CHECK(en.ToDisplay(0.f) == 0.f);
    CHECK(en.ToDisplay(0.49f) == 1.f);
    CHECK(en.ToDisplay(1.f) == 2.f);
    CHECK(en.FromDisplay(2.f) == doctest::Approx(1.f));
}

TEST_CASE("out-of-range input is clamped")
{
    Param lg = LogParam("Time", "ms", 20.f, 2000.f, 0.5f);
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

TEST_CASE("Format produces short OLED-friendly strings")
{
    char buf[16];
    Param lg = LogParam("Time", "ms", 20.f, 2000.f, 0.5f);
    lg.Format(lg.FromDisplay(350.f), buf, sizeof buf);
    CHECK(std::strcmp(buf, "350ms") == 0);

    Param hz = LogParam("Rate", "Hz", 0.5f, 15.f, 0.5f);
    hz.Format(hz.FromDisplay(2.5f), buf, sizeof buf);
    CHECK(std::strcmp(buf, "2.5Hz") == 0);
    hz.Format(1.f, buf, sizeof buf);
    CHECK(std::strcmp(buf, "15Hz") == 0);

    Param pc = PercentParam("Mix", 0.3f);
    pc.Format(0.456f, buf, sizeof buf);
    CHECK(std::strcmp(buf, "46%") == 0);

    static const char* const names[] = {"Sine", "Tri", "Square"};
    Param en = EnumParam("Shape", names, 3, 0.f);
    en.Format(1.f, buf, sizeof buf);
    CHECK(std::strcmp(buf, "Square") == 0);

    // Truncation is safe.
    en.Format(1.f, buf, 4);
    CHECK(std::strlen(buf) == 3);
}

TEST_CASE("every effect's params are valid protocol tokens and ranges")
{
    EffectBank bank;
    for(int id = 0; id < bank.Count(); id++)
    {
        Effect* fx = bank.At(id);
        REQUIRE(fx != nullptr);
        CAPTURE(fx->Name());
        CHECK(std::strlen(fx->Name()) >= 1);
        CHECK(std::strlen(fx->Name()) <= 16);
        CHECK(fx->NumParams() <= kMaxParams);
        for(int i = 0; i < fx->NumParams(); i++)
        {
            const Param& p = fx->ParamAt(i);
            CAPTURE(p.name);
            size_t len = std::strlen(p.name);
            CHECK(len >= 1);
            CHECK(len <= 16);
            for(size_t c = 0; c < len; c++)
            {
                char ch = p.name[c];
                bool ok = (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')
                          || (ch >= '0' && ch <= '9') || ch == '_' || ch == '-';
                CHECK(ok);
            }
            CHECK(std::strchr(p.unit, ' ') == nullptr);
            CHECK(p.def >= 0.f);
            CHECK(p.def <= 1.f);
            if(p.scale == Scale::Log)
            {
                CHECK(p.min > 0.f);
                CHECK(p.max > p.min);
            }
            if(p.scale == Scale::Enum)
            {
                CHECK(p.enum_count >= 2);
                CHECK(p.enum_names != nullptr);
            }
        }
        // Default map only points at real params of this effect.
        const int8_t* m = fx->DefaultMap();
        for(int k = 0; k < kMaxKnobs; k++)
        {
            CHECK(m[k] >= -1);
            CHECK(m[k] < fx->NumParams());
        }
    }
}

TEST_SUITE_END();
