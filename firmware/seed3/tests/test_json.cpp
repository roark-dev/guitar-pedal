#include "doctest.h"
#include "json.h"
#include "codec_util.h"
#include <cstring>
#include <string>

using namespace btp;

TEST_SUITE_BEGIN("json");

TEST_CASE("parses objects, arrays, strings, numbers, bools, null")
{
    const char* s = R"({"a":1,"b":[1,2.5,-3e2],"c":{"d":"x\"y","e":true,"f":null},"g":"", "h":false})";
    Json        j;
    REQUIRE(j.Parse(s, std::strlen(s)) > 0);
    CHECK(j.TypeOf(0) == JsonType::Object);
    CHECK(j.ChildCount(0) == 5);
    int   a = j.Find(0, "a");
    float f;
    CHECK(j.GetNumber(a, &f));
    CHECK(f == 1.f);
    int b = j.Find(0, "b");
    CHECK(j.TypeOf(b) == JsonType::Array);
    CHECK(j.ChildCount(b) == 3);
    CHECK(j.GetNumber(j.Child(b, 2), &f));
    CHECK(f == -300.f);
    int  c = j.Find(0, "c");
    char buf[16];
    CHECK(j.GetString(j.Find(c, "d"), buf, sizeof buf));
    CHECK(std::string(buf) == "x\"y");
    bool bv = false;
    CHECK(j.GetBool(j.Find(c, "e"), &bv));
    CHECK(bv);
    CHECK(j.IsNull(j.Find(c, "f")));
    CHECK(j.GetString(j.Find(0, "g"), buf, sizeof buf));
    CHECK(buf[0] == 0);
    CHECK(j.Find(0, "zzz") == -1);
    // keys of an object are enumerable
    CHECK(j.StrEq(j.Key(c, 1), "e"));
    CHECK(j.Child(c, 1) == j.Find(c, "e"));
}

TEST_CASE("rejects malformed input with a byte offset")
{
    const char* bad[] = {
        "",              "{",          "}",         "{\"a\":}",   "{\"a\" 1}",  "{\"a\":1,}",
        "[1,]",          "[1 2]",      "{\"a\":1}x", "{a:1}",     "{\"a\":\"x}", "{\"a\":\"\\q\"}",
        "{\"a\":1}{",    "nul",        "{\"a\"}",   "[\"a\":1]",  "{1:2}",
    };
    for(const char* s : bad)
    {
        Json j;
        CAPTURE(s);
        int r = j.Parse(s, std::strlen(s));
        CHECK(r < 0);
        CHECK(-r - 1 <= (int)std::strlen(s));
    }
}

TEST_CASE("token table is bounded")
{
    std::string s = "[";
    for(int i = 0; i < Json::kMaxTokens + 10; i++)
        s += "1,";
    s.back() = ']';
    Json j;
    CHECK(j.Parse(s.c_str(), s.size()) < 0);
    std::string deep;
    for(int i = 0; i < Json::kMaxDepth + 2; i++)
        deep += "[";
    for(int i = 0; i < Json::kMaxDepth + 2; i++)
        deep += "]";
    CHECK(j.Parse(deep.c_str(), deep.size()) < 0);
}

TEST_CASE("base64 round trip and CRC32 known answer")
{
    const char* text = "The quick brown fox jumps over the lazy dog";
    char        enc[128];
    uint8_t     dec[128];
    int         el = Base64Encode(reinterpret_cast<const uint8_t*>(text), std::strlen(text), enc, sizeof enc);
    REQUIRE(el > 0);
    CHECK(std::string(enc) == "VGhlIHF1aWNrIGJyb3duIGZveCBqdW1wcyBvdmVyIHRoZSBsYXp5IGRvZw==");
    int dl = Base64Decode(enc, el, dec, sizeof dec);
    REQUIRE(dl == (int)std::strlen(text));
    CHECK(std::memcmp(dec, text, dl) == 0);
    // unpadded input is accepted too
    CHECK(Base64Decode(enc, el - 2, dec, sizeof dec) == dl);
    CHECK(Base64Decode("A", 1, dec, sizeof dec) == -1);
    CHECK(Base64Decode("A!==", 4, dec, sizeof dec) == -1);
    // zlib crc32("The quick brown fox jumps over the lazy dog") = 0x414FA339
    CHECK(Crc32(0, reinterpret_cast<const uint8_t*>(text), std::strlen(text)) == 0x414FA339u);
    // incremental == one shot
    uint32_t c = Crc32(0, reinterpret_cast<const uint8_t*>(text), 10);
    c          = Crc32(c, reinterpret_cast<const uint8_t*>(text) + 10, std::strlen(text) - 10);
    CHECK(c == 0x414FA339u);
}

TEST_SUITE_END();
