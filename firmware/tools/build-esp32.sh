#!/usr/bin/env bash
# Compile the ESP32-C3 bridge sketch (or the chunk-0 blink) with arduino-cli.
#   bash tools/build-esp32.sh          -> esp32c3/build/btpedal_bridge.ino.bin
#   bash tools/build-esp32.sh blink    -> esp32c3/build-blink/blink_c3.ino.bin
# Runs tools/setup-esp32-core.sh first if the esp32 core is not installed.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ESP="$HERE/../esp32c3"
FQBN="esp32:esp32:esp32c3:CDCOnBoot=cdc,PartitionScheme=huge_app"

if ! command -v arduino-cli >/dev/null || ! arduino-cli core list 2>/dev/null | grep -q '^esp32:esp32'; then
  bash "$HERE/setup-esp32-core.sh"
fi

# NimBLE-Arduino is vendored by setup (GitHub release zip) because the Arduino
# library index host may be blocked; see fetch_nimble below.
LIBDIR="$ESP/lib"
NIMBLE_VER="${NIMBLE_VER:-2.3.6}"
if [ ! -d "$LIBDIR/NimBLE-Arduino" ]; then
  mkdir -p "$LIBDIR"
  tmp="$(mktemp -d)"
  curl -sSL -o "$tmp/nimble.tar.gz" "https://github.com/h2zero/NimBLE-Arduino/archive/refs/tags/${NIMBLE_VER}.tar.gz"
  tar xzf "$tmp/nimble.tar.gz" -C "$tmp"
  mv "$tmp/NimBLE-Arduino-${NIMBLE_VER}" "$LIBDIR/NimBLE-Arduino"
  rm -rf "$tmp"
fi

filter() { grep -v "Download failed\|downloads.arduino.cc\|Error initializing instance" || true; }

case "${1:-}" in
  blink)
    arduino-cli compile --fqbn esp32:esp32:esp32c3 --output-dir "$ESP/build-blink" "$ESP/blink_c3" 2>&1 | filter
    ls -la "$ESP"/build-blink/*.bin ;;
  *)
    arduino-cli compile --fqbn "$FQBN" --libraries "$LIBDIR" \
      --build-property "compiler.cpp.extra_flags=-DBTPEDAL_ESP_VERSION=\"0.1.0\"" \
      --output-dir "$ESP/build" "$ESP/btpedal_bridge" 2>&1 | filter
    ls -la "$ESP"/build/*.bin ;;
esac
