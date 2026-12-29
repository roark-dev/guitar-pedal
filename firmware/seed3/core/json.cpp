#include "json.h"
#include <cstdlib>
#include <cstring>

namespace btp
{

namespace
{
bool IsWs(char c)
{
    return c == ' ' || c == '\t' || c == '\n' || c == '\r';
}
bool IsPrimChar(char c)
{
    return (c >= '0' && c <= '9') || c == '-' || c == '+' || c == '.' || c == 'e' || c == 'E'
           || (c >= 'a' && c <= 'z');
}
} // namespace

int Json::Alloc()
{
    if(count_ >= kMaxTokens)
        return -1;
    JsonTok& t = toks_[count_];
    t.type     = JsonType::Undefined;
    t.start = t.end = 0;
    t.size          = 0;
    t.parent        = -1;
    return count_++;
}

// Iterative parser with an explicit container stack: a key/value state per
// object level keeps "key must be a string followed by ':'" honest.
int Json::Parse(const char* text, size_t len)
{
    text_  = text;
    len_   = len;
    count_ = 0;
    if(len > 0xFFF0)
        return -1; // offsets are 16-bit

    int  stack[kMaxDepth];
    bool expect_key[kMaxDepth]; // object: next token must be a key
    bool have_key[kMaxDepth];   // object: a key was read, value pending
    int  depth = -1;
    bool need_value_sep = false; // a value just ended: expect ',' or close

    auto fail = [&](size_t pos) { return -static_cast<int>(pos) - 1; };

    size_t i = 0;
    for(; i < len; i++)
    {
        const char c = text[i];
        if(IsWs(c))
            continue;

        if(c == '{' || c == '[')
        {
            if(need_value_sep)
                return fail(i);
            if(depth >= 0 && toks_[stack[depth]].type == JsonType::Object && !have_key[depth])
                return fail(i);
            if(depth + 1 >= kMaxDepth)
                return fail(i);
            const int t = Alloc();
            if(t < 0)
                return fail(i);
            toks_[t].type   = c == '{' ? JsonType::Object : JsonType::Array;
            toks_[t].start  = static_cast<uint16_t>(i);
            toks_[t].parent = depth >= 0 ? static_cast<int16_t>(stack[depth]) : -1;
            if(depth >= 0)
            {
                // Object size was already counted when its key was read.
                if(toks_[stack[depth]].type == JsonType::Array)
                    toks_[stack[depth]].size++;
                have_key[depth] = false;
            }
            depth++;
            stack[depth]      = t;
            expect_key[depth] = c == '{';
            have_key[depth]   = false;
            continue;
        }
        if(c == '}' || c == ']')
        {
            if(depth < 0)
                return fail(i);
            JsonTok& ct = toks_[stack[depth]];
            if((c == '}') != (ct.type == JsonType::Object))
                return fail(i);
            if(have_key[depth]) // "key": with no value
                return fail(i);
            // A trailing comma leaves need_value_sep false with size>0 and a
            // separator consumed; detect via the flag we set on ','.
            if(ct.size > 0 && !need_value_sep)
                return fail(i);
            ct.end = static_cast<uint16_t>(i + 1);
            depth--;
            need_value_sep = true;
            continue;
        }
        if(c == ',')
        {
            if(depth < 0 || !need_value_sep)
                return fail(i);
            need_value_sep = false;
            if(toks_[stack[depth]].type == JsonType::Object)
                expect_key[depth] = true;
            continue;
        }
        if(c == ':')
        {
            if(depth < 0 || toks_[stack[depth]].type != JsonType::Object)
                return fail(i);
            if(!have_key[depth] || !need_value_sep)
                return fail(i);
            need_value_sep = false; // value follows
            continue;
        }
        if(c == '"')
        {
            if(need_value_sep)
                return fail(i);
            size_t j = i + 1;
            for(; j < len && text[j] != '"'; j++)
            {
                if(text[j] == '\\')
                {
                    j++;
                    if(j >= len)
                        return fail(j);
                    const char e = text[j];
                    if(!(e == '"' || e == '\\' || e == '/' || e == 'n' || e == 't' || e == 'r'))
                        return fail(j);
                }
                else if(static_cast<unsigned char>(text[j]) < 0x20)
                    return fail(j);
            }
            if(j >= len)
                return fail(i);
            const int t = Alloc();
            if(t < 0)
                return fail(i);
            toks_[t].type  = JsonType::String;
            toks_[t].start = static_cast<uint16_t>(i + 1);
            toks_[t].end   = static_cast<uint16_t>(j);
            if(depth >= 0)
            {
                toks_[t].parent = static_cast<int16_t>(stack[depth]);
                JsonTok& ct     = toks_[stack[depth]];
                if(ct.type == JsonType::Object)
                {
                    if(expect_key[depth] && !have_key[depth])
                    {
                        // this string is a key
                        have_key[depth]   = true;
                        expect_key[depth] = false;
                        ct.size++;           // size counts key/value pairs
                        need_value_sep = true; // ':' is accepted as the "separator"
                        i              = j;
                        continue;
                    }
                    if(!have_key[depth])
                        return fail(i);
                    have_key[depth] = false;
                }
                else
                    ct.size++;
            }
            need_value_sep = true;
            i              = j;
            continue;
        }
        if(IsPrimChar(c))
        {
            if(need_value_sep)
                return fail(i);
            if(depth >= 0 && toks_[stack[depth]].type == JsonType::Object && !have_key[depth])
                return fail(i);
            size_t j = i;
            while(j < len && IsPrimChar(text[j]))
                j++;
            // Only numbers and the three literals are primitives.
            const size_t pl = j - i;
            if(!((c >= '0' && c <= '9') || c == '-')
               && !(pl == 4 && std::memcmp(text + i, "true", 4) == 0)
               && !(pl == 5 && std::memcmp(text + i, "false", 5) == 0)
               && !(pl == 4 && std::memcmp(text + i, "null", 4) == 0))
                return fail(i);
            const int t = Alloc();
            if(t < 0)
                return fail(i);
            toks_[t].type  = JsonType::Primitive;
            toks_[t].start = static_cast<uint16_t>(i);
            toks_[t].end   = static_cast<uint16_t>(j);
            if(depth >= 0)
            {
                toks_[t].parent = static_cast<int16_t>(stack[depth]);
                JsonTok& ct     = toks_[stack[depth]];
                if(ct.type == JsonType::Object)
                    have_key[depth] = false;
                else
                    ct.size++;
            }
            need_value_sep = true;
            i              = j - 1;
            continue;
        }
        return fail(i);
    }
    if(depth != -1 || count_ == 0)
        return fail(len);
    return count_;
}

int Json::Child(int container, int index) const
{
    if(container < 0 || container >= count_)
        return -1;
    const JsonTok& ct = toks_[container];
    if(ct.type != JsonType::Object && ct.type != JsonType::Array)
        return -1;
    int n = 0;
    for(int i = container + 1; i < count_; i++)
    {
        if(toks_[i].start >= ct.end)
            break;
        if(toks_[i].parent != container)
            continue;
        if(ct.type == JsonType::Object)
        {
            // children alternate key, value; value tokens are the odd ones
            if(n / 2 == index && (n & 1))
                return i;
            n++;
        }
        else
        {
            if(n == index)
                return i;
            n++;
        }
    }
    return -1;
}

int Json::Key(int obj, int index) const
{
    if(obj < 0 || obj >= count_ || toks_[obj].type != JsonType::Object)
        return -1;
    int n = 0;
    for(int i = obj + 1; i < count_; i++)
    {
        if(toks_[i].start >= toks_[obj].end)
            break;
        if(toks_[i].parent != obj)
            continue;
        if(n / 2 == index && !(n & 1))
            return i;
        n++;
    }
    return -1;
}

int Json::Find(int obj, const char* key) const
{
    if(obj < 0 || obj >= count_ || toks_[obj].type != JsonType::Object)
        return -1;
    const size_t klen = std::strlen(key);
    int          n    = 0;
    for(int i = obj + 1; i < count_; i++)
    {
        if(toks_[i].start >= toks_[obj].end)
            break;
        if(toks_[i].parent != obj)
            continue;
        if(!(n & 1)) // key
        {
            const JsonTok& t = toks_[i];
            if(t.type == JsonType::String && static_cast<size_t>(t.end - t.start) == klen
               && std::memcmp(text_ + t.start, key, klen) == 0)
            {
                // next child of obj is the value
                for(int j = i + 1; j < count_; j++)
                    if(toks_[j].parent == obj)
                        return j;
                return -1;
            }
        }
        n++;
    }
    return -1;
}

bool Json::GetString(int tok, char* out, size_t n) const
{
    if(tok < 0 || tok >= count_ || toks_[tok].type != JsonType::String || n == 0)
        return false;
    size_t w = 0;
    for(size_t i = toks_[tok].start; i < toks_[tok].end; i++)
    {
        char c = text_[i];
        if(c == '\\')
        {
            i++;
            c = text_[i];
            if(c == 'n')
                c = '\n';
            else if(c == 't')
                c = '\t';
            else if(c == 'r')
                c = '\r';
        }
        if(w + 1 >= n)
        {
            out[w] = 0;
            return false;
        }
        out[w++] = c;
    }
    out[w] = 0;
    return true;
}

bool Json::StrEq(int tok, const char* s) const
{
    if(tok < 0 || tok >= count_ || toks_[tok].type != JsonType::String)
        return false;
    const size_t l = std::strlen(s);
    return static_cast<size_t>(toks_[tok].end - toks_[tok].start) == l && std::memcmp(text_ + toks_[tok].start, s, l) == 0;
}

bool Json::GetNumber(int tok, float* out) const
{
    if(tok < 0 || tok >= count_ || toks_[tok].type != JsonType::Primitive)
        return false;
    const JsonTok& t = toks_[tok];
    const char     c = text_[t.start];
    if(!((c >= '0' && c <= '9') || c == '-' || c == '+' || c == '.'))
        return false;
    char buf[32];
    const size_t l = t.end - t.start;
    if(l >= sizeof buf)
        return false;
    std::memcpy(buf, text_ + t.start, l);
    buf[l]    = 0;
    char* end = nullptr;
    *out      = std::strtof(buf, &end);
    return end == buf + l;
}

bool Json::GetInt(int tok, int* out) const
{
    float f;
    if(!GetNumber(tok, &f))
        return false;
    const int i = static_cast<int>(f);
    if(static_cast<float>(i) != f)
        return false;
    *out = i;
    return true;
}

bool Json::GetBool(int tok, bool* out) const
{
    if(tok < 0 || tok >= count_ || toks_[tok].type != JsonType::Primitive)
        return false;
    const JsonTok& t = toks_[tok];
    const size_t   l = t.end - t.start;
    if(l == 4 && std::memcmp(text_ + t.start, "true", 4) == 0)
        return *out = true, true;
    if(l == 5 && std::memcmp(text_ + t.start, "false", 5) == 0)
        return *out = false, true;
    return false;
}

bool Json::IsNull(int tok) const
{
    if(tok < 0 || tok >= count_ || toks_[tok].type != JsonType::Primitive)
        return false;
    const JsonTok& t = toks_[tok];
    return t.end - t.start == 4 && std::memcmp(text_ + t.start, "null", 4) == 0;
}

} // namespace btp
