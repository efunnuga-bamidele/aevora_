#!/usr/bin/env python3
"""Make the Novrin Glass wallpapers from design/glass-tokens.json (R39). Original Novrin artwork.

Each colour style gets a still wallpaper: the deep backdrop gradient (165deg, b1 at 0 %, b2 at 48 %,
b3 at 100 %), a soft glow of glowLeft at the top left (55 %), a glow of glowRight at the bottom
right (30 %) and a faint third glow of the accent g1. The smooth field is worked out in floating
point at a low resolution, scaled up in floating point, then an 8x8 ordered (Bayer) dither is
added before rounding to 8 bits, so the deep gradients show no bands. No randomness: the output
is the same on every run.

The styles are dark only, so each package ships contents/images/ alone (Plasma uses it whatever
the colour scheme). Sizes: SIZES below.

Usage: make-glass-wallpapers.py <glass-tokens.json> <artwork/wallpapers dir>   (needs Pillow)
"""
import json
import math
import struct
import sys
from pathlib import Path

from PIL import Image, ImageMath

SIZES = ((3840, 2160),)
FIELD = (640, 360)  # resolution of the floating-point field before it is scaled up
BAYER8 = [
    [0, 32, 8, 40, 2, 34, 10, 42], [48, 16, 56, 24, 50, 18, 58, 26],
    [12, 44, 4, 36, 14, 46, 6, 38], [60, 28, 52, 20, 62, 30, 54, 22],
    [3, 35, 11, 43, 1, 33, 9, 41], [51, 19, 59, 27, 49, 17, 57, 25],
    [15, 47, 7, 39, 13, 45, 5, 37], [63, 31, 55, 23, 61, 29, 53, 21],
]


def rgb(c):
    h = c.lstrip("#")
    return [int(h[i:i + 2], 16) for i in (0, 2, 4)]


def glows(style, tokens):
    g = tokens["gradients"]
    # (centre x, centre y as fractions of the image, radius as a fraction of its height, colour, alpha)
    return [
        (0.16, 0.12, 0.85, rgb(style["glowLeft"]), g["glowLeftAlpha"]),
        (0.88, 0.92, 0.80, rgb(style["glowRight"]), g["glowRightAlpha"]),
        (0.62, 0.30, 0.45, rgb(style["accent"][0]), 0.10),
    ]


def field(style, tokens, w, h):
    """Three lists of floats (0..255), one per channel, w x h, row by row."""
    stops = list(zip(tokens["gradients"]["backdrop"]["stops"], (rgb(c) for c in style["backdrop"])))
    a = math.radians(tokens["gradients"]["backdrop"]["angleDeg"])
    dx, dy = math.sin(a), -math.cos(a)                 # CSS angle: 0deg points up, 90deg right
    length = abs(w * dx) + abs(h * dy)
    lights = glows(style, tokens)
    out = ([], [], [])
    for y in range(h):
        py = y + 0.5
        for x in range(w):
            px = x + 0.5
            t = min(1.0, max(0.0, ((px - w / 2) * dx + (py - h / 2) * dy) / length + 0.5))
            for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
                if t <= t1:
                    k = (t - t0) / (t1 - t0)
                    col = [u + (v - u) * k for u, v in zip(c0, c1)]
                    break
            for cx, cy, r, gc, alpha in lights:
                d2 = ((px - cx * w) ** 2 + (py - cy * h) ** 2) / (r * h) ** 2
                k = alpha * math.exp(-2.6 * d2)
                col = [u + (v - u) * k for u, v in zip(col, gc)]
            for i in range(3):
                out[i].append(col[i])
    return out


def dither(size):
    w, h = size
    tile = Image.frombytes("F", (8, 8), struct.pack("<64f", *((v + 0.5) / 64 - 0.5 for row in BAYER8 for v in row)))
    strip = Image.new("F", (w, 8))
    for x in range(0, w, 8):
        strip.paste(tile, (x, 0))
    full = Image.new("F", (w, h))
    for y in range(0, h, 8):
        full.paste(strip, (0, y))
    return full


def render(style, tokens, size):
    fw, fh = FIELD
    noise = dither(size)
    bands = []
    for channel in field(style, tokens, fw, fh):
        small = Image.frombytes("F", (fw, fh), struct.pack(f"<{fw * fh}f", *channel))
        big = small.resize(size, Image.Resampling.BICUBIC)
        mixed = ImageMath.lambda_eval(lambda a: a["min"](a["max"](a["b"] + a["n"] + 0.5, 0), 255), b=big, n=noise)
        bands.append(mixed.convert("L"))
    return Image.merge("RGB", bands)


def main(tokens_path, root):
    tokens = json.loads(Path(tokens_path).read_text(encoding="utf-8"))
    root = Path(root)
    for style_id, style in tokens["colourStyles"].items():
        name = "NovrinGlass" + style_id.capitalize()
        out = root / name
        (out / "contents" / "images").mkdir(parents=True, exist_ok=True)
        for size in SIZES:
            render(style, tokens, size).save(out / "contents" / "images" / f"{size[0]}x{size[1]}.png", optimize=True)
        meta = {"KPlugin": {"Authors": [{"Name": "Novrin project"}], "Id": name,
                            "License": "CC-BY-4.0", "Name": style["name"]}}
        (out / "metadata.json").write_text(json.dumps(meta, indent=4) + "\n", encoding="utf-8")
        print(f"wrote {name}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
