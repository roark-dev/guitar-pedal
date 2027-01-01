# The scripted demo

Settings → Diagnostics → **Run scripted demo (simulator)**. It switches the app to the
simulator (a software ESP32 + Seed3), then drives the whole protocol while you watch
**Home**. Each step shows as a toast; the Console tab shows the wire traffic.
The same script runs in the unit tests (`SessionTests.testScriptedDemoRuns`), so "the demo
works" is checked by `make test`, not by hand.

| # | Step (toast) | On the wire | What to look at on Home |
|---|---|---|---|
| 1 | Connecting to the simulator… | `PING`→`PONG`, `ESP?`, `VER?`, `FXLIST`, `STATE?`, `KNOBS?`, `EXP?`, `PARAMS 1` | status bar turns green; A = Delay (on), B = empty; four tiles at 50 % |
| 2 | Listing effects | (from step 1) | "Pedal has 10 effects: None, Delay, Tremolo, Reverb, Overdrive, Chorus, Phaser, EQ, Comp, Boost" (the count comes from `FXLIST`, nothing is hard-coded) |
| 3 | Loading Tremolo into A first… | `FX 0 2` → `OK FX 0 2`, `EV FX 0 2`, `EV MAP 1 0:0` … `EV MAP 4 0:3`, then `PARAMS 2`, `MAP?`, `KNOBS?` | A card says Tremolo; tiles relabel to A Rate / Depth / Shape / Level |
| 4 | Loading Delay into A (FX 0 1)… | `FX 0 1` … | A = Delay; tiles A Time / Feedback / Mix / Tone with values in ms / % |
| 5 | Loading Reverb into B… | `FX 1 3` → `EV FX 1 3`, `EV MAP 1 0:0`, `EV MAP 2 0:1`, `EV MAP 3 0:2`, `EV MAP 4 1:0` | B card = Reverb; knob 4 tile turns lilac: "B Size" |
| 6 | Mapping knob 2 → A Feedback | `MAP 2 0 2` → `OK MAP 2 0:2`, `EV MAP 2 0:2`; then `MAP 2 0 1` → … `0:1` | tile 2 flips to A Mix, then back to A Feedback |
| 7 | Turning knobs on the pedal | `EV KNOB 2 800`, `EV KNOB 1 120` | tile 2 → 80 % (≈ 76 %), tile 1 → 12 % (≈ 35 ms, log curve) |
| 8 | Plugging in an expression pedal (v1.1) | `EV EXP 1`; `MAP 5 0 2` → `OK MAP 5 0:2`, `EV MAP 5 0:2`; `EV KNOB 5 900`; `MAP 5 -` → `EV MAP 5 -`; `EV EXP 0` | a fifth **EXP** tile appears (A Mix), sweeps to 90 %, then disappears again; Mapping shows the *Expression pedal* row only while plugged |
| 9 | Left footswitch: bypass | `EV BYP 1` | Bypass pill lights; slot cards dim |
| 10 | Right footswitch: tap tempo | `EV TAP 500` | tempo 500 ms / 120 BPM |
| 11 | Switching footswitch mode to A/B | `SWMODE AB` → `OK SWMODE AB`, `EV SWMODE AB`, `EV BYP 0`; `EV ON 1 0` (right switch); `SWMODE BYPASS_TAP` | Bypass pill disabled in AB, B toggles off, mode returns |
| — | Demo complete | knob drift continues (`EV KNOB`) | tiles keep moving slightly |

Notes

- The demo parks any knob maps you saved in Mapping and restores them afterwards, so the
  firmware's default map is what you see after each effect change.
- Everything the demo does from the app side is a real command through the real session;
  the only "cheats" are the simulated footswitch/knob actions (`MockTransport.simulate`).
- The simulator reproduces every case in `protocol/vectors.json` — including the error
  texts — so you can also poke it from the Console: try `FX 0 1` twice quickly
  (`ERR BUSY slot-switching`), `BYP 1` in AB mode, `TEMPO 50`, `MAP 6 0 0`
  (`ERR MAP knob-must-be-1-to-5`), `EXP?`, or an `UPLOAD` by hand.
