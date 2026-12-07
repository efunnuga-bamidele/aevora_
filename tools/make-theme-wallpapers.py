#!/usr/bin/env python3
"""Make the Coast, Sage, Ember and Graphite wallpapers from the Aevora Dawn and Dusk art (L7).

Each theme's wallpaper is the Aevora wave art recoloured to the theme: every colour's hue is
pulled towards the theme's hue (its distance from the art's main lavender-blue kept at a quarter,
so the bands stay distinct but read as one family), then saturation and brightness are scaled, applied to both the light (images/) and dark (images_dark/) set, so
Plasma switches between them with the colour scheme as it does for Aevora itself. The shapes, the
layout and the light are the original art's; only the colours change (CC BY 4.0: the change is
recorded in artwork/LICENSE.md and in each package's metadata).

Usage: make-theme-wallpapers.py <artwork/wallpapers dir>   (needs Pillow; output is deterministic)
"""
import json
import sys
from pathlib import Path

from PIL import Image

ART_HUE = 235  # degrees: the Aevora art's main lavender-blue
SPREAD = 0.25  # how much of each colour's distance from ART_HUE is kept
# theme hue (degrees), saturation scale, brightness scale; light set first, then dark set
THEMES = {
    "Coast": {"name": "Aevora Coast", "hue": 174, "sat": (1.1, 1.0), "val": (1.0, 0.95)},
    "Sage": {"name": "Aevora Sage", "hue": 140, "sat": (0.6, 0.55), "val": (0.98, 0.92)},
    "Ember": {"name": "Aevora Ember", "hue": 24, "sat": (1.15, 1.1), "val": (1.0, 0.92)},
    "Graphite": {"name": "Aevora Graphite", "hue": 220, "sat": (0.08, 0.10), "val": (0.98, 0.95)},
}
SIZES = ("3840x2160", "5120x2880")


def recolour(image, hue, sat, val):
    h, s, v = image.convert("RGB").convert("HSV").split()
    def pull(x):
        diff = (x * 360 / 256 - ART_HUE + 180) % 360 - 180  # -180..180 from the art's hue
        return round(((hue + diff * SPREAD) % 360) * 256 / 360) % 256
    h = h.point(pull)
    s = s.point(lambda x: min(255, round(x * sat)))
    v = v.point(lambda x: min(255, round(x * val)))
    return Image.merge("HSV", (h, s, v)).convert("RGB")


def main(root):
    root = Path(root)
    src = root / "Aevora" / "contents"
    for key, t in THEMES.items():
        out = root / f"Aevora{key}"
        for folder, i in (("images", 0), ("images_dark", 1)):
            (out / "contents" / folder).mkdir(parents=True, exist_ok=True)
            for size in SIZES:
                art = Image.open(src / folder / f"{size}.png")
                recolour(art, t["hue"], t["sat"][i], t["val"][i]).save(
                    out / "contents" / folder / f"{size}.png", optimize=True)
        meta = {"KPlugin": {"Authors": [{"Name": "Aevora project"}], "Id": f"Aevora{key}",
                            "License": "CC-BY-4.0", "Name": t["name"]}}
        (out / "metadata.json").write_text(json.dumps(meta, indent=4) + "\n", encoding="utf-8")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
