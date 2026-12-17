#!/usr/bin/env python3
"""Generate the Novrin Plasma styles ("novrin", "novrin-mac", "novrin-eleven", "novrin-glass",
"novrin-lucent").

Usage: make-plasma-theme.py <output-dir>

Writes <output-dir>/<style>/ for every style in STYLES, each with metadata.json, plasmarc and
SVG frames for panels, pop-ups, tooltips and desktop widgets. Fills use Plasma's ColorScheme
classes, so each style follows Novrin Dawn and Novrin Dusk. The styles differ only in their
glass recipe (KINDS below for "novrin"; MAC_KINDS, ELEVEN_KINDS, GLASS_KINDS, LUCENT_KINDS) and
blur settings.
Three variants are written per style:
  base         glass, used when KWin can blur behind it
  translucent  less transparent, used when compositing works but blur does not
  solid        opaque, used without compositing (the solid fallback)
Original Novrin work; output is deterministic (UTF-8, LF, no BOM).
"""
import json
import math
import os
import sys

# Glass recipe per frame kind: corner radius, fill opacity per variant,
# highlight (inner 1 px edge) and outline opacity, shadow size, content margins.
# Content margins (hint-*-margin) are the padding between a pop-up's edge and its text: at
# least 14 px for pop-ups and desktop widgets, 10 px for tooltips, so nothing sits on the edge
# (Release thirteen; tools/tests/test-padding.sh checks the minimums).
# Optional: shadow_alpha (default 0.20), sheen (top gloss opacity, default 0.22).
KINDS = {
    # floating top bar and dock
    "panel":   dict(r=14, fill={"base": 0.40, "translucent": 0.84, "solid": 1.0},
                    hi=0.30, line=0.10, shadow=0, margin=4,
                    # The top bar ("north-", Plasma's prefix for a top panel) is clearer glass,
                    # close to macOS Tahoe's see-through menu bar (Dele, 6 Dec); KWin's blur and
                    # the contrast effect (plasmarc) keep its text readable. The dock keeps "".
                    prefix_fill={"north-": {"base": 0.22, "translucent": 0.72, "solid": 1.0}}),
    # every pop-up: launcher, calendar, tray, notifications, menus drawn by Plasma
    "dialog":  dict(r=18, fill={"base": 0.54, "translucent": 0.90, "solid": 1.0},
                    hi=0.32, line=0.12, shadow=24, margin=14),
    "tooltip": dict(r=10, fill={"base": 0.68, "translucent": 0.94, "solid": 1.0},
                    hi=0.28, line=0.12, shadow=12, margin=10),
    # widgets placed on the desktop
    "widget":  dict(r=18, fill={"base": 0.38, "translucent": 0.82, "solid": 1.0},
                    hi=0.30, line=0.10, shadow=18, margin=16),
}
# novrin-mac: clearer glass, larger corners, wider and softer shadows, a brighter inner edge.
MAC_KINDS = {
    "panel":   dict(r=16, fill={"base": 0.30, "translucent": 0.52, "solid": 1.0},
                    hi=0.40, line=0.08, shadow=0, margin=4, sheen=0.28,
                    # Tahoe's see-through menu bar: mostly wallpaper, blurred and colour-boosted
                    # by KWin's blur (plasmarc ContrastEffect), so the bar takes the wallpaper's
                    # colours (Dele, 6 Dec 22:12: "multi colour and the glass like feeling").
                    # Plasma draws translucent/ whenever KWin composites; the dock is clearer too.
                    prefix_fill={"north-": {"base": 0.12, "translucent": 0.28, "solid": 1.0}}),
    "dialog":  dict(r=22, fill={"base": 0.42, "translucent": 0.88, "solid": 1.0},
                    hi=0.42, line=0.10, shadow=32, margin=16, shadow_alpha=0.14, sheen=0.28),
    "tooltip": dict(r=12, fill={"base": 0.58, "translucent": 0.92, "solid": 1.0},
                    hi=0.36, line=0.10, shadow=16, margin=10, shadow_alpha=0.14, sheen=0.28),
    "widget":  dict(r=22, fill={"base": 0.30, "translucent": 0.80, "solid": 1.0},
                    hi=0.40, line=0.08, shadow=24, margin=16, shadow_alpha=0.14, sheen=0.28),
}
# novrin-eleven: frosted, mostly opaque material, 8 px corners, flat (no gloss, no inner
# highlight), a hairline outline and a short, light shadow.
ELEVEN_KINDS = {
    "panel":   dict(r=8, fill={"base": 0.78, "translucent": 0.92, "solid": 1.0},
                    hi=0, line=0.10, shadow=0, margin=4, sheen=0),
    "dialog":  dict(r=8, fill={"base": 0.82, "translucent": 0.94, "solid": 1.0},
                    hi=0, line=0.12, shadow=20, margin=14, shadow_alpha=0.22, sheen=0),
    "tooltip": dict(r=6, fill={"base": 0.90, "translucent": 0.96, "solid": 1.0},
                    hi=0, line=0.12, shadow=10, margin=10, shadow_alpha=0.20, sheen=0),
    "widget":  dict(r=8, fill={"base": 0.74, "translucent": 0.90, "solid": 1.0},
                    hi=0, line=0.10, shadow=16, margin=14, shadow_alpha=0.18, sheen=0),
}
# novrin-glass (R39-2), for the four Novrin Glass looks: frosted glass over their deep gradient
# wallpapers. The tint is the colour scheme's (dark) window colour, so one style serves Navy,
# Violet, Emerald and Ember and text stays readable on any wallpaper; a white veil (frost, the
# mean of the design's 8.5 % to 3.5 % glass fill) and the top sheen give the frosted look, a
# white 1 px top highlight the inset edge, the light text colour at 11 % the hairline border.
# Radii: pop-ups 20, panels 18, tooltips 10 (design/glass-tokens.json). Plasma draws translucent/
# while KWin's blur and contrast run, so that is the clearest glass; base/ (no blur) is denser.
GLASS_KINDS = {
    "panel":   dict(r=18, fill={"base": 0.78, "translucent": 0.42, "solid": 1.0},
                    hi=0.24, line=0.11, shadow=0, margin=4, sheen=0.10, frost=0.06, hi_top_only=True),
    "dialog":  dict(r=20, fill={"base": 0.86, "translucent": 0.52, "solid": 1.0},
                    hi=0.24, line=0.11, shadow=28, margin=16, shadow_alpha=0.26, sheen=0.10,
                    frost=0.06, hi_top_only=True),
    "tooltip": dict(r=10, fill={"base": 0.90, "translucent": 0.66, "solid": 1.0},
                    hi=0.20, line=0.11, shadow=12, margin=10, shadow_alpha=0.24, sheen=0.08,
                    frost=0.06, hi_top_only=True),
    "widget":  dict(r=20, fill={"base": 0.74, "translucent": 0.36, "solid": 1.0},
                    hi=0.24, line=0.11, shadow=20, margin=16, shadow_alpha=0.22, sheen=0.10,
                    frost=0.06, hi_top_only=True),
}
# novrin-lucent (Release A), for the Novrin Lucent looks: GLASS_KINDS' frosted recipe made clearer
# (translucent/ fills 0.08 lower, so more of the wallpaper shows through KWin's blur) with one 16 px
# radius for panels, pop-ups, tooltips and desktop widgets. LUCENT_PLASMARC keeps the text readable.
LUCENT_KINDS = {
    "panel":   dict(GLASS_KINDS["panel"], r=16, fill={"base": 0.78, "translucent": 0.34, "solid": 1.0}),
    "dialog":  dict(GLASS_KINDS["dialog"], r=16, fill={"base": 0.86, "translucent": 0.44, "solid": 1.0}),
    "tooltip": dict(GLASS_KINDS["tooltip"], r=16, fill={"base": 0.90, "translucent": 0.58, "solid": 1.0}),
    "widget":  dict(GLASS_KINDS["widget"], r=16, fill={"base": 0.74, "translucent": 0.28, "solid": 1.0}),
}
FILES = {
    "widgets/panel-background.svg": ("panel", ["", "north-", "south-", "east-", "west-", "floating-"]),
    "dialogs/background.svg": ("dialog", [""]),
    "widgets/tooltip.svg": ("tooltip", [""]),
    "widgets/background.svg": ("widget", [""]),
}
PIECES = ["topleft", "top", "topright", "left", "center", "right", "bottomleft", "bottom", "bottomright"]

STYLE = ('<style type="text/css" id="current-color-scheme">'
         '.ColorScheme-Background{color:#f5f5f7;}'
         '.ColorScheme-Text{color:#1d1d1f;}'
         '</style>')


def f(x):
    return ("%.3f" % x).rstrip("0").rstrip(".")


class Sheet:
    """Lays elements out on a grid; every element gets an invisible bounds rect."""

    def __init__(self):
        self.parts = []
        self.y = 0

    def group(self, eid, x, y, w, h, body=""):
        self.parts.append(
            f'<g id="{eid}"><rect x="{f(x)}" y="{f(y)}" width="{f(w)}" height="{f(h)}" '
            f'fill="none" stroke="none"/>{body}</g>')


def pt(c, r, deg):
    return (c[0] + r * math.cos(math.radians(deg)), c[1] + r * math.sin(math.radians(deg)))


def sector(c, r, a0, a1):
    p0, p1 = pt(c, r, a0), pt(c, r, a1)
    return (f"M{f(c[0])},{f(c[1])} L{f(p0[0])},{f(p0[1])} "
            f"A{f(r)},{f(r)} 0 0 1 {f(p1[0])},{f(p1[1])} Z")


def annulus(c, ro, ri, a0, a1):
    o0, o1, i0, i1 = pt(c, ro, a0), pt(c, ro, a1), pt(c, ri, a0), pt(c, ri, a1)
    return (f"M{f(o0[0])},{f(o0[1])} A{f(ro)},{f(ro)} 0 0 1 {f(o1[0])},{f(o1[1])} "
            f"L{f(i1[0])},{f(i1[1])} A{f(ri)},{f(ri)} 0 0 0 {f(i0[0])},{f(i0[1])} Z")


def rect(x, y, w, h, style):
    return f'<rect x="{f(x)}" y="{f(y)}" width="{f(w)}" height="{f(h)}" style="{style}"/>'


# Corner cells: (arc centre offset inside the cell, start angle). Angles in screen degrees.
CORNERS = {"topleft": ((1, 1), 180), "topright": ((0, 1), 270),
           "bottomright": ((0, 0), 0), "bottomleft": ((1, 0), 90)}
# Edge cells: the side the outline sits on.
EDGES = {"top": "t", "bottom": "b", "left": "l", "right": "r"}


def frame(sheet, prefix, ox, oy, r, fill_op, hi, line, gid, sheen=0.22, frost=0, hi_top_only=False):
    """A rounded glass frame cut into nine pieces. Every piece is drawn only inside its
    own cell (Qt sizes an element by everything in it and ignores clipping). frost lays a white
    veil over the tinted fill; hi_top_only keeps the inner highlight to the top edge."""
    size = 3 * r
    fill = f"fill:currentColor;fill-opacity:{f(fill_op)}"
    edge = f"fill:currentColor;fill-opacity:{f(line)}"
    glow = f"fill:#ffffff;fill-opacity:{f(hi)}"
    veil = f"fill:#ffffff;fill-opacity:{f(frost)}" if frost and fill_op < 1.0 else ""
    sheen_op = 0.0 if fill_op >= 1.0 else sheen
    sheen = f"fill:url(#{gid}-sheen)"
    defs = [f'<linearGradient id="{gid}-sheen" gradientUnits="userSpaceOnUse" x1="0" y1="{f(oy)}" '
            f'x2="0" y2="{f(oy + r)}"><stop offset="0" stop-color="#ffffff" stop-opacity="{f(sheen_op)}"/>'
            f'<stop offset="1" stop-color="#ffffff" stop-opacity="0"/></linearGradient>']
    cells = {
        "topleft": (0, 0), "top": (r, 0), "topright": (2 * r, 0),
        "left": (0, r), "center": (r, r), "right": (2 * r, r),
        "bottomleft": (0, 2 * r), "bottom": (r, 2 * r), "bottomright": (2 * r, 2 * r),
    }
    for piece, (cx, cy) in cells.items():
        x, y = ox + cx, oy + cy
        top = piece.startswith("top")
        parts = []
        if piece in CORNERS:
            (kx, ky), a0 = CORNERS[piece]
            c = (x + kx * r, y + ky * r)
            parts.append(f'<path class="ColorScheme-Background" style="{fill}" d="{sector(c, r, a0, a0 + 90)}"/>')
            if veil:
                parts.append(f'<path style="{veil}" d="{sector(c, r, a0, a0 + 90)}"/>')
            if top and sheen_op:
                parts.append(f'<path style="{sheen}" d="{sector(c, r, a0, a0 + 90)}"/>')
            if hi and (top or not hi_top_only):
                parts.append(f'<path style="{glow}" d="{annulus(c, r - 1, r - 2, a0, a0 + 90)}"/>')
            if line:
                parts.append(f'<path class="ColorScheme-Text" style="{edge}" d="{annulus(c, r, r - 1, a0, a0 + 90)}"/>')
        else:
            parts.append(f'<g class="ColorScheme-Background">{rect(x, y, r, r, fill)}</g>')
            if veil:
                parts.append(rect(x, y, r, r, veil))
            if top and sheen_op:
                parts.append(rect(x, y, r, r, sheen))
            side = EDGES.get(piece)
            if side and (hi or line):
                band = {"t": (x, y, r, 1), "b": (x, y + r - 1, r, 1),
                        "l": (x, y, 1, r), "r": (x + r - 1, y, 1, r)}[side]
                inner = {"t": (x, y + 1, r, 1), "b": (x, y + r - 2, r, 1),
                         "l": (x + 1, y, 1, r), "r": (x + r - 2, y, 1, r)}[side]
                if hi and (side == "t" or not hi_top_only):
                    parts.append(rect(*inner, glow))
                if line:
                    parts.append(f'<g class="ColorScheme-Text">{rect(*band, edge)}</g>')
        sheet.group(f"{prefix}{piece}", x, y, r, r, "".join(parts))
    return defs, size


def shadow(sheet, prefix, ox, oy, s, r, gid, a=0.20):
    """Soft shadow around a frame with corner radius r (Plasma 'shadow-' prefix), fading out
    over s pixels. KWin places the pieces around the window by the hint margins, which equal
    the edge thickness s on every side, so the shadow starts exactly at the window's edge and
    never lies under the glass (it would show through as a grey layer, H16). The corner pieces
    are s + r square and reach r pixels into the window's corner: the frame's quarter disc is
    cut out of them, so the shadow follows the rounded corner. Each piece stays in its cell."""
    defs = []
    c = s + r  # corner cell size
    span = 3 * r
    e = c + span  # x/y of the far corner cells
    cells = {
        "topleft": (0, 0, c, c), "top": (c, 0, span, s), "topright": (e, 0, c, c),
        "left": (0, c, s, span), "right": (e + r, c, s, span),
        "bottomleft": (0, e, c, c), "bottom": (c, e + r, span, s), "bottomright": (e, e, c, c),
    }

    def stops(inner):
        """Same fall-off as the edges, starting `inner` of the way out (0 for the edges)."""
        def off(v):
            return f(inner + (1 - inner) * v)
        return (f'<stop offset="0" stop-color="#000000" stop-opacity="{f(a)}"/>'
                f'<stop offset="{off(0)}" stop-color="#000000" stop-opacity="{f(a)}"/>'
                f'<stop offset="{off(0.45)}" stop-color="#000000" stop-opacity="{f(a * 0.35)}"/>'
                f'<stop offset="1" stop-color="#000000" stop-opacity="0"/>')
    for piece, (cx, cy, cw, ch) in cells.items():
        x, y = ox + cx, oy + cy
        gid_p = f"{gid}-{piece}"
        if piece in EDGES:
            x1, y1, x2, y2 = {"top": (0, y + ch, 0, y), "bottom": (0, y, 0, y + ch),
                              "left": (x + cw, 0, x, 0), "right": (x, 0, x + cw, 0)}[piece]
            defs.append(f'<linearGradient id="{gid_p}" gradientUnits="userSpaceOnUse" x1="{f(x1)}" '
                        f'y1="{f(y1)}" x2="{f(x2)}" y2="{f(y2)}">{stops(0)}</linearGradient>')
            body = rect(x, y, cw, ch, f"fill:url(#{gid_p})")
        else:
            # centre of the frame's corner arc: the cell corner that touches the window
            gx = x + (c if "left" in piece else 0)
            gy = y + (c if piece.startswith("top") else 0)
            defs.append(f'<radialGradient id="{gid_p}" gradientUnits="userSpaceOnUse" cx="{f(gx)}" '
                        f'cy="{f(gy)}" r="{f(c)}">{stops(r / c)}</radialGradient>')
            # the cell minus the frame's quarter disc (even-odd), the disc facing the window
            sx = -1 if "left" in piece else 1
            sy = -1 if piece.startswith("top") else 1
            p0, p1 = (gx + sx * r, gy), (gx, gy + sy * r)
            sweep = 1 if sx * sy > 0 else 0
            d = (f"M{f(x)},{f(y)} h{f(cw)} v{f(ch)} h{f(-cw)} Z "
                 f"M{f(gx)},{f(gy)} L{f(p0[0])},{f(p0[1])} "
                 f"A{f(r)},{f(r)} 0 0 {sweep} {f(p1[0])},{f(p1[1])} Z")
            body = f'<path fill-rule="evenodd" style="fill:url(#{gid_p})" d="{d}"/>'
        sheet.group(f"{prefix}{piece}", x, y, cw, ch, body)
    for side in ("top", "bottom", "left", "right"):
        sheet.group(f"{prefix}hint-{side}-margin", ox + e + c + 4, oy, s, s)
    return defs, e + c


def hints(sheet, ox, oy, margin):
    for side in ("top", "bottom", "left", "right"):
        sheet.group(f"hint-{side}-margin", ox, oy, margin, margin)
        ox += margin + 2


def build_svg(rel, variant, kinds=KINDS):
    kind, prefixes = FILES[rel]
    k = kinds[kind]
    sheet = Sheet()
    defs = []
    x = 0
    y = 0
    for i, prefix in enumerate(prefixes):
        fill = k.get("prefix_fill", {}).get(prefix, k["fill"])[variant]
        d, size = frame(sheet, prefix, x, y, k["r"], fill, k["hi"], k["line"],
                        f"c{i}", k.get("sheen", 0.22), k.get("frost", 0), k.get("hi_top_only", False))
        defs += d
        y += size + 8
    # one mask set (Plasma blurs only inside the shape, so the glass keeps its corners)
    d, size = frame(sheet, "mask-", x, y, k["r"], 1.0, 0, 0, "cm")
    defs += d
    y += size + 8
    # The top bar and dock carry no shadow: on the wallpaper it read as a smudge past their
    # edges (Dele, VM and hardware tests). Pop-ups, tooltips and desktop widgets keep theirs.
    if kind != "panel":
        d, size = shadow(sheet, "shadow-", x, y, k["shadow"], k["r"], "cs", k.get("shadow_alpha", 0.20))
        defs += d
        y += size + 8
    hints(sheet, x, y, k["margin"])
    y += k["margin"] + 8
    sheet.group("hint-stretch-borders", x, y, 4, 4)
    y += 12
    width = max(200, 5 * k["r"] + 3 * k["shadow"] + 8)
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{f(y)}" '
            f'viewBox="0 0 {width} {f(y)}">\n'
            f'<!-- Novrin Plasma theme: {rel} ({variant}). Generated by make-plasma-theme.py. -->\n'
            f'{STYLE}\n<defs>{"".join(defs)}</defs>\n'
            + "\n".join(sheet.parts) + "\n</svg>\n")


METADATA = {
    "KPlugin": {
        "Authors": [{"Name": "Novrin project"}],
        "Description": "Novrin glass panels, pop-ups and widgets for Dawn and Dusk",
        "Id": "novrin",
        "License": "GPL-2.0-or-later",
        "Name": "Novrin",
        "Version": "0.1",
    },
    "X-Plasma-API-Minimum-Version": "6.0",
}
PLASMARC = """[ContrastEffect]
enabled=true
contrast=0.45
intensity=1.15
saturation=1.6

[BlurBehindEffect]
enabled=true

[AdaptiveTransparency]
enabled=false
"""


# Dock task indicators (widgets/tasks.svg), Dele 6 Dec: KDE's square highlight poked out of the
# dock's rounded edge. Each state is a 9-piece frame whose fill is a rounded tile inset from the
# task's edges, so it stays inside the dock, plus a short bar under the icon drawn only in the
# "bottom" piece: the corners are TASK_R wide, so the bar is the task width minus 2 * TASK_R.
TASK_R = 18        # corner cell size; the tile's radius is TASK_R - TASK_INSET
TASK_INSET = 3     # tile inset from the task's edges
TASK_BAR = 3       # bar thickness
TASK_BAR_GAP = 2   # bar distance from the task's bottom edge
# Content margins (Release three): without them Plasma pads each task by the TASK_R pieces and the
# icons shrink to a third of the dock. Bottom leaves room for the bar under the icon.
TASK_MARGINS = {"top": 4, "bottom": TASK_BAR + TASK_BAR_GAP + 1, "left": 4, "right": 4}
TASK_STYLE = ('<style type="text/css" id="current-color-scheme">'
              '.ColorScheme-Text{color:#1d1d1f;}'
              '.ColorScheme-Highlight{color:#2f6feb;}'
              '.ColorScheme-NegativeText{color:#d93838;}'
              '</style>')
# state: (tile class, tile opacity, bar class, bar opacity); opacity 0 draws nothing.
TASK_STATES = {
    "normal":    ("ColorScheme-Text", 0.0, "ColorScheme-Text", 0.45),
    "minimized": ("ColorScheme-Text", 0.0, "ColorScheme-Text", 0.25),
    "hover":     ("ColorScheme-Text", 0.08, "ColorScheme-Text", 0.45),
    "focus":     ("ColorScheme-Highlight", 0.16, "ColorScheme-Highlight", 1.0),
    "attention": ("ColorScheme-NegativeText", 0.16, "ColorScheme-NegativeText", 1.0),
}


def lucent_corner(x, y, r, i, t, piece):
    """A corner cell of a tile inset i from the task's edges with a radius-t corner (t < r - i)."""
    # Drawn as the top-left corner in cell coordinates (u, v), then mirrored into place.
    mx, my = piece.endswith("right"), piece.startswith("bottom")
    def p(u, v):
        return f"{f(x + (r - u if mx else u))},{f(y + (r - v if my else v))}"
    sweep = 0 if mx != my else 1
    return (f"M{p(i, i + t)} A{f(t)},{f(t)} 0 0 {sweep} {p(i + t, i)} "
            f"L{p(r, i)} L{p(r, r)} L{p(i, r)} Z")


def task_frame(sheet, prefix, ox, oy, tile_cls, tile_op, bar_cls, bar_op, tile_r=None):
    r, i = TASK_R, TASK_INSET
    tile = f"fill:currentColor;fill-opacity:{f(tile_op)}"
    bar = f"fill:currentColor;fill-opacity:{f(bar_op)}"
    cells = {
        "topleft": (0, 0), "top": (r, 0), "topright": (2 * r, 0),
        "left": (0, r), "center": (r, r), "right": (2 * r, r),
        "bottomleft": (0, 2 * r), "bottom": (r, 2 * r), "bottomright": (2 * r, 2 * r),
    }
    for piece, (cx, cy) in cells.items():
        x, y = ox + cx, oy + cy
        parts = []
        if tile_op:
            if piece in CORNERS:
                if tile_r is None:
                    (kx, ky), a0 = CORNERS[piece]
                    c = (x + kx * r, y + ky * r)
                    d = sector(c, r - i, a0, a0 + 90)
                else:
                    d = lucent_corner(x, y, r, i, tile_r, piece)
                parts.append(f'<path class="{tile_cls}" style="{tile}" d="{d}"/>')
            else:
                bx, by, bw, bh = x, y, r, r
                if piece == "top":
                    by, bh = y + i, r - i
                elif piece == "bottom":
                    bh = r - i
                elif piece == "left":
                    bx, bw = x + i, r - i
                elif piece == "right":
                    bw = r - i
                parts.append(f'<g class="{tile_cls}">{rect(bx, by, bw, bh, tile)}</g>')
        if piece == "bottom" and bar_op:
            parts.append(f'<g class="{bar_cls}">{rect(x, y + r - TASK_BAR_GAP - TASK_BAR, r, TASK_BAR, bar)}</g>')
        sheet.group(f"{prefix}-{piece}", x, y, r, r, "".join(parts))
    mx = ox + 3 * r + 2
    for side, m in TASK_MARGINS.items():
        sheet.group(f"{prefix}-hint-{side}-margin", mx, oy, m, m)
        mx += m + 2
    return 3 * r


def build_tasks_svg(tile_r=None, label=""):
    sheet = Sheet()
    y = 0
    for state, (tile_cls, tile_op, bar_cls, bar_op) in TASK_STATES.items():
        y += task_frame(sheet, state, 0, y, tile_cls, tile_op, bar_cls, bar_op, tile_r) + 8
    sheet.group("hint-stretch-borders", 0, y, 4, 4)
    y += 12
    width = 3 * TASK_R + 2 + sum(m + 2 for m in TASK_MARGINS.values()) + 8
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{f(y)}" '
            f'viewBox="0 0 {width} {f(y)}">\n'
            f'<!-- Novrin Plasma theme: widgets/tasks.svg{label}. Generated by make-plasma-theme.py. -->\n'
            f'{TASK_STYLE}\n' + "\n".join(sheet.parts) + "\n</svg>\n")


# Eleven's task indicators follow Windows 11's taskbar: a short rounded pill centred under a
# running app's icon, a wider accent pill under the focused one, a small rounded tile on hover.
# A nine-piece frame has no fixed-size centre piece, so the pill sits mid-"bottom" and stretches
# with it: the "bottom" cell is ELEVEN_TASK_SPAN wide, the 48 px Eleven taskbar's square task
# less its two corners, so at that size the pills draw at their nominal widths.
ELEVEN_TASK_C = 8        # corner cell size; the tile's radius is ELEVEN_TASK_C - ELEVEN_TASK_INSET
ELEVEN_TASK_INSET = 2    # tile inset from the task's edges
ELEVEN_TASK_SPAN = 32    # width of the top, center and bottom cells
ELEVEN_TASK_STYLE = ('<style type="text/css" id="current-color-scheme">'
                     '.ColorScheme-Text{color:#1d1d1f;}'
                     '.ColorScheme-Highlight{color:#2f6feb;}'
                     '.ColorScheme-NeutralText{color:#744000;}'
                     '</style>')
# state: (tile class, tile opacity, pill class, pill opacity, pill width); opacity 0 draws nothing.
# Attention keeps the running pill's width (the app is not focused) but turns tile and pill amber.
ELEVEN_TASK_STATES = {
    "normal":    ("ColorScheme-Text", 0.0, "ColorScheme-Text", 0.55, 6),
    "minimized": ("ColorScheme-Text", 0.0, "ColorScheme-Text", 0.30, 6),
    "hover":     ("ColorScheme-Text", 0.08, "ColorScheme-Text", 0.55, 6),
    "focus":     ("ColorScheme-Text", 0.06, "ColorScheme-Highlight", 1.0, 16),
    "attention": ("ColorScheme-NeutralText", 0.16, "ColorScheme-NeutralText", 1.0, 6),
    # Hovering a state keeps its pill and adds the hover tile (hover's 0.08 text tile, or the
    # state's own amber one), so the focused app stays wide under the cursor.
    "minimized-hover": ("ColorScheme-Text", 0.08, "ColorScheme-Text", 0.30, 6),
    "focus-hover":     ("ColorScheme-Text", 0.12, "ColorScheme-Highlight", 1.0, 16),
    "attention-hover": ("ColorScheme-NeutralText", 0.24, "ColorScheme-NeutralText", 1.0, 6),
}


def eleven_task_frame(sheet, prefix, ox, oy, tile_cls, tile_op, pill_cls, pill_op, pill_w):
    c, s, i = ELEVEN_TASK_C, ELEVEN_TASK_SPAN, ELEVEN_TASK_INSET
    tile = f"fill:currentColor;fill-opacity:{f(tile_op)}"
    pill = f"fill:currentColor;fill-opacity:{f(pill_op)}"
    cells = {
        "topleft": (0, 0, c), "top": (c, 0, s), "topright": (c + s, 0, c),
        "left": (0, c, c), "center": (c, c, s), "right": (c + s, c, c),
        "bottomleft": (0, 2 * c, c), "bottom": (c, 2 * c, s), "bottomright": (c + s, 2 * c, c),
    }
    for piece, (cx, cy, w) in cells.items():
        x, y, h = ox + cx, oy + cy, c
        parts = []
        if tile_op:
            if piece in CORNERS:
                (kx, ky), a0 = CORNERS[piece]
                k = (x + kx * c, y + ky * c)
                parts.append(f'<path class="{tile_cls}" style="{tile}" d="{sector(k, c - i, a0, a0 + 90)}"/>')
            else:
                bx, by, bw, bh = x, y, w, h
                if piece == "top":
                    by, bh = y + i, h - i
                elif piece == "bottom":
                    bh = h - i
                elif piece == "left":
                    bx, bw = x + i, w - i
                elif piece == "right":
                    bw = w - i
                parts.append(f'<g class="{tile_cls}">{rect(bx, by, bw, bh, tile)}</g>')
        if piece == "bottom" and pill_op:
            px, py = x + (s - pill_w) / 2, y + c - TASK_BAR_GAP - TASK_BAR
            parts.append(f'<g class="{pill_cls}"><rect x="{f(px)}" y="{f(py)}" width="{f(pill_w)}" '
                         f'height="{f(TASK_BAR)}" rx="{f(TASK_BAR / 2)}" style="{pill}"/></g>')
        sheet.group(f"{prefix}-{piece}", x, y, w, h, "".join(parts))
    mx = ox + 2 * c + s + 2
    for side, m in TASK_MARGINS.items():
        sheet.group(f"{prefix}-hint-{side}-margin", mx, oy, m, m)
        mx += m + 2
    return 3 * c


def build_eleven_tasks_svg():
    sheet = Sheet()
    y = 0
    for state, spec in ELEVEN_TASK_STATES.items():
        y += eleven_task_frame(sheet, state, 0, y, *spec) + 8
    sheet.group("hint-stretch-borders", 0, y, 4, 4)
    y += 12
    width = 2 * ELEVEN_TASK_C + ELEVEN_TASK_SPAN + 2 + sum(m + 2 for m in TASK_MARGINS.values()) + 8
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{f(y)}" '
            f'viewBox="0 0 {width} {f(y)}">\n'
            '<!-- Novrin Plasma theme: widgets/tasks.svg (Eleven). Generated by make-plasma-theme.py. -->\n'
            f'{ELEVEN_TASK_STYLE}\n' + "\n".join(sheet.parts) + "\n</svg>\n")


# Lucent keeps the 18 px corner cells, so the bar under the icon keeps its width, and draws the
# tile's corners at radius LUCENT_TASK_TILE_R inside them: a squarer tile, like the 16 px glass.
LUCENT_TASK_TILE_R = 8


def build_lucent_tasks_svg():
    return build_tasks_svg(LUCENT_TASK_TILE_R, " (Lucent)")


# Styles whose task indicators differ from build_tasks_svg's.
TASK_SVGS = {"novrin-eleven": build_eleven_tasks_svg, "novrin-lucent": build_lucent_tasks_svg}


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def metadata(sid, name, description):
    meta = json.loads(json.dumps(METADATA))
    meta["KPlugin"].update(Id=sid, Name=name, Description=description)
    return meta


MAC_PLASMARC = """[ContrastEffect]
enabled=true
contrast=0.35
intensity=1.1
saturation=1.9

[BlurBehindEffect]
enabled=true

[AdaptiveTransparency]
enabled=false
"""
ELEVEN_PLASMARC = """[ContrastEffect]
enabled=true
contrast=0.2
intensity=1.05
saturation=1.2

[BlurBehindEffect]
enabled=true

[AdaptiveTransparency]
enabled=false
"""
# Glass: strong blur and a saturation lift so the wallpaper's colour glows through the frost.
GLASS_PLASMARC = """[ContrastEffect]
enabled=true
contrast=0.30
intensity=1.0
saturation=1.8

[BlurBehindEffect]
enabled=true

[AdaptiveTransparency]
enabled=false
"""
# Lucent: clearer glass than Glass, so a lighter contrast pass and a little less saturation keep
# the wallpaper's own colours under KWin's blur.
LUCENT_PLASMARC = """[ContrastEffect]
enabled=true
contrast=0.22
intensity=1.0
saturation=1.7

[BlurBehindEffect]
enabled=true

[AdaptiveTransparency]
enabled=false
"""
# id: (metadata, plasmarc, glass recipe). Every style ships the same set of files, so none
# falls back to a stock theme's frames.
STYLES = {
    "novrin": (METADATA, PLASMARC, KINDS),
    "novrin-mac": (metadata("novrin-mac", "Novrin Mac",
                            "Novrin clear glass with large rounded corners and soft shadows, for Dawn and Dusk"),
                   MAC_PLASMARC, MAC_KINDS),
    "novrin-eleven": (metadata("novrin-eleven", "Novrin Eleven",
                               "Novrin frosted, flat panels and pop-ups with small corners, for Dawn and Dusk"),
                      ELEVEN_PLASMARC, ELEVEN_KINDS),
    "novrin-glass": (metadata("novrin-glass", "Novrin Glass",
                              "Novrin frosted glass panels and pop-ups for the Novrin Glass looks"),
                     GLASS_PLASMARC, GLASS_KINDS),
    "novrin-lucent": (metadata("novrin-lucent", "Novrin Lucent",
                               "Novrin clear frosted glass with 16 px corners for the Novrin Lucent looks"),
                      LUCENT_PLASMARC, LUCENT_KINDS),
}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__.strip().splitlines()[2])
    for sid, (meta, plasmarc, kinds) in STYLES.items():
        root = os.path.join(sys.argv[1], sid)
        write(os.path.join(root, "metadata.json"), json.dumps(meta, indent=4, sort_keys=True) + "\n")
        write(os.path.join(root, "plasmarc"), plasmarc)
        count = 0
        for rel in sorted(FILES):
            for variant, sub in (("base", ""), ("translucent", "translucent"), ("solid", "solid")):
                write(os.path.join(root, sub, rel), build_svg(rel, variant, kinds))
                count += 1
        # Task indicators look the same in every variant: one file, Plasma falls back to it.
        write(os.path.join(root, "widgets", "tasks.svg"), TASK_SVGS.get(sid, build_tasks_svg)())
        count += 1
        print(f"{sid}: {count} frames")


if __name__ == "__main__":
    main()
