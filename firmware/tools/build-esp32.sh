#!/usr/bin/env bash
# Compile the ESP32-C3 bridge sketch (or the prove-out images) with arduino-cli.
#   bash tools/build-esp32.sh          -> esp32c3/build/btpedal_bridge.ino.{bin,merged.bin}
#   bash tools/build-esp32.sh blink    -> esp32c3/build-blink/blink_c3.ino.{bin,merged.bin}
#   bash tools/build-esp32.sh example  -> esp32c3/build-example/NimBLE_Server.ino.merged.bin
#                                         (NimBLE-Arduino's own server example, same core,
#                                         same library, same board flags: the bisect image)
#   bash tools/build-esp32.sh maxpower -> esp32c3/build-maxpower/btpedal_bridge.ino.merged.bin
#                                         (diagnostic variant: +20 dBm (TX_DBM=n to change),
#                                         explicit ADV/SCAN_RSP payloads hex-dumped in the banner)
#   bash tools/build-esp32.sh all
# Runs tools/setup-esp32-core.sh first if the esp32 core is not installed.
# The *.merged.bin files are full 4 MB flash images (bootloader + partition
# table + app) to be written at address 0 with esptool-js or esptool.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ESP="$HERE/../esp32c3"
FQBN="esp32:esp32:esp32c3:CDCOnBoot=cdc,PartitionScheme=huge_app"

if ! command -v arduino-cli >/dev/null || ! arduino-cli core list 2>/dev/null | grep -q '^esp32:esp32'; then
  bash "$HERE/setup-esp32-core.sh"
fi

# NimBLE-Arduino is vendored (GitHub release tarball) because the Arduino
# library index host may be blocked. 2.3.8 is the minimum for arduino-esp32
# 3.3.7+: older releases never tell the core they use BLE, the core frees the
# controller memory before setup() and esp_bt_controller_init() faults in
# r_lld_env_init (NimBLE-Arduino CHANGELOG 2.3.8 "Crash on init with esp32
# devices with Arduino core 3.3.7 and later"). A wrong version already in
# lib/ is replaced.
LIBDIR="$ESP/lib"
NIMBLE_VER="${NIMBLE_VER:-2.6.1}"
have="$(sed -n 's/^version=//p' "$LIBDIR/NimBLE-Arduino/library.properties" 2>/dev/null || true)"
if [ "$have" != "$NIMBLE_VER" ]; then
  rm -rf "$LIBDIR/NimBLE-Arduino"
  mkdir -p "$LIBDIR"
  tmp="$(mktemp -d)"
  curl -sSL -o "$tmp/nimble.tar.gz" "https://github.com/h2zero/NimBLE-Arduino/archive/refs/tags/${NIMBLE_VER}.tar.gz"
  tar xzf "$tmp/nimble.tar.gz" -C "$tmp"
  mv "$tmp/NimBLE-Arduino-${NIMBLE_VER}" "$LIBDIR/NimBLE-Arduino"
  rm -rf "$tmp"
  echo "== vendored NimBLE-Arduino $NIMBLE_VER into esp32c3/lib/"
fi

filter() { grep -v "Download failed\|downloads.arduino.cc\|Error initializing instance" || true; }

build_bridge() {
  arduino-cli compile --clean --fqbn "$FQBN" --libraries "$LIBDIR" --warnings default \
    --build-property "compiler.cpp.extra_flags=-DBTPEDAL_ESP_VERSION=\"0.1.0\"" \
    --output-dir "$ESP/build" "$ESP/btpedal_bridge" 2>&1 | filter
  ls -la "$ESP"/build/*.bin
}
build_maxpower() {
  local dbm="${TX_DBM:-20}"
  arduino-cli compile --clean --fqbn "$FQBN" --libraries "$LIBDIR" --warnings default \
    --build-property "compiler.cpp.extra_flags=-DBTPEDAL_ESP_VERSION=\"0.1.0\" -DBTPEDAL_MAXPOWER=1 -DBTPEDAL_TX_DBM=$dbm" \
    --output-dir "$ESP/build-maxpower" "$ESP/btpedal_bridge" 2>&1 | filter
  ls -la "$ESP"/build-maxpower/*.bin
}
build_blink() {
  arduino-cli compile --fqbn esp32:esp32:esp32c3 --output-dir "$ESP/build-blink" "$ESP/blink_c3" 2>&1 | filter
  ls -la "$ESP"/build-blink/*.bin
}
build_example() {
  # The library's own example, copied verbatim (arduino-cli wants dir name == sketch name).
  mkdir -p "$ESP/build-example/NimBLE_Server"
  cp "$LIBDIR/NimBLE-Arduino/examples/NimBLE_Server/NimBLE_Server.ino" "$ESP/build-example/NimBLE_Server/"
  arduino-cli compile --clean --fqbn "$FQBN" --libraries "$LIBDIR" \
    --output-dir "$ESP/build-example" "$ESP/build-example/NimBLE_Server" 2>&1 | filter
  ls -la "$ESP"/build-example/*.bin
}

case "${1:-}" in
  blink)   build_blink ;;
  example) build_example ;;
  maxpower) build_maxpower ;;
  all)     build_bridge; build_blink; build_example; build_maxpower ;;
  *)       build_bridge ;;
esac
