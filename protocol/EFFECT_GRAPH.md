# Custom effects: the effect graph (v1.1)

A custom effect is a small signal graph built from **primitives** the firmware
already contains. The phone stores graphs as JSON files (no server), uploads
one to the pedal over the same text protocol, and the pedal runs it in a slot
like a built-in effect. An AI chat in the app writes and revises graphs by
emitting this JSON; the app validates it before anything reaches the pedal.

Design rule: the **firmware is the source of truth** for what primitives exist
and what they cost. The app asks the pedal (`PRIMS`) and never assumes.

## Graph JSON

```json
{
  "schema": 1,
  "id": "6f1c2d3e-...",                 // UUID, assigned by the app
  "name": "WobbleVerb",                 // <= 16 chars [A-Za-z0-9_-], shown on the OLED
  "title": "Wobble Verb",               // free text for the app
  "notes": "Chorus into a dark hall",   // free text, app only
  "created": "2026-12-28T21:40:00Z",
  "nodes": [
    { "id": "ch",  "type": "moddelay", "params": { "base_ms": 12, "depth_ms": 4 } },
    { "id": "lfo", "type": "lfo",      "params": { "rate_hz": 0.8, "shape": "sine" } },
    { "id": "rv",  "type": "reverb",   "params": { "size": 0.8, "damp": 0.6 } },
    { "id": "mix", "type": "mix2",     "params": { "mix": 0.4 } }
  ],
  "connections": [
    { "from": "in",      "to": "ch.in" },
    { "from": "lfo.out", "to": "ch.mod" },
    { "from": "ch.out",  "to": "rv.in" },
    { "from": "in",      "to": "mix.a" },
    { "from": "rv.out",  "to": "mix.b" },
    { "from": "mix.out", "to": "out" }
  ],
  "params": [
    { "name": "Rate",  "unit": "Hz", "min": 0.1, "max": 8,   "curve": "log", "default": 0.8,
      "targets": [ { "node": "lfo", "param": "rate_hz" } ] },
    { "name": "Depth", "unit": "ms", "min": 0,   "max": 10,  "curve": "lin", "default": 4,
      "targets": [ { "node": "ch", "param": "depth_ms" } ] },
    { "name": "Mix",   "unit": "%",  "min": 0,   "max": 100, "curve": "lin", "default": 40,
      "targets": [ { "node": "mix", "param": "mix", "scale": 0.01 } ] }
  ],
  "tempo": { "param": "Rate", "divisions": [1, 0.5, 0.25] }   // optional: tap tempo drives this param
}
```

Rules:
- `in` and `out` are the slot's audio input and output. Mono audio in v1;
  a node's `out` may feed several inputs; several sources feeding one input
  are summed.
- Ports are `audio` or `control`. A control port takes one value per block
  (smoothed by the receiver). `lfo.out` and `env.out` are control; `moddelay.mod`,
  `gain.mod`, `filter.mod` are control inputs. Audio and control must not be
  crossed; the app validates this against `PRIMS`.
- `params` are the knobs the user sees. Each exposes a 0–1000 knob value
  mapped through `min`/`max`/`curve` (`lin`, `log`, `exp`; v1.1 adds `db`, and
  a `values` list makes an `enum`) to one or more node parameters, each with an
  optional `scale` and `offset`. At most 6 params. Their order is the default
  knob map (first four → knobs 1–4); a fifth or sixth param is reachable only
  through `MAP` (knob 4 or the expression pedal, knob 5).
- `curve: "db"` (v1.1): the knob is displayed linearly in dB between `min` and
  `max`, and the node target receives the **linear amplitude** `10^(dB/20)`
  before `scale`/`offset`. Use it to drive a linear node param such as
  `gain.gain` from a dB knob (the Boost built-in). For node params that are
  already in dB (`peq.gain_db`, `comp.threshold_db`, …) use `lin`.
- A node parameter not driven by an exposed param keeps its `params` value.
- No cycles except through a `delay`/`moddelay` node's built-in feedback,
  which is a parameter, not a connection.

## Primitives (initial catalogue, firmware may extend it)

| type | audio in → out | control in | parameters (unit, range) | notes |
|---|---|---|---|---|
| `gain` | in → out | mod | `gain` (0–10; was 0–4 before v1.1) | `mod` multiplies the gain: value = gain × (1 + mod). Tremolo = gain + lfo with the LFO kept ≤ 0 (see the example below) |
| `mix2` | a, b → out | mod | `mix` (0–1) | equal-power crossfade a→b; `mod` adds to mix |
| `delay` | in → out | mod | `time_ms` (1–2000), `feedback` (0–0.98), `tone` (0–1) | internal feedback path with a low-pass in the loop; `mod` offsets time |
| `moddelay` | in → out | mod | `base_ms` (0.5–50), `depth_ms` (0–20), `feedback` (−0.9–0.9) | chorus / flanger / vibrato core |
| `lfo` | → out (control) | — | `rate_hz` (0.05–20), `shape` (sine, tri, square, saw, ramp, random), `phase` (0–1) | tempo-syncable |
| `env` | in → out (control) | — | `attack_ms`, `release_ms`, `gain` | envelope follower |
| `filter` | in → out | mod | `type` (lp, hp, bp, notch, allpass — v1.1), `cutoff_hz` (20–20000), `q` (0.3–10), `mod_oct` | `mod` sweeps cutoff in octaves (auto-wah = filter + env); `allpass` is the second-order Simper allpass (unity magnitude, 180° at cutoff) |
| `shaper` | in → out | — | `drive` (1–50), `type` (soft, hard, tube, fold), `bias` (−0.5–0.5) | distortion / fuzz core, oversampled 2× |
| `tone` | in → out | — | `bass` (−12–12 dB), `treble` (−12–12 dB) | simple two-band shelf |
| `reverb` | in → out | — | `size` (0–1), `damp` (0–1), `predelay_ms` (0–100) | DaisySP ReverbSc |
| `bitcrush` | in → out | — | `bits` (2–16), `rate_div` (1–64) | lo-fi |
| `pitch` | in → out | — | `semitones` (−24–24) | granular shifter, later |
| `dcblock` | in → out | — | — | inserted automatically after `shaper` |
| `phaser` (v1.1) | in → out | mod | `stages` (4–8, even), `centre_hz` (100–5000), `depth_oct` (0–4), `feedback` (−0.9–0.9), `mix` (0–1) | N first-order allpass stages; `mod` (−1..1, from an `lfo`) sweeps the stage corner ±`depth_oct` octaves around `centre_hz`, like `filter.mod_oct`; `feedback` regenerates the wet signal inside the node (allowed: it is a parameter, not a connection); `mix` 0.5 = classic. Cost 16 |
| `peq` (v1.1) | in → out | — | `freq_hz` (20–20000), `q` (0.3–10), `gain_db` (−15–15) | RBJ peaking biquad, coefficients recomputed on change. Cost 3 |
| `shelf` (v1.1) | in → out | — | `type` (low, high), `freq_hz` (20–20000), `gain_db` (−15–15) | RBJ shelf, slope 1. Cost 3 |
| `comp` (v1.1) | in → out | — | `threshold_db` (−60–0), `ratio` (1–20), `attack_ms` (0.1–100), `release_ms` (10–1000), `makeup_db` (0–24) | feed-forward peak compressor, fixed 6 dB soft knee; detector per sample, gain computed once per 1 ms block and ramped. Cost 4 |
| `gate` (v1.1) | in → out | — | `threshold_db` (−80–−20), `attack_ms` (0.1–50), `release_ms` (10–1000), `range_db` (−80–0) | opens above threshold, closes 4 dB below it, attenuates by `range_db` when closed. Cost 3 |

`PRIMS` returns exactly this table for the running firmware (multi-line per
primitive on the wire, see `protocol/vectors.json`; `protocol/primitives.json`
is the same data as a file), with a `cost` figure used for budgeting.

## Examples (v1.1)

**Tremolo, the right way.** `gain` computes `gain × (1 + mod)`, so an LFO that
swings −1..+1 would modulate *above* unity (up to 2×, clipping). Keep the LFO
at or below zero by giving it `depth = D/2` and `offset = −D/2` — the built-in
Tremolo does exactly this from one Depth knob with two targets:

```json
{"schema":1,"name":"Tremolo",
 "nodes":[
  {"id":"lfo","type":"lfo","params":{"rate_hz":5,"shape":"sine","depth":0.3,"offset":-0.3}},
  {"id":"g","type":"gain","params":{"gain":1}}],
 "connections":[
  {"from":"in","to":"g.in"},{"from":"lfo.out","to":"g.mod"},{"from":"g.out","to":"out"}],
 "params":[
  {"name":"Rate","unit":"Hz","min":0.5,"max":15,"curve":"log","default":5,
   "targets":[{"node":"lfo","param":"rate_hz"}]},
  {"name":"Depth","unit":"%","min":0,"max":100,"default":60,
   "targets":[{"node":"lfo","param":"depth","scale":0.005},{"node":"lfo","param":"offset","scale":-0.005}]}],
 "tempo":{"param":"Rate","divisions":[1,2,4]}}
```

At Depth 60 % the gain swings between 1 − 0.6 = 0.4 and 1.0; never above 1.
(A graph that sets only `lfo.depth` is valid but sounds wrong and clips at
depth 1; the app's example library and the composer's recipe should use this
form.)

**Phaser with tap tempo** (the built-in, id 6): the LFO drives `phaser.mod`;
`Stages` is an enum whose index 0/1/2 becomes 4/6/8 through `scale` 2,
`offset` 4.

```json
{"schema":1,"name":"Phaser",
 "nodes":[
  {"id":"lfo","type":"lfo","params":{"rate_hz":0.5,"shape":"sine"}},
  {"id":"ph","type":"phaser","params":{"stages":4,"centre_hz":800,"depth_oct":1.5,"feedback":0.3,"mix":0.5}}],
 "connections":[
  {"from":"in","to":"ph.in"},{"from":"lfo.out","to":"ph.mod"},{"from":"ph.out","to":"out"}],
 "params":[
  {"name":"Rate","unit":"Hz","min":0.1,"max":8,"curve":"log","default":0.5,"targets":[{"node":"lfo","param":"rate_hz"}]},
  {"name":"Depth","unit":"%","min":0,"max":100,"default":50,"targets":[{"node":"ph","param":"depth_oct","scale":0.03}]},
  {"name":"Regen","unit":"%","min":0,"max":90,"default":30,"targets":[{"node":"ph","param":"feedback","scale":0.01}]},
  {"name":"Stages","min":0,"max":2,"default":0,"values":["4","6","8"],"targets":[{"node":"ph","param":"stages","scale":2,"offset":4}]}],
 "tempo":{"param":"Rate","divisions":[1,2,4]}}
```

**Boost with a dB knob** (the built-in, id 9): `curve: "db"` turns 0–20 dB
into `gain.gain` 1–10; the Tilt knob drives both `tone` bands with opposite
signs.

```json
{"schema":1,"name":"Boost",
 "nodes":[
  {"id":"g","type":"gain","params":{"gain":1}},
  {"id":"tn","type":"tone","params":{"bass":0,"treble":0}},
  {"id":"lv","type":"gain","params":{"gain":1}}],
 "connections":[
  {"from":"in","to":"g.in"},{"from":"g.out","to":"tn.in"},{"from":"tn.out","to":"lv.in"},{"from":"lv.out","to":"out"}],
 "params":[
  {"name":"Gain","unit":"dB","min":0,"max":20,"curve":"db","default":6,"targets":[{"node":"g","param":"gain"}]},
  {"name":"Tilt","unit":"%","min":-100,"max":100,"default":0,
   "targets":[{"node":"tn","param":"bass","scale":-0.06},{"node":"tn","param":"treble","scale":0.06}]},
  {"name":"Level","unit":"%","min":0,"max":100,"default":100,"targets":[{"node":"lv","param":"gain","scale":0.01}]}]}
```

The other v1.1 built-ins (7 EQ: `shelf` low 120 Hz → `peq` 800 Hz → `shelf`
high 3 kHz → `gain`, with `MidFreq` as a fifth param; 8 Comp: one `comp` node
with `Attack` as a fifth param) are in `firmware/seed3/core/builtin_graphs.cpp`.

## Limits (firmware enforces, app pre-checks)

- ≤ 12 nodes, ≤ 24 connections, ≤ 6 exposed params per graph.
- Per-slot CPU budget: the sum of node `cost` values must be ≤ the budget
  `PRIMS` reports; the pedal refuses an upload that exceeds it, with the sum.
- Delay memory per `delay` node ≤ 2 s at 48 kHz (buffers come from SDRAM,
  pre-allocated per slot).
- Up to 16 custom effects stored in the pedal's flash; ids 100–115. They
  appear in `FXLIST` with `custom=1` and survive power cycles. Unlimited
  graphs can live on the phone and be swapped in.

## Protocol additions

| Command | Reply | Meaning |
|---|---|---|
| `PRIMS` | `PRIM <type> <cost> <ports…> <param:unit:min:max…>` …, `BUDGET <units>`, `END` | Primitive catalogue and the per-slot budget |
| `UPLOAD <id 100–115> <name> <bytes>` | `OK UPLOAD <id>` | Begin a graph upload; `bytes` is the length of the compact JSON |
| `DATA <base64 ≤ 48 chars>` | `OK DATA <received>` | Next chunk; lines must arrive in order |
| `COMMIT <crc32 hex>` | `OK COMMIT <id> <cost>` or `ERR GRAPH <reason>` | Pedal parses, validates, compiles, stores to flash |
| `UPLOAD ABORT` | `OK ABORT` | Discard a partial upload |
| `DEL <id>` | `OK DEL <id>` | Remove a custom effect from the pedal |
| `GRAPH? <id>` | `GRAPH <id> <bytes> <crc32>` | Lets the app check what the pedal holds without re-uploading |

Error reasons for `ERR GRAPH`: `PARSE`, `SCHEMA`, `UNKNOWN_NODE <type>`,
`UNKNOWN_PORT <node.port>`, `KIND_MISMATCH <from> <to>`, `CYCLE`, `TOO_MANY_NODES`,
`BUDGET <sum> <max>`, `BAD_PARAM <node.param>`.

Uploads happen only while a slot is not running that id; loading a custom
effect into a slot is the normal `FX <slot> <id>`. Built-in effects may be
implemented as graphs internally; the wire protocol does not care.

## Storage on the phone

- Each graph is one JSON file in the app's Application Support directory
  (`CustomEffects/<id>.json`); the library index is derived from the folder,
  not a database. Settings (footswitch mode, last device, knob maps per
  effect) are a single `settings.json`.
- Optional iCloud Drive sync by placing the same folder in the app's ubiquity
  container; no server either way.
- Export/import a graph as a `.pedalfx.json` file through the share sheet,
  so graphs can be mailed, saved to GitHub, or shared between users.

## AI composer in the app

- A chat screen in the app. The system prompt carries the live `PRIMS`
  catalogue and these rules; the model answers with a graph JSON (structured
  output / tool call), which the app validates against the schema and the
  pedal's limits before showing it as a graph preview with its knob list.
- Iteration is conversational ("more wobble", "darker tail"): the model gets
  the current graph and returns a revised one; the app shows a diff of
  parameters.
- "Try on pedal" uploads to a scratch id (115) and loads it into the current
  slot; "Save" names it and writes the file; "Keep on pedal" assigns a
  permanent id.
- Model access: the user's own Anthropic API key stored in the Keychain,
  called directly from the phone (no server). On iOS 26, the on-device
  Foundation Models framework with guided generation is a second, free
  backend to try for simple edits; keep the backend behind a protocol so
  either can be used.

## Changelog

- v1, Dec 28: initial.
- v1.1, Dec 31 (chunk 10): primitives `phaser`, `peq`, `shelf`, `comp`, `gate`;
  `filter` type `allpass`; `gain.gain` 0–10; curve `db`; examples section
  (Tremolo done right, Phaser, Boost); built-ins 6–9 noted. Existing graphs are
  unaffected (a `gain` above 4 was rejected before, never accepted).
