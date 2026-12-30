#include "effect_bank.h"
#include <cstring>

namespace btp
{

// ---------------------------------------------------------------------------
bool RamGraphStore::Read(int idx, StoredGraphHeader* h, char* json, size_t cap)
{
    if(idx < 0 || idx >= 16 || recs_[idx].h.magic != StoredGraphHeader::kMagic)
        return false;
    if(h)
        *h = recs_[idx].h;
    if(json)
    {
        if(cap < recs_[idx].h.len)
            return false;
        std::memcpy(json, recs_[idx].json, recs_[idx].h.len);
    }
    return true;
}
bool RamGraphStore::Write(int idx, const StoredGraphHeader& h, const char* json, size_t len)
{
    if(idx < 0 || idx >= 16 || len > kMaxGraphJson)
        return false;
    recs_[idx].h = h;
    std::memcpy(recs_[idx].json, json, len);
    return true;
}
bool RamGraphStore::Erase(int idx)
{
    if(idx < 0 || idx >= 16)
        return false;
    std::memset(&recs_[idx], 0, sizeof recs_[idx]);
    return true;
}

// ---------------------------------------------------------------------------
bool EffectBank::Init(GraphStore* store)
{
    store_  = store;
    bool ok = true;
    std::memset(&builtins_[0], 0, sizeof builtins_[0]);
    std::strcpy(builtins_[0].name, "None");
    builtins_[0].tempo_param = -1;
    for(int i = 1; i < kBuiltinCount; i++)
    {
        GraphErrorInfo info;
        if(ParseGraph(kBuiltinGraphJson[i], std::strlen(kBuiltinGraphJson[i]), &builtins_[i], &info)
           != GraphError::Ok)
        {
            // A built-in that fails to validate is a firmware bug; keep the
            // slot usable (None) and report through Init's result.
            std::memset(&builtins_[i], 0, sizeof builtins_[i]);
            std::strcpy(builtins_[i].name, "Broken");
            builtins_[i].tempo_param = -1;
            ok                       = false;
        }
    }
    for(int i = 0; i < kCustomCount; i++)
    {
        custom_present_[i] = store_ && store_->Read(i, &custom_hdr_[i], nullptr, 0)
                             && custom_hdr_[i].magic == StoredGraphHeader::kMagic
                             && custom_hdr_[i].len <= kMaxGraphJson;
    }
    return ok;
}

bool EffectBank::Exists(int id) const
{
    if(id >= 0 && id < kBuiltinCount)
        return true;
    if(IsCustomId(id))
        return custom_present_[id - kCustomBase];
    return false;
}

bool EffectBank::GetInfo(int id, Info* out) const
{
    if(!Exists(id))
        return false;
    out->id = id;
    if(id < kBuiltinCount)
    {
        std::strcpy(out->name, builtins_[id].name);
        out->nparams    = builtins_[id].n_params;
        out->uses_tempo = builtins_[id].tempo_param >= 0;
    }
    else
    {
        const StoredGraphHeader& h = custom_hdr_[id - kCustomBase];
        std::memcpy(out->name, h.name, sizeof out->name);
        out->name[kNameLen] = 0;
        out->nparams        = h.nparams;
        out->uses_tempo     = h.uses_tempo != 0;
    }
    return true;
}

int EffectBank::List(Info* out, int cap) const
{
    int n = 0;
    for(int id = 0; id < kBuiltinCount && n < cap; id++)
        if(GetInfo(id, &out[n]))
            n++;
    for(int i = 0; i < kCustomCount && n < cap; i++)
        if(custom_present_[i] && GetInfo(kCustomBase + i, &out[n]))
            n++;
    return n;
}

const GraphDesc* EffectBank::Desc(int id)
{
    if(id > 0 && id < kBuiltinCount)
        return &builtins_[id];
    if(!IsCustomId(id) || !custom_present_[id - kCustomBase])
        return nullptr;
    StoredGraphHeader h;
    if(!store_->Read(id - kCustomBase, &h, json_buf_, sizeof json_buf_))
        return nullptr;
    GraphErrorInfo info;
    if(ParseGraph(json_buf_, h.len, &scratch_, &info) != GraphError::Ok)
        return nullptr;
    return &scratch_;
}

GraphError EffectBank::StoreCustom(int id, const char* json, size_t len, uint32_t crc, GraphErrorInfo* info, int* cost_out)
{
    if(!IsCustomId(id) || !store_)
    {
        info->err = GraphError::Schema;
        std::strcpy(info->detail, "id");
        return GraphError::Schema;
    }
    const GraphError e = ParseGraph(json, len, &scratch_, info);
    if(e != GraphError::Ok)
        return e;
    StoredGraphHeader h{};
    h.magic      = StoredGraphHeader::kMagic;
    h.crc        = crc;
    h.len        = static_cast<uint16_t>(len);
    h.nparams    = static_cast<uint8_t>(scratch_.n_params);
    h.uses_tempo = scratch_.tempo_param >= 0 ? 1 : 0;
    std::memcpy(h.name, scratch_.name, sizeof h.name);
    const int idx = id - kCustomBase;
    if(!store_->Write(idx, h, json, len))
    {
        info->err = GraphError::Schema;
        std::strcpy(info->detail, "store");
        return GraphError::Schema;
    }
    custom_hdr_[idx]     = h;
    custom_present_[idx] = true;
    if(cost_out)
        *cost_out = scratch_.cost;
    return GraphError::Ok;
}

bool EffectBank::DeleteCustom(int id)
{
    if(!IsCustomId(id) || !custom_present_[id - kCustomBase])
        return false;
    store_->Erase(id - kCustomBase);
    custom_present_[id - kCustomBase] = false;
    return true;
}

bool EffectBank::CustomMeta(int id, size_t* bytes, uint32_t* crc) const
{
    if(!IsCustomId(id) || !custom_present_[id - kCustomBase])
        return false;
    *bytes = custom_hdr_[id - kCustomBase].len;
    *crc   = custom_hdr_[id - kCustomBase].crc;
    return true;
}

} // namespace btp
