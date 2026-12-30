# Licences of the mirrored firmware sources

Everything in this directory is a verbatim copy of files from `firmware/` (list:
`firmware/hostdsp/sources.txt`; refresh with `make sync-dsp`; `make check` fails on drift).
Do not edit here — edit in `firmware/` and re-sync.

| Group | Files | Licence |
|---|---|---|
| `btp_dsp.cpp`, `include/btp_dsp.h`, `core/*` | the pedal's own graph engine | this project's licence (MIT-style) |
| `DaisySP-LGPL/Source/Effects/reverbsc.{h,cpp}` | ReverbSc from DaisySP-LGPL | **LGPL-2.1** |

ReverbSc is the only LGPL code in the app. For Ben's personal build this is fine. Before
distributing the app (App Store, TestFlight to others) the LGPL's relinking provision
must be honoured — ship ReverbSc as a separately relinkable object/dynamic framework or
swap the reverb for a permissively licensed one. Tracked in `firmware/STATUS.md` and
`app/README.md`.
