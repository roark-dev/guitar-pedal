#!/usr/bin/env python3
"""Generate the BTPedal app icon: an original glyph (a stomp-box outline with one big
knob, an indicator dot and three radio arcs), no brand imagery. Writes an SVG plus the
PNG sizes the iOS and macOS asset catalogs need.

Usage: make_icon.py <PedalApp/Resources dir>
"""
import math
import os
import sys

from PIL import Image, ImageDraw

BG = (14, 14, 17)
AMBER = (255, 176, 0)
AMBER_DARK = (140, 97, 0)
SKY = (92, 199, 255)
WHITE = (240, 240, 240)
GREY = (60, 60, 68)

SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <rect width="1024" height="1024" rx="224" fill="#0e0e11"/>
  <rect x="232" y="268" width="560" height="560" rx="72" fill="#3c3c44"/>
  <circle cx="512" cy="508" r="190" fill="#8c6100"/>
  <circle cx="512" cy="508" r="160" fill="#ffb000"/>
  <path d="M512 508 L512 372" stroke="#0e0e11" stroke-width="40" stroke-linecap="round"/>
  <circle cx="512" cy="508" r="20" fill="#0e0e11"/>
  <circle cx="364" cy="750" r="28" fill="#5cc7ff"/>
  <circle cx="660" cy="750" r="28" fill="#5cc7ff"/>
  <g fill="none" stroke="#5cc7ff" stroke-width="34" stroke-linecap="round">
    <path d="M700 224 A 140 140 0 0 1 740 184"/>
    <path d="M744 268 A 200 200 0 0 1 800 212"/>
    <path d="M788 312 A 260 260 0 0 1 860 240"/>
  </g>
</svg>
"""


def render(size: int) -> Image.Image:
    s = 4  # supersample for smooth edges
    W = size * s
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = W / 1024

    def box(x, y, w, h, r, fill):
        d.rounded_rectangle([x * k, y * k, (x + w) * k, (y + h) * k], radius=r * k, fill=fill)

    def circle(cx, cy, r, fill):
        d.ellipse([(cx - r) * k, (cy - r) * k, (cx + r) * k, (cy + r) * k], fill=fill)

    box(0, 0, 1024, 1024, 224, BG)
    box(232, 268, 560, 560, 72, GREY)
    circle(512, 508, 190, AMBER_DARK)
    circle(512, 508, 160, AMBER)
    d.line([(512 * k, 508 * k), (512 * k, 372 * k)], fill=BG, width=int(40 * k))
    circle(512, 372, 20, BG)
    circle(512, 508, 20, BG)
    circle(364, 750, 28, SKY)
    circle(660, 750, 28, SKY)
    # radio arcs around a centre at (700, 324)
    cx, cy = 700, 324
    for r in (100, 170, 240):
        bbox = [(cx - r) * k, (cy - r) * k, (cx + r) * k, (cy + r) * k]
        d.arc(bbox, start=275, end=355, fill=SKY, width=int(34 * k))
    out = img.resize((size, size), Image.LANCZOS)
    return out


def main(resources: str):
    appicon = os.path.join(resources, "Assets.xcassets", "AppIcon.appiconset")
    os.makedirs(appicon, exist_ok=True)
    # The editable master lives next to this script, NOT in Resources/ (a synced folder:
    # anything in there would be copied into the app bundle).
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "icon.svg"), "w") as f:
        f.write(SVG)
    # iOS: a single 1024 image (Xcode 14+). macOS: the classic size set.
    images = []
    master = render(1024)
    master.convert("RGB").save(os.path.join(appicon, "ios-1024.png"))
    images.append({"filename": "ios-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"})
    for pt, scale in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]:
        px = pt * scale
        name = f"mac-{pt}x{pt}@{scale}x.png"
        (master if px == 1024 else render(px)).convert("RGB").save(os.path.join(appicon, name))
        images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{pt}x{pt}"})
    import json
    with open(os.path.join(appicon, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2)
    with open(os.path.join(resources, "Assets.xcassets", "Contents.json"), "w") as f:
        json.dump({"info": {"author": "xcode", "version": 1}}, f, indent=2)
    print(f"wrote {len(images)} icon images into {appicon}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "PedalApp/Resources")
