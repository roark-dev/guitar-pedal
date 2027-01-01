# Building BTPedal on your Mac

You need: a Mac with **Xcode 26.6** (you have it), Homebrew, and — to run on the iPhone —
a free Apple ID signed into Xcode. Everything below is a one-time setup except the
first two commands.

## 1. Tests and project

```sh
brew install xcodegen          # once; generates the .xcodeproj from PedalApp/project.yml
cd <repo>/app
make test                      # swift test for PedalCore (~100 tests) and PedalDSP (~20)
make xcode                     # xcodegen generate && open PedalApp/BTPedal.xcodeproj
```

`make test` is the ground truth for the protocol layer: it replays every case of
`protocol/vectors.json` through the Swift parser, serializer, simulated pedal and model.

The project uses synchronized folders, so **you run `xcodegen` once**; new Swift files
under `PedalApp/Shared` appear in Xcode by themselves. Re-run `make xcode` only after
editing `project.yml`. `BTPedal.xcodeproj` is git-ignored.

## 2. Signing (free Apple ID is enough)

1. Xcode → Settings → Accounts → **+** → sign in with your Apple ID.
2. Select the project (blue icon) → target **BTPedal-macOS** → *Signing & Capabilities* →
   tick *Automatically manage signing* → Team: *Your Name (Personal Team)*.
3. Repeat for **BTPedal-iOS**. Change the bundle identifier prefix if Xcode says
   `dev.btpedal.app` is taken: edit `bundleIdPrefix` in `project.yml`, run `make xcode`.

A free account can install on your own iPhone; the build expires after **7 days** (just
run again from Xcode). Paid membership ($99/yr) is only needed for iCloud Drive sync of the
library (see §5) and for TestFlight.

## 3. Run on the Mac first (real Bluetooth, no phone needed)

Scheme **BTPedal-macOS** → ⌘R. The first scan triggers macOS's Bluetooth permission
prompt (System Settings → Privacy & Security → Bluetooth if you dismissed it). The Mac
app is sandboxed with the `com.apple.security.device.bluetooth` entitlement, which the
project generates; nothing to click.

The app starts in **simulator mode** (a software pedal). To talk to the real pedal: **Connect**
tab → the scan lists `BTPedal-xxxx` → tap it. The last pedal is remembered and reconnected
on launch.

## 4. Run on the iPhone

1. Plug in the iPhone, unlock it, trust the Mac.
2. Scheme **BTPedal-iOS**, destination *your iPhone* → ⌘R.
3. First launch: iPhone → Settings → General → VPN & Device Management → trust your
   developer certificate (free accounts only), then open the app again.
4. The Bluetooth permission prompt text is in `project.yml`
   (`NSBluetoothAlwaysUsageDescription`).

Wireless debugging: Window → Devices and Simulators → *Connect via network*.

## 5. iCloud Drive for the effect library (optional, paid account only)

The library is a folder of `*.pedalfx.json` files in Application Support. With a paid
developer account you can move it to iCloud Drive so phone and Mac share it:

1. Create `PedalApp/Resources/iCloud.entitlements` containing an
   `com.apple.developer.icloud-container-identifiers` array with
   `iCloud.<your bundle id>` and `com.apple.developer.ubiquity-container-identifiers` with
   the same value (Xcode → target → Signing & Capabilities → **+ iCloud** → *iCloud
   Documents* writes exactly this file; then move it to that path).
2. In `project.yml` uncomment `CODE_SIGN_ENTITLEMENTS: Resources/iCloud.entitlements` for
   the iOS target and add the same key to the macOS target; `make xcode`.
3. In the app: Settings → *Sync library with iCloud Drive*. Without the entitlement the
   toggle explains why it cannot turn on and the library stays local — nothing breaks.

## 6. The AI composer (Apple Intelligence) — test it on the Mac first

The **Compose** tab talks to Apple's on-device language model through the
`FoundationModels` framework. It runs entirely on the machine; there is no cloud backend
and no API key anywhere in this version. Requirements: **macOS 26 on Apple Silicon** (or
iOS 26 on an iPhone 15 Pro or newer) with **Apple Intelligence turned on and its model
downloaded**. The sandboxed macOS app needs no extra entitlement for it (checked: the
framework is available to sandboxed apps; only Bluetooth and audio input need entitlements).

1. **System Settings → Apple Intelligence & Siri → turn on Apple Intelligence.** The first
   time, macOS downloads the model in the background (a few GB; keep power and Wi-Fi).
2. Run **BTPedal-macOS** (⌘R). Open **Settings → AI composer**. The section always tells
   you what is happening:
   - *In use: On-device (Apple Intelligence)* and "On-device model: ready" — done.
   - "Apple Intelligence is off" — do step 1, then come back to the app (it re-checks
     when it becomes active) or press **Check again**.
   - "model downloading" — wait; press **Check again** every few minutes.
   - "device not eligible" / "needs iOS 26 / macOS 26" — this machine cannot run it; the
     composer uses canned answers.
3. **Model preference** (same section): **Auto** (default) uses the on-device model
   whenever it is available — in simulator mode too — and canned answers otherwise;
   **On-device** never falls back (composing explains the reason instead);
   **Canned** forces the offline recipes (handy for demos). The Compose tab's header
   shows the same status line, so you always know which model answered.
4. Open **Compose**, type "a slow chorus into a dark hall", wait for the proposal card,
   then **Try on pedal** (works against the simulator too — it uploads to id 115 and loads
   it into the slot chosen in Settings), **Save** to the Library, or ask for changes
   ("darker", "more wobble") and watch the parameter diff.

If `FoundationModelsBackend.swift` fails to compile with your SDK, add `BTPEDAL_NO_FM` to
`SWIFT_ACTIVE_COMPILATION_CONDITIONS` in `project.yml` (`make xcode`) and run tests with
`swift test --package-path PedalCore -Xswiftc -DBTPEDAL_NO_FM`; Settings then says
"not in this build".

## 7. Hear effects on the Mac (Audition)

No pedal needed. Library → an effect → **Audition on this device** → **Play**: the demo
guitar clip loops through the firmware's DSP and comes out of the Mac's speakers. The
same card sits on the Effects list (ear button on each built-in) and behind **Hear it**
in the composer.

- **Dry / Effect** switches the local engine's bypass while it plays (the pedal's own
  5 ms crossfade, no click). **Loop** repeats the clip with half a second of silence
  between passes; **Play once** plays it once and lets the tail ring out; **A/B: dry,
  then effect** plays the clip dry, 0.5 s of silence, then with the effect, and stops —
  the composer's *Hear it* starts with that automatically.
- **Live input**: pick *Live input* → macOS asks for microphone access (the app's
  sandbox has the audio-input entitlement; the prompt text is in `project.yml`). Choose
  your guitar interface as the default input in System Settings → Sound → Input first.
  If you declined once: System Settings → Privacy & Security → Microphone → BTPedal.
- **Latency** is the device's I/O buffer (~5–10 ms on the Mac); the engine runs at the
  output device's sample rate and resamples the input if the interface runs at another.
- **Knobs** on the card drive only the local engine (label says so). The pedal's own
  knobs are never set by the app — Ben's rule.
- **Expression pedal (local)**: below the four knobs, switch *Expression pedal* on, pick
  the parameter it drives (any of the effect's params — the wah's *Sweep*, EQ's
  *MidFreq*, Comp's *Attack*) and drag heel→toe. Same code path as the firmware's knob 5.
- The engine's *cost / budget* line comes from the firmware's own parser
  (`btp_engine_graph_cost`); the app's validator estimate is shown next to it and should
  match — if not, that is a bug worth reporting.

## 8. Talk to the real firmware without hardware: the virtual pedal

`firmware/seed3/virtual/virtual_pedal` is the real firmware core (protocol, slots, knob
mapper, UI) plus the real ESP32 bridge logic, running as a program and listening on
**TCP 127.0.0.1:7331**. The bytes on that socket are exactly what Bluetooth carries, so
the app talks to it with the same session code — only the transport differs.

```sh
cd <repo>
cmake -S firmware/seed3/virtual -B build/virtual && cmake --build build/virtual
./build/virtual/virtual_pedal            # prints "[virtual] listening on 127.0.0.1:7331 …"
#   type `help` in its terminal for knobs/footswitches/encoder commands; --help for options
```

Then in the app: **Settings → Connection → Link: Virtual pedal** (or the *Connect to the
virtual pedal* card on the Connect screen). The status bar shows the link coming up; the
**Console** stamps every line with `TCP` so you can watch the firmware answer. While
`virtual_pedal` is not running the app shows "cannot reach 127.0.0.1:7331 — nothing is
listening" and retries with back-off; **Retry now** in the status bar skips the wait.
One client at a time, like BLE: a second app instance is told "the virtual pedal already
has a client".

Host/port are editable in the same Settings section (a Mac on the same network, for the
iPhone later). The macOS app has the `network.client` sandbox entitlement for this; the
iOS-on-Mac build needs nothing extra (iOS apps on Mac get outgoing network access).
Firmware-side details (stdin commands, OLED PNG, state dir, `--wav` input, `--notify-split`)
are in `firmware/seed3/virtual/README.md` once it lands; `virtual_pedal --help` lists them.

## 9. Troubleshooting

| Symptom | Fix |
|---|---|
| `xcodegen: command not found` | `brew install xcodegen` (2.49 or newer: synced folders) |
| "No signing certificate" | §2; make sure a Team is selected for *both* targets |
| Scan finds nothing | Bluetooth permission (§3), pedal powered and advertising `BTPedal-…`, toggle *Show all devices* on Connect to see unnamed devices |
| Connected but "Bridge only" banner | ESP32 answers, Seed3 does not: UART wiring/baud; see TESTING-WITH-ESP32.md |
| "Pedal firmware x.y.z speaks a different protocol" | the Seed3 reports a protocol major the app does not know (app: 1.x); the app disconnects on purpose — update whichever side is behind |
| Compose shows "Canned answers — …" | Settings → AI composer tells you why; usually Apple Intelligence is off or still downloading (§6) |
| Virtual pedal: "cannot reach 127.0.0.1:7331 — nothing is listening" | start `virtual_pedal` (§8), then Retry now; check its port with `--port` if you changed it |
| Virtual pedal: "already has a client" | another app instance (or a terminal client) holds the socket; close it |
| Audition: Play does nothing / "no device" | pick an output device in System Settings → Sound; the engine restarts itself when the device changes |
| Audition: live input silent | microphone permission (§7) and the right default input device; the input meter on the card should move |
| Tests skipped "no vectors" | they should not: copies ship in the test bundle; run `make sync-protocol` if you moved `protocol/` |
