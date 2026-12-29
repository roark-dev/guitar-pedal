# Pedal control protocol v1

One text protocol is used end to end: phone ⇄ BLE ⇄ ESP32-C3 ⇄ UART ⇄ Seed3.
The ESP32-C3 is a transparent bridge: every byte received on BLE is written to
UART and vice versa. It parses nothing except for its own `ESP` commands below.

## Pedal model

The pedal has **two effect slots, A and B, in series (A → B)**. Each slot holds
one effect (or nothing) and is on or off. There is also a **global bypass**.
Audio path: if bypass is on, dry signal passes through untouched; otherwise the
signal goes through A if A is on, then through B if B is on.

Slots are numbered `0` (A) and `1` (B) on the wire.

**Footswitch modes** (`SWMODE`):

| Mode | Left switch | Right switch | LED left | LED right |
|---|---|---|---|---|
| `BYPASS_TAP` (default) | toggles global bypass; hold 1 s = tuner (later) | tap tempo; hold 1 s = toggle slot B on/off | lit when not bypassed | blinks at tempo |
| `AB` | toggles slot A on/off | toggles slot B on/off | lit when A is on | lit when B is on |

In `AB` mode global bypass is forced off and tempo comes from the app
(`TEMPO`), the encoder push, or an external switch on the TRS jack.

**Knobs** (1–3, optionally 4) each map to one parameter of one slot, e.g.
knob 3 → slot B param 2. The phone sets the mapping; the knobs set the values.
When an effect is loaded into a slot, the firmware applies a default map
(documented in the firmware) and reports it with `EV MAP`.

## Framing

- ASCII, one message per line, terminated by `\n` (`\r` before it is ignored).
- Tokens separated by single spaces. Max line length 64 bytes including `\n`.
- Numbers are decimal integers unless stated. Knob/param values are 0–1000
  (fixed-point 0.0–1.0 with three decimals), never floats.
- Names are `[A-Za-z0-9_-]{1,16}`, no spaces. Modes are uppercase words.
- Case-sensitive, uppercase keywords.
- A knob mapping is written `<slot>:<paramidx>`, e.g. `0:2`; unassigned is `-`.
- Every command from the phone gets exactly one reply line starting with `OK`,
  `ERR`, or the query's own keyword. Multi-line replies end with `END`.
- Unsolicited lines from the pedal start with `EV` (event).

## Commands (phone → pedal) and replies (pedal → phone)

| Command | Reply | Meaning |
|---|---|---|
| `PING` | `PONG` | Link check |
| `VER?` | `VER seed3 <semver> esp32 <semver>` | Firmware versions (the ESP32 appends its own before forwarding the reply) |
| `FXLIST` | `FXL <id> <name> <nparams> <usesTempo 0/1>` …, `END` | Effects compiled into the firmware; id 0 is `None` |
| `PARAMS <fxid>` | `PRM <idx> <name> <unit>` …, `END` | Parameters of one effect, idx from 0 |
| `FX <slot> <fxid>` | `OK FX <slot> <fxid>` | Load effect into slot (0 = empty the slot). Resets the default knob map for that slot. |
| `FX?` | `FX <fxA> <fxB>` | Effect ids in both slots |
| `ON <slot> <0/1>` | `OK ON <slot> <0/1>` | Turn a slot on or off (same as its footswitch in `AB` mode) |
| `BYP <0/1>` | `OK BYP <0/1>` | Global bypass (same as the left switch in `BYPASS_TAP` mode); `ERR BADARG` in `AB` mode |
| `SWMODE <BYPASS_TAP|AB>` | `OK SWMODE <mode>` | Footswitch mode; persisted |
| `SWMODE?` | `SWMODE <mode>` | |
| `TEMPO <ms>` | `OK TEMPO <ms>` | Set tap tempo from the app, 100–2000 ms |
| `MAP <knob> <slot> <paramidx>` | `OK MAP <knob> <slot>:<paramidx>` | Assign physical knob 1–4 to a parameter of a slot |
| `MAP?` | `MAPS <m1> <m2> <m3> [<m4>]` | Current assignments as `slot:param` or `-` |
| `STATE?` | `ST <fxA> <onA> <fxB> <onB> <byp> <swmode> <tempo_ms> <m1> <m2> <m3> [<m4>]` | Full snapshot |
| `KNOBS?` | `KN <v1> <v2> <v3> [<v4>] [<exp>]` | Knob positions 0–1000, display only |
| `ESP?` | `ESP <semver> <rssi>` | Answered by the ESP32 itself, not forwarded |

Errors: `ERR <code> <text>` where code is `BADCMD`, `BADARG`, `NOFX`, `NOPARAM`, `NOSLOT`, `BUSY`.

The phone never sets a parameter value. Values come only from the physical
knobs. This is deliberate (no soft-takeover logic).

## Events (pedal → phone, unsolicited)

| Event | When |
|---|---|
| `EV FX <slot> <fxid>` | Effect in a slot changed (by phone or on-pedal) |
| `EV ON <slot> <0/1>` | A slot was switched on or off (footswitch, hold gesture, or app) |
| `EV BYP <0/1>` | Global bypass toggled |
| `EV SWMODE <mode>` | Footswitch mode changed |
| `EV MAP <knob> <slot>:<paramidx>` | Mapping changed, including defaults applied after `FX` |
| `EV TAP <tempo_ms>` | New tempo from the footswitch, encoder or `TEMPO` |
| `EV KNOB <knob> <value>` | Knob moved; throttled to ≤ 20 events/s total, only while a phone is connected |
| `EV LINK <0/1>` | ESP32 tells the Seed3 a phone connected/disconnected (UART only) |

## Transport details

**BLE (ESP32-C3):** Nordic UART Service so that nRF Connect can be used for
testing before the app exists.
- Service UUID `6E400001-B5A3-F393-E0A9-E50E24DCCA9E`
- RX characteristic (phone writes) `6E400002-B5A3-F393-E0A9-E50E24DCCA9E`, Write / Write Without Response
- TX characteristic (phone subscribes) `6E400003-B5A3-F393-E0A9-E50E24DCCA9E`, Notify
- Advertised name `BTPedal-xxxx` where xxxx is the last 4 hex of the MAC.
- One central at a time. MTU request 128. Lines may be split across BLE
  packets; both ends must buffer until `\n`.

**UART (ESP32-C3 ⇄ Seed3):** 115200 8N1, 3.3 V logic, two wires plus ground.
Seed3 TX → ESP32 RX, Seed3 RX ← ESP32 TX. No flow control.

## Versioning

`VER?` carries semver for both boards. Breaking protocol changes bump the major
version of both firmwares and the app refuses to pair across a major mismatch.

## Conformance vectors

`protocol/vectors.json` holds request/response pairs and event lines. Firmware
(C++) and app (Swift) test suites both load it, so the two implementations are
tested against the same bytes.

## Changelog

- v1, Dec 28: initial.
- v1 revised, Dec 28 (before any implementation shipped): two effect slots with
  per-slot on/off, footswitch modes `BYPASS_TAP` and `AB`, `TEMPO`, mappings
  carry the slot. Replaces the single-effect `FX <id>`, `MAP <knob> <param>`,
  `EV BYPASS` forms.
