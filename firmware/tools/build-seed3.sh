#!/usr/bin/env bash
# Build the Seed3 firmware. Usage:
#   bash tools/build-seed3.sh            -> seed3/build/btpedal.bin
#   bash tools/build-seed3.sh blink      -> seed3/build/btpedal-blink.bin (chunk-0 prove-out)
#   bash tools/build-seed3.sh clean
# Requires arm-none-eabi-gcc on PATH and lib/ populated by tools/fetch-libs.sh
# (this script runs fetch-libs.sh automatically if lib/ is missing).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SEED="$HERE/../seed3"

if ! command -v arm-none-eabi-gcc >/dev/null; then
  echo "arm-none-eabi-gcc not found. Linux: apt install gcc-arm-none-eabi; macOS: brew install --cask gcc-arm-embedded" >&2
  exit 1
fi
if [ ! -f "$SEED/lib/libDaisy/build/libdaisy.a" ] || [ ! -f "$SEED/lib/DaisySP/DaisySP-LGPL/build/libdaisysp-lgpl.a" ]; then
  bash "$HERE/fetch-libs.sh"
fi

JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)"
case "${1:-}" in
  clean) make -C "$SEED" clean; make -C "$SEED" BLINK=1 clean; exit 0 ;;
  blink) make -C "$SEED" -j"$JOBS" BLINK=1 ;;
  *)     make -C "$SEED" -j"$JOBS" ;;
esac
echo
ls -la "$SEED"/build/*.bin
