#!/usr/bin/env python3
"""Mirror the firmware's host DSP sources into the app's SwiftPM target.

The list of files is firmware/hostdsp/sources.txt (owned by the firmware agent). Each
file is copied to app/PedalDSP/Sources/CPedalDSP/ as follows:

    firmware/hostdsp/btp_dsp.h                              -> include/btp_dsp.h   (public)
    firmware/hostdsp/btp_dsp.cpp                            -> btp_dsp.cpp
    firmware/seed3/core/<f>                                 -> core/<f>
    firmware/seed3/lib/DaisySP/DaisySP-LGPL/Source/<p>/<f>  -> DaisySP-LGPL/Source/<p>/<f>   (LGPL-2.1 group)

plus firmware/demo-audio/dry.wav -> app/PedalDSP/Sources/PedalDSP/Resources/dry.wav.

Usage:
    sync_dsp.py <repo root>            copy (make sync-dsp)
    sync_dsp.py <repo root> --check    exit 1 if any copy differs or is missing (make check)
"""
import os
import sys

MAP = [
    ("firmware/hostdsp/btp_dsp.h", "include/btp_dsp.h"),
    ("firmware/hostdsp/", ""),
    ("firmware/seed3/core/", "core/"),
    ("firmware/seed3/lib/DaisySP/DaisySP-LGPL/Source/", "DaisySP-LGPL/Source/"),
]
EXTRA = [("firmware/demo-audio/dry.wav", "app/PedalDSP/Sources/PedalDSP/Resources/dry.wav")]
TARGET = "app/PedalDSP/Sources/CPedalDSP"


def destination(src: str) -> str:
    for prefix, dest in MAP:
        if src == prefix:
            return os.path.join(TARGET, dest)
        if prefix.endswith("/") and src.startswith(prefix):
            return os.path.join(TARGET, dest + src[len(prefix):])
    raise SystemExit(f"sync_dsp: no mapping for {src} — extend MAP in tools/sync_dsp.py")


def listed(root: str):
    with open(os.path.join(root, "firmware/hostdsp/sources.txt")) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                yield line


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    root = os.path.abspath(argv[1])
    check = "--check" in argv
    pairs = [(os.path.join(root, s), os.path.join(root, destination(s))) for s in listed(root)]
    pairs += [(os.path.join(root, s), os.path.join(root, d)) for s, d in EXTRA]
    bad = 0
    for src, dst in pairs:
        if not os.path.exists(src):
            print(f"missing in firmware: {os.path.relpath(src, root)}")
            bad += 1
            continue
        with open(src, "rb") as f:
            data = f.read()
        same = os.path.exists(dst) and open(dst, "rb").read() == data
        if check:
            if not same:
                print(f"DIFFERS: {os.path.relpath(dst, root)}  (run: make sync-dsp)")
                bad += 1
        elif not same:
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as f:
                f.write(data)
            print(f"updated {os.path.relpath(dst, root)}")
    # Stale copies that are no longer listed.
    wanted = {dst for _, dst in pairs}
    tdir = os.path.join(root, TARGET)
    for dirpath, _, files in os.walk(tdir):
        for name in files:
            p = os.path.join(dirpath, name)
            if p in wanted or name in ("module.modulemap", "LICENSE-NOTE.md"):
                continue
            print(f"{'STALE' if check else 'stale (delete by hand)'}: {os.path.relpath(p, root)}")
            if check:
                bad += 1
    if check:
        print(f"sync_dsp: {len(pairs)} files {'in sync' if not bad else 'OUT OF SYNC'}")
    else:
        print(f"sync_dsp: {len(pairs)} files mirrored")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
