#!/usr/bin/env python3
"""
Regenerate Parleur app iconset from a canonical 1024×1024 drawing.

The user's source PNG was only 128×128, which produces blurry upscales
when sips scales to 1024. Instead of scaling up, we draw the simple
"text-alignment" glyph directly at 1024 using Pillow, then Lanczos-
downsample to every size the asset catalog needs. Pixel ratios are
derived from the 128 source:
  - bg color #14141A, bar color #F5F2EC, divider #69686A
  - icon corner radius ≈ 15/128 of side
  - top bar    x: 30..97   (w=67)  y: 36..47 (h=11)
  - divider    x: 22..105  (w=83)  y: 62..64 (h=3)
  - middle bar x: 30..71   (w=41)  y: 74..83 (h=9)
  - bottom bar x: 30..87   (w=57)  y: 90..99 (h=9)

Run from repo root or anywhere:
  python3 scripts/generate-icon.py
"""

from pathlib import Path
from PIL import Image, ImageDraw

REPO_MAC = Path(__file__).resolve().parents[1]
ICONSET  = REPO_MAC / "Parleur/Resources/Assets.xcassets/AppIcon.appiconset"

BG   = (20, 20, 26, 255)     # #14141A
BAR  = (245, 242, 236, 255)  # #F5F2EC
DIV  = (105, 104, 105, 255)  # sampled middle-value for divider

SIZE = 1024
SCALE = SIZE / 128.0

def px(v): return int(round(v * SCALE))

def rr(draw: ImageDraw.ImageDraw, x0, y0, x1, y1, radius, fill):
    draw.rounded_rectangle([x0, y0, x1, y1], radius=radius, fill=fill)

def draw_1024() -> Image.Image:
    im = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)

    # Icon body (dark rounded square, full canvas)
    rr(d, 0, 0, SIZE-1, SIZE-1, radius=px(15), fill=BG)

    # Top bar
    rr(d, px(30), px(36), px(97), px(47), radius=px(3), fill=BAR)

    # Divider (full-width hairline with slight rounding)
    rr(d, px(22), px(62), px(105), px(64), radius=px(1), fill=DIV)

    # Middle bar (narrowest)
    rr(d, px(30), px(74), px(71), px(83), radius=px(3), fill=BAR)

    # Bottom bar
    rr(d, px(30), px(90), px(87), px(99), radius=px(3), fill=BAR)

    return im

def main():
    master = draw_1024()

    sizes = [16, 32, 64, 128, 256, 512, 1024]
    for s in sizes:
        img = master if s == 1024 else master.resize((s, s), Image.Resampling.LANCZOS)
        out = ICONSET / f"icon_{s}.png"
        img.save(out, format="PNG", optimize=True)
        print(f"  ✓ {out.name}  ({s}×{s}, {out.stat().st_size} bytes)")

if __name__ == "__main__":
    main()
