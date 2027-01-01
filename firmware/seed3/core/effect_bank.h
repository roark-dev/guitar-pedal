#pragma once
// Every effect the pedal can load: built-ins (graph JSON compiled into the
// firmware, ids 0..99) and custom graphs (ids 100..115) kept in a GraphStore
// (QSPI flash on target, RAM on the host).
#include <cstddef>
#include <cstdint>
#include "graph.h"

namespace btp
{

// Flash record for one custom graph. The JSON follows the header.
struct StoredGraphHeader
{
    static constexpr uint32_t kMagic = 0x47585042u; // "BPXG"
    uint32_t magic;
    uint32_t crc;      // CRC-32 of the JSON bytes, as COMMIT received it
    uint16_t len;      // JSON length
    uint8_t  nparams;  // cached for FXLIST without re-parsing
    uint8_t  uses_tempo;
    char     name[kNameLen + 1];
    uint8_t  pad[3];
};

class GraphStore
{
  public:
    virtual ~GraphStore() = default;
    // Reads record idx (0..15). Returns false if empty/invalid. `json` may be
    // null to fetch only the header.
    virtual bool Read(int idx, StoredGraphHeader* h, char* json, size_t cap) = 0;
    virtual bool Write(int idx, const StoredGraphHeader& h, const char* json, size_t len) = 0;
    virtual bool Erase(int idx) = 0;
};

// Simple RAM store for tests and the demo renderer.
class RamGraphStore : public GraphStore
{
  public:
    bool Read(int idx, StoredGraphHeader* h, char* json, size_t cap) override;
    bool Write(int idx, const StoredGraphHeader& h, const char* json, size_t len) override;
    bool Erase(int idx) override;

  private:
    struct Rec
    {
        StoredGraphHeader h;
        char              json[kMaxGraphJson];
    } recs_[16] = {};
};

extern const char* const kBuiltinGraphJson[]; // builtin_graphs.cpp

class EffectBank
{
  public:
    static constexpr int kBuiltinCount = 10; // ids 0..9 (0 = None); v1.1 added 6 Phaser, 7 EQ, 8 Comp, 9 Boost
    static constexpr int kCustomBase   = 100;
    static constexpr int kCustomCount  = 16;

    struct Info
    {
        int  id;
        char name[kNameLen + 1];
        int  nparams;
        bool uses_tempo;
    };

    // Parses the built-ins (asserts they validate) and indexes the store.
    bool Init(GraphStore* store);

    bool Exists(int id) const;
    static bool IsCustomId(int id) { return id >= kCustomBase && id < kCustomBase + kCustomCount; }
    bool GetInfo(int id, Info* out) const;
    // Enumerate for FXLIST: built-ins then present customs. Returns count.
    int  List(Info* out, int cap) const;

    // Full description (built-in: cached; custom: parsed from the store into
    // the bank's scratch GraphDesc). Null if id is empty/absent. id 0 returns
    // null too: callers treat None as CompileEmpty.
    const GraphDesc* Desc(int id);

    // Custom graph management (COMMIT / DEL / GRAPH?).
    GraphError StoreCustom(int id, const char* json, size_t len, uint32_t crc, GraphErrorInfo* info, int* cost_out);
    bool       DeleteCustom(int id);
    bool       CustomMeta(int id, size_t* bytes, uint32_t* crc) const;

  private:
    GraphStore* store_ = nullptr;
    GraphDesc   builtins_[kBuiltinCount];
    bool        custom_present_[kCustomCount] = {};
    StoredGraphHeader custom_hdr_[kCustomCount] = {};
    GraphDesc   scratch_;
    char        json_buf_[kMaxGraphJson];
};

} // namespace btp
