# iOS/macOS app — STATUS

_Owner: iOS engineer agent. Updated after every chunk._

## Current chunk

**Chunk 1 — codec + model + tests on the REVISED protocol (two slots)** — in progress.
Session restarted once (during chunk 0/1 of the original single-effect protocol); the
pre-restart codec/model/mock/vectors were written for the old wire format and are being
rewritten, not patched.

## Chunk status (order per orchestrator: 0, 1, 2, 5, 3, 6, 4)

| Chunk | Status | Notes |
|---|---|---|
| 0 Package + app skeleton, project.yml, README | in progress | PedalCore package exists; app skeleton + project.yml being written |
| 1 Codec + model + tests vs vectors (slots) | in progress | |
| 2 MockTransport + five screens + previews + demo | not started | |
| 5 Custom effects: graph model, validation, storage, upload, Library/Graph screens | not started | |
| 3 BLETransport + Connect + TESTING-WITH-ESP32.md | BLETransport drafted | |
| 6 AI composer (Anthropic + FoundationModels + Fake backends) | not started | |
| 4 Polish (reconnect, toasts, VoiceOver, icon) | not started | |

## What was executed WHERE

- **This container (Linux, no Swift toolchain):** swift.org and download.swift.org are
  blocked by the network policy; GitHub release pages for swiftlang/swift carry no
  toolchain tarballs; Ubuntu apt has no Swift. **No Swift code was compiled or run here.**
  What _was_ run here:
  - `tools/refcodec.py --selftest` and `--emit/--check vectors.draft.json` — a Python
    mirror of the Swift parser, command serializer, line assembler and simulated pedal,
    executed against the draft vectors (counts in the chunk notes below).
  - `tools/swiftlint_lite.py` — bracket/structure lint over every Swift file.
- **Ben's Mac (Xcode 26.6):** `make test` runs the XCTest suite; `make xcode` generates the
  project. Until that has run once, treat the Swift as carefully reviewed but uncompiled.

## Decisions / assumptions (running log)

- Toolchain: `swift-tools-version: 5.9`, Swift 5 language mode with strict-concurrency
  warnings. Rationale: Swift 6 mode turns concurrency diagnostics into errors and nothing
  could be compile-checked here; flipping later is one line (README).
- Deployment targets iOS 17 / macOS 14; FoundationModels backend gated by
  `#if canImport(FoundationModels)` + `@available(iOS 26, macOS 26, *)`.
- `protocol/vectors.json` and `protocol/primitives.json` did not exist → drafts at
  `app/vectors.draft.json` and `app/PedalCore/Sources/PedalCore/Resources/primitives.json`
  (derived from EFFECT_GRAPH.md's table; costs invented, see below). **Reconcile with the
  firmware agent's files.** Swift tests load the official vectors file if present, the
  draft always.
- Custom effects are recognised in `FXLIST` by `id >= 100` (EFFECT_GRAPH.md says
  "custom=1" but the `FXL` grammar has no such field). An optional 5th `FXL` token is
  parsed as the custom flag if the firmware adds one.
- `FX <slot> <fxid>` into an empty slot turns the slot on; `FX <slot> 0` turns it off
  (mock behaviour; the firmware should confirm).
- Unassigning a knob: the app sends `MAP <knob> -` (the spec defines `-` only in replies).
- Upload: the app sends the *wire graph* (schema, id, name, nodes, connections, params,
  tempo — not title/notes/created) as compact JSON (sorted keys, no whitespace);
  `bytes` = its UTF-8 length; CRC32 (IEEE, as zlib) over those bytes, 8 lowercase hex;
  `DATA` chunks are 48 base64 chars (multiple of 4) and `OK DATA <n>` is read as the
  cumulative decoded byte count.
- `PRIMS` reply lines cannot fit the 64-byte limit for several primitives as specified
  (`delay` needs ~85 bytes). Draft resolution implemented in the app and mock: a
  primitive may span several `PRIM <type> <cost> …` lines; the app merges by type.
  Token forms: ports `name:ai|ao|ci|co`, numeric params `name:unit:min:max`, enum params
  `name:enum:a|b|c`.
- Invented primitive costs (budget 60/slot): gain 1, mix2 1, delay 6, moddelay 8, lfo 1,
  env 2, filter 3, shaper 6, tone 2, reverb 25, bitcrush 2, pitch 30, dcblock 1. A
  `dcblock` is counted once per `shaper` node because the firmware inserts one.

## Protocol ambiguities found (for the orchestrator / firmware agent)

1. `FXL` has no custom marker (see above). Proposal: 5th token `<custom 0/1>`.
2. `MAP` has no documented way to unassign a knob. Proposal: `MAP <knob> -`.
3. `PRIM` lines exceed 64 bytes for `delay`, `moddelay`, `filter`, `shaper`. Proposal:
   allow continuation lines (implemented) or raise the limit for `PRIMS` only.
4. `KN <v1> <v2> <v3> [<v4>] [<exp>]` is ambiguous with four values. App rule: the
   `MAPS` entry count defines the knob count; values beyond it are the expression pedal.
5. Whether `FX` into a slot switches it on is unspecified (mock: yes).
6. Whether `OK` precedes the `EV` lines a command triggers is unspecified; the app
   accepts either order (replies and events are matched independently).
7. `ERR GRAPH` is `ERR <code> <text>` with code `GRAPH` and the reason as text — fine,
   but `BUDGET <sum> <max>` and `KIND_MISMATCH <from> <to>` put spaces in the reason;
   the app shows the whole text.
8. `OK DATA <received>` — bytes or chunks? App reads it as decoded bytes and only uses
   it for progress display, so either works.
9. `CRC32` hex case and whether it covers JSON bytes or base64 text: app uses lowercase
   over the JSON bytes; the mock accepts either case.
10. `VER` with only the Seed3 pair (bridge not appending) parses fine; the app then
    shows the ESP32 version from `ESP?`.
