#!/usr/bin/env bash
# Install arduino-cli + the espressif ESP32 Arduino core, ESP32-C3 only.
#
# Why this is not just `arduino-cli core install esp32:esp32`:
#   * The official index host (espressif.github.io) is blocked in the build
#     sandbox, but the SAME file is attached to every arduino-esp32 GitHub
#     release, and every tool it references lives on github.com too.
#   * The full core pulls ~1 GB of toolchains for nine chip families. We only
#     need the RISC-V toolchain and the C3 SDK libs, so we trim the platform's
#     toolsDependencies in a local copy of the index before installing.
#
# Usage:  tools/setup-esp32-core.sh            (idempotent)
# Env:    ESP32_CORE_VERSION  (default pinned below)
#         ARDUINO_CLI_VERSION (default pinned below)
#         HTTPS_PROXY         honoured via arduino-cli's network.proxy setting
set -euo pipefail

ESP32_CORE_VERSION="${ESP32_CORE_VERSION:-3.3.13}"
ARDUINO_CLI_VERSION="${ARDUINO_CLI_VERSION:-1.6.1}"
WORK="${ESP32_SETUP_WORK:-$HOME/.cache/bt-pedal-esp32}"
IDX_DIR="$WORK/index"
mkdir -p "$IDX_DIR"

# 1. arduino-cli from the GitHub release tarball (brew users: `brew install arduino-cli`).
if ! command -v arduino-cli >/dev/null 2>&1; then
  os="$(uname -s)"; arch="$(uname -m)"
  case "$os-$arch" in
    Linux-x86_64)  asset="Linux_64bit" ;;
    Linux-aarch64) asset="Linux_ARM64" ;;
    Darwin-arm64)  asset="macOS_ARM64" ;;
    Darwin-x86_64) asset="macOS_64bit" ;;
    *) echo "unsupported host $os-$arch; install arduino-cli manually" >&2; exit 1 ;;
  esac
  mkdir -p "$WORK/cli"
  curl -sSL -o "$WORK/cli/cli.tar.gz" \
    "https://github.com/arduino/arduino-cli/releases/download/v${ARDUINO_CLI_VERSION}/arduino-cli_${ARDUINO_CLI_VERSION}_${asset}.tar.gz"
  tar -xzf "$WORK/cli/cli.tar.gz" -C "$WORK/cli"
  install -m 0755 "$WORK/cli/arduino-cli" /usr/local/bin/arduino-cli 2>/dev/null \
    || { mkdir -p "$HOME/bin"; install -m 0755 "$WORK/cli/arduino-cli" "$HOME/bin/arduino-cli"; export PATH="$HOME/bin:$PATH"; }
fi
arduino-cli version

# 2. Config: proxy (if any) and a local file:// board index.
arduino-cli config init --overwrite >/dev/null
if [ -n "${HTTPS_PROXY:-}" ]; then arduino-cli config set network.proxy "$HTTPS_PROXY"; fi

FULL_IDX="$IDX_DIR/package_esp32_index.full.json"
TRIM_IDX="$IDX_DIR/package_esp32_index.json"   # name must match what arduino-cli expects
if [ ! -s "$FULL_IDX" ]; then
  curl -sSL -o "$FULL_IDX" \
    "https://github.com/espressif/arduino-esp32/releases/download/${ESP32_CORE_VERSION}/package_esp32_index.json"
fi

# 3. Trim to the ESP32-C3 tool set. Tools kept: esp-rv32 (RISC-V gcc), esptool_py,
#    esp32c3-libs (SDK), mkspiffs/mklittlefs (platform.txt references them),
#    openocd/gdb are tiny but unneeded for compile -> dropped.
python3 - "$FULL_IDX" "$TRIM_IDX" "$ESP32_CORE_VERSION" <<'PY'
import json, sys
src, dst, ver = sys.argv[1:4]
d = json.load(open(src))
keep_tools = {"esp-rv32", "esptool_py", "esp32c3-libs", "mkspiffs", "mklittlefs"}
for p in d["packages"]:
    if p["name"] != "esp32":
        continue
    p["platforms"] = [pl for pl in p["platforms"] if pl["version"] == ver]
    if not p["platforms"]:
        sys.exit(f"core version {ver} not in index")
    pl = p["platforms"][0]
    pl["toolsDependencies"] = [t for t in pl["toolsDependencies"] if t["name"] in keep_tools]
    wanted = {(t["name"], t["version"]) for t in pl["toolsDependencies"]}
    p["tools"] = [t for t in p["tools"] if (t["name"], t["version"]) in wanted]
    print("kept tools:", sorted(wanted))
json.dump(d, open(dst, "w"))
PY

arduino-cli config set board_manager.additional_urls "file://$TRIM_IDX"

# 4. "builtin" tools (ctags is required to preprocess .ino files; the discovery
#    tools only silence "Error initializing instance" noise). arduino-cli normally
#    fetches these from downloads.arduino.cc, which may be blocked; the identical
#    binaries are release assets of the arduino/* repos. arduino-cli accepts any
#    tool it finds already unpacked under packages/builtin/tools/<name>/<ver>/.
DATA_DIR="$(arduino-cli config get directories.data)"
BUILTIN="$DATA_DIR/packages/builtin/tools"
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64)  ct="x86_64-pc-linux-gnu"; go="Linux_64bit" ;;
  Linux-aarch64) ct="aarch64-linux-gnu";   go="Linux_ARM64" ;;
  Darwin-arm64)  ct="arm64-apple-darwin";  go="macOS_ARM64" ;;
  Darwin-x86_64) ct="x86_64-apple-darwin"; go="macOS_64bit" ;;
esac
fetch_builtin() { # name version url strip
  local name="$1" ver="$2" url="$3" strip="${4:-0}" dst="$BUILTIN/$1/$2"
  [ -e "$dst/$name" ] && return 0
  mkdir -p "$dst" "$WORK/builtin"
  local f="$WORK/builtin/$(basename "$url")"
  [ -s "$f" ] || curl -sSL -o "$f" "$url"
  case "$f" in
    *.tar.bz2) tar xjf "$f" -C "$dst" --strip-components="$strip" ;;
    *)         tar xzf "$f" -C "$dst" --strip-components="$strip" ;;
  esac
}
fetch_builtin ctags 5.8-arduino11 "https://github.com/arduino/ctags/releases/download/5.8-arduino11/ctags-5.8-arduino11-${ct}.tar.bz2" 0
fetch_builtin serial-discovery 1.4.1 "https://github.com/arduino/serial-discovery/releases/download/v1.4.1/serial-discovery_v1.4.1_${go}.tar.gz" 1
fetch_builtin mdns-discovery 1.0.9 "https://github.com/arduino/mdns-discovery/releases/download/v1.0.9/mdns-discovery_v1.0.9_${go}.tar.gz" 1
fetch_builtin serial-monitor 0.15.0 "https://github.com/arduino/serial-monitor/releases/download/v0.15.0/serial-monitor_v0.15.0_${go}.tar.gz" 1

# update-index will also try downloads.arduino.cc for the main index; that host may be
# blocked, which only costs a warning because we never install anything from it.
arduino-cli core update-index 2>&1 | grep -v "Download failed\|Error initializing" || true
arduino-cli core install "esp32:esp32@${ESP32_CORE_VERSION}" 2>&1 | grep -v "Download failed\|Error initializing" || true
arduino-cli core list 2>/dev/null
