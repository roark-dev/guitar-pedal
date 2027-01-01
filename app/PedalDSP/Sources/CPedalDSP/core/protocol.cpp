// Text protocol (PROTOCOL.md + EFFECT_GRAPH.md "Protocol additions"):
// tokenizing, argument checks, replies and events. Member functions of Pedal
// so the state changes stay in pedal.cpp.
//
// Decisions recorded in STATUS.md ("resolutions for the app agent"):
//  * ERR text is one hyphenated token, so every line tokenizes on spaces.
//  * MAP?/STATE?/KNOBS? always carry kKnobCount map tokens; KNOBS? appends
//    the expression value last (kKnobCount + 1 values).
//  * `MAP <knob> -` unassigns a knob.
//  * v1.1: the expression pedal is knob 5 (MAP 5 ..., EV KNOB 5, EXP?).
//    MAP?/STATE? append its map token only while it is assigned, so v1
//    replies stay byte-identical; KNOBS?'s last value is 0 when nothing is
//    plugged in.
//  * PRM lines are `PRM <idx> <name> <unit> <min> <max> <curve>` with
//    `PRV <idx> <i> <label>` lines for enum params (extra tokens are optional
//    for a parser that only wants the spec's first three).
//  * PRIMS is multi-line per primitive (PRIM / PORT / PPAR / PENUM) because a
//    one-line form cannot fit the 64-byte frame.
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include "codec_util.h"
#include "pedal.h"
#include "line_buffer.h"

#ifndef BTPEDAL_FW_VERSION
#define BTPEDAL_FW_VERSION "0.1.0"
#endif

namespace btp
{

namespace
{
// Decimal with up to 3 fractional digits, trailing zeros trimmed ("0.5",
// "2000", "0.05"). No float printf on the target.
void FmtNum(float v, char* out, size_t n)
{
    const bool neg = v < 0.f;
    if(neg)
        v = -v;
    const long whole = static_cast<long>(v);
    int        frac  = static_cast<int>((v - static_cast<float>(whole)) * 1000.f + 0.5f);
    long       w     = whole;
    if(frac >= 1000)
    {
        w++;
        frac -= 1000;
    }
    if(frac == 0)
        std::snprintf(out, n, "%s%ld", neg ? "-" : "", w);
    else
    {
        char f[12];
        std::snprintf(f, sizeof f, "%03d", frac % 1000);
        size_t l = std::strlen(f);
        while(l > 1 && f[l - 1] == '0')
            f[--l] = 0;
        std::snprintf(out, n, "%s%ld.%s", neg ? "-" : "", w, f);
    }
}

bool ParseInt(const char* s, int* out)
{
    if(!s || !*s)
        return false;
    const char* p   = s;
    bool        neg = false;
    if(*p == '-')
    {
        neg = true;
        p++;
    }
    if(!*p)
        return false;
    long v = 0;
    for(; *p; p++)
    {
        if(*p < '0' || *p > '9')
            return false;
        v = v * 10 + (*p - '0');
        if(v > 1000000)
            return false;
    }
    *out = static_cast<int>(neg ? -v : v);
    return true;
}

bool ParseHex32(const char* s, uint32_t* out)
{
    if(!s || !*s)
        return false;
    if(s[0] == '0' && (s[1] == 'x' || s[1] == 'X'))
        s += 2;
    uint32_t v = 0;
    int      n = 0;
    for(; *s; s++, n++)
    {
        char c = *s;
        int  d;
        if(c >= '0' && c <= '9')
            d = c - '0';
        else if(c >= 'a' && c <= 'f')
            d = c - 'a' + 10;
        else if(c >= 'A' && c <= 'F')
            d = c - 'A' + 10;
        else
            return false;
        if(n >= 8)
            return false;
        v = (v << 4) | static_cast<uint32_t>(d);
    }
    *out = v;
    return n > 0;
}

const char* CurveName(Curve c)
{
    switch(c)
    {
        case Curve::Log: return "log";
        case Curve::Exp: return "exp";
        case Curve::Enum: return "enum";
        case Curve::Db: return "db";
        default: return "lin";
    }
}
} // namespace

// ---------------------------------------------------------------------------
void Pedal::Reply(const char* fmt, ...)
{
    char    buf[kMaxLine + 1];
    va_list ap;
    va_start(ap, fmt);
    int n = std::vsnprintf(buf, sizeof buf - 1, fmt, ap);
    va_end(ap);
    if(n < 0)
        return;
    if(n > static_cast<int>(kMaxLine - 1))
        n = kMaxLine - 1;
    buf[n++] = '\n';
    sink_.Write(buf, static_cast<size_t>(n));
}

void Pedal::Event(const char* fmt, ...)
{
    char    buf[kMaxLine + 1];
    va_list ap;
    va_start(ap, fmt);
    int n = std::vsnprintf(buf, sizeof buf - 1, fmt, ap);
    va_end(ap);
    if(n < 0)
        return;
    if(n > static_cast<int>(kMaxLine - 1))
        n = kMaxLine - 1;
    buf[n++] = '\n';
    sink_.Write(buf, static_cast<size_t>(n));
}

void Pedal::Error(const char* code, const char* text)
{
    Reply("ERR %s %s", code, text);
}

void Pedal::FormatMap(int knob, char* out, size_t n) const
{
    const KnobMap m = knobs_.MapOf(knob);
    if(m.Assigned())
        std::snprintf(out, n, "%d:%d", m.slot, m.param);
    else
        std::snprintf(out, n, "-");
}

void Pedal::HandleLineTooLong()
{
    Error("BADCMD", "line-too-long");
}

// ---------------------------------------------------------------------------
void Pedal::HandleLine(const char* line, size_t len)
{
    if(len == 0 || len >= kMaxLine)
        return;
    char  buf[kMaxLine];
    std::memcpy(buf, line, len);
    buf[len] = 0;

    // Tokenize on single spaces; runs of spaces are tolerated on input.
    char* argv[8];
    int   argc = 0;
    for(char* p = buf; *p && argc < 8;)
    {
        while(*p == ' ')
            p++;
        if(!*p)
            break;
        argv[argc++] = p;
        while(*p && *p != ' ')
            p++;
        if(*p)
            *p++ = 0;
    }
    if(argc == 0)
        return;
    const char* cmd = argv[0];
    auto        arg_int = [&](int i, int* out) { return i < argc && ParseInt(argv[i], out); };

    // Lines from the bridge (not commands): no reply.
    if(std::strcmp(cmd, "EV") == 0)
    {
        int v;
        if(argc == 3 && std::strcmp(argv[1], "LINK") == 0 && arg_int(2, &v))
            link_ = v != 0;
        return;
    }

    if(std::strcmp(cmd, "PING") == 0)
        return Reply("PONG");
    if(std::strcmp(cmd, "VER?") == 0)
        return Reply("VER seed3 %s", BTPEDAL_FW_VERSION); // the ESP32 appends " esp32 <ver>"
    if(std::strcmp(cmd, "FXLIST") == 0)
        return CmdFxList();
    if(std::strcmp(cmd, "PARAMS") == 0)
    {
        int fx;
        if(argc != 2 || !arg_int(1, &fx))
            return Error("BADARG", "expected-PARAMS-<fxid>");
        return CmdParams(fx);
    }
    if(std::strcmp(cmd, "FX") == 0)
    {
        int slot, fx;
        if(argc != 3 || !arg_int(1, &slot) || !arg_int(2, &fx))
            return Error("BADARG", "expected-FX-<slot>-<fxid>");
        if(slot < 0 || slot >= kNumSlots)
            return Error("NOSLOT", "slot-must-be-0-or-1");
        if(!bank_.Exists(fx))
            return Error("NOFX", "no-such-effect");
        if(upload_.active && upload_.id == fx)
            return Error("BUSY", "upload-in-progress");
        if(slots_[slot].pending_swap.load(std::memory_order_acquire))
            return Error("BUSY", "slot-switching");
        Reply("OK FX %d %d", slot, fx);
        LoadSlot(slot, fx, true);
        return;
    }
    if(std::strcmp(cmd, "FX?") == 0)
        return Reply("FX %d %d", slots_[0].fx_id, slots_[1].fx_id);
    if(std::strcmp(cmd, "ON") == 0)
    {
        int slot, on;
        if(argc != 3 || !arg_int(1, &slot) || !arg_int(2, &on) || (on != 0 && on != 1))
            return Error("BADARG", "expected-ON-<slot>-<0/1>");
        if(slot < 0 || slot >= kNumSlots)
            return Error("NOSLOT", "slot-must-be-0-or-1");
        Reply("OK ON %d %d", slot, on);
        SetSlotOn(slot, on != 0, true);
        return;
    }
    if(std::strcmp(cmd, "BYP") == 0)
    {
        int on;
        if(argc != 2 || !arg_int(1, &on) || (on != 0 && on != 1))
            return Error("BADARG", "expected-BYP-<0/1>");
        if(mode_ == SwMode::AB)
            return Error("BADARG", "bypass-forced-off-in-AB-mode");
        Reply("OK BYP %d", on);
        SetBypass(on != 0, true);
        return;
    }
    if(std::strcmp(cmd, "SWMODE") == 0)
    {
        SwMode m;
        if(argc != 2 || !ParseSwMode(argv[1], &m))
            return Error("BADARG", "expected-SWMODE-BYPASS_TAP|AB");
        Reply("OK SWMODE %s", SwModeName(m));
        SetMode(m, true);
        return;
    }
    if(std::strcmp(cmd, "SWMODE?") == 0)
        return Reply("SWMODE %s", SwModeName(mode_));
    if(std::strcmp(cmd, "TEMPO") == 0)
    {
        int ms;
        if(argc != 2 || !arg_int(1, &ms) || ms < static_cast<int>(TapTempo::kMinMs)
           || ms > static_cast<int>(TapTempo::kMaxMs))
            return Error("BADARG", "tempo-must-be-100-2000-ms");
        Reply("OK TEMPO %d", ms);
        SetTempo(static_cast<float>(ms), true);
        return;
    }
    if(std::strcmp(cmd, "MAP") == 0)
    {
        int knob;
        if(argc < 2 || !arg_int(1, &knob) || knob < 1 || knob > kMaxKnobs || (knob > kKnobCount && knob != kExpKnob + 1))
            return Error("BADARG", "knob-must-be-1-to-5");
        GraphInstance* ctl[kNumSlots] = {Ctl(0), Ctl(1)};
        if(argc == 3 && std::strcmp(argv[2], "-") == 0)
        {
            Reply("OK MAP %d -", knob);
            knobs_.Map(knob - 1, KnobMap{-1, -1}, ctl);
            Touch();
            Event("EV MAP %d -", knob);
            return;
        }
        int slot, param;
        if(argc != 4 || !arg_int(2, &slot) || !arg_int(3, &param))
            return Error("BADARG", "expected-MAP-<knob>-<slot>-<paramidx>");
        if(slot < 0 || slot >= kNumSlots)
            return Error("NOSLOT", "slot-must-be-0-or-1");
        if(param < 0 || param >= Ctl(slot)->NumParams())
            return Error("NOPARAM", "no-such-param-in-slot");
        Reply("OK MAP %d %d:%d", knob, slot, param);
        knobs_.Map(knob - 1, KnobMap{static_cast<int8_t>(slot), static_cast<int8_t>(param)}, ctl);
        Touch();
        Event("EV MAP %d %d:%d", knob, slot, param);
        return;
    }
    if(std::strcmp(cmd, "MAP?") == 0)
        return CmdMapQuery();
    if(std::strcmp(cmd, "EXP?") == 0)
        return CmdExpQuery();
    if(std::strcmp(cmd, "STATE?") == 0)
        return CmdState();
    if(std::strcmp(cmd, "KNOBS?") == 0)
        return CmdKnobs();
    if(std::strcmp(cmd, "PRIMS") == 0)
        return CmdPrims();
    if(std::strcmp(cmd, "UPLOAD") == 0)
        return CmdUpload(argc, argv);
    if(std::strcmp(cmd, "DATA") == 0)
    {
        if(argc != 2)
            return Error("BADARG", "expected-DATA-<base64>");
        return CmdData(argv[1]);
    }
    if(std::strcmp(cmd, "COMMIT") == 0)
    {
        if(argc != 2)
            return Error("BADARG", "expected-COMMIT-<crc32hex>");
        return CmdCommit(argv[1]);
    }
    if(std::strcmp(cmd, "DEL") == 0)
    {
        int id;
        if(argc != 2 || !arg_int(1, &id))
            return Error("BADARG", "expected-DEL-<id>");
        return CmdDelete(id);
    }
    if(std::strcmp(cmd, "GRAPH?") == 0)
    {
        int id;
        if(argc != 2 || !arg_int(1, &id))
            return Error("BADARG", "expected-GRAPH?-<id>");
        return CmdGraphQuery(id);
    }
    Error("BADCMD", "unknown-command");
}

// ---------------------------------------------------------------------------
void Pedal::CmdFxList()
{
    EffectBank::Info list[EffectBank::kBuiltinCount + EffectBank::kCustomCount];
    const int        n = bank_.List(list, static_cast<int>(sizeof list / sizeof list[0]));
    for(int i = 0; i < n; i++)
        Reply("FXL %d %s %d %d", list[i].id, list[i].name, list[i].nparams, list[i].uses_tempo ? 1 : 0);
    Reply("END");
}

void Pedal::CmdParams(int fx)
{
    if(!bank_.Exists(fx))
        return Error("NOFX", "no-such-effect");
    if(fx != 0)
    {
        const GraphDesc* d = bank_.Desc(fx);
        if(!d)
            return Error("NOFX", "no-such-effect");
        for(int i = 0; i < d->n_params; i++)
        {
            const Param& p = d->params[i].param;
            char         mn[16], mx[16];
            FmtNum(p.min, mn, sizeof mn);
            FmtNum(p.max, mx, sizeof mx);
            Reply("PRM %d %s %s %s %s %s", i, p.name, p.unit, mn, mx, CurveName(p.curve));
            if(p.curve == Curve::Enum)
                for(int v = 0; v < p.enum_count; v++)
                    Reply("PRV %d %d %s", i, v, p.values[v]);
        }
    }
    Reply("END");
}

void Pedal::CmdPrims()
{
    for(int t = 0; t < static_cast<int>(PrimType::Count); t++)
    {
        const PrimDef& p = PrimAt(static_cast<PrimType>(t));
        Reply("PRIM %s %d %d %d", p.type, p.cost, p.n_in + 1, p.n_params);
        for(int i = 0; i < p.n_in; i++)
            Reply("PORT %s %s %s in", p.type, p.inputs[i].name, p.inputs[i].kind == PortKind::Audio ? "a" : "c");
        Reply("PORT %s %s %s out", p.type, p.output.name, p.output.kind == PortKind::Audio ? "a" : "c");
        for(int i = 0; i < p.n_params; i++)
        {
            const PrimParamDef& pp = p.params[i];
            char                mn[16], mx[16], df[16];
            FmtNum(pp.min, mn, sizeof mn);
            FmtNum(pp.max, mx, sizeof mx);
            FmtNum(pp.def, df, sizeof df);
            Reply("PPAR %s %s %s %s %s %s", p.type, pp.name, pp.unit, mn, mx, df);
            if(pp.enums)
            {
                char list[48] = "";
                for(int e = 0; e < pp.enum_count; e++)
                {
                    if(e)
                        std::strncat(list, ",", sizeof list - std::strlen(list) - 1);
                    std::strncat(list, pp.enums[e], sizeof list - std::strlen(list) - 1);
                }
                Reply("PENUM %s %s %s", p.type, pp.name, list);
            }
        }
    }
    Reply("BUDGET %d", kBudget);
    Reply("END");
}

void Pedal::FormatMaps(char* out, size_t n) const
{
    out[0] = 0;
    for(int k = 0; k < kMaxKnobs; k++)
    {
        if(k >= kKnobCount && !(k == kExpKnob && knobs_.MapOf(k).Assigned()))
            continue;
        char m[8];
        FormatMap(k, m, sizeof m);
        std::strncat(out, " ", n - std::strlen(out) - 1);
        std::strncat(out, m, n - std::strlen(out) - 1);
    }
}

void Pedal::CmdMapQuery()
{
    char maps[kMaxLine];
    FormatMaps(maps, sizeof maps);
    Reply("MAPS%s", maps);
}

void Pedal::CmdState()
{
    char maps[kMaxLine];
    FormatMaps(maps, sizeof maps);
    Reply("ST %d %d %d %d %d %s %d%s", slots_[0].fx_id, SlotOn(0) ? 1 : 0, slots_[1].fx_id, SlotOn(1) ? 1 : 0,
          bypass_ ? 1 : 0, SwModeName(mode_), static_cast<int>(tempo_ms_ + 0.5f), maps);
}

void Pedal::CmdKnobs()
{
    char line[kMaxLine] = "KN";
    for(int k = 0; k < kKnobCount; k++)
    {
        char v[8];
        std::snprintf(v, sizeof v, " %d", knobs_.Value(k));
        std::strncat(line, v, sizeof line - std::strlen(line) - 1);
    }
    char e[8];
    std::snprintf(e, sizeof e, " %d", Expression());
    std::strncat(line, e, sizeof line - std::strlen(line) - 1);
    Reply("%s", line);
}

// EXP <plugged 0/1> <value 0..1000> <map>: the expression pedal (knob 5) on its own.
void Pedal::CmdExpQuery()
{
    char m[8];
    FormatMap(kExpKnob, m, sizeof m);
    Reply("EXP %d %d %s", ExpressionPlugged() ? 1 : 0, Expression(), m);
}

// ---------------------------------------------------------------------------
// Custom graph upload: UPLOAD <id> <name> <bytes> / DATA <b64> ... / COMMIT <crc>
void Pedal::CmdUpload(int argc, char** argv)
{
    if(argc == 2 && std::strcmp(argv[1], "ABORT") == 0)
    {
        upload_.active = false;
        return Reply("OK ABORT");
    }
    int id, bytes;
    if(argc != 4 || !ParseInt(argv[1], &id) || !ParseInt(argv[3], &bytes))
        return Error("BADARG", "expected-UPLOAD-<id>-<name>-<bytes>");
    if(!EffectBank::IsCustomId(id))
        return Error("BADARG", "id-must-be-100-115");
    const size_t nl = std::strlen(argv[2]);
    if(nl < 1 || nl > kNameLen)
        return Error("BADARG", "name-1-16-chars");
    if(bytes < 2 || bytes > static_cast<int>(kMaxGraphJson))
        return Error("BADARG", "bytes-must-be-2-4096");
    if(SlotRuns(id))
        return Error("BUSY", "effect-loaded-in-a-slot");
    upload_.active   = true;
    upload_.id       = id;
    upload_.bytes    = static_cast<size_t>(bytes);
    upload_.received = 0;
    std::strncpy(upload_.name, argv[2], kNameLen);
    upload_.name[kNameLen] = 0;
    Reply("OK UPLOAD %d", id);
}

void Pedal::CmdData(const char* b64)
{
    if(!upload_.active)
        return Error("BADARG", "no-upload-in-progress");
    const size_t l = std::strlen(b64);
    if(l > 48)
    {
        upload_.active = false;
        return Error("BADARG", "chunk-longer-than-48");
    }
    uint8_t   tmp[40];
    const int n = Base64Decode(b64, l, tmp, sizeof tmp);
    if(n < 0)
    {
        upload_.active = false;
        return Error("BADARG", "bad-base64");
    }
    if(upload_.received + static_cast<size_t>(n) > upload_.bytes)
    {
        upload_.active = false;
        return Error("BADARG", "more-data-than-declared");
    }
    std::memcpy(upload_.buf + upload_.received, tmp, static_cast<size_t>(n));
    upload_.received += static_cast<size_t>(n);
    Reply("OK DATA %u", static_cast<unsigned>(upload_.received));
}

void Pedal::CmdCommit(const char* crc_hex)
{
    if(!upload_.active)
        return Error("BADARG", "no-upload-in-progress");
    upload_.active = false; // one shot either way
    uint32_t crc;
    if(!ParseHex32(crc_hex, &crc))
        return Error("BADARG", "bad-crc32-hex");
    if(upload_.received != upload_.bytes)
        return Error("BADARG", "length-mismatch");
    const uint32_t actual = Crc32(0, reinterpret_cast<const uint8_t*>(upload_.buf), upload_.received);
    if(actual != crc)
        return Error("BADARG", "crc-mismatch");
    GraphErrorInfo info;
    int            cost = 0;
    const GraphError e = bank_.StoreCustom(upload_.id, upload_.buf, upload_.received, crc, &info, &cost);
    if(e != GraphError::Ok)
    {
        char text[48];
        info.Format(text, sizeof text);
        return Error("GRAPH", text);
    }
    Reply("OK COMMIT %d %d", upload_.id, cost);
}

void Pedal::CmdDelete(int id)
{
    if(!EffectBank::IsCustomId(id) || !bank_.Exists(id))
        return Error("NOFX", "no-such-effect");
    if(SlotRuns(id))
        return Error("BUSY", "effect-loaded-in-a-slot");
    bank_.DeleteCustom(id);
    Reply("OK DEL %d", id);
}

void Pedal::CmdGraphQuery(int id)
{
    size_t   bytes;
    uint32_t crc;
    if(!bank_.CustomMeta(id, &bytes, &crc))
        return Error("NOFX", "no-such-effect");
    Reply("GRAPH %d %u %08x", id, static_cast<unsigned>(bytes), static_cast<unsigned>(crc));
}

} // namespace btp
