#!/usr/bin/env bash
# One command for everything that runs on the host:
#   1. build the demo tools and regenerate protocol/primitives.json and
#      protocol/vectors.json from the firmware's own tables,
#   2. run the Seed3 core tests (param, json, graph, knobs, protocol),
#   3. run the ESP32-C3 bridge core tests,
#   4. render the demo WAVs into firmware/demo-audio (fails on clipping),
#   5. build the host DSP C library (firmware/hostdsp) with clang when
#      available (strict -std=c++17, what Xcode uses), run its tests, and
#      check render_graph reproduces demo-audio/wobbleverb.wav bit for bit,
#   6. build the virtual pedal (seed3/virtual), run its TCP scenario suite and
#      a scripted smoke session.
#   bash tools/test-host.sh
# Set BTP_BUILD_DIR if the repo lives on a noexec mount (the sandbox does):
#   BTP_BUILD_DIR=/tmp/btp-build bash tools/test-host.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FW="$HERE/.."
ROOT="$FW/.."
B="${BTP_BUILD_DIR:-$FW/seed3/tests/build}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)"

[ -d "$FW/seed3/lib/DaisySP/DaisySP-LGPL/Source" ] || bash "$HERE/fetch-libs.sh"

echo "== host tools (demo renderer, prims_dump)"
cmake -S "$FW/seed3/demo" -B "$B/demo" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$B/demo" -j"$JOBS" | grep -E "error|warning" || true

echo "== regenerate protocol/primitives.json and protocol/vectors.json"
"$B/demo/prims_dump" json "$ROOT/protocol/primitives.json"
python3 -I "$HERE/gen-vectors.py" "$B/demo/prims_dump"

echo "== seed3 core tests"
cmake -S "$FW/seed3/tests" -B "$B/seed3-tests" -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null
cmake --build "$B/seed3-tests" -j"$JOBS" | grep -E "error|warning" || true
ctest --test-dir "$B/seed3-tests" --output-on-failure

echo "== esp32c3 bridge core tests"
cmake -S "$FW/esp32c3/tests" -B "$B/esp32-tests" >/dev/null
cmake --build "$B/esp32-tests" -j"$JOBS" | grep -E "error|warning" || true
ctest --test-dir "$B/esp32-tests" --output-on-failure

echo "== demo audio render"
mkdir -p "$FW/demo-audio"
"$B/demo/render_demo" "$FW/demo-audio"

echo "== host DSP library (firmware/hostdsp)"
HOSTDSP_CC=()
if command -v clang++ >/dev/null 2>&1; then
  HOSTDSP_CC=(-DCMAKE_CXX_COMPILER=clang++ -DCMAKE_C_COMPILER=clang)
fi
cmake -S "$FW/hostdsp" -B "$B/hostdsp" -DCMAKE_BUILD_TYPE=Release "${HOSTDSP_CC[@]}" >/dev/null
cmake --build "$B/hostdsp" -j"$JOBS" | grep -E "error|warning" || true
ctest --test-dir "$B/hostdsp" --output-on-failure
"$B/demo/render_graph" "$ROOT/protocol/examples/wobbleverb.json" "$FW/demo-audio/dry.wav" "$B/hostdsp/wobbleverb-via-lib.wav"
cmp "$B/hostdsp/wobbleverb-via-lib.wav" "$FW/demo-audio/wobbleverb.wav" && echo "render_graph output is bit-identical to render_demo's wobbleverb.wav"

if [ -x "$B/demo/render_screens" ]; then
  echo "== OLED screen render"
  mkdir -p "$FW/seed3/tests/out"
  "$B/demo/render_screens" "$FW/seed3/tests/out"
fi
echo "== virtual pedal (seed3/virtual)"
cmake -S "$FW/seed3/virtual" -B "$B/virtual" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$B/virtual" -j"$JOBS" | grep -E "error|warning" || true
ctest --test-dir "$B/virtual" --output-on-failure --timeout 600
"$B/virtual/virtual_pedal" --port 0 --state-dir none --no-diag --quiet --oled-png none \
  --script "$FW/seed3/virtual/examples/smoke.txt" >/dev/null && echo "virtual_pedal scripted smoke session ok"
echo "== all host tests passed"
