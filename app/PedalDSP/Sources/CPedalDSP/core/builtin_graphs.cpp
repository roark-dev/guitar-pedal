// The built-in effects, expressed as effect graphs (EFFECT_GRAPH.md) so
// that built-ins and user graphs share one DSP path. Parsed once at boot.
// IDs are protocol-visible: 0 None, 1 Delay, 2 Tremolo, 3 Reverb, 4 Overdrive,
// 5 Chorus, and since v1.1 (chunk 10) 6 Phaser, 7 EQ, 8 Comp, 9 Boost. New
// built-ins go at the end (ids 10..99); existing ids never change meaning.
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
// 4/6/8 first-order allpass stages swept +-Depth octaves around 800 Hz by a
// tempo-syncable LFO; Regen feeds the wet signal back for the vocal peaks.
// Stages is an enum whose index maps to 4/6/8 through scale 2 + offset 4.
static const char kPhaserJson[] =
R"({"schema":1,"name":"Phaser",
"nodes":[
 {"id":"lfo","type":"lfo","params":{"rate_hz":0.5,"shape":"sine"}},
 {"id":"ph","type":"phaser","params":{"stages":4,"centre_hz":800,"depth_oct":1.5,"feedback":0.3,"mix":0.5}}],
"connections":[
 {"from":"in","to":"ph.in"},{"from":"lfo.out","to":"ph.mod"},{"from":"ph.out","to":"out"}],
"params":[
 {"name":"Rate","unit":"Hz","min":0.1,"max":8,"curve":"log","default":0.5,
  "targets":[{"node":"lfo","param":"rate_hz"}]},
 {"name":"Depth","unit":"%","min":0,"max":100,"default":50,
  "targets":[{"node":"ph","param":"depth_oct","scale":0.03}]},
 {"name":"Regen","unit":"%","min":0,"max":90,"default":30,
  "targets":[{"node":"ph","param":"feedback","scale":0.01}]},
 {"name":"Stages","min":0,"max":2,"default":0,"values":["4","6","8"],
  "targets":[{"node":"ph","param":"stages","scale":2,"offset":4}]}],
"tempo":{"param":"Rate","divisions":[1,2,4]}})";

// Three bands: low shelf 120 Hz, peaking mid (frequency on the fifth param,
// reachable through MAP / the expression pedal), high shelf 3 kHz, then level.
static const char kEqJson[] =
R"({"schema":1,"name":"EQ",
"nodes":[
 {"id":"lo","type":"shelf","params":{"type":"low","freq_hz":120,"gain_db":0}},
 {"id":"mid","type":"peq","params":{"freq_hz":800,"q":1,"gain_db":0}},
 {"id":"hi","type":"shelf","params":{"type":"high","freq_hz":3000,"gain_db":0}},
 {"id":"lv","type":"gain","params":{"gain":1}}],
"connections":[
 {"from":"in","to":"lo.in"},{"from":"lo.out","to":"mid.in"},{"from":"mid.out","to":"hi.in"},
 {"from":"hi.out","to":"lv.in"},{"from":"lv.out","to":"out"}],
"params":[
 {"name":"Low","unit":"dB","min":-15,"max":15,"default":0,
  "targets":[{"node":"lo","param":"gain_db"}]},
 {"name":"Mid","unit":"dB","min":-15,"max":15,"default":0,
  "targets":[{"node":"mid","param":"gain_db"}]},
 {"name":"High","unit":"dB","min":-15,"max":15,"default":0,
  "targets":[{"node":"hi","param":"gain_db"}]},
 {"name":"Level","unit":"%","min":0,"max":200,"default":100,
  "targets":[{"node":"lv","param":"gain","scale":0.01}]},
 {"name":"MidFreq","unit":"Hz","min":200,"max":3000,"curve":"log","default":800,
  "targets":[{"node":"mid","param":"freq_hz"}]}]})";

// Feed-forward compressor with a fixed 6 dB soft knee. Attack is the fifth
// param (default 10 ms) so the four knobs stay Thresh / Ratio / Release / Makeup.
static const char kCompJson[] =
R"({"schema":1,"name":"Comp",
"nodes":[
 {"id":"cp","type":"comp","params":{"threshold_db":-20,"ratio":4,"attack_ms":10,"release_ms":100,"makeup_db":0}}],
"connections":[
 {"from":"in","to":"cp.in"},{"from":"cp.out","to":"out"}],
"params":[
 {"name":"Threshold","unit":"dB","min":-60,"max":0,"default":-20,
  "targets":[{"node":"cp","param":"threshold_db"}]},
 {"name":"Ratio","min":1,"max":20,"curve":"log","default":4,
  "targets":[{"node":"cp","param":"ratio"}]},
 {"name":"Release","unit":"ms","min":10,"max":1000,"curve":"log","default":100,
  "targets":[{"node":"cp","param":"release_ms"}]},
 {"name":"Makeup","unit":"dB","min":0,"max":24,"default":0,
  "targets":[{"node":"cp","param":"makeup_db"}]},
 {"name":"Attack","unit":"ms","min":0.1,"max":100,"curve":"log","default":10,
  "targets":[{"node":"cp","param":"attack_ms"}]}]})";

// Clean boost: up to +20 dB (the "db" curve turns the dB knob into the gain
// node's linear value), a tilt control on the two-band tone (bass down /
// treble up for positive values), and an output level. Note the analog
// output ceiling (STATUS.md): +20 dB of digital boost clips the DAC well
// before it clips an amp.
static const char kBoostJson[] =
R"({"schema":1,"name":"Boost",
"nodes":[
 {"id":"g","type":"gain","params":{"gain":1}},
 {"id":"tn","type":"tone","params":{"bass":0,"treble":0}},
 {"id":"lv","type":"gain","params":{"gain":1}}],
"connections":[
 {"from":"in","to":"g.in"},{"from":"g.out","to":"tn.in"},{"from":"tn.out","to":"lv.in"},{"from":"lv.out","to":"out"}],
"params":[
 {"name":"Gain","unit":"dB","min":0,"max":20,"curve":"db","default":6,
  "targets":[{"node":"g","param":"gain"}]},
 {"name":"Tilt","unit":"%","min":-100,"max":100,"default":0,
  "targets":[{"node":"tn","param":"bass","scale":-0.06},{"node":"tn","param":"treble","scale":0.06}]},
 {"name":"Level","unit":"%","min":0,"max":100,"default":100,
  "targets":[{"node":"lv","param":"gain","scale":0.01}]}]})";
// clang-format on

const char* const kBuiltinGraphJson[EffectBank::kBuiltinCount] = {
    nullptr, // 0 = None
    kDelayJson, kTremoloJson, kReverbJson, kOverdriveJson, kChorusJson,
    kPhaserJson, kEqJson, kCompJson, kBoostJson,
};

} // namespace btp
