#!/usr/bin/env bash
# Checks the Tahoe-style state colours (Dele, 6 Dec): each tray state icon Plasma 6.8 asks for
# carries its accent (Wi-Fi and Bluetooth connected blue, charging green, low amber, critical
# red, microphone in use orange, camera in use green) as a fixed colour (battery, microphone
# and camera on top of a ColorScheme-Text outline), plain states carry none, the muted speaker is greyed, every accent is
# at least 3:1 on its theme's surface; and each Control Centre tile binds its own ON colour
# with a glyph at least 3:1 on it, in Dawn and Dusk.
# Usage: bash tools/tests/test-status-colours.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
python3 - "${RUNTIME}" <<'PY'
import configparser, pathlib, re, sys
import xml.etree.ElementTree as ET
rt = pathlib.Path(sys.argv[1])
# The agreed accents (status_icons.ACCENT / ACCENT_DUSK): Apple's system colours, deepened on
# Dawn where needed for 3:1.
ACCENT = {"blue": "#007AFF", "green": "#1F9D48", "amber": "#B87800", "orange": "#E06A00", "red": "#FF3B30"}
ACCENT_DUSK = {"blue": "#0A84FF", "green": "#30D158", "amber": "#FFD60A", "orange": "#FF9F0A", "red": "#FF453A"}
fails, checked = [], 0


def lum(h):
    c = [int(h.lstrip("#")[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    c = [v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def contrast(a, b):
    a, b = lum(a), lum(b)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)


def surface(scheme):
    c = configparser.RawConfigParser()
    c.read(rt / f"color-schemes/{scheme}.colors")
    return "#%02x%02x%02x" % tuple(int(x) for x in c.get("Colors:Window", "BackgroundNormal").split(",")[:3])


# --- Status icons ------------------------------------------------------------------------
WIFI = [f"network-wireless-{p}" for p in (0, 20, 40, 60, 80, 100)]  # plasma-nm connectionicon.cpp
ACCENTED = {n: "blue" for n in WIFI + [f"network-wireless-connected-{p}" for p in ("00", 20, 40, 60, 80, 100)]}
ACCENTED["network-bluetooth-activated"] = "blue"            # bluedevil applet: a device connected
for lvl in range(0, 101, 10):                                # powerdevil/plasma-workspace BatteryIcon
    ACCENTED[f"battery-{lvl:03d}-charging"] = "green"
ACCENTED.update({"battery-010": "amber", "battery-caution": "amber", "battery-000": "red", "battery-empty": "red"})
for lvl in ("low", "medium", "high"):                        # plasma-pa microphone indicator
    ACCENTED[f"microphone-sensitivity-{lvl}"] = "orange"
ACCENTED["camera-on"] = "green"                              # plasma-workspace camera indicator
PLAIN = (["network-wireless-disconnected", "network-wireless-off", "network-wireless-acquiring",
          "network-bluetooth", "network-bluetooth-inactive", "bluetooth-disabled",
          "microphone-sensitivity-muted", "camera-ready", "camera-off",
          "audio-volume-high", "audio-volume-medium", "audio-volume-low", "audio-volume-muted"]
         + [f"battery-{lvl:03d}" for lvl in range(20, 101, 10)])
ALL_ACCENTS = {v.lower() for v in list(ACCENT.values()) + list(ACCENT_DUSK.values())}

for theme, scheme, palette in (("Aevora", "AevoraDawn", ACCENT), ("AevoraDark", "AevoraDusk", ACCENT_DUSK)):
    bg = surface(scheme)
    for key, colour in palette.items():
        if contrast(colour, bg) < 3:
            fails.append(f"{theme}: accent {key} {colour} is {contrast(colour, bg):.2f}:1 on {bg}")
    status = rt / f"icons/{theme}/scalable/status"
    for base in list(ACCENTED) + PLAIN:
        for name in (base, base + "-symbolic"):
            f = status / f"{name}.svg"
            if not f.exists():
                fails.append(f"{theme}: {name} missing"); continue
            root = ET.fromstring(f.read_bytes())
            shapes = [e for e in root.iter() if e.tag.split("}")[-1] in ("path", "rect", "circle")]
            styles = [(e.get("class"), (e.get("style") or "").lower()) for e in shapes]
            text = [s for c, s in styles if c == "ColorScheme-Text"]
            # Wi-Fi and Bluetooth turn blue as a whole when connected (full-signal Wi-Fi has no
            # unlit arc left); battery, microphone and camera keep a text-colour outline.
            if not text and ACCENTED.get(base) != "blue":
                fails.append(f"{theme}: {name} has no ColorScheme-Text glyph")
            used = {h for _, s in styles for h in re.findall(r"#[0-9a-f]{6}", s)}
            checked += 1
            if base in ACCENTED:
                want = palette[ACCENTED[base]].lower()
                if not any(c is None and want in s for c, s in styles):
                    fails.append(f"{theme}: {name} lacks its {ACCENTED[base]} accent {want}")
                if used - {want}:
                    fails.append(f"{theme}: {name} carries other colours {sorted(used - {want})}")
            elif used & ALL_ACCENTS:
                fails.append(f"{theme}: plain state {name} carries an accent {sorted(used & ALL_ACCENTS)}")
            if base == "audio-volume-muted":
                ops = [float(m.group(1)) if (m := re.search(r"opacity:([0-9.]+)", s)) else 1.0
                       for _, s in styles]
                if not ops or max(ops) > 0.5:
                    fails.append(f"{theme}: {name} is not greyed (opacities {ops})")

# --- Control Centre tiles ------------------------------------------------------------------
ui = rt / "plasmoids/org.aevora.controlcentre/contents/ui"
tile = (ui / "Tile.qml").read_text()
if "color: tile.on ? tile.onColor" not in tile:
    fails.append("Tile.qml: the icon well does not fill with onColor when on")
if "color: tile.on ? tile.onGlyph" not in tile:
    fails.append("Tile.qml: the glyph does not follow onGlyph when on")
if '>= 3 ? "#ffffff" : "#1d1d1f"' not in tile:
    fails.append("Tile.qml: onGlyph is not white-or-ink by the 3:1 rule")
main = (ui / "main.qml").read_text()
m = re.search(r"tileColours: darkSurface\s*\?\s*(\{[^}]*\})\s*:\s*(\{[^}]*\})", main)
if not m:
    fails.append("main.qml: tileColours (dark ? {...} : {...}) not found")
    palettes = {}
else:
    parse = lambda t: dict(re.findall(r'(\w+):\s*"(#[0-9A-Fa-f]{6})"', t))
    palettes = {"Dusk": parse(m.group(1)), "Dawn": parse(m.group(2))}
WANT = {'i18n("Wi-Fi")': "blue", 'i18n("Bluetooth")': "blue", 'i18n("Light")': "orange",
        'i18n("Auto updates")': "green", 'i18n("Aevora Agent")': "redOrange", 'i18n("Phone")': "green"}
blocks = re.split(r"\n\s*Tile \{", main)[1:]
for title, key in WANT.items():
    block = next((b for b in blocks if re.search(r"\btitle:.*" + re.escape(title), b)), None)
    if block is None:
        fails.append(f"main.qml: no tile titled {title}"); continue
    if not re.search(r"\bonColor: root\.tileColours\." + key + r"\b", block):
        fails.append(f"main.qml: tile {title} does not bind onColor to tileColours.{key}")
    for name, pal in palettes.items():
        fill = pal.get(key)
        if not fill:
            fails.append(f"main.qml: {name} tileColours lacks {key}"); continue
        glyph = "#ffffff" if contrast(fill, "#ffffff") >= 3 else "#1d1d1f"
        if contrast(fill, glyph) < 3:
            fails.append(f"{name}: tile {title} glyph {glyph} on {fill} is {contrast(fill, glyph):.2f}:1")
    checked += 1
phone = next((b for b in blocks if 'i18n("Phone")' in b), "")
if 'on: root.phone === "connected"' not in phone:
    fails.append('main.qml: the Phone tile is not on while a phone is connected')

for f in fails:
    print("FAIL", f)
print(f"status colours: {checked} checks, {len(fails)} failed")
sys.exit(1 if fails or checked == 0 else 0)
PY
