# Custom effects: the effect graph (v1)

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
  mapped through `min`/`max`/`curve` (`lin`, `log`, `exp`) to one or more node
  parameters, each with an optional `scale` and `offset`. At most 6 params.
  Their order is the default knob map (first three → knobs 1–3).
- A node parameter not driven by an exposed param keeps its `params` value.
- No cycles except through a `delay`/`moddelay` node's built-in feedback,
  which is a parameter, not a connection.

## Primitives (initial catalogue, firmware may extend it)

| type | audio in → out | control in | parameters (unit, range) | notes |
|---|---|---|---|---|
| `gain` | in → out | mod | `gain` (0–4) | `mod` multiplies the gain (tremolo = gain + lfo) |
| `mix2` | a, b → out | mod | `mix` (0–1) | equal-power crossfade a→b; `mod` adds to mix |
| `delay` | in → out | mod | `time_ms` (1–2000), `feedback` (0–0.98), `tone` (0–1) | internal feedback path with a low-pass in the loop; `mod` offsets time |
| `moddelay` | in → out | mod | `base_ms` (0.5–50), `depth_ms` (0–20), `feedback` (−0.9–0.9) | chorus / flanger / vibrato core |
| `lfo` | → out (control) | — | `rate_hz` (0.05–20), `shape` (sine, tri, square, saw, ramp, random), `phase` (0–1) | tempo-syncable |
| `env` | in → out (control) | — | `attack_ms`, `release_ms`, `gain` | envelope follower |
| `filter` | in → out | mod | `type` (lp, hp, bp, notch), `cutoff_hz` (20–20000), `q` (0.3–10) | `mod` sweeps cutoff in octaves (auto-wah = filter + env) |
| `shaper` | in → out | — | `drive` (1–50), `type` (soft, hard, tube, fold), `bias` (−0.5–0.5) | distortion / fuzz core, oversampled 2× |
| `tone` | in → out | — | `bass` (−12–12 dB), `treble` (−12–12 dB) | simple two-band shelf |
| `reverb` | in → out | — | `size` (0–1), `damp` (0–1), `predelay_ms` (0–100) | DaisySP ReverbSc |
| `bitcrush` | in → out | — | `bits` (2–16), `rate_div` (1–64) | lo-fi |
| `pitch` | in → out | — | `semitones` (−24–24) | granular shifter, later |
| `dcblock` | in → out | — | — | inserted automatically after `shaper` |

`PRIMS` returns exactly this table for the running firmware, one line per
primitive, with a `cost` figure used for budgeting.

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
