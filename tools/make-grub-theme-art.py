#!/usr/bin/env python3
"""Make the bitmaps of the Aevora GRUB theme (FIXES L9) from the validated artwork.

Usage: python3 tools/make-grub-theme-art.py   (from the repository root; needs Pillow)

Writes into desktop/shell/artwork/grub/aevora/:
  background.png  the Dusk (dark) wallpaper at 1920x1080, a little darker so text reads
  logo.png        the white Aevora mark at 96x96
  select_*.png    the selected-entry highlight: a rounded glass box in nine slices
  menu_*.png      the panel behind the menu: a fainter rounded glass box in nine slices
The PNGs are pinned by SHA-256 in validate-artwork.py: after running this, review the images
and update the pins. GRUB reads 8-bit, non-interlaced RGB/RGBA PNGs, which is what is saved.
"""
import os
from PIL import Image, ImageDraw, ImageEnhance

ART = "desktop/shell/artwork"
OUT = os.path.join(ART, "grub/aevora")


def save(im, name):
    im.save(os.path.join(OUT, name), format="PNG", optimize=True)


def nine_slices(prefix, radius, fill, border):
    """A rounded box drawn 4x larger and reduced (smooth corners), cut into GRUB's nine slices.
    Corners are radius x radius; edges are one pixel along their length; the centre is 1x1."""
    size, k = 2 * radius + 1, 4
    big = Image.new("RGBA", (size * k, size * k), (0, 0, 0, 0))
    ImageDraw.Draw(big).rounded_rectangle((0, 0, size * k - 1, size * k - 1), radius=radius * k,
                                          fill=fill, outline=border, width=k)
    box = big.resize((size, size), Image.Resampling.LANCZOS)
    r = radius
    cuts = {"nw": (0, 0, r, r), "n": (r, 0, r + 1, r), "ne": (r + 1, 0, size, r),
            "w": (0, r, r, r + 1), "c": (r, r, r + 1, r + 1), "e": (r + 1, r, size, r + 1),
            "sw": (0, r + 1, r, size), "s": (r, r + 1, r + 1, size), "se": (r + 1, r + 1, size, size)}
    for part, rect in cuts.items():
        save(box.crop(rect), f"{prefix}_{part}.png")


os.makedirs(OUT, exist_ok=True)
wall = Image.open(os.path.join(ART, "wallpapers/Aevora/contents/images_dark/3840x2160.png")).convert("RGB")
save(ImageEnhance.Brightness(wall.resize((1920, 1080), Image.Resampling.LANCZOS)).enhance(0.85), "background.png")
mark = Image.open(os.path.join(ART, "logos/aevora-boot-white-256.png")).convert("RGBA")
save(mark.resize((96, 96), Image.Resampling.LANCZOS), "logo.png")
nine_slices("select", 14, (255, 255, 255, 38), (255, 255, 255, 72))
nine_slices("menu", 22, (16, 18, 40, 92), (255, 255, 255, 26))
