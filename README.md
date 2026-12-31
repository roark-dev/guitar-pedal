# guitar-pedal

A DIY Bluetooth-controlled digital guitar pedal.

- **firmware/seed3** — Daisy Seed3 audio firmware (libDaisy + DaisySP, C++17), host-testable DSP core
- **firmware/esp32c3** — ESP32-C3 Super Mini BLE ⇄ UART bridge (Arduino)
- **app** — iPhone/Mac app (SwiftUI + CoreBluetooth): picks the effect and maps the physical knobs
- **hardware** — pin map, power budget, SPICE-verified analog front end, KiCad schematic, breadboard and perfboard guides
  - open `hardware/assembly/breadboard-steps.html` in a browser for the breadboard build one part per screen (probe diagrams, part pictures, play test)
- **enclosure** — 3D-printed enclosure (parametric model, STEP/STL exports, print notes)
- **protocol** — the one text protocol used end to end, plus conformance vectors shared by firmware and app tests
- **docs** — plan and decisions

Control model: the phone only chooses which effect is loaded and which parameter each physical knob controls. The knobs set the values. Footswitches do bypass and tap tempo on the pedal.
