#!/usr/bin/env python3
"""Generate the Aevora icon theme ("Aevora").

Usage: make-icons.py <output-dir>

Writes <output-dir>/Aevora/ and <output-dir>/AevoraDark/ with index.theme and scalable SVG icons for places (folders,
home, trash, drives), common file types and the core apps (files, terminal, browser,
settings, text editor, software store). Everything else falls back to Breeze through
Inherits=. One visual language: soft rounded shapes, a gentle top-to-bottom gradient,
a 1 px light edge, and white line glyphs. Original Aevora work (artwork licence per D28);
output is deterministic (UTF-8, LF, no BOM).
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from status_icons import ACCENT, ACCENT_DUSK, STATUS_ICONS  # noqa: E402  (tray icons, own module)

# Aevora palette: (top, bottom) gradient stops per hue.
HUES = {
    "blue": ("#5b9cff", "#2f6fe4"), "sky": ("#58c3f0", "#2b8fd0"), "teal": ("#3fcfb4", "#159a86"),
    "green": ("#5ad27e", "#24a253"), "amber": ("#ffc55a", "#f0962e"), "coral": ("#ff8a7a", "#e5534b"),
    "pink": ("#ff8fc7", "#e0559c"), "violet": ("#a98bff", "#7356e8"), "slate": ("#8c96a8", "#5d6678"),
    "ink": ("#41444f", "#24262d"), "silver": ("#b9c0cd", "#8790a3"), "sand": ("#d9b58c", "#b0855a"),
    "red": ("#d8202a", "#b1060f"),
}


def f(x):
    return ("%.2f" % x).rstrip("0").rstrip(".")


def svg(body, defs=""):
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">\n'
            f"<defs>{defs}</defs>\n{body}\n</svg>\n")


def grad(gid, hue):
    top, bottom = HUES[hue]
    return (f'<linearGradient id="{gid}" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" stop-color="{top}"/><stop offset="1" stop-color="{bottom}"/></linearGradient>')


SHADOW = ('<filter id="sh" x="-20%" y="-20%" width="140%" height="150%">'
          '<feDropShadow dx="0" dy="1.5" stdDeviation="1.6" flood-color="#000" flood-opacity="0.22"/></filter>')
LINE = 'fill="none" stroke="#ffffff" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"'

# Line glyphs drawn in white, centred on (32, 38) for folders and (32, 34) for app tiles.
GLYPHS = {
    "documents": '<path {L} d="M24 33h16M24 39h16M24 45h10"/>',
    "download": '<path {L} d="M32 30v14M26 38l6 6 6-6M24 48h16"/>',
    "music": '<path {L} d="M28 46a3.5 3.5 0 1 1 0-0.1V32l12-3v14"/><circle cx="36.5" cy="43" r="3.5" fill="#fff"/><circle cx="24.5" cy="46" r="3.5" fill="#fff"/>',
    "pictures": '<path {L} d="M23 46l7-8 5 5 3-3 5 6zM23 31h18v15H23z"/><circle cx="37" cy="35" r="2" fill="#fff"/>',
    "videos": '<path fill="#ffffff" d="M28 30.5v15l12-7.5z"/>',
    "desktop": '<path {L} d="M23 31h18v11H23zM29 47h6M32 42v5"/>',
    "home": '<path {L} d="M23 39l9-8 9 8M26 37v10h12V37"/>',
    "templates": '<path {L} d="M25 31h14v16H25zM29 36h6M29 41h6"/>',
    "public": '<circle cx="32" cy="34" r="4" fill="#fff"/><path fill="#fff" d="M24 47a8 8 0 0 1 16 0z"/>',
    "projects": '<path {L} d="M24 32h7l2 3h7v11H24z"/>',
}


def folder(hue, glyph=None):
    top, bottom = HUES[hue]
    defs = (SHADOW + grad("g", hue)
            + f'<linearGradient id="b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{bottom}"/>'
            f'<stop offset="1" stop-color="{bottom}" stop-opacity="0.85"/></linearGradient>')
    back = '<path fill="url(#b)" d="M6 16a5 5 0 0 1 5-5h13.5a4 4 0 0 1 3 1.4l3.2 3.6H53a5 5 0 0 1 5 5v4H6z"/>'
    front = ('<rect x="6" y="20" width="52" height="36" rx="6" fill="url(#g)"/>'
             '<rect x="6.5" y="20.5" width="51" height="35" rx="5.5" fill="none" stroke="#ffffff" stroke-opacity="0.35"/>')
    g = GLYPHS[glyph].replace("{L}", LINE) if glyph else ""
    return svg(f'<g filter="url(#sh)">{back}{front}</g>{g}', defs)


def tile(hue, glyph_svg):
    """App icon: a rounded square with a light edge and a white glyph."""
    defs = SHADOW + grad("g", hue)
    base = ('<rect x="6" y="6" width="52" height="52" rx="14" fill="url(#g)" filter="url(#sh)"/>'
            '<rect x="6.5" y="6.5" width="51" height="51" rx="13.5" fill="none" stroke="#ffffff" stroke-opacity="0.35"/>')
    return svg(base + glyph_svg, defs)


def letter_tile(hue, letters):
    """AI service icon: an app tile with the service's initial(s) in white. Aevora artwork,
    not the company's logo; each service has its own hue so they tell apart in the menu."""
    size, baseline = (30, 43) if len(letters) == 1 else (24, 40.5)
    return tile(hue, f'<text x="32" y="{f(baseline)}" text-anchor="middle" font-family="Inter, sans-serif" '
                     f'font-size="{size}" font-weight="700" fill="#ffffff">{letters}</text>')


# A page's hairline edge: a dark line sets the white page off a light surface (Dawn); on Dusk's
# dark surfaces a black line is lost, so AevoraDark draws it light, like the tiles' edges.
PAGE_EDGE = 'stroke="#000000" stroke-opacity="0.08"'
PAGE_EDGE_DARK = 'stroke="#ffffff" stroke-opacity="0.35"'


def page(hue, label=None, glyph_svg=""):
    """File-type icon: a white page with a folded corner and a coloured band with a label."""
    defs = SHADOW + grad("g", hue)
    body = ('<g filter="url(#sh)"><path fill="#ffffff" d="M14 6h24l14 14v34a4 4 0 0 1-4 4H14a4 4 0 0 1-4-4V10a4 4 0 0 1 4-4z"/></g>'
            '<path fill="#e3e6ee" d="M38 6v10a4 4 0 0 0 4 4h10z"/>'
            f'<path fill="none" {PAGE_EDGE} d="M14 6.5h23.8l13.7 13.7V54a3.5 3.5 0 0 1-3.5 3.5H14a3.5 3.5 0 0 1-3.5-3.5V10A3.5 3.5 0 0 1 14 6.5z"/>')
    if label:
        size = 10 if len(label) <= 3 else 8
        body += (f'<rect x="10" y="38" width="42" height="14" rx="3" fill="url(#g)"/>'
                 f'<text x="31" y="48.5" text-anchor="middle" font-family="Inter, sans-serif" font-size="{size}" '
                 f'font-weight="700" fill="#ffffff">{label}</text>')
    return svg(body + glyph_svg, defs)


def page_glyph(hue, path):
    top, bottom = HUES[hue]
    return f'<path fill="none" stroke="{bottom}" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" d="{path}"/>'


def trash(full):
    """Trash as an app-style tile (slate) with a white bin, so it matches the dock icons.
    Full: a sheet of paper rises out of the bin."""
    paper = ('<path fill="#ffffff" fill-opacity="0.9" d="M26 15h10l3 3v6H26z" transform="rotate(-8 32 20)"/>'
             if full else "")
    glyph = (f'{paper}<path {LINE} d="M20 25h24M28 25v-3h8v3M23 25l2 19a3 3 0 0 0 3 2.6h8a3 3 0 0 0 3-2.6l2-19"/>'
             '<path fill="none" stroke="#ffffff" stroke-opacity="0.8" stroke-width="2.2" stroke-linecap="round" d="M29 31v10M35 31v10"/>')
    return tile("silver", glyph)


def drive(hue, removable):
    defs = SHADOW + grad("g", hue)
    body = ('<rect x="8" y="22" width="48" height="22" rx="6" fill="url(#g)" filter="url(#sh)"/>'
            '<rect x="8.5" y="22.5" width="47" height="21" rx="5.5" fill="none" stroke="#fff" stroke-opacity="0.35"/>'
            '<circle cx="46" cy="33" r="2.6" fill="#7dffb0"/>'
            '<path stroke="#ffffff" stroke-opacity="0.7" stroke-width="2.4" stroke-linecap="round" d="M16 33h18"/>')
    if removable:
        body += '<rect x="22" y="12" width="20" height="10" rx="2" fill="#c9cfdb"/><path fill="#8c96a8" d="M27 15h3v4h-3zM34 15h3v4h-3z"/>'
    return svg(body, defs)


APP_GLYPHS = {
    "files": f'<path {LINE} d="M19 24h9l3 4h14v14a3 3 0 0 1-3 3H22a3 3 0 0 1-3-3z"/>',
    "terminal": f'<path {LINE} d="M19 25l8 7-8 7M31 41h13"/>',
    "browser": ('<circle cx="32" cy="32" r="15" fill="none" stroke="#fff" stroke-width="3"/>'
                '<path fill="#ffffff" d="M38.5 25.5l-4.2 9-9 4.2 4.2-9z"/><circle cx="32" cy="32" r="1.8" fill="#2b8fd0"/>'),
    "settings": (f'<path {LINE} d="M20 25h24M20 32h24M20 39h24"/>'
                 '<circle cx="36" cy="25" r="3.6" fill="#5d6678" stroke="#fff" stroke-width="2.6"/>'
                 '<circle cx="26" cy="32" r="3.6" fill="#5d6678" stroke="#fff" stroke-width="2.6"/>'
                 '<circle cx="39" cy="39" r="3.6" fill="#5d6678" stroke="#fff" stroke-width="2.6"/>'),
    "editor": f'<path {LINE} d="M22 42l2.5-8 13-13a3.5 3.5 0 0 1 5 5l-13 13zM34.5 24l5 5M22 46h20"/>',
    "store": (f'<path {LINE} d="M21 27h22l-2 17a3 3 0 0 1-3 2.6H26a3 3 0 0 1-3-2.6zM27 27v-2a5 5 0 0 1 10 0v2"/>'),
    "monitor": f'<path {LINE} d="M18 23h28v18H18zM27 47h10M32 41v6"/>',
    "help": (f'<path {LINE} d="M27 27a5 5 0 1 1 6.5 4.8c-1 .3-1.5 1.2-1.5 2.2v2"/><circle cx="32" cy="42" r="2" fill="#fff"/>'),
    "play": '<path fill="#ffffff" stroke="#ffffff" stroke-width="2" stroke-linejoin="round" d="M26 21.5v21l18-10.5z"/>',
}

ICONS = {
    # places
    "places/folder.svg": lambda: folder("blue"),
    "places/inode-directory.svg": lambda: folder("blue"),
    "places/folder-blue.svg": lambda: folder("blue"),
    "places/folder-documents.svg": lambda: folder("sky", "documents"),
    "places/folder-download.svg": lambda: folder("teal", "download"),
    "places/folder-downloads.svg": lambda: folder("teal", "download"),
    "places/folder-music.svg": lambda: folder("coral", "music"),
    "places/folder-pictures.svg": lambda: folder("violet", "pictures"),
    "places/folder-images.svg": lambda: folder("violet", "pictures"),
    "places/folder-videos.svg": lambda: folder("pink", "videos"),
    "places/folder-video.svg": lambda: folder("pink", "videos"),
    "places/folder-desktop.svg": lambda: folder("slate", "desktop"),
    "places/user-desktop.svg": lambda: folder("slate", "desktop"),
    "places/user-home.svg": lambda: folder("blue", "home"),
    "places/folder-home.svg": lambda: folder("blue", "home"),
    "places/folder-templates.svg": lambda: folder("amber", "templates"),
    "places/folder-publicshare.svg": lambda: folder("green", "public"),
    "places/folder-projects.svg": lambda: folder("violet", "projects"),
    "places/user-trash.svg": lambda: trash(False),
    "places/user-trash-full.svg": lambda: trash(True),
    "devices/drive-harddisk.svg": lambda: drive("slate", False),
    "devices/drive-removable-media.svg": lambda: drive("sky", True),
    "devices/drive-removable-media-usb.svg": lambda: drive("sky", True),
    # file types
    "mimetypes/text-x-generic.svg": lambda: page("slate", None, page_glyph("slate", "M18 18h16M18 25h28M18 32h28M18 39h20")),
    "mimetypes/text-plain.svg": lambda: page("slate", "TXT"),
    "mimetypes/text-markdown.svg": lambda: page("slate", "MD"),
    "mimetypes/application-pdf.svg": lambda: page("coral", "PDF"),
    "mimetypes/image-x-generic.svg": lambda: page("violet", None, page_glyph("violet", "M17 44l9-11 7 7 4-4 9 8zM17 22h30v22H17z")),
    "mimetypes/image-png.svg": lambda: page("violet", "PNG"),
    "mimetypes/image-jpeg.svg": lambda: page("violet", "JPG"),
    "mimetypes/image-svg+xml.svg": lambda: page("violet", "SVG"),
    "mimetypes/x-office-document.svg": lambda: page("blue", "DOC"),
    "mimetypes/application-vnd.openxmlformats-officedocument.wordprocessingml.document.svg": lambda: page("blue", "DOCX"),
    "mimetypes/application-vnd.oasis.opendocument.text.svg": lambda: page("blue", "ODT"),
    "mimetypes/x-office-spreadsheet.svg": lambda: page("green", "XLS"),
    "mimetypes/text-csv.svg": lambda: page("green", "CSV"),
    "mimetypes/application-vnd.openxmlformats-officedocument.spreadsheetml.sheet.svg": lambda: page("green", "XLSX"),
    "mimetypes/x-office-presentation.svg": lambda: page("amber", "PPT"),
    "mimetypes/application-vnd.openxmlformats-officedocument.presentationml.presentation.svg": lambda: page("amber", "PPTX"),
    "mimetypes/package-x-generic.svg": lambda: page("sand", "ZIP"),
    "mimetypes/application-zip.svg": lambda: page("sand", "ZIP"),
    "mimetypes/application-x-compressed-tar.svg": lambda: page("sand", "TAR"),
    "mimetypes/audio-x-generic.svg": lambda: page("pink", None, page_glyph("pink", "M26 42V24l14-3v18") + '<circle cx="23" cy="42" r="3.6" fill="#e0559c"/><circle cx="37" cy="39" r="3.6" fill="#e0559c"/>'),
    "mimetypes/video-x-generic.svg": lambda: page("pink", None, '<path fill="#e0559c" d="M24 22v22l18-11z"/>'),
    "mimetypes/text-x-script.svg": lambda: page("teal", None, page_glyph("teal", "M22 26l-6 6 6 6M42 26l6 6-6 6M35 22l-6 20")),
    "mimetypes/text-x-python.svg": lambda: page("teal", "PY"),
    "mimetypes/application-json.svg": lambda: page("teal", "JSON"),
    "mimetypes/text-html.svg": lambda: page("sky", "HTML"),
    "mimetypes/application-x-executable.svg": lambda: page("ink", "RUN"),
    "mimetypes/application-octet-stream.svg": lambda: page("slate"),
    "mimetypes/unknown.svg": lambda: page("slate"),
    # apps
    "apps/org.aevora.files.svg": lambda: tile("blue", APP_GLYPHS["files"]),
    "apps/system-file-manager.svg": lambda: tile("blue", APP_GLYPHS["files"]),
    "apps/org.kde.dolphin.svg": lambda: tile("blue", APP_GLYPHS["files"]),
    "apps/utilities-terminal.svg": lambda: tile("ink", APP_GLYPHS["terminal"]),
    "apps/org.kde.konsole.svg": lambda: tile("ink", APP_GLYPHS["terminal"]),
    "apps/internet-web-browser.svg": lambda: tile("sky", APP_GLYPHS["browser"]),
    "apps/preferences-system.svg": lambda: tile("slate", APP_GLYPHS["settings"]),
    "apps/systemsettings.svg": lambda: tile("slate", APP_GLYPHS["settings"]),
    "apps/accessories-text-editor.svg": lambda: tile("amber", APP_GLYPHS["editor"]),
    "apps/org.kde.kate.svg": lambda: tile("violet", APP_GLYPHS["editor"]),
    "apps/system-software-install.svg": lambda: tile("teal", APP_GLYPHS["store"]),
    "apps/io.github.kolunmi.Bazaar.svg": lambda: tile("teal", APP_GLYPHS["store"]),
    "apps/org.kde.plasma-systemmonitor.svg": lambda: tile("green", APP_GLYPHS["monitor"]),
    "apps/help-browser.svg": lambda: tile("sky", APP_GLYPHS["help"]),
    # AI assistants (also installed in hicolor by build.sh, so they show under other icon themes)
    "apps/org.aevora.ai.chatgpt.svg": lambda: letter_tile("teal", "C"),
    "apps/org.aevora.ai.claude.svg": lambda: letter_tile("coral", "C"),
    "apps/org.aevora.ai.gemini.svg": lambda: letter_tile("blue", "G"),
    "apps/org.aevora.ai.deepseek.svg": lambda: letter_tile("violet", "D"),
    "apps/org.aevora.ai.copilot.svg": lambda: letter_tile("amber", "M"),
    "apps/org.aevora.ai.perplexity.svg": lambda: letter_tile("teal", "P"),
    "apps/org.aevora.ai.github-copilot.svg": lambda: letter_tile("ink", "GH"),
    "apps/org.aevora.ai.vscode.svg": lambda: letter_tile("sky", "VS"),
    # The Aevora Browser (Google Chrome's own entry under Aevora's name; docs/AEVORA-BROWSER.md)
    "apps/org.aevora.browser.svg": lambda: letter_tile("blue", "A"),
    # Netflix as a web app (aevora-web-app netflix): an Aevora play tile, not Netflix's logo
    "apps/org.aevora.netflix.svg": lambda: tile("red", APP_GLYPHS["play"]),
}

INDEX = """[Icon Theme]
Name={name}
Comment=Aevora icons (original Aevora artwork); other icons come from {parent_label}
Inherits={parent},hicolor
Example=folder
DisplayDepth=32
Directories=scalable/apps,scalable/places,scalable/devices,scalable/mimetypes,scalable/status

[scalable/apps]
Size=64
MinSize=16
MaxSize=512
Context=Applications
Type=Scalable

[scalable/places]
Size=64
MinSize=16
MaxSize=512
Context=Places
Type=Scalable

[scalable/devices]
Size=64
MinSize=16
MaxSize=512
Context=Devices
Type=Scalable

[scalable/mimetypes]
Size=64
MinSize=16
MaxSize=512
Context=MimeTypes
Type=Scalable

[scalable/status]
Size=22
MinSize=16
MaxSize=256
Context=Status
Type=Scalable
"""


# Per-look tray themes (R13): Plasma 6.8 recolours ColorScheme-Text in tray icons but not
# ColorScheme-Highlight, so a look's accent must be baked in. Each look whose colour-scheme accent
# (Selection DecorationHover) reads as a colour of its own gets a small theme with only the status
# icons, its accent in place of the connected blue (Wi-Fi, Bluetooth) and the new-notification dot,
# inheriting the base theme the look used before for everything else. Privacy cues (microphone,
# camera) and battery colours stay as they are. Skipped, so keeping the default blue: an accent
# under 3:1 on the look's surface, or one too close to the plain glyph to tell apart (CIELAB chroma
# under 10 or a distance under 20 from the scheme's text colour), as Graphite's near-white grey.
LOOKS = (("Coast", "Aevora"), ("Sage", "Aevora"), ("Ember", "AevoraDark"), ("Graphite", "AevoraDark"))
LOOK_INDEX = """[Icon Theme]
Name={name}
Comment=Aevora tray icons in the {look} accent; everything else comes from {parent}
Inherits={parent}
DisplayDepth=32
Directories=scalable/status

[scalable/status]
Size=22
MinSize=16
MaxSize=256
Context=Status
Type=Scalable
"""


def scheme_colour(look, group, key):
    """#rrggbb of [group] key in the look's generated colour scheme (color-schemes/Aevora<look>.colors)."""
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "color-schemes", f"Aevora{look}.colors")
    section = None
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line.startswith("["):
                section = line[1:-1]
            elif section == group and line.startswith(key + "="):
                return "#%02x%02x%02x" % tuple(int(v) for v in line.split("=", 1)[1].split(",")[:3])
    raise KeyError(f"{path}: [{group}] {key}")


def _lin(c):
    c /= 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _rgb(h):
    return [_lin(int(h[i:i + 2], 16)) for i in (1, 3, 5)]


def contrast(a, b):
    la, lb = (0.2126 * r + 0.7152 * g + 0.0722 * bl for r, g, bl in (_rgb(a), _rgb(b)))
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def lab(h):
    r, g, b = _rgb(h)
    xyz = ((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047, 0.2126 * r + 0.7152 * g + 0.0722 * b,
           (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
    fx, fy, fz = (t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116 for t in xyz)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)


def look_accent(look):
    """(accent, None) when the look's accent qualifies for the tray, else (None, reason)."""
    # The accent itself: dark schemes select on a deepened shade of it (Selection BackgroundNormal).
    accent = scheme_colour(look, "Colors:Selection", "DecorationHover")
    surface = scheme_colour(look, "Colors:Window", "BackgroundNormal")
    text = scheme_colour(look, "Colors:Window", "ForegroundNormal")
    (l1, a1, b1), (l2, a2, b2) = lab(accent), lab(text)
    if contrast(accent, surface) < 3:
        return None, f"{accent} is {contrast(accent, surface):.2f}:1 on {surface}"
    if math.hypot(a1, b1) < 10 or math.dist((l1, a1, b1), (l2, a2, b2)) < 20:
        return None, f"{accent} is too close to the text colour {text} to tell apart"
    return accent, None


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__.strip().splitlines()[2])
    # Aevora (Dawn) falls back to Breeze; AevoraDark (Dusk) carries the same icons and falls
    # back to Breeze Dark, so inherited monochrome icons stay readable on dark surfaces.
    for name, parent, label in (("Aevora", "breeze", "Breeze"), ("AevoraDark", "breeze-dark", "Breeze Dark")):
        root = os.path.join(sys.argv[1], name)
        write(os.path.join(root, "index.theme"), INDEX.format(name=name, parent=parent, parent_label=label))
        for rel, make in sorted(ICONS.items()):
            text = make()
            if name == "AevoraDark":
                text = text.replace(PAGE_EDGE, PAGE_EDGE_DARK)
            write(os.path.join(root, "scalable", rel), text)
        # Tray icons are monochrome; Plasma recolours them, and this is only their colour
        # before it does: dark on Dawn, light on Dusk (as Breeze and Breeze Dark). State
        # accents are fixed colours: Dusk takes the dark-appearance values.
        for icon, make in sorted(STATUS_ICONS.items()):
            text = make()
            if name == "AevoraDark":
                text = text.replace(".ColorScheme-Text{color:#232629;}", ".ColorScheme-Text{color:#fcfcfc;}")
                for key, colour in ACCENT.items():
                    text = text.replace(colour, ACCENT_DUSK[key])
            write(os.path.join(root, "scalable", "status", icon + ".svg"), text)
    looks = []
    for look, parent in LOOKS:
        accent, why = look_accent(look)
        if not accent:
            print(f"Aevora{look}: no tray theme, the default blue stays ({why})")
            continue
        root = os.path.join(sys.argv[1], f"Aevora{look}")
        write(os.path.join(root, "index.theme"), LOOK_INDEX.format(name=f"Aevora{look}", look=look, parent=parent))
        blue = (ACCENT_DUSK if parent == "AevoraDark" else ACCENT)["blue"]
        for icon in sorted(STATUS_ICONS):
            with open(os.path.join(sys.argv[1], parent, "scalable", "status", icon + ".svg"), encoding="utf-8") as fh:
                text = fh.read().replace(blue, accent.upper())
            text = text.replace(".ColorScheme-Highlight{color:#2f6feb;}", f".ColorScheme-Highlight{{color:{accent};}}")
            write(os.path.join(root, "scalable", "status", icon + ".svg"), text)
        looks.append(f"Aevora{look}")
    print(f"Aevora icons: {len(ICONS)} + {len(STATUS_ICONS)} status in Aevora and AevoraDark;"
          f" status only in {', '.join(looks)}")


if __name__ == "__main__":
    main()
