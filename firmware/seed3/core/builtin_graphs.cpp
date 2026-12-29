// The six built-in effects, expressed as effect graphs (EFFECT_GRAPH.md) so
// that built-ins and user graphs share one DSP path. Parsed once at boot.
// IDs are protocol-visible: 0 None, 1 Delay, 2 Tremolo, 3 Reverb, 4 Overdrive,
// 5 Chorus. New built-ins go at the end (ids 6..99).
#include "effect_bank.h"

namespace btp
{

// clang-format off
static const char kDelayJson[] =
R"({"schema":1,"name":"Delay",
"nodes":[
 {"id":"dl","type":"delay","params":{"time_ms":350,"feedback":0.35,"tone":0.7}},
 {"id":"mix","type":"mix2","params":{"mix":0.4}}],
"connections":[
 {"from":"in","to":"dl.in"},{"from":"in","to":"mix.a"},
 {"from":"dl.out","to":"mix.b"},{"from":"mix.out","to":"out"}],
"params":[
 {"name":"Time","unit":"ms","min":20,"max":2000,"curve":"log","default":350,
  "targets":[{"node":"dl","param":"time_ms"}]},
 {"name":"Feedback","unit":"%","min":0,"max":95,"default":35,
  "targets":[{"node":"dl","param":"feedback","scale":0.01}]},
 {"name":"Mix","unit":"%","min":0,"max":100,"default":40,
  "targets":[{"node":"mix","param":"mix","scale":0.01}]},
 {"name":"Tone","unit":"%","min":0,"max":100,"default":70,
  "targets":[{"node":"dl","param":"tone","scale":0.01}]}],
"tempo":{"param":"Time","divisions":[1,0.5,0.75]}})";

// gain = 1 * (1 + mod); the LFO is scaled to -depth..0 by setting
// lfo.depth = D/2 and lfo.offset = -D/2 from the one Depth knob.
static const char kTremoloJson[] =
R"({"schema":1,"name":"Tremolo",
"nodes":[
 {"id":"lfo","type":"lfo","params":{"rate_hz":5,"shape":"sine","depth":0.3,"offset":-0.3}},
 {"id":"g","type":"gain","params":{"gain":1}}],
"connections":[
 {"from":"in","to":"g.in"},{"from":"lfo.out","to":"g.mod"},{"from":"g.out","to":"out"}],
"params":[
 {"name":"Rate","unit":"Hz","min":0.5,"max":15,"curve":"log","default":5,
  "targets":[{"node":"lfo","param":"rate_hz"}]},
 {"name":"Depth","unit":"%","min":0,"max":100,"default":60,
  "targets":[{"node":"lfo","param":"depth","scale":0.005},{"node":"lfo","param":"offset","scale":-0.005}]},
 {"name":"Shape","min":0,"max":2,"default":0,"values":["Sine","Tri","Square"],
  "targets":[{"node":"lfo","param":"shape"}]},
 {"name":"Level","unit":"%","min":0,"max":200,"default":100,
  "targets":[{"node":"g","param":"gain","scale":0.01}]}],
"tempo":{"param":"Rate","divisions":[1,2,4]}})";

static const char kReverbJson[] =
R"({"schema":1,"name":"Reverb",
"nodes":[
 {"id":"rv","type":"reverb","params":{"size":0.5,"damp":0.4,"predelay_ms":0}},
 {"id":"mix","type":"mix2","params":{"mix":0.3}}],
"connections":[
 {"from":"in","to":"rv.in"},{"from":"in","to":"mix.a"},
 {"from":"rv.out","to":"mix.b"},{"from":"mix.out","to":"out"}],
"params":[
 {"name":"Size","unit":"%","min":0,"max":100,"default":50,
  "targets":[{"node":"rv","param":"size","scale":0.01}]},
 {"name":"Damp","unit":"%","min":0,"max":100,"default":40,
  "targets":[{"node":"rv","param":"damp","scale":0.01}]},
 {"name":"Mix","unit":"%","min":0,"max":100,"default":30,
  "targets":[{"node":"mix","param":"mix","scale":0.01}]},
 {"name":"PreDelay","unit":"ms","min":0,"max":100,"default":0,
  "targets":[{"node":"rv","param":"predelay_ms"}]}]})";

// hp 70 Hz tightens the low end before clipping (TS-style), soft shaper
// (2x oversampled, internal DC blocker), lp tone, output level.
static const char kOverdriveJson[] =
R"({"schema":1,"name":"Overdrive",
"nodes":[
 {"id":"hp","type":"filter","params":{"type":"hp","cutoff_hz":70,"q":0.5}},
 {"id":"sh","type":"shaper","params":{"drive":13,"type":"soft"}},
 {"id":"lp","type":"filter","params":{"type":"lp","cutoff_hz":2400,"q":0.5}},
 {"id":"lv","type":"gain","params":{"gain":0.6}}],
"connections":[
 {"from":"in","to":"hp.in"},{"from":"hp.out","to":"sh.in"},
 {"from":"sh.out","to":"lp.in"},{"from":"lp.out","to":"lv.in"},{"from":"lv.out","to":"out"}],
"params":[
 {"name":"Drive","unit":"%","min":0,"max":100,"curve":"exp","default":25,
  "targets":[{"node":"sh","param":"drive","scale":0.49,"offset":1}]},
 {"name":"Tone","unit":"Hz","min":700,"max":8000,"curve":"log","default":2400,
  "targets":[{"node":"lp","param":"cutoff_hz"}]},
 {"name":"Level","unit":"%","min":0,"max":100,"default":60,
  "targets":[{"node":"lv","param":"gain","scale":0.01}]},
 {"name":"Shape","min":0,"max":2,"default":0,"values":["Soft","Hard","Tube"],
  "targets":[{"node":"sh","param":"type"}]}]})";

static const char kChorusJson[] =
R"({"schema":1,"name":"Chorus",
"nodes":[
 {"id":"lfo","type":"lfo","params":{"rate_hz":0.8,"shape":"sine","phase":0.25}},
 {"id":"md","type":"moddelay","params":{"base_ms":7,"depth_ms":3,"feedback":0}},
 {"id":"mix","type":"mix2","params":{"mix":0.5}}],
"connections":[
 {"from":"in","to":"md.in"},{"from":"lfo.out","to":"md.mod"},
 {"from":"in","to":"mix.a"},{"from":"md.out","to":"mix.b"},{"from":"mix.out","to":"out"}],
"params":[
 {"name":"Rate","unit":"Hz","min":0.1,"max":5,"curve":"log","default":0.8,
  "targets":[{"node":"lfo","param":"rate_hz"}]},
 {"name":"Depth","unit":"ms","min":0,"max":8,"default":3,
  "targets":[{"node":"md","param":"depth_ms"}]},
 {"name":"Mix","unit":"%","min":0,"max":100,"default":50,
  "targets":[{"node":"mix","param":"mix","scale":0.01}]},
 {"name":"Feedback","unit":"%","min":0,"max":80,"default":0,
  "targets":[{"node":"md","param":"feedback","scale":0.01}]}],
"tempo":{"param":"Rate","divisions":[1,2,4]}})";
// clang-format on

const char* const kBuiltinGraphJson[EffectBank::kBuiltinCount] = {
    nullptr, // 0 = None
    kDelayJson, kTremoloJson, kReverbJson, kOverdriveJson, kChorusJson,
};

} // namespace btp
