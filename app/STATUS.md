# iOS/macOS app — STATUS

_Owner: iOS engineer agent. Updated as chunks land. Newest at top of each section._

## Current chunk

**Chunk 0 — skeleton** (in progress)

## Chunk status

| Chunk | Status | Notes |
|---|---|---|
| 0 Package + app skeleton, project.yml, README | in progress | |
| 1 Codec + model + tests vs vectors | not started | |
| 2 MockTransport + five screens + previews + demo | not started | |
| 3 BLETransport + Connect + TESTING-WITH-ESP32.md | not started | |
| 4 Polish (reconnect, toasts, VoiceOver, icon) | not started | |

## What was executed WHERE

- **This container (Linux, no Swift toolchain):** swift.org and download.swift.org are
  blocked by the network policy; GitHub release pages for swiftlang/swift do not carry
  toolchain tarballs (they link to download.swift.org); Ubuntu apt has no Swift package.
  Therefore **no Swift code was compiled or run here.** What _was_ run here is listed
  per chunk below (Python reference codec vs. vectors, structural lints).
- **Ben's Mac (Xcode 26.6):** `make test` runs the full XCTest suite. Until he does,
  treat the Swift as carefully reviewed but uncompiled.

## Decisions / assumptions (running log)

- Toolchain: `swift-tools-version: 5.9`, Swift 5 language mode with strict-concurrency
  warnings enabled. Rationale: Swift 6 language mode turns concurrency diagnostics into
  errors, and nothing here could be compile-checked; one flag flips it later
  (see README "Switching to Swift 6 mode").
- Deployment targets stay iOS 17 / macOS 14 (orchestrator instruction).
- `protocol/vectors.json` did not exist when chunk 1 started → wrote
  `app/vectors.draft.json` from PROTOCOL.md. **Must be reconciled with the firmware
  agent's file** (orchestrator merge). The Swift tests load the official file if present
  and the draft always.

## Protocol ambiguities found (for the orchestrator / firmware agent)

(filled in during chunk 1)
