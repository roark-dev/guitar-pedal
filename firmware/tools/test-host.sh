#!/usr/bin/env bash
# Build and run every host-side test (Seed3 core + ESP32 bridge core) and the
# demo renderer. One command for the orchestrator:
#   bash tools/test-host.sh
# Set BTP_BUILD_DIR if the repo lives on a noexec mount (the sandbox does):
#   BTP_BUILD_DIR=/tmp/btp-build bash tools/test-host.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FW="$HERE/.."
B="${BTP_BUILD_DIR:-$FW/seed3/tests/build}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)"

[ -d "$FW/seed3/lib/DaisySP/DaisySP-LGPL/Source" ] || bash "$HERE/fetch-libs.sh"

echo "== seed3 core tests"
cmake -S "$FW/seed3/tests" -B "$B/seed3-tests" -DCMAKE_BUILD_TYPE=RelWithDebInfo >/dev/null
cmake --build "$B/seed3-tests" -j"$JOBS" | grep -E "error|warning" || true
ctest --test-dir "$B/seed3-tests" --output-on-failure

if [ -f "$FW/esp32c3/tests/CMakeLists.txt" ]; then
  echo "== esp32c3 bridge core tests"
  cmake -S "$FW/esp32c3/tests" -B "$B/esp32-tests" >/dev/null
  cmake --build "$B/esp32-tests" -j"$JOBS" | grep -E "error|warning" || true
  ctest --test-dir "$B/esp32-tests" --output-on-failure
fi

if [ -f "$FW/seed3/demo/CMakeLists.txt" ]; then
  echo "== demo audio render"
  cmake -S "$FW/seed3/demo" -B "$B/demo" -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build "$B/demo" -j"$JOBS" | grep -E "error|warning" || true
  "$B/demo/render_demo" "$FW/demo-audio"
fi
echo "== all host tests passed"
