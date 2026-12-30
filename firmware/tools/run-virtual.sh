#!/usr/bin/env bash
# Build (if needed) and run the virtual pedal on this machine. No ARM toolchain required.
# Usage: bash firmware/tools/run-virtual.sh [extra virtual_pedal args]
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"          # firmware/
BUILD="$HERE/build/virtual"
command -v cmake >/dev/null 2>&1 || { echo "cmake missing — installing with Homebrew"; brew install cmake; }
[ -d "$HERE/seed3/lib/DaisySP" ] || bash "$HERE/tools/fetch-libs.sh"
cmake -S "$HERE/seed3/virtual" -B "$BUILD" >/dev/null
cmake --build "$BUILD" -j >/dev/null
echo "virtual_pedal ready: TCP 127.0.0.1:7331, OLED → /tmp/btpedal-oled.png  (type 'help' for pedal controls, Ctrl-C to stop)"
exec "$BUILD/virtual_pedal" --port 7331 --oled-png /tmp/btpedal-oled.png "$@"
