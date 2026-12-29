# Pedal control protocol v1

One text protocol is used end to end: phone ⇄ BLE ⇄ ESP32-C3 ⇄ UART ⇄ Seed3.
The ESP32-C3 is a transparent bridge: every byte received on BLE is written to
UART and vice versa. It parses nothing except for its own `ESP` commands below.

## Framing

- ASCII, one message per line, terminated by `\n` (`\r` before it is ignored).
- Tokens separated by single spaces. Max line length 64 bytes including `\n`.
- Numbers are decimal integers unless stated. Knob/param values are 0–1000
  (a fixed-point 0.0–1.0 with three decimals), never floats.
- Names are `[A-Za-z0-9_-]{1,16}`, no spaces.
- Case-sensitive, uppercase keywords.
- Every command from the phone gets exactly one reply line starting with `OK`,
  `ERR`, or the query's own keyword. Multi-line replies end with `END`.
- Unsolicited lines from the pedal start with `EV` (event).

## Commands (phone → pedal) and replies (pedal → phone)

| Command | Reply | Meaning |
|---|---|---|
| `PING` | `PONG` | Link check |
| `VER?` | `VER seed3 <semver> esp32 <semver>` | Firmware versions (ESP32 appends its own before forwarding the reply) |
| `FXLIST` | `FXL <id> <name> <nparams>` …, `END` | Effects compiled into the firmware |
| `PARAMS <fxid>` | `PRM <idx> <name> <unit>` …, `END` | Parameters of one effect, idx from 0 |
| `FX <fxid>` | `OK FX <fxid>` | Load effect. Knob map resets to that effect's default map. |
| `FX?` | `FX <fxid> <name>` | Current effect |
| `MAP <knob> <paramidx>` | `OK MAP <knob> <paramidx>` | Assign physical knob 1–3 (or 4 if fitted) to a parameter of the current effect |
| `MAP?` | `MAPS <p1> <p2> <p3> [<p4>]` | Current assignment; `-1` = unassigned |
| `STATE?` | `ST <fxid> <bypass> <tempo_ms> <p1> <p2> <p3>` | Snapshot: bypass 0/1, tap tempo in ms (0 = none), knob map |
| `KNOBS?` | `KN <v1> <v2> <v3> [<v4>] [<exp>]` | Current knob positions 0–1000, for display only |
| `ESP?` | `ESP <semver> <rssi>` | Answered by the ESP32 itself, not forwarded |

Errors: `ERR <code> <text>` where code is `BADCMD`, `BADARG`, `NOFX`, `NOPARAM`, `BUSY`.

The phone never sets a parameter value. Values come only from the physical
knobs. This is deliberate (no soft-takeover logic).

## Events (pedal → phone, unsolicited)

| Event | When |
|---|---|
| `EV FX <fxid>` | Effect changed (by phone or on-pedal) |
| `EV MAP <knob> <paramidx>` | Mapping changed |
| `EV BYPASS <0/1>` | Footswitch 1 toggled bypass |
| `EV TAP <tempo_ms>` | Footswitch 2 set a new tempo |
| `EV KNOB <knob> <value>` | Knob moved; throttled to ≤ 20 events/s total, only sent while a phone is connected |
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
