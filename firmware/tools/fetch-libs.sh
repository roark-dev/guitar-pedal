#!/usr/bin/env bash
# Clone libDaisy and DaisySP (plus the DaisySP-LGPL sub-library that holds
# ReverbSc) at pinned commits into firmware/seed3/lib/, then build both static
# libraries. Idempotent: re-running checks out the pinned commit again.
#
# Pinned commits (2026-12-28; still upstream master on 2026-12-31):
#   libDaisy  v9.0.0-13-gd74d16d4  — v9.0.0 is the first release that detects the
#             Seed3 (PH6 strap) and drives its codec; verified on Ben's Seed3.
#   (the GitHub org moved from electro-smith to daisyaudio; old URLs redirect)
#   DaisySP   V1.0.0-30-g2c72eaf
#   DaisySP-LGPL c89d380           — ReverbSc lives here since DaisySP 1.0
#
# Why github.com and not www.github.com: DaisySP's .gitmodules points the LGPL
# submodule at www.github.com, which some proxies refuse; the bare host serves
# the same repo.
set -euo pipefail

LIBDAISY_COMMIT="${LIBDAISY_COMMIT:-d74d16d43e4b3079725552ea9bbabc0114292ce7}"
DAISYSP_COMMIT="${DAISYSP_COMMIT:-2c72eaf9eac5fc0dca1919d65d606da907832618}"
DAISYSP_LGPL_COMMIT="${DAISYSP_LGPL_COMMIT:-c89d380c62620d6fee9105c5035e081c9b7ea843}"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB="$HERE/../seed3/lib"
mkdir -p "$LIB"
export GIT_TERMINAL_PROMPT=0

clone_at() { # url dir commit
  local url="$1" dir="$2" commit="$3"
  if [ ! -d "$dir/.git" ]; then
    git clone --quiet "$url" "$dir"
  fi
  git -C "$dir" fetch --quiet origin "$commit" 2>/dev/null || git -C "$dir" fetch --quiet origin
  git -C "$dir" checkout --quiet "$commit"
}

clone_at https://github.com/daisyaudio/libDaisy.git "$LIB/libDaisy" "$LIBDAISY_COMMIT"
# Only the submodules the firmware build needs (skips googletest and CMSIS-DSP).
git -C "$LIB/libDaisy" submodule update --init --depth 1 \
  Drivers/CMSIS_5 Drivers/CMSIS-Device/ST/STM32H7xx \
  Drivers/STM32H7xx_HAL_Driver Middlewares/ST/STM32_USB_Device_Library

clone_at https://github.com/daisyaudio/DaisySP.git "$LIB/DaisySP" "$DAISYSP_COMMIT"
git -C "$LIB/DaisySP" config submodule.DaisySP-LGPL.url https://github.com/daisyaudio/DaisySP-LGPL
clone_at https://github.com/daisyaudio/DaisySP-LGPL.git "$LIB/DaisySP/DaisySP-LGPL" "$DAISYSP_LGPL_COMMIT"

JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)"
if command -v arm-none-eabi-gcc >/dev/null 2>&1; then
  echo "== building libDaisy"
  make -C "$LIB/libDaisy" -j"$JOBS" >/dev/null
  echo "== building DaisySP (+LGPL)"
  make -C "$LIB/DaisySP" -j"$JOBS" >/dev/null
  ls -la "$LIB/libDaisy/build/libdaisy.a" "$LIB/DaisySP/build/libdaisysp.a" "$LIB/DaisySP/DaisySP-LGPL/build/libdaisysp-lgpl.a" 2>/dev/null || true
else
  echo "== arm-none-eabi-gcc not found: sources fetched, ARM library builds skipped (enough for the host tools, hostdsp and the virtual pedal)"
fi
echo "done"
