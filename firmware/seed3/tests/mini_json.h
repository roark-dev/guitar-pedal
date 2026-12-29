#pragma once
// Minimal host-side JSON reader for test fixtures (vectors.json is far larger
// than the MCU tokenizer's table). Not used on target.
#include <cstdlib>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace mj
{

struct Value
{
    enum Type
    {
        TNull,
        TBool,
        TNumber,
        TString,
        TArray,
        TObject
    } type = TNull;
    bool                         b = false;
    double                       num = 0;
    std::string                  str;
    std::vector<Value>           arr;
    std::map<std::string, Value> obj;

    bool         Has(const std::string& k) const { return type == TObject && obj.count(k) > 0; }
    const Value& operator[](const std::string& k) const
    {
        static const Value null;
        auto               it = obj.find(k);
        return it == obj.end() ? null : it->second;
    }
    const Value& operator[](size_t i) const
    {
        static const Value null;
        return i < arr.size() ? arr[i] : null;
    }
    std::string Str(const std::string& def = "") const { return type == TString ? str : def; }
    double      Num(double def = 0) const { return type == TNumber ? num : def; }
    bool        Bool(bool def = false) const { return type == TBool ? b : def; }
    size_t      Size() const { return type == TArray ? arr.size() : (type == TObject ? obj.size() : 0); }
};

class Parser
{
  public:
    explicit Parser(const std::string& s) : s_(s) {}
    bool Parse(Value& out)
    {
        Ws();
        if(!Val(out))
            return false;
        Ws();
        return p_ == s_.size();
    }

  private:
    const std::string& s_;
    size_t             p_ = 0;
    void               Ws()
    {
        while(p_ < s_.size() && (s_[p_] == ' ' || s_[p_] == '\n' || s_[p_] == '\t' || s_[p_] == '\r'))
            p_++;
    }
    bool Str(std::string& out)
    {
        if(s_[p_] != '"')
            return false;
        p_++;
        while(p_ < s_.size() && s_[p_] != '"')
        {
            char c = s_[p_++];
            if(c == '\\')
            {
                char e = s_[p_++];
                switch(e)
                {
                    case 'n': out += '\n'; break;
                    case 't': out += '\t'; break;
                    case 'r': out += '\r'; break;
                    case 'u':
                    {
                        unsigned cp = std::strtoul(s_.substr(p_, 4).c_str(), nullptr, 16);
                        p_ += 4;
                        if(cp < 0x80)
                            out += static_cast<char>(cp);
                        else if(cp < 0x800)
                        {
                            out += static_cast<char>(0xC0 | (cp >> 6));
                            out += static_cast<char>(0x80 | (cp & 0x3F));
                        }
                        else
                        {
                            out += static_cast<char>(0xE0 | (cp >> 12));
                            out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
                            out += static_cast<char>(0x80 | (cp & 0x3F));
                        }
                        break;
                    }
                    default: out += e; break;
                }
            }
            else
                out += c;
        }
        if(p_ >= s_.size())
            return false;
        p_++;
        return true;
    }
    bool Val(Value& v)
    {
        if(p_ >= s_.size())
            return false;
        char c = s_[p_];
        if(c == '{')
        {
            v.type = Value::TObject;
            p_++;
            Ws();
            if(s_[p_] == '}')
                return p_++, true;
            while(true)
            {
                Ws();
                std::string k;
                if(!Str(k))
                    return false;
                Ws();
                if(s_[p_] != ':')
                    return false;
                p_++;
                Ws();
                if(!Val(v.obj[k]))
                    return false;
                Ws();
                if(s_[p_] == ',')
                {
                    p_++;
                    continue;
                }
                if(s_[p_] == '}')
                    return p_++, true;
                return false;
            }
        }
        if(c == '[')
        {
            v.type = Value::TArray;
            p_++;
            Ws();
            if(s_[p_] == ']')
                return p_++, true;
            while(true)
            {
                Ws();
                v.arr.emplace_back();
                if(!Val(v.arr.back()))
                    return false;
                Ws();
                if(s_[p_] == ',')
                {
                    p_++;
                    continue;
                }
                if(s_[p_] == ']')
                    return p_++, true;
                return false;
            }
        }
        if(c == '"')
        {
            v.type = Value::TString;
            return Str(v.str);
        }
        if(s_.compare(p_, 4, "true") == 0)
            return v.type = Value::TBool, v.b = true, p_ += 4, true;
        if(s_.compare(p_, 5, "false") == 0)
            return v.type = Value::TBool, v.b = false, p_ += 5, true;
        if(s_.compare(p_, 4, "null") == 0)
            return v.type = Value::TNull, p_ += 4, true;
        char*  end = nullptr;
        double d   = std::strtod(s_.c_str() + p_, &end);
        if(end == s_.c_str() + p_)
            return false;
        v.type = Value::TNumber;
        v.num  = d;
        p_     = end - s_.c_str();
        return true;
    }
};

} // namespace mj
