# Testing the app against the real ESP32 bridge

Three stages, each one proving one more link in phone ⇄ BLE ⇄ ESP32-C3 ⇄ UART ⇄ Seed3.
You can stop at any stage and still learn something useful.

## Stage 0 — no hardware: the simulator

Run the app (Mac or iPhone). It starts in simulator mode: `MockTransport` is a software
ESP32 + Seed3 that reproduces every case in `protocol/vectors.json`, splits lines across
BLE-sized packets (MTU 23 by default) and drifts the knobs. Settings → Diagnostics →
*Run scripted demo* walks through the whole protocol ([DEMO.md](DEMO.md)). The **Console**
tab shows every line in both directions; this is what you will compare the real pedal
against.

## Stage 1 — ESP32 alone, UART in loopback

Prove the Bluetooth link and the bridge without a Seed3.

1. On the ESP32-C3 board, join **UART TX to UART RX** with a jumper (the pins the bridge
   firmware uses for the Seed3 link). Everything the phone sends now comes straight back.
2. Power the board; it advertises `BTPedal-xxxx`.
3. In the app: **Connect** tab → the pedal appears with its RSSI → tap it. The app sends
   `PING` three times. In loopback the *echo* `PING` comes back instead of `PONG`, so the
   handshake reports **Bridge only** on Home (that is correct: "the ESP32 answers, the
   Seed3 does not"). `ESP?` is answered by the bridge itself, so Settings → Versions shows
   the ESP32 version and the link RSSI bar fills.
4. **Console** tab → type any line (e.g. `HELLO`) → it comes back unchanged. Type a line of
   70 characters: the app refuses to send it (64-byte limit) — the protocol limit is
   enforced before the radio.
5. Send `VER?`: the bridge may append ` esp32 <semver>` to the echoed line, which the app
   logs as a malformed `VER` (fine — it is loopback).

What this proves: scanning, connecting, NUS discovery, MTU, chunked writes, notification
reassembly across packets, the console, RSSI polling, disconnect/reconnect (power-cycle
the board and watch the status bar count down to the next attempt).

## Stage 2 — ESP32 + Seed3

Remove the jumper, wire Seed3 TX → ESP32 RX, Seed3 RX ← ESP32 TX, common ground,
115200 8N1. Connect from the app.

Expected handshake in the Console (`→` sent, `←` received):

```
→ PING                ← PONG
→ ESP?                ← ESP 0.1.0 -58
→ VER?                ← VER seed3 0.1.0 esp32 0.1.0
→ FXLIST              ← FXL 0 None 0 0 … FXL 5 Chorus 3 1 … END
→ STATE?              ← ST 1 1 0 1 0 BYPASS_TAP 0 0:0 0:1 0:2 0:3
→ KNOBS?              ← KN 500 500 500 500 0
→ PARAMS 1            ← PRM 0 Time ms 20 2000 log … END
```

Then try, in this order, watching Home update only when the pedal confirms:

| Do | Expect on the wire | Expect on screen |
|---|---|---|
| Turn a knob | `EV KNOB <n> <v>` | that knob's tile moves; value shown in real units |
| Press left footswitch | `EV BYP 1` | Bypass pill lights, slot cards dim |
| Tap right footswitch twice | `EV TAP <ms>` | tempo updates (ms and BPM) |
| Effects → slot B → Reverb | `FX 1 3` → `OK FX 1 3`, `EV FX 1 3`, `EV MAP ×4` | B card shows Reverb; knob 4 now "B Size" |
| Mapping → knob 2 → B Decay | `MAP 2 1 1` → `OK MAP 2 1:1`, `EV MAP 2 1:1` | row and tile update |
| Mapping → knob 3 → Unassigned | `MAP 3 -` → `OK MAP 3 -` | tile says Unassigned |
| Plug an expression pedal into the jack (v1.1) | `EV EXP 1`, then `EV KNOB 5 <v>` as you rock it | Mapping grows an *Expression pedal* row (unassigned); Home shows an EXP tile |
| Mapping → Expression pedal → A Mix | `MAP 5 0 2` → `OK MAP 5 0:2`, `EV MAP 5 0:2`; `MAP?` now has a 5th token | EXP tile says A Mix and follows the pedal |
| Mapping → *Save this map* | nothing (stored in the app) | bookmark filled |
| Effects → slot A → Tremolo | `FX 0 2` … `EV MAP ×4` (default), then the app re-sends `MAP …` for the saved map | knobs return to what you saved |
| Settings → footswitch mode AB | `SWMODE AB` → `OK SWMODE AB`, `EV SWMODE AB` (+ `EV BYP 0` if bypassed) | Bypass pill disabled, switches toggle slots |
| Library → Wobble Verb → *Upload as 100* | `UPLOAD 100 WobbleVerb <bytes> <crc>`, `DATA …`×n, `COMMIT` → `OK COMMIT 100 58` | progress bar; effect appears in Effects list as custom |
| Pull the Seed3's power | nothing arrives | commands time out after 2 s with a toast; Home shows the last known state greyed |

## nRF Connect (phone) as a second opinion

If the app and the pedal disagree, use nRF Connect (iOS/Android) to talk to the bridge
by hand: connect, open the Nordic UART Service, enable notifications on
`6E400003-…`, write text to `6E400002-…` **with a trailing newline** (`\n`). Note: the app
cannot connect while nRF Connect holds the link (one central at a time); disconnect in
nRF Connect first.

## Reading the Console

- `→` lines are sent by the app, `←` received. Timestamps are local time.
- `ERR <CODE> <one-token-reason>` lines are shown as toasts with a plain explanation; the
  raw line stays in the Console.
- Settings → *Poll bridge RSSI* adds an `ESP?` every 10 s; turn it off when comparing
  transcripts.
- Long-press any Console line to copy it; the share button exports the whole transcript.

## Things that look like bugs but are not

- **Both slots are reported on after power-up** (`ST 1 1 0 1 …`): A = Delay on, B = empty
  but "on". Loading an effect into B does not switch it on or off; `ON 1 0` does.
- **Loading an effect resets the knob map** to the firmware's default; that is why
  Mapping has *Save this map* — the app re-sends your map after every effect change.
- **`EV MAP` arrives four times after every `FX`**, even for knobs that did not change.
- **`MAPS` has four tokens** (one per pot) **plus a fifth only while the expression
  pedal (knob 5) is assigned** — firmware v1.1. A three-knob build sends three; the app
  learns the pot count from `KNOBS?` (pots, then the expression value) and shows that
  many tiles. The *Expression pedal* row in Mapping, and the EXP tile on Home, appear
  only after `EV EXP 1` / `EXP <1 …>`; the firmware's default map never assigns knob 5.
- **A second `FX` into the same slot within the swap window** answers `ERR BUSY
  slot-switching`; the app shows "Pedal is still switching, try again".
