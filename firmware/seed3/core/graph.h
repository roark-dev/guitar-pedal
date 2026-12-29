#pragma once
// Effect graphs (EFFECT_GRAPH.md): JSON -> GraphDesc (validated, ordered)
// -> GraphInstance (runtime, pre-allocated buffers, no allocation in Process).
#include <cstddef>
#include <cstdint>
#include "param.h"
#include "primitives.h"

namespace btp
{

constexpr int kMaxTargets   = 4;
constexpr int kMaxDivisions = 4;
constexpr int kMaxFanIn     = 6; // sources summed into one input port
constexpr int kNodeIdLen    = 15;
constexpr size_t kMaxGraphJson = 4096; // UPLOAD <bytes> limit

enum class GraphError : uint8_t
{
    Ok,
    Parse,
    Schema,
    UnknownNode,
    UnknownPort,
    KindMismatch,
    Cycle,
    TooManyNodes,
    Budget,
    BadParam,
};

struct NodeDesc
{
    char     id[kNodeIdLen + 1];
    PrimType type;
    float    params[kMaxNodeParams]; // physical units, as in the JSON (defaults filled in)
};

// Endpoint node index: -1 = graph "in" (as a source) / graph "out" (as a sink).
struct ConnDesc
{
    int8_t from_node;
    int8_t to_node;
    int8_t to_port; // input index on to_node; ignored for graph out
};

struct TargetDesc
{
    int8_t node;
    int8_t param;
    float  scale;
    float  offset;
};

struct ExposedDesc
{
    Param      param;
    TargetDesc targets[kMaxTargets];
    int        n_targets;
};

struct GraphDesc
{
    char        name[kNameLen + 1];
    int         n_nodes;
    NodeDesc    nodes[kMaxNodes];
    int         n_conns;
    ConnDesc    conns[kMaxConns];
    int         n_params;
    ExposedDesc params[kMaxParams];
    int8_t      tempo_param; // -1 = none
    int         n_div;
    float       divisions[kMaxDivisions];
    int         cost;
    uint8_t     order[kMaxNodes]; // topological execution order

    bool UsesTempo() const { return tempo_param >= 0; }
};

// Text form of an error for `ERR GRAPH <reason> [detail]` (without "ERR GRAPH ").
struct GraphErrorInfo
{
    GraphError err = GraphError::Ok;
    char       detail[40]; // e.g. "foo" for UNKNOWN_NODE, "120 100" for BUDGET
    // Writes "UNKNOWN_NODE foo" into out; returns chars written.
    int Format(char* out, size_t n) const;
};

// Parse + validate. On success fills `out` (including order and cost).
GraphError ParseGraph(const char* json, size_t len, GraphDesc* out, GraphErrorInfo* info);

// Runtime instance. One per slot side (active / staging).
class GraphInstance
{
  public:
    void BindPools(const EnginePools& pools) { pools_ = pools; }
    // Main thread only. Zeroes all state. Returns false only if pools are
    // exhausted, which ParseGraph's budget check makes impossible.
    bool Compile(const GraphDesc& d, float sample_rate);
    // Empty graph = passthrough (slot holds "None").
    void CompileEmpty(float sample_rate);

    // Audio thread.
    void Process(const float* in, float* out, size_t n);

    const GraphDesc& Desc() const { return desc_; }
    bool             IsEmpty() const { return empty_; }
    int              NumParams() const { return empty_ ? 0 : desc_.n_params; }
    const Param&     ParamAt(int i) const { return desc_.params[i].param; }

    // Exposed params, normalized 0..1 (main thread).
    void  SetParam(int i, float norm);
    float GetParam(int i) const { return (i >= 0 && i < desc_.n_params) ? exposed_[i] : 0.f; }
    bool  UsesTempo() const { return !empty_ && desc_.tempo_param >= 0; }
    // Tap tempo -> the graph's tempo param (ms -> ms, or Hz = 1000/ms).
    void  SetTempoMs(float ms);

  private:
    struct PortSources
    {
        int8_t count;
        int8_t src[kMaxFanIn]; // node index, or kGraphIn
    };
    static constexpr int8_t kGraphIn = -1;

    void SumAudio(const PortSources& ps, const float* in, float* dst, size_t n) const;
    float SumCtrl(const PortSources& ps) const;

    EnginePools pools_{};
    GraphDesc   desc_{};
    bool        empty_ = true;
    float       sr_    = 48000.f;
    float       exposed_[kMaxParams] = {};
    float       node_params_[kMaxNodes][kMaxNodeParams] = {};
    NodeState   state_[kMaxNodes];
    PortSources inputs_[kMaxNodes][kMaxPorts];
    PortSources out_sources_;
    float       bufs_[kMaxNodes][kBlock];
    float       scratch_[kMaxPorts][kBlock];
    float       ctrl_out_[kMaxNodes];
};

} // namespace btp
