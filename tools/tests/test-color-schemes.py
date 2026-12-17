#!/usr/bin/env python3
"""Colour scheme contrast checks for every Novrin color-schemes/*.colors file.

For each scheme this checks that:
  * [ColorEffects:Disabled] and [ColorEffects:Inactive] are present, so KDE's default
    disabled fade (about 2.2:1 on the light looks) is never what applies;
  * Disabled ForegroundNormal, as KColorScheme paints it, is at least 3:1 against the
    background of its own set, for Window, View, Button and Tooltip;
  * white selection text is at least 4.5:1 on the Selection background (Ember: 4.8:1).

How KColorScheme paints a disabled foreground (kcolorscheme.cpp, StateEffects::brush with a
background): the intensity effect, then the colour effect, then the contrast effect. With
IntensityEffect=0 and ColorEffect=0 only the contrast effect runs, and ContrastEffect=1 (fade) is
KColorUtils::mix(foreground, background, ContrastAmount): per sRGB channel,
fg + (bg - fg) * amount. The ratio is the WCAG 2 contrast ratio of that colour against the
background. This script applies the same formula, so it only models Intensity/Color effects
of 0 and refuses a scheme that sets anything else.
"""
import configparser
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2] / "desktop" / "shell" / "runtime" / "color-schemes"
DISABLED_MIN = 3.0
SELECTION_MIN = {"NovrinEmber": 4.8}
SELECTION_DEFAULT_MIN = 4.5

failed = 0


def check(ok, message):
    global failed
    print(("ok   " if ok else "FAIL ") + message)
    if not ok:
        failed += 1


def channel(v):
    v /= 255
    return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4


def luminance(c):
    return 0.2126 * channel(c[0]) + 0.7152 * channel(c[1]) + 0.0722 * channel(c[2])


def ratio(a, b):
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def colour(text):
    return tuple(int(x) for x in text.split(","))


def load(path):
    cp = configparser.RawConfigParser()
    cp.optionxform = str
    cp.read(path, encoding="utf-8")
    return cp


files = sorted(ROOT.glob("*.colors"))
check(len(files) == 12, f"twelve Novrin colour schemes (six themes, four Novrin Glass styles, two Novrin Lucent) found ({len(files)})")
for path in files:
    name = path.stem
    cp = load(path)
    for section in ("ColorEffects:Disabled", "ColorEffects:Inactive"):
        check(cp.has_section(section), f"{name}: [{section}] is present")
    if not cp.has_section("ColorEffects:Disabled"):
        continue
    dis = cp["ColorEffects:Disabled"]
    modelled = (dis.get("IntensityEffect") == "0" and dis.get("ColorEffect") == "0"
                and dis.get("ContrastEffect") == "1" and "ContrastAmount" in dis)
    check(modelled, f"{name}: Disabled uses only the contrast fade (IntensityEffect=0, ColorEffect=0, ContrastEffect=1)")
    if not modelled:
        continue
    amount = float(dis["ContrastAmount"])
    for setname in ("Window", "View", "Button", "Tooltip"):
        sec = cp[f"Colors:{setname}"]
        fg, bg = colour(sec["ForegroundNormal"]), colour(sec["BackgroundNormal"])
        faded = tuple(f + (b - f) * amount for f, b in zip(fg, bg))
        r = ratio(faded, bg)
        check(r >= DISABLED_MIN, f"{name}: disabled text on {setname} is {r:.2f}:1 (needs {DISABLED_MIN}:1)")
    sel = cp["Colors:Selection"]
    r = ratio(colour(sel["ForegroundNormal"]), colour(sel["BackgroundNormal"]))
    need = SELECTION_MIN.get(name, SELECTION_DEFAULT_MIN)
    check(r >= need, f"{name}: selection text is {r:.2f}:1 (needs {need}:1)")

print(f"{failed} failed")
sys.exit(1 if failed else 0)
