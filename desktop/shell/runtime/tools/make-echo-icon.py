#!/usr/bin/env python3
"""Makes ECHO's icon (org.aevora.echo) from Dele's companion avatar, dele-aevora.png.

The avatar is a sprite sheet (4 x 2 poses); the icon is the front-facing pose, head and
shoulders, on an Aevora tile (same shape as the AI tiles in icons/Aevora: 52/64 with rounded
corners, Aevora's two blues). PNGs for every hicolor size are written, plus nothing else.

  python3 tools/make-echo-icon.py [SOURCE.png] [OUT-DIR]
defaults: echo/companions/dele-aevora.png -> echo/icons (hicolor/<N>x<N>/apps/org.aevora.echo.png)
"""
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

RUNTIME = Path(__file__).resolve().parent.parent
SIZES = (16, 22, 24, 32, 48, 64, 128, 256, 512)
WORK = 1024                      # drawn once at this size, then scaled down
TILE = (96, 96, 928, 928)        # 6..58 of 64, as the Aevora AI tiles
RADIUS = 224                     # 14 of 64
TOP, BOTTOM = (0x8B, 0xD6, 0xF3), (0x2F, 0x6F, 0xEB)  # aevora-mark.svg
# Front-facing pose: first cell of the sheet (a quarter of the width, half the height).
# Head and shoulders, as a square in that cell's coordinates (measured on dele-aevora.png:
# the head spans x 152-310, y 25-185 of a 443 px cell).
FACE_BOX = (0.264, 0.040, 0.780, 0.556)  # left, top, right, bottom as fractions of the cell


def tile_mask():
    mask = Image.new("L", (WORK, WORK), 0)
    ImageDraw.Draw(mask).rounded_rectangle(TILE, RADIUS, fill=255)
    return mask


def gradient():
    ramp = Image.new("RGBA", (1, WORK))
    for y in range(WORK):
        t = min(max((y - TILE[1]) / (TILE[3] - TILE[1]), 0.0), 1.0)
        ramp.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)) + (255,))
    return ramp.resize((WORK, WORK))


def avatar(sheet):
    cell_w, cell_h = sheet.width / 4, sheet.height / 2
    l, t, r, b = FACE_BOX
    face = sheet.crop((round(l * cell_w), round(t * cell_h), round(r * cell_w), round(b * cell_h)))
    side = TILE[2] - TILE[0] - 40
    return face.resize((side, side), Image.LANCZOS)


def make(source):
    sheet = Image.open(source).convert("RGBA")
    mask = tile_mask()
    icon = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
    icon.paste(gradient(), (0, 0), mask)
    face = avatar(sheet)
    # Sitting on the tile's bottom edge, so the shoulders run out of the tile like a portrait.
    layer = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
    layer.paste(face, (TILE[0] + 20, TILE[3] - face.height + 40), face)
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))  # clipped to the tile
    icon = Image.alpha_composite(icon, layer)
    edge = Image.new("RGBA", (WORK, WORK), (0, 0, 0, 0))
    ImageDraw.Draw(edge).rounded_rectangle(TILE, RADIUS, outline=(255, 255, 255, 90), width=8)
    return Image.alpha_composite(icon, edge)


def main(argv):
    source = Path(argv[0]) if argv else RUNTIME / "echo" / "companions" / "dele-aevora.png"
    out = Path(argv[1]) if len(argv) > 1 else RUNTIME / "echo" / "icons"
    big = make(source)
    for size in SIZES:
        dest = out / "hicolor" / f"{size}x{size}" / "apps" / "org.aevora.echo.png"
        dest.parent.mkdir(parents=True, exist_ok=True)
        big.resize((size, size), Image.LANCZOS).save(dest, optimize=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
