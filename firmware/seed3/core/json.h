#pragma once
// Tiny bounded JSON tokenizer for the MCU: no allocation, no exceptions, no
// recursion depth beyond kMaxDepth. jsmn-style: Parse() fills a fixed token
// table (type, byte range, parent), accessors walk it. Strings are returned
// unescaped for the small escape set we accept (\" \\ \/ \n \t); anything
// else makes Parse() fail, which is fine for machine-generated graph JSON.
#include <cstddef>
#include <cstdint>

namespace btp
{

enum class JsonType : uint8_t
{
    Undefined,
    Object,
    Array,
    String,
    Primitive, // number, true, false, null
};

struct JsonTok
{
    JsonType type;
    uint16_t start; // byte offset of first char (string: after the quote)
    uint16_t end;   // one past the last char (string: before the closing quote)
    uint16_t size;  // children for object/array; 0 otherwise
    int16_t  parent;
};

class Json
{
  public:
    static constexpr int kMaxTokens = 640; // 4 KB of graph JSON needs ~400
    static constexpr int kMaxDepth  = 16;

    // Returns the number of tokens, or a negative error offset: -(pos+1) where
    // pos is the byte at which parsing failed (the ERR GRAPH PARSE detail).
    int Parse(const char* text, size_t len);

    int            Count() const { return count_; }
    const JsonTok& Tok(int i) const { return toks_[i]; }
    JsonType       TypeOf(int i) const { return (i >= 0 && i < count_) ? toks_[i].type : JsonType::Undefined; }

    // Object access: value token of `key` in object `obj`, or -1.
    int Find(int obj, const char* key) const;
    // Array / object iteration: i-th child value (object: i-th value, its key is child-1).
    int Child(int container, int index) const;
    int ChildCount(int container) const { return (container >= 0 && container < count_) ? toks_[container].size : 0; }
    // i-th key token of an object.
    int Key(int obj, int index) const;

    bool GetString(int tok, char* out, size_t n) const; // false if not a string / truncated
    bool StrEq(int tok, const char* s) const;
    bool GetNumber(int tok, float* out) const;
    bool GetInt(int tok, int* out) const;
    bool GetBool(int tok, bool* out) const;
    bool IsNull(int tok) const;

  private:
    int  Alloc();
    const char* text_  = nullptr;
    size_t      len_   = 0;
    int         count_ = 0;
    JsonTok     toks_[kMaxTokens];
};

} // namespace btp
