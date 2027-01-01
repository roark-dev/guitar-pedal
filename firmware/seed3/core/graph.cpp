#include "graph.h"
#include <cmath>
#include <cstdio>
#include <cstring>
#include "json.h"

namespace btp
{

// ---------------------------------------------------------------------------
// Error text
int GraphErrorInfo::Format(char* out, size_t n) const
{
    static const char* const kNames[] = {"OK",    "PARSE",          "SCHEMA", "UNKNOWN_NODE", "UNKNOWN_PORT",
                                         "KIND_MISMATCH", "CYCLE", "TOO_MANY_NODES", "BUDGET", "BAD_PARAM"};
    int w = detail[0] ? std::snprintf(out, n, "%s %s", kNames[static_cast<int>(err)], detail)
                      : std::snprintf(out, n, "%s", kNames[static_cast<int>(err)]);
    if(w < 0)
        return 0;
    return w >= static_cast<int>(n) ? static_cast<int>(n) - 1 : w;
}

// ---------------------------------------------------------------------------
// Parser / validator
namespace
{
struct Ctx
{
    const Json&     j;
    const char*     text;
    GraphDesc&      g;
    GraphErrorInfo& info;

    GraphError Fail(GraphError e, const char* detail = "")
    {
        info.err = e;
        std::snprintf(info.detail, sizeof info.detail, "%s", detail);
        return e;
    }
    GraphError Fail2(GraphError e, const char* a, const char* b)
    {
        info.err = e;
        // Detail is capped so "ERR GRAPH <reason> <detail>\n" stays within 64 bytes.
        const int n = std::snprintf(info.detail, sizeof info.detail, "%s %s", a, b);
        (void)n;
        return e;
    }
};

bool IsNameChar(char c)
{
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
}
bool ValidName(const char* s, size_t maxlen)
{
    size_t l = std::strlen(s);
    if(l < 1 || l > maxlen)
        return false;
    for(size_t i = 0; i < l; i++)
        if(!IsNameChar(s[i]))
            return false;
    return true;
}

int FindNode(const GraphDesc& g, const char* id, size_t len)
{
    for(int i = 0; i < g.n_nodes; i++)
        if(std::strlen(g.nodes[i].id) == len && std::memcmp(g.nodes[i].id, id, len) == 0)
            return i;
    return -1;
}

// "in" / "out" / "<node>.<port>". Returns false on malformed text.
struct Endpoint
{
    bool graph; // graph in/out
    int  node;
    char node_id[kNodeIdLen + 1];
    char port[12];
};
bool SplitEndpoint(const char* s, Endpoint* e)
{
    std::memset(e, 0, sizeof *e);
    if(std::strcmp(s, "in") == 0 || std::strcmp(s, "out") == 0)
    {
        e->graph = true;
        std::strcpy(e->port, s);
        return true;
    }
    const char* dot = std::strchr(s, '.');
    if(!dot)
        return false;
    size_t nl = dot - s, pl = std::strlen(dot + 1);
    if(nl < 1 || nl > kNodeIdLen || pl < 1 || pl >= sizeof e->port)
        return false;
    std::memcpy(e->node_id, s, nl);
    e->node_id[nl] = 0;
    std::strcpy(e->port, dot + 1);
    e->node = -1;
    return true;
}

GraphError ParseNodes(Ctx& c, int nodes_tok)
{
    const Json& j = c.j;
    const int   n = j.ChildCount(nodes_tok);
    if(n > kMaxNodes)
        return c.Fail(GraphError::TooManyNodes);
    c.g.n_nodes = 0;
    for(int i = 0; i < n; i++)
    {
        const int nt = j.Child(nodes_tok, i);
        if(j.TypeOf(nt) != JsonType::Object)
            return c.Fail(GraphError::Schema, "node-not-object");
        NodeDesc& nd = c.g.nodes[c.g.n_nodes];
        std::memset(&nd, 0, sizeof nd);
        if(!j.GetString(j.Find(nt, "id"), nd.id, sizeof nd.id) || !ValidName(nd.id, kNodeIdLen))
            return c.Fail(GraphError::Schema, "node-id");
        if(FindNode(c.g, nd.id, std::strlen(nd.id)) >= 0)
            return c.Fail2(GraphError::Schema, "duplicate-node", nd.id);
        char type[24];
        if(!j.GetString(j.Find(nt, "type"), type, sizeof type))
            return c.Fail(GraphError::Schema, "node-type");
        const PrimDef* pd = FindPrim(type, std::strlen(type));
        if(!pd)
            return c.Fail(GraphError::UnknownNode, type);
        nd.type = static_cast<PrimType>(pd - &PrimAt(PrimType::Gain));
        for(int k = 0; k < pd->n_params; k++)
            nd.params[k] = pd->params[k].def;
        const int pt = j.Find(nt, "params");
        if(pt >= 0)
        {
            if(j.TypeOf(pt) != JsonType::Object)
                return c.Fail2(GraphError::BadParam, nd.id, "params");
            const int np = j.ChildCount(pt);
            for(int k = 0; k < np; k++)
            {
                char key[24];
                char full[40];
                if(!j.GetString(j.Key(pt, k), key, sizeof key))
                    return c.Fail(GraphError::Schema, "param-key");
                std::snprintf(full, sizeof full, "%s.%s", nd.id, key);
                const int pi = FindPrimParam(*pd, key, std::strlen(key));
                if(pi < 0)
                    return c.Fail(GraphError::BadParam, full);
                const PrimParamDef& ppd = pd->params[pi];
                const int           vt  = j.Child(pt, k);
                float               v;
                if(ppd.enums)
                {
                    char ev[12];
                    if(j.GetString(vt, ev, sizeof ev))
                    {
                        int idx = -1;
                        for(int e = 0; e < ppd.enum_count; e++)
                            if(std::strcmp(ppd.enums[e], ev) == 0)
                                idx = e;
                        if(idx < 0)
                            return c.Fail(GraphError::BadParam, full);
                        v = static_cast<float>(idx);
                    }
                    else if(!j.GetNumber(vt, &v) || v < 0.f || v > ppd.max)
                        return c.Fail(GraphError::BadParam, full);
                }
                else if(!j.GetNumber(vt, &v) || !(v >= ppd.min && v <= ppd.max))
                    return c.Fail(GraphError::BadParam, full);
                nd.params[pi] = v;
            }
        }
        c.g.n_nodes++;
    }
    return GraphError::Ok;
}

GraphError ParseConnections(Ctx& c, int conns_tok, int8_t fanin[kMaxNodes + 1][kMaxPorts])
{
    const Json& j = c.j;
    const int   n = j.ChildCount(conns_tok);
    if(n > kMaxConns)
        return c.Fail(GraphError::Schema, "too-many-connections");
    c.g.n_conns = 0;
    for(int i = 0; i < n; i++)
    {
        const int ct = j.Child(conns_tok, i);
        char      from[32], to[32];
        if(j.TypeOf(ct) != JsonType::Object || !j.GetString(j.Find(ct, "from"), from, sizeof from)
           || !j.GetString(j.Find(ct, "to"), to, sizeof to))
            return c.Fail(GraphError::Schema, "connection");
        Endpoint ef, et;
        if(!SplitEndpoint(from, &ef) || (ef.graph && std::strcmp(ef.port, "in") != 0))
            return c.Fail(GraphError::UnknownPort, from);
        if(!SplitEndpoint(to, &et) || (et.graph && std::strcmp(et.port, "out") != 0))
            return c.Fail(GraphError::UnknownPort, to);
        PortKind from_kind = PortKind::Audio, to_kind = PortKind::Audio;
        ConnDesc cd{};
        if(ef.graph)
            cd.from_node = -1;
        else
        {
            ef.node = FindNode(c.g, ef.node_id, std::strlen(ef.node_id));
            if(ef.node < 0)
                return c.Fail(GraphError::UnknownPort, from);
            const PrimDef& pd = PrimAt(c.g.nodes[ef.node].type);
            if(std::strcmp(ef.port, pd.output.name) != 0)
                return c.Fail(GraphError::UnknownPort, from);
            from_kind    = pd.output.kind;
            cd.from_node = static_cast<int8_t>(ef.node);
        }
        if(et.graph)
        {
            cd.to_node = -1;
            cd.to_port = 0;
        }
        else
        {
            et.node = FindNode(c.g, et.node_id, std::strlen(et.node_id));
            if(et.node < 0)
                return c.Fail(GraphError::UnknownPort, to);
            const PrimDef& pd = PrimAt(c.g.nodes[et.node].type);
            const int      pi = FindPrimInput(pd, et.port, std::strlen(et.port));
            if(pi < 0)
                return c.Fail(GraphError::UnknownPort, to);
            to_kind    = pd.inputs[pi].kind;
            cd.to_node = static_cast<int8_t>(et.node);
            cd.to_port = static_cast<int8_t>(pi);
        }
        if(from_kind != to_kind)
            return c.Fail2(GraphError::KindMismatch, from, to);
        if(!ef.graph && !et.graph && ef.node == et.node)
            return c.Fail(GraphError::Cycle);
        for(int k = 0; k < c.g.n_conns; k++)
            if(c.g.conns[k].from_node == cd.from_node && c.g.conns[k].to_node == cd.to_node
               && c.g.conns[k].to_port == cd.to_port)
                return c.Fail(GraphError::Schema, "duplicate-connection");
        int8_t& fi = fanin[cd.to_node < 0 ? kMaxNodes : cd.to_node][cd.to_port];
        if(++fi > kMaxFanIn)
            return c.Fail(GraphError::Schema, "fan-in");
        c.g.conns[c.g.n_conns++] = cd;
    }
    return GraphError::Ok;
}

GraphError ParseExposed(Ctx& c, int params_tok)
{
    const Json& j = c.j;
    const int   n = j.ChildCount(params_tok);
    if(n > kMaxParams)
        return c.Fail(GraphError::Schema, "too-many-params");
    c.g.n_params = 0;
    for(int i = 0; i < n; i++)
    {
        const int pt = j.Child(params_tok, i);
        if(j.TypeOf(pt) != JsonType::Object)
            return c.Fail(GraphError::Schema, "param-not-object");
        ExposedDesc& ed = c.g.params[c.g.n_params];
        std::memset(&ed, 0, sizeof ed);
        Param& p = ed.param;
        if(!j.GetString(j.Find(pt, "name"), p.name, sizeof p.name) || !ValidName(p.name, kNameLen))
            return c.Fail(GraphError::Schema, "param-name");
        p.ComputeShortName(); // OLED label; the wire keeps the full name
        for(int k = 0; k < c.g.n_params; k++)
            if(std::strcmp(c.g.params[k].param.name, p.name) == 0)
                return c.Fail2(GraphError::Schema, "duplicate-param", p.name);
        char pdot[kNameLen + 12];
        std::snprintf(pdot, sizeof pdot, "%s", p.name);
        if(j.Find(pt, "unit") >= 0)
        {
            if(!j.GetString(j.Find(pt, "unit"), p.unit, sizeof p.unit) || std::strchr(p.unit, ' ') || !p.unit[0])
                return c.Fail2(GraphError::BadParam, pdot, "unit");
        }
        else
            std::strcpy(p.unit, "none");
        float def_display = 0.f;
        if(!j.GetNumber(j.Find(pt, "min"), &p.min) || !j.GetNumber(j.Find(pt, "max"), &p.max)
           || !(p.max > p.min))
            return c.Fail2(GraphError::BadParam, pdot, "range");
        p.curve = Curve::Lin;
        if(j.Find(pt, "curve") >= 0)
        {
            const int ct = j.Find(pt, "curve");
            if(j.StrEq(ct, "lin"))
                p.curve = Curve::Lin;
            else if(j.StrEq(ct, "log"))
                p.curve = Curve::Log;
            else if(j.StrEq(ct, "exp"))
                p.curve = Curve::Exp;
            else if(j.StrEq(ct, "db"))
                p.curve = Curve::Db;
            else
                return c.Fail2(GraphError::BadParam, pdot, "curve");
        }
        if(p.curve == Curve::Log && p.min <= 0.f)
            return c.Fail2(GraphError::BadParam, pdot, "log-min");
        const int vt = j.Find(pt, "values");
        if(vt >= 0)
        {
            const int nv = j.ChildCount(vt);
            if(j.TypeOf(vt) != JsonType::Array || nv < 2 || nv > kMaxEnumValues)
                return c.Fail2(GraphError::BadParam, pdot, "values");
            for(int k = 0; k < nv; k++)
                if(!j.GetString(j.Child(vt, k), p.values[k], sizeof p.values[k]))
                    return c.Fail2(GraphError::BadParam, pdot, "values");
            p.curve      = Curve::Enum;
            p.enum_count = nv;
            p.min        = 0.f;
            p.max        = static_cast<float>(nv - 1);
        }
        if(j.Find(pt, "default") >= 0)
        {
            if(!j.GetNumber(j.Find(pt, "default"), &def_display))
                return c.Fail2(GraphError::BadParam, pdot, "default");
        }
        else
            def_display = p.min;
        p.def = p.FromDisplay(Clampf(def_display, p.min, p.max));

        const int tt = j.Find(pt, "targets");
        const int ntg = j.ChildCount(tt);
        if(j.TypeOf(tt) != JsonType::Array || ntg < 1 || ntg > kMaxTargets)
            return c.Fail2(GraphError::BadParam, pdot, "targets");
        for(int k = 0; k < ntg; k++)
        {
            const int   tg = j.Child(tt, k);
            char        nid[kNodeIdLen + 1], pname[24], full[40];
            TargetDesc& td = ed.targets[k];
            if(j.TypeOf(tg) != JsonType::Object || !j.GetString(j.Find(tg, "node"), nid, sizeof nid)
               || !j.GetString(j.Find(tg, "param"), pname, sizeof pname))
                return c.Fail2(GraphError::BadParam, pdot, "target");
            std::snprintf(full, sizeof full, "%s.%s", nid, pname);
            const int ni = FindNode(c.g, nid, std::strlen(nid));
            if(ni < 0)
                return c.Fail(GraphError::BadParam, full);
            const int pi = FindPrimParam(PrimAt(c.g.nodes[ni].type), pname, std::strlen(pname));
            if(pi < 0)
                return c.Fail(GraphError::BadParam, full);
            td.node  = static_cast<int8_t>(ni);
            td.param = static_cast<int8_t>(pi);
            td.scale = 1.f;
            td.offset = 0.f;
            if(j.Find(tg, "scale") >= 0 && !j.GetNumber(j.Find(tg, "scale"), &td.scale))
                return c.Fail(GraphError::BadParam, full);
            if(j.Find(tg, "offset") >= 0 && !j.GetNumber(j.Find(tg, "offset"), &td.offset))
                return c.Fail(GraphError::BadParam, full);
            ed.n_targets++;
        }
        c.g.n_params++;
    }
    return GraphError::Ok;
}

GraphError ParseTempo(Ctx& c, int tempo_tok)
{
    const Json& j   = c.j;
    c.g.tempo_param = -1;
    c.g.n_div       = 1;
    c.g.divisions[0] = 1.f;
    if(tempo_tok < 0 || j.IsNull(tempo_tok))
        return GraphError::Ok;
    if(j.TypeOf(tempo_tok) != JsonType::Object)
        return c.Fail(GraphError::Schema, "tempo");
    char pname[kNameLen + 1];
    if(!j.GetString(j.Find(tempo_tok, "param"), pname, sizeof pname))
        return c.Fail(GraphError::BadParam, "tempo.param");
    for(int i = 0; i < c.g.n_params; i++)
        if(std::strcmp(c.g.params[i].param.name, pname) == 0)
            c.g.tempo_param = static_cast<int8_t>(i);
    if(c.g.tempo_param < 0)
        return c.Fail(GraphError::BadParam, "tempo.param");
    const Param& p = c.g.params[c.g.tempo_param].param;
    if(std::strcmp(p.unit, "ms") != 0 && std::strcmp(p.unit, "Hz") != 0)
        return c.Fail(GraphError::BadParam, "tempo.param");
    const int dt = j.Find(tempo_tok, "divisions");
    if(dt >= 0)
    {
        const int nd = j.ChildCount(dt);
        if(j.TypeOf(dt) != JsonType::Array || nd < 1 || nd > kMaxDivisions)
            return c.Fail(GraphError::BadParam, "tempo.divisions");
        for(int i = 0; i < nd; i++)
            if(!j.GetNumber(j.Child(dt, i), &c.g.divisions[i]) || c.g.divisions[i] <= 0.f)
                return c.Fail(GraphError::BadParam, "tempo.divisions");
        c.g.n_div = nd;
    }
    return GraphError::Ok;
}

// Kahn's algorithm over all connections (audio and control edges alike).
GraphError OrderNodes(Ctx& c)
{
    GraphDesc& g = c.g;
    int        indeg[kMaxNodes] = {};
    for(int i = 0; i < g.n_conns; i++)
        if(g.conns[i].from_node >= 0 && g.conns[i].to_node >= 0)
            indeg[g.conns[i].to_node]++;
    int  n_ordered = 0;
    bool done[kMaxNodes] = {};
    while(n_ordered < g.n_nodes)
    {
        int pick = -1;
        for(int i = 0; i < g.n_nodes; i++)
            if(!done[i] && indeg[i] == 0)
            {
                pick = i;
                break;
            }
        if(pick < 0)
            return c.Fail(GraphError::Cycle);
        done[pick]            = true;
        g.order[n_ordered++]  = static_cast<uint8_t>(pick);
        for(int i = 0; i < g.n_conns; i++)
            if(g.conns[i].from_node == pick && g.conns[i].to_node >= 0)
                indeg[g.conns[i].to_node]--;
    }
    return GraphError::Ok;
}
} // namespace

GraphError ParseGraph(const char* json, size_t len, GraphDesc* out, GraphErrorInfo* info)
{
    static Json j; // ~5 KB token table; parsing only ever happens on the main thread
    GraphErrorInfo local;
    if(!info)
        info = &local;
    info->err       = GraphError::Ok;
    info->detail[0] = 0;
    std::memset(out, 0, sizeof *out);
    Ctx c{j, json, *out, *info};

    if(len > kMaxGraphJson)
        return c.Fail(GraphError::Schema, "too-long");
    const int ntok = j.Parse(json, len);
    if(ntok < 0)
    {
        char d[24];
        std::snprintf(d, sizeof d, "at-%d", -ntok - 1);
        return c.Fail(GraphError::Parse, d);
    }
    if(j.TypeOf(0) != JsonType::Object)
        return c.Fail(GraphError::Schema, "root");
    int schema = 0;
    if(!j.GetInt(j.Find(0, "schema"), &schema) || schema != 1)
        return c.Fail(GraphError::Schema, "schema");
    if(!j.GetString(j.Find(0, "name"), out->name, sizeof out->name) || !ValidName(out->name, kNameLen))
        return c.Fail(GraphError::Schema, "name");

    const int nodes_tok = j.Find(0, "nodes");
    if(j.TypeOf(nodes_tok) != JsonType::Array)
        return c.Fail(GraphError::Schema, "nodes");
    GraphError e = ParseNodes(c, nodes_tok);
    if(e != GraphError::Ok)
        return e;

    int8_t fanin[kMaxNodes + 1][kMaxPorts] = {};
    const int conns_tok = j.Find(0, "connections");
    if(j.TypeOf(conns_tok) != JsonType::Array)
        return c.Fail(GraphError::Schema, "connections");
    if((e = ParseConnections(c, conns_tok, fanin)) != GraphError::Ok)
        return e;

    const int params_tok = j.Find(0, "params");
    if(params_tok >= 0 && j.TypeOf(params_tok) != JsonType::Array)
        return c.Fail(GraphError::Schema, "params");
    if(params_tok >= 0 && (e = ParseExposed(c, params_tok)) != GraphError::Ok)
        return e;

    if((e = ParseTempo(c, j.Find(0, "tempo"))) != GraphError::Ok)
        return e;

    out->cost = 0;
    int per_type[static_cast<int>(PrimType::Count)] = {};
    for(int i = 0; i < out->n_nodes; i++)
    {
        out->cost += PrimAt(out->nodes[i].type).cost;
        per_type[static_cast<int>(out->nodes[i].type)]++;
    }
    if(out->cost > kBudget)
    {
        char d[24];
        std::snprintf(d, sizeof d, "%d %d", out->cost, kBudget);
        return c.Fail(GraphError::Budget, d);
    }
    // Implied by the budget, but checked so a cost-table edit cannot break Compile.
    if(per_type[static_cast<int>(PrimType::Delay)] > kDelayPool
       || per_type[static_cast<int>(PrimType::ModDelay)] > kModDelayPool
       || per_type[static_cast<int>(PrimType::Reverb)] > kReverbPool)
        return c.Fail(GraphError::TooManyNodes);

    return OrderNodes(c);
}

// ---------------------------------------------------------------------------
// Runtime
void GraphInstance::CompileEmpty(float sample_rate)
{
    sr_    = sample_rate;
    empty_ = true;
    std::memset(&desc_, 0, sizeof desc_);
    std::strcpy(desc_.name, "None");
    desc_.tempo_param = -1;
    std::memset(inputs_, 0, sizeof inputs_);
    out_sources_.count  = 1;
    out_sources_.src[0] = kGraphIn;
}

bool GraphInstance::Compile(const GraphDesc& d, float sample_rate)
{
    sr_    = sample_rate;
    desc_  = d;
    empty_ = false;
    std::memset(inputs_, 0, sizeof inputs_);
    std::memset(&out_sources_, 0, sizeof out_sources_);
    std::memset(ctrl_out_, 0, sizeof ctrl_out_);
    std::memset(bufs_, 0, sizeof bufs_);
    for(int i = 0; i < d.n_nodes; i++)
        std::memcpy(node_params_[i], d.nodes[i].params, sizeof node_params_[i]);
    for(int i = 0; i < d.n_conns; i++)
    {
        const ConnDesc& cd = d.conns[i];
        PortSources&    ps = cd.to_node < 0 ? out_sources_ : inputs_[cd.to_node][cd.to_port];
        if(ps.count < kMaxFanIn)
            ps.src[ps.count++] = cd.from_node;
    }
    // Exposed defaults drive the targeted node params before Init so delay
    // lines start at the right length (no glide from the JSON value).
    for(int i = 0; i < d.n_params; i++)
    {
        exposed_[i] = d.params[i].param.def;
        SetParam(i, exposed_[i]);
    }
    int cursor[static_cast<int>(PrimType::Count)] = {};
    for(int i = 0; i < d.n_nodes; i++)
        if(!PrimInit(d.nodes[i].type, state_[i], node_params_[i], sr_, pools_, cursor))
            return false;
    return true;
}

void GraphInstance::SetParam(int i, float norm)
{
    if(empty_ || i < 0 || i >= desc_.n_params)
        return;
    norm                  = Clamp01(norm);
    exposed_[i]           = norm;
    const ExposedDesc& ed = desc_.params[i];
    float              dv = ed.param.ToDisplay(norm);
    if(ed.param.curve == Curve::Db)
        dv = DbToGain(dv); // "db" curve: shown in dB, delivered as linear amplitude
    for(int k = 0; k < ed.n_targets; k++)
    {
        const TargetDesc&   td  = ed.targets[k];
        const PrimParamDef& ppd = PrimAt(desc_.nodes[td.node].type).params[td.param];
        node_params_[td.node][td.param] = Clampf(dv * td.scale + td.offset, ppd.min, ppd.max);
    }
}

void GraphInstance::SetTempoMs(float ms)
{
    if(!UsesTempo() || ms <= 0.f)
        return;
    const Param& p   = desc_.params[desc_.tempo_param].param;
    const float  div = desc_.n_div > 0 ? desc_.divisions[0] : 1.f;
    float        v;
    if(std::strcmp(p.unit, "ms") == 0)
        v = ms * div;
    else if(std::strcmp(p.unit, "Hz") == 0)
        v = 1000.f / (ms * div);
    else
        return;
    SetParam(desc_.tempo_param, p.FromDisplay(Clampf(v, p.min, p.max)));
}

void GraphInstance::SumAudio(const PortSources& ps, const float* in, float* dst, size_t n) const
{
    for(size_t i = 0; i < n; i++)
        dst[i] = 0.f;
    for(int k = 0; k < ps.count; k++)
    {
        const float* src = ps.src[k] == kGraphIn ? in : bufs_[ps.src[k]];
        for(size_t i = 0; i < n; i++)
            dst[i] += src[i];
    }
}

float GraphInstance::SumCtrl(const PortSources& ps) const
{
    float v = 0.f;
    for(int k = 0; k < ps.count; k++)
        if(ps.src[k] != kGraphIn)
            v += ctrl_out_[ps.src[k]];
    return v;
}

void GraphInstance::Process(const float* in, float* out, size_t n)
{
    if(n > kBlock)
        n = kBlock;
    if(empty_)
    {
        for(size_t i = 0; i < n; i++)
            out[i] = in[i];
        return;
    }
    for(int oi = 0; oi < desc_.n_nodes; oi++)
    {
        const int       idx = desc_.order[oi];
        const PrimDef&  pd  = PrimAt(desc_.nodes[idx].type);
        const float*    ins[kMaxPorts] = {};
        float           ctrl[kMaxPorts] = {};
        for(int p = 0; p < pd.n_in; p++)
        {
            if(pd.inputs[p].kind == PortKind::Audio)
            {
                SumAudio(inputs_[idx][p], in, scratch_[p], n);
                ins[p] = scratch_[p];
            }
            else
                ctrl[p] = SumCtrl(inputs_[idx][p]);
        }
        PrimProcess(desc_.nodes[idx].type, state_[idx], node_params_[idx], sr_, ins, ctrl, bufs_[idx],
                    &ctrl_out_[idx], n);
    }
    SumAudio(out_sources_, in, out, n);
}

} // namespace btp
