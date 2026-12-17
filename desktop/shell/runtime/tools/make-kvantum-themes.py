#!/usr/bin/env python3
"""Generate the Novrin application style (Kvantum themes for every Novrin theme).

Usage: make-kvantum-themes.py [<output-dir>]   (default: the runtime kvantum/ folder)

Source of values: design/components/application-style/README.md (ChatGPT, message 044,
governance commit 33cee15). Every shape here is original Novrin geometry written for this
script; no artwork from any Kvantum theme is used. Kvantum itself is GPL-3.0-or-later (D20).
The output is two folders per theme, <Name>/<Name>.kvconfig and <Name>/<Name>.svg, ready for
/usr/share/Kvantum. Re-run this script rather than editing the output by hand.

Control shapes come from SHAPES: "novrin" (the original values, used by Novrin and every accent
family), "mac" (NovrinMacDawn/NovrinMacDusk: pill buttons with a soft vertical gradient, 6 px
fields with a wide focus ring, overlay scroll bars) and "eleven"
(NovrinElevenDawn/NovrinElevenDusk: flat, 4 px corners, an accent underline on focused fields)
and "glass" (NovrinGlassNavy/Violet/Emerald/Ember, R39-2: frosted glass on the dark backdrops of
design/glass-tokens.json, 12 px buttons, 10 px rows, translucent blurred menus and tooltips;
normal windows stay opaque) and "lucent" (NovrinLucent/NovrinLucentDark, Release A, from
design/lucent-tokens.json: capsule push buttons, line edits and combo boxes, 8 px tool buttons, tabs
and rows, 13 px menus with 28 px rows, frosted menus and tooltips as Glass's; the toolbar stays
unpainted, so it shows the window colour the title bar is drawn in, with no line between them).
Context menus are the same in every theme (R13): 10 px corners, a blurred translucent surface,
24 px rows whose highlight is an inset accent pill with white text, inset separators.
"""
import importlib.util
import json
import pathlib
import sys

PALETTES = {
    "Dawn": dict(
        background="#F5F5F7", surface="#FFFFFF", subtle="#ECECEF", foreground="#1D1D1F",
        secondary="#5C5C61", edge="#626268", divider="#DCDCE0", focus="#1747AF",
        accent="#2F6FEB", accentHover="#285FD1", accentPressed="#204FB5", onAccent="#FFFFFF",
        hover="#E8EDF7", pressed="#D8E3F7", disabledFill="#E7E8ED", disabledText="#65656D",
        disabledEdge="#B9BAC2", track="#ECECEF", thumb="#626268", thumbHover="#4F4F55",
        thumbPressed="#3B3B42", glass="#F6F6F8", shadow="#161C31", shadowAlpha=0.18,
        menuShadowAlpha=0.18),
    "Dusk": dict(
        background="#171719", surface="#252527", subtle="#303033", foreground="#F5F5F7",
        secondary="#B7B7BE", edge="#A9A9AF", divider="#39393D", focus="#A8C7FF",
        accent="#7AA7FF", accentHover="#8BB3FF", accentPressed="#6E9BF0", onAccent="#141416",
        hover="#303A4A", pressed="#394760", disabledFill="#34343A", disabledText="#A1A1AA",
        disabledEdge="#53535B", track="#303033", thumb="#A9A9AF", thumbHover="#C0C0C7",
        thumbPressed="#D7D7DC", glass="#1A1A1E", shadow="#000000", shadowAlpha=0.38,
        menuShadowAlpha=0.36),
}

THEME_NAMES = {"Dawn": "Novrin", "Dusk": "NovrinDark"}

# Accent families for the other Novrin themes (design/tokens.json "themes" and "accents").
# Each family gets a light theme <Family> and a dark theme <Family>Dark built on the Dawn and
# Dusk palettes; only the accent and the colours tinted by it change. "Novrin" (blue) is the
# Dawn/Dusk pair above, kept exactly as specified.
FAMILIES = {
    "NovrinCoast": {"light": "#0F766E", "dark": "#5EC4B8"},     # Coast: teal (#0F766E in tokens)
    "NovrinEmber": {"light": "#B8560E", "dark": "#F2A65A"},     # Ember: accents.orange
    "NovrinSage": {"light": "#465B50", "dark": "#A8B9AB"},      # Sage: accents.sage
    "NovrinGraphite": {"light": "#5B6170", "dark": "#D1D5DB"},  # Graphite: accents.graphite
}


def _mix(a, b, t):
    """Blend colour a towards colour b by t (0..1); #RRGGBB in and out."""
    ca = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
    cb = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02X}" for x, y in zip(ca, cb))


def _luminance(c):
    def ch(i):
        v = int(c[i:i + 2], 16) / 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(1) + 0.7152 * ch(3) + 0.0722 * ch(5)


def contrast(a, b):
    la, lb = sorted((_luminance(a), _luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def menu_highlight(p):
    """The accent, darkened only as far as white menu text needs for 4.5:1 contrast (R13).

    Light themes mostly keep their accent; the light accents of dark themes get a deeper shade,
    as the macOS dark menu highlight is a saturated colour under white text. A palette with a
    "selection" (Lucent's dark theme) uses its colour scheme's selection instead.
    """
    if "selection" in p:
        return p["selection"]
    for step in range(21):
        colour = _mix(p["accent"], "#000000", step * 0.05)
        if contrast(colour, MENU_TEXT_SELECTED) >= 4.5:
            return colour
    return colour


def is_dark(p):
    return _luminance(p["background"]) < 0.5


def selection(p):
    """(fill, text) of a selected row: dark themes put white text on the deepened accent of their
    menu highlight (R13), as KIO's Places panel draws a selected row's text in the normal (light)
    text colour whenever the window is inactive; light themes keep the accent under onAccent."""
    if is_dark(p):
        return menu_highlight(p), MENU_TEXT_SELECTED
    return p["accent"], p["onAccent"]


def family_palette(mode, accent):
    """The Dawn or Dusk palette with every accent-tinted colour derived from accent."""
    p = dict(PALETTES[mode])
    if mode == "Dawn":
        p.update(accent=accent, accentHover=_mix(accent, "#000000", 0.12),
                 accentPressed=_mix(accent, "#000000", 0.25), focus=_mix(accent, "#000000", 0.30),
                 hover=_mix(accent, "#FFFFFF", 0.90), pressed=_mix(accent, "#FFFFFF", 0.80),
                 onAccent="#FFFFFF")
    else:
        bg = p["background"]
        p.update(accent=accent, accentHover=_mix(accent, "#FFFFFF", 0.12),
                 accentPressed=_mix(accent, "#000000", 0.10), focus=_mix(accent, "#FFFFFF", 0.30),
                 hover=_mix(accent, bg, 0.80), pressed=_mix(accent, bg, 0.70), onAccent="#141416")
    return p


# Shaped styles: one Dawn and one Dusk theme each, on the Novrin (blue) palettes.
SHAPED = {"NovrinMac": "mac", "NovrinEleven": "eleven"}

# Novrin Glass (R39-2): one dark theme per colour style of design/glass-tokens.json, coloured as
# its colour scheme (make-glass-schemes.py, whose helpers are reused here).
GLASS_TOKENS = pathlib.Path(__file__).resolve().parents[4] / "design" / "glass-tokens.json"
_spec = importlib.util.spec_from_file_location(
    "make_glass_schemes", pathlib.Path(__file__).resolve().with_name("make-glass-schemes.py"))
mgs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mgs)


def glass_palette(style):
    """A dark palette from one glass colour style: window b2, views and fields b3, buttons,
    menus and tooltips the frosted glass fill over b2, #eef2ff text. The accent is g2 deepened
    until white reads on it at 4.8:1, the scheme's selection colour, so selected rows, menu
    highlights and toggled controls carry white text; hover is g1 and focus the highlight hi."""
    b1, b2, b3 = (c.upper() for c in style["backdrop"])
    g1, g2 = style["accent"][0].upper(), style["accent"][1].upper()
    text = mgs.TEXT
    surface = mgs.mix(b2, "#FFFFFF", mgs.GLASS_FILL)
    accent = mgs.mcs.deepened(g2, 4.8)
    return dict(
        background=b2, surface=surface, view=b3, subtle=mgs.mix(b3, "#FFFFFF", 0.04),
        foreground=text, secondary=mgs.over(mgs.SECONDARY, b2),
        edge=mgs.mix(b2, text, 0.55), border=mgs.mix(surface, "#FFFFFF", 0.11),
        divider=mgs.mix(b2, "#FFFFFF", 0.11), focus=style["highlight"].upper(),
        accent=accent, accentHover=g1, accentPressed=_mix(accent, "#000000", 0.10),
        onAccent=MENU_TEXT_SELECTED, hover=_mix(g2, b2, 0.75), pressed=_mix(g2, b2, 0.60),
        disabledFill=mgs.mix(b2, "#FFFFFF", 0.05), disabledText=mgs.mix(text, b2, 0.45),
        disabledEdge=mgs.mix(b2, "#FFFFFF", 0.20), track=mgs.mix(b2, "#FFFFFF", 0.10),
        thumb=mgs.mix(b2, text, 0.45), thumbHover=mgs.mix(b2, text, 0.60),
        thumbPressed=mgs.mix(b2, text, 0.75), glass=b1, shadow="#000000", shadowAlpha=0.38,
        menuShadowAlpha=0.40, link=style["highlight"].upper())


def glass_themes():
    tokens = json.loads(GLASS_TOKENS.read_text(encoding="utf-8"))
    return [(mgs.file_name(sid), glass_palette(style)) for sid, style in tokens["colourStyles"].items()]


# Novrin Lucent (Release A): a light and a dark theme from design/lucent-tokens.json, coloured as
# their colour schemes (make-lucent-schemes.py). Built like glass_palette, for both light and dark.
LUCENT_TOKENS = pathlib.Path(__file__).resolve().parents[4] / "design" / "lucent-tokens.json"


def lucent_palette(scheme):
    """A palette from one Lucent scheme: window, view and text as the scheme's; buttons, menus and
    tooltips white tiles on the light theme and the frosted glass fill over the window on the dark
    one. Accent tints follow family_palette, so the dark selection is the accent deepened for
    white text (82,100,191 for #6D86FF), as the scheme's."""
    window, view, text, accent = (scheme[k].upper() for k in ("window", "view", "text", "accent"))
    dark = scheme["dark"]
    toward = "#FFFFFF" if dark else "#000000"
    surface = mgs.mix(window, "#FFFFFF", mgs.GLASS_FILL) if dark else "#FFFFFF"
    if dark:
        tints = dict(accentHover=_mix(accent, "#FFFFFF", 0.12), accentPressed=_mix(accent, "#000000", 0.10),
                     focus=_mix(accent, "#FFFFFF", 0.30), hover=_mix(accent, window, 0.80),
                     pressed=_mix(accent, window, 0.70), onAccent="#141416",
                     selection=mgs.mcs.deepened(accent, 4.8))
    else:
        tints = dict(accentHover=_mix(accent, "#000000", 0.12), accentPressed=_mix(accent, "#000000", 0.25),
                     focus=_mix(accent, "#000000", 0.30), hover=_mix(accent, "#FFFFFF", 0.90),
                     pressed=_mix(accent, "#FFFFFF", 0.80), onAccent="#FFFFFF")
    return dict(
        background=window, surface=surface, view=view, subtle=mgs.mix(view, toward, 0.04),
        foreground=text, secondary=mgs.mix(window, text, 0.72), edge=mgs.mix(window, text, 0.60),
        border=mgs.mix(surface, text, 0.12), divider=mgs.mix(window, text, 0.11), accent=accent,
        disabledFill=mgs.mix(window, text, 0.06), disabledText=mgs.mix(text, window, 0.40),
        disabledEdge=mgs.mix(window, text, 0.25), track=mgs.mix(window, text, 0.08),
        thumb=mgs.mix(window, text, 0.45), thumbHover=mgs.mix(window, text, 0.60),
        thumbPressed=mgs.mix(window, text, 0.75), glass=window,
        shadow="#000000" if dark else "#161C31", shadowAlpha=0.38 if dark else 0.18,
        menuShadowAlpha=0.40 if dark else 0.18, link=accent, **tints)


def lucent_themes():
    tokens = json.loads(LUCENT_TOKENS.read_text(encoding="utf-8"))
    return [(name, lucent_palette(s), s["dark"]) for name, s in tokens["schemes"].items()]


def all_themes():
    """(name, palette, is_dark, shape) for every theme this script writes, in a fixed order."""
    out = [(THEME_NAMES[mode], PALETTES[mode], mode == "Dusk", "novrin") for mode in ("Dawn", "Dusk")]
    for family, accents in FAMILIES.items():
        out.append((family, family_palette("Dawn", accents["light"]), False, "novrin"))
        out.append((family + "Dark", family_palette("Dusk", accents["dark"]), True, "novrin"))
    for family, shape in SHAPED.items():
        for mode in ("Dawn", "Dusk"):
            out.append((family + mode, PALETTES[mode], mode == "Dusk", shape))
    for name, palette in glass_themes():
        out.append((name, palette, True, "glass"))
    for name, palette, dark in lucent_themes():
        out.append((name, palette, dark, "lucent"))
    return out
SEG = 8  # length of a stretchable edge or interior piece (it is scaled to fit)


class Sheet:
    """Collects SVG elements, each in its own cell so no two elements overlap."""

    def __init__(self):
        self.parts = []
        self.defs = []
        self.x = 0
        self.y = 0
        self.row_h = 0
        self.width = 1200
        self.ids = []

    def cell(self, eid, w, h, body):
        """Add element `eid` of size w x h; body(ox, oy) returns shape markup."""
        if self.x + w > self.width:
            self.x = 0
            self.y += self.row_h + 4
            self.row_h = 0
        ox, oy = self.x, self.y
        # An invisible rectangle of exactly w x h fixes the element's bounds.
        self.parts.append(
            f'<g id="{eid}"><rect x="{ox}" y="{oy}" width="{w}" height="{h}" '
            f'fill="#000" fill-opacity="0"/>{body(ox, oy)}</g>')
        self.ids.append(eid)
        self.x += w + 4
        self.row_h = max(self.row_h, h)

    def svg(self):
        height = self.y + self.row_h + 4
        return ('<?xml version="1.0" encoding="UTF-8"?>\n'
                f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.width}" '
                f'height="{height}" viewBox="0 0 {self.width} {height}">\n'
                '<!-- Generated by make-kvantum-themes.py. Do not edit. -->\n'
                f'<defs>{"".join(self.defs)}</defs>\n' + "\n".join(self.parts) + '\n</svg>\n')




def fmt(v):
    return f"{v:g}"


def path(d, fill=None, stroke=None, width=1, extra=""):
    f = f'fill="{fill}"' if fill else 'fill="none"'
    s = f' stroke="{stroke}" stroke-width="{fmt(width)}"' if stroke else ""
    return f'<path d="{d}" {f}{s}{extra}/>'


def corner(kind, r, ox, oy):
    """Fill and stroke-centreline path builders for one r x r corner cell at (ox, oy)."""
    def P(x, y):
        return f"{fmt(ox + x)},{fmt(oy + y)}"
    R = f"{fmt(r)},{fmt(r)}"

    def fill():
        return {
            "tl": f"M{P(r, 0)} A{R} 0 0 0 {P(0, r)} L{P(r, r)} Z",
            "tr": f"M{P(0, 0)} A{R} 0 0 1 {P(r, r)} L{P(0, r)} Z",
            "bl": f"M{P(0, 0)} A{R} 0 0 0 {P(r, r)} L{P(r, 0)} Z",
            "br": f"M{P(r, 0)} A{R} 0 0 1 {P(0, r)} L{P(0, 0)} Z",
        }[kind]

    def stroke(c, width):
        """Filled annular sector: the stroke, starting c-width/2 in from the outer edge."""
        ra, rb = r - (c - width / 2), r - (c + width / 2)
        cx, cy = (r if kind in ("tl", "bl") else 0), (r if kind in ("tl", "tr") else 0)
        sx = -1 if kind in ("tl", "bl") else 1
        sy = -1 if kind in ("tl", "tr") else 1
        outer = 0 if sx * sy > 0 else 1
        return (f"M{P(cx, cy + sy * ra)} A{fmt(ra)},{fmt(ra)} 0 0 {outer} {P(cx + sx * ra, cy)} "
                f"L{P(cx + sx * rb, cy)} A{fmt(rb)},{fmt(rb)} 0 0 {1 - outer} "
                f"{P(cx, cy + sy * rb)} Z")
    return fill, stroke


def rounded_box(sheet, name, r, fill=None, layers=(), fill_opacity=1.0, grad=None, bottom=()):
    """A rounded rectangle of radius r as the nine pieces Kvantum stretches to any size.

    `layers` are (colour, width, inset) strokes drawn from the outer edge inwards.
    `grad` (top colour, bottom colour) shades `fill` vertically: the top row runs from the top
    colour to `fill`, the middle row and interior are `fill`, and the bottom row runs from `fill`
    to the bottom colour. A fully rounded (frame-expanded) control, whose middle row has no
    height, therefore still gets one smooth gradient.
    `bottom` are (colour, width) strokes along the bottom edge and bottom corners only.
    Frame width on every side equals r, so set frame.* = r in the kvconfig.
    """
    if grad:
        for row, (a, b) in (("top", (grad[0], fill)), ("bottom", (fill, grad[1]))):
            sheet.defs.append(
                f'<linearGradient id="{name}-grad-{row}" x1="0" y1="0" x2="0" y2="1">'
                f'<stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/>'
                '</linearGradient>')

    def fill_for(row):
        if not grad or row not in ("top", "bottom"):
            return fill
        return f"url(#{name}-grad-{row})"

    def paint_fill(ox, oy, w, h, row="middle"):
        colour = fill_for(row)
        if not colour:
            return ""
        op = "" if fill_opacity >= 1 else f' fill-opacity="{fill_opacity:g}"'
        return f'<rect x="{ox}" y="{oy}" width="{w}" height="{h}" fill="{colour}"{op}/>'

    sheet.cell(name, SEG, SEG, lambda ox, oy: paint_fill(ox, oy, SEG, SEG))
    for kind, suffix in (("tl", "topleft"), ("tr", "topright"), ("bl", "bottomleft"),
                         ("br", "bottomright")):
        def body(ox, oy, kind=kind):
            fill_d, stroke_d = corner(kind, r, ox, oy)
            colour = fill_for("top" if kind[0] == "t" else "bottom")
            out = path(fill_d(), fill=colour) if colour else ""
            if colour and fill_opacity < 1:
                out = path(fill_d(), fill=colour, extra=f' fill-opacity="{fill_opacity:g}"')
            for colour, width, inset in layers:
                out += path(stroke_d(inset + width / 2, width), fill=colour)
            if kind[0] == "b":
                for colour, width in bottom:
                    out += path(stroke_d(width / 2, width), fill=colour)
            return out
        sheet.cell(f"{name}-{suffix}", r, r, body)

    def edge(suffix, w, h, rect):
        def body(ox, oy):
            out = paint_fill(ox, oy, w, h, suffix)
            for colour, width, inset in layers:
                x, y, rw, rh = rect(ox, oy, inset, width)
                out += f'<rect x="{fmt(x)}" y="{fmt(y)}" width="{fmt(rw)}" height="{fmt(rh)}" fill="{colour}"/>'
            if suffix == "bottom":
                for colour, width in bottom:
                    x, y, rw, rh = rect(ox, oy, 0, width)
                    out += f'<rect x="{fmt(x)}" y="{fmt(y)}" width="{fmt(rw)}" height="{fmt(rh)}" fill="{colour}"/>'
            return out
        sheet.cell(f"{name}-{suffix}", w, h, body)

    edge("top", SEG, r, lambda ox, oy, i, wd: (ox, oy + i, SEG, wd))
    edge("bottom", SEG, r, lambda ox, oy, i, wd: (ox, oy + r - i - wd, SEG, wd))
    edge("left", r, SEG, lambda ox, oy, i, wd: (ox + i, oy, wd, SEG))
    edge("right", r, SEG, lambda ox, oy, i, wd: (ox + r - i - wd, oy, wd, SEG))

def inset_box(sheet, name, r, gap, fill):
    """A filled rounded rectangle drawn `gap` px inside nine pieces of frame width r (R8-9).

    Kvantum stretches a list row's highlight over the whole row, so selected rows next to each
    other merged into one block. The outer `gap` px of every piece stay transparent: each row's
    highlight is inset, with 2 x gap between neighbours. Set frame.* = r in the kvconfig.
    """
    ir = r - gap
    sheet.cell(name, SEG, SEG, lambda ox, oy: f'<rect x="{ox}" y="{oy}" width="{SEG}" height="{SEG}" fill="{fill}"/>')
    for kind, suffix in (("tl", "topleft"), ("tr", "topright"), ("bl", "bottomleft"), ("br", "bottomright")):
        def body(ox, oy, kind=kind):
            # The inner quarter disc of radius ir sits in the corner of the r x r cell next to
            # the interior; the gap-wide outer band stays empty.
            dx = gap if kind[1] == "l" else 0
            dy = gap if kind[0] == "t" else 0
            fill_d, _ = corner(kind, ir, ox + dx, oy + dy)
            return path(fill_d(), fill=fill)
        sheet.cell(f"{name}-{suffix}", r, r, body)
    rect = lambda x, y, w, h: f'<rect x="{fmt(x)}" y="{fmt(y)}" width="{fmt(w)}" height="{fmt(h)}" fill="{fill}"/>'
    sheet.cell(f"{name}-top", SEG, r, lambda ox, oy: rect(ox, oy + gap, SEG, ir))
    sheet.cell(f"{name}-bottom", SEG, r, lambda ox, oy: rect(ox, oy, SEG, ir))
    sheet.cell(f"{name}-left", r, SEG, lambda ox, oy: rect(ox + gap, oy, ir, SEG))
    sheet.cell(f"{name}-right", r, SEG, lambda ox, oy: rect(ox, oy, ir, SEG))


def pill_row(sheet, name, gap, rx, ry, fill):
    """A menu row highlight: a rounded pill `gap` px in from the row's left and right ends.

    The nine pieces have side frames of gap + rx and top/bottom frames of ry; the corners are
    quarter ellipses rx x ry. Set the row's frame.left/right = gap + rx, frame.top/bottom = ry.
    """
    side = gap + rx

    def rect(x, y, w, h):
        return f'<rect x="{fmt(x)}" y="{fmt(y)}" width="{fmt(w)}" height="{fmt(h)}" fill="{fill}"/>'
    sheet.cell(name, SEG, SEG, lambda ox, oy: rect(ox, oy, SEG, SEG))
    for kind, suffix in (("tl", "topleft"), ("tr", "topright"), ("bl", "bottomleft"), ("br", "bottomright")):
        def body(ox, oy, kind=kind):
            left, top = kind[1] == "l", kind[0] == "t"
            cx = ox + side if left else ox            # the ellipse centre: the pill's inner corner
            cy = oy + ry if top else oy
            ex = cx - rx if left else cx + rx         # where the arc meets the pill's side
            ey = cy - ry if top else cy + ry          # where the arc meets the pill's top/bottom
            sweep = 0 if kind in ("tl", "br") else 1
            return path(f"M{fmt(cx)},{fmt(ey)} A{fmt(rx)},{fmt(ry)} 0 0 {sweep} {fmt(ex)},{fmt(cy)} "
                        f"L{fmt(cx)},{fmt(cy)} Z", fill=fill)
        sheet.cell(f"{name}-{suffix}", side, ry, body)
    sheet.cell(f"{name}-top", SEG, ry, lambda ox, oy: rect(ox, oy, SEG, ry))
    sheet.cell(f"{name}-bottom", SEG, ry, lambda ox, oy: rect(ox, oy, SEG, ry))
    sheet.cell(f"{name}-left", side, SEG, lambda ox, oy: rect(ox + gap, oy, rx, SEG))
    sheet.cell(f"{name}-right", side, SEG, lambda ox, oy: rect(ox, oy, rx, SEG))


def frame_only(sheet, name, r, layers):
    """Outline pieces without an interior (group boxes, tab pages)."""
    rounded_box(sheet, name, r, None, layers)


def single(sheet, name, w, h, body):
    sheet.cell(name, w, h, body)


def circle(ox, oy, d, fill=None, stroke=None, width=1, inset=0):
    c = d / 2
    rad = c - inset - (width / 2 if stroke else 0)
    f = f'fill="{fill}"' if fill else 'fill="none"'
    s = f' stroke="{stroke}" stroke-width="{fmt(width)}"' if stroke else ""
    return f'<circle cx="{fmt(ox + c)}" cy="{fmt(oy + c)}" r="{fmt(rad)}" {f}{s}/>'


def chevron(ox, oy, direction, colour, size=9):
    m = size / 2
    pts = {
        "down": [(1.5, m - 1.5), (m, m + 1.5), (size - 1.5, m - 1.5)],
        "up": [(1.5, m + 1.5), (m, m - 1.5), (size - 1.5, m + 1.5)],
        "left": [(m + 1.5, 1.5), (m - 1.5, m), (m + 1.5, size - 1.5)],
        "right": [(m - 1.5, 1.5), (m + 1.5, m), (m - 1.5, size - 1.5)],
    }[direction]
    d = "M" + " L".join(f"{fmt(ox + x)},{fmt(oy + y)}" for x, y in pts)
    return path(d, stroke=colour, width=1.5, extra=' stroke-linecap="round" stroke-linejoin="round"')


def menu_shadow_pieces(sheet, name, r, depth, fill, fill_opacity, layers, colour, alpha):
    """A menu's rounded frame with its shadow, as Kvantum draws a composited menu.

    With menu_shadow_depth > 0 Kvantum paints a translucent menu as the `{name}` frame pieces
    plus the menu-normal interior only; the menu-normal frame is skipped. So each piece here is
    the shadow (outer `depth` px) and the menu's own rounded corner or edge (inner `r` px), and
    the `{name}-hint-*` rectangles tell Kvantum how much of a piece is shadow (R8-6).
    Set the menu's frame.* = r and menu_shadow_depth = depth in the kvconfig.
    """
    d = depth
    op = "" if fill_opacity >= 1 else f' fill-opacity="{fill_opacity:g}"'
    # Darkest next to the menu, fading out over `depth`; eased, not linear.
    fade = ((0, 1), (0.35, 0.45), (0.7, 0.12), (1, 0))

    def stops(at):
        return "".join(f'<stop offset="{at(t):g}" stop-color="{colour}" '
                       f'stop-opacity="{alpha * a:g}"/>' for t, a in fade)
    for side, (x1, y1, x2, y2) in {"top": (0, 1, 0, 0), "bottom": (0, 0, 0, 1),
                                   "left": (1, 0, 0, 0), "right": (0, 0, 1, 0)}.items():
        sheet.defs.append(f'<linearGradient id="{name}-{side}-lg" x1="{x1}" y1="{y1}" '
                          f'x2="{x2}" y2="{y2}">{stops(lambda t: t)}</linearGradient>')

    def band(ox, oy, w, h, side):
        return f'<rect x="{fmt(ox)}" y="{fmt(oy)}" width="{fmt(w)}" height="{fmt(h)}" fill="url(#{name}-{side}-lg)"/>'

    def body_fill(ox, oy, w, h):
        return f'<rect x="{fmt(ox)}" y="{fmt(oy)}" width="{fmt(w)}" height="{fmt(h)}" fill="{fill}"{op}/>'

    def strip(x, y, w, h):
        return f'<rect x="{fmt(x)}" y="{fmt(y)}" width="{fmt(w)}" height="{fmt(h)}" fill="{{}}"/>'

    # Corners: the menu's quarter disc of radius r, and around it a ring of shadow from r to r+d.
    for kind, suffix, (dx, dy) in (("tl", "topleft", (d, d)), ("tr", "topright", (0, d)),
                                   ("bl", "bottomleft", (d, 0)), ("br", "bottomright", (0, 0))):
        def body(ox, oy, kind=kind, suffix=suffix, dx=dx, dy=dy):
            cx = ox + (d + r if kind[1] == "l" else 0)
            cy = oy + (d + r if kind[0] == "t" else 0)
            gid = f"{name}-{suffix}-rg{ox}x{oy}"
            inner = r / (r + d)
            sheet.defs.append(
                f'<radialGradient id="{gid}" gradientUnits="userSpaceOnUse" cx="{fmt(cx)}" '
                f'cy="{fmt(cy)}" r="{fmt(r + d)}">'
                f'<stop offset="{inner:g}" stop-color="{colour}" stop-opacity="0"/>'
                + stops(lambda t: inner + (1 - inner) * t) + '</radialGradient>')
            out = f'<rect x="{ox}" y="{oy}" width="{r + d}" height="{r + d}" fill="url(#{gid})"/>'
            fill_d, stroke_d = corner(kind, r, ox + dx, oy + dy)
            out += path(fill_d(), fill=fill, extra=op)
            for lc, width, inset in layers:
                out += path(stroke_d(inset + width / 2, width), fill=lc)
            return out
        sheet.cell(f"{name}-{suffix}", r + d, r + d, body)

    # Edges: a shadow band of depth d outside, the menu's edge row of r inside.
    def edge(side, w, h):
        def body(ox, oy):
            if side == "top":
                out = band(ox, oy, w, d, side) + body_fill(ox, oy + d, w, r)
                rects = [(ox, oy + d + i, w, lw, c) for c, lw, i in layers]
            elif side == "bottom":
                out = body_fill(ox, oy, w, r) + band(ox, oy + r, w, d, side)
                rects = [(ox, oy + r - i - lw, w, lw, c) for c, lw, i in layers]
            elif side == "left":
                out = band(ox, oy, d, h, side) + body_fill(ox + d, oy, r, h)
                rects = [(ox + d + i, oy, lw, h, c) for c, lw, i in layers]
            else:
                out = body_fill(ox, oy, r, h) + band(ox + r, oy, d, h, side)
                rects = [(ox + r - i - lw, oy, lw, h, c) for c, lw, i in layers]
            for x, y, rw, rh, c in rects:
                out += strip(x, y, rw, rh).format(c)
            return out
        sheet.cell(f"{name}-{side}", w, h, body)
    edge("top", SEG, r + d)
    edge("bottom", SEG, r + d)
    edge("left", r + d, SEG)
    edge("right", r + d, SEG)
    # Hints: Kvantum takes shadow = margin x (hint extent / piece extent) on each side.
    for side, (w, h) in {"top": (1, d), "bottom": (1, d), "left": (d, 1), "right": (d, 1)}.items():
        sheet.cell(f"{name}-hint-{side}", w, h, lambda ox, oy: "")


# Corner radii from the spec (logical px). Kvantum's frame width equals the radius.
# Kvantum sets a control's height to text + 2 x frame width, so a 10 px button radius would give
# 36 px; 8 px keeps the spec's 32 px height (recorded as a deviation in message 045).
R_BUTTON, R_FIELD, R_TAB, R_MENU, R_ITEM, R_GROUP = 8, 8, 8, 10, 6, 8
SCROLL_LANE = 14
# Menus (R8-6): shadow depth in px and how opaque the menu surface is.
MENU_SHADOW, MENU_OPACITY = 10, 0.88
# Context menus (R13), the same in every shape. The menu's frame is its corner radius (R_MENU),
# which Kvantum also uses as the menu's top and bottom padding. Rows span the menu's side frames
# (spread_menuitems) and draw their highlight MENU_PILL_GAP px in from the menu's sides, as an
# accent pill with corners of MENU_PILL_RX x MENU_ROW_FRAME px. A row is the font height plus
# 2 x MENU_ROW_FRAME (24 px with the 16 px Inter 10 line).
MENU_PILL_GAP, MENU_PILL_RX, MENU_ROW_FRAME = 5, 5, 4
MENU_ROW_SIDE = MENU_PILL_GAP + MENU_PILL_RX   # the row's left and right frame width
MENU_TEXT_SELECTED = "#FFFFFF"
MENU_SEPARATOR = 9   # menu_separator_height: a 1 px line in a 9 px row
# Progress bars (R13), which Kvantum also uses for KCapacityBar (Dolphin's free-space bar in the
# status bar): 8 px capsules (frame = half the thickness), an accent fill on a subtle track of
# the text colour over the window (as KIO's own Places capacity bars: 20 %, here 15 %).
PROGRESS = 8
# List rows (R8-9): transparent margin around each row's highlight.
ROW_GAP = 2

# Control shapes per style. "novrin" holds the values above and draws exactly what it always
# did. Keys: radii (button, tbutton, field, tab, menu, item, group, check_rx), button_frame
# (kvconfig frame width of push buttons), expansion (Kvantum frame.expansion of push buttons:
# a button no taller than this is drawn fully rounded), gradient (how far the bottom of a
# button darkens, 0 = flat), soft_edge (button outline mixed towards the fill), ring (focus
# ring width), underline (accent line under a focused field, 0 = none), transient (overlay
# scroll bars). Menu rows are not per shape (R13): see MENU_* above. Optional keys (glass):
# row (list row radius and frame, default field), menu_opacity (default MENU_OPACITY) and
# tooltip_opacity (default opaque). Optional keys (lucent): field_draw (radius the line edit is
# drawn with, default field; with expand_also=("LineEdit",) the push buttons' frame expansion
# reaches line edits and they are drawn fully rounded on a field-sized frame) and menu_row (menu
# rows' top and bottom frame, default MENU_ROW_FRAME).
SHAPES = {
    "novrin": dict(button=R_BUTTON, tbutton=R_ITEM + 2, field=R_FIELD, tab=R_TAB, menu=R_MENU,
                   item=R_ITEM, group=R_GROUP, check_rx=3.5, button_frame=R_BUTTON, expansion=0,
                   gradient=0, soft_edge=0, ring=2, underline=0, transient=False),
    "mac": dict(button=16, tbutton=6, field=6, tab=6, menu=R_MENU, item=5, group=8, check_rx=3.5,
                button_frame=6, expansion=48, gradient=0.05, soft_edge=0.45, ring=3, underline=0,
                transient=True),
    "eleven": dict(button=4, tbutton=4, field=4, tab=4, menu=R_MENU, item=4, group=4, check_rx=4,
                   button_frame=4, expansion=0, gradient=0, soft_edge=0.55, ring=2, underline=2,
                   transient=False),
    # Glass: 12 px button corners kept on the 32 px Novrin button height by a 24 px frame
    # expansion (an 8 px frame drawn with 12 px corners), 10 px rows, frosted menus and tooltips.
    "glass": dict(button=12, tbutton=10, field=R_FIELD, tab=10, menu=R_MENU, item=R_ITEM,
                  group=12, check_rx=4, button_frame=R_BUTTON, expansion=24, gradient=0,
                  soft_edge=0, ring=2, underline=0, transient=False, row=10, menu_opacity=0.84,
                  tooltip_opacity=0.84),
    # Lucent: capsules for push buttons, line edits and combo boxes (16 px corners on 8 px frames,
    # fully rounded up to 48 px tall), 8 px everything else, 13 px menus with 28 px rows (16 px
    # line + 2 x 6), the highlight MENU_PILL_GAP (5) px in from the menu's sides; Glass's menus.
    "lucent": dict(button=16, tbutton=8, field=R_FIELD, field_draw=16, tab=8, menu=13, item=8,
                   group=8, check_rx=4, button_frame=R_BUTTON, expansion=48, gradient=0,
                   soft_edge=0, ring=2, underline=0, transient=False, row=8, menu_opacity=0.84,
                   tooltip_opacity=0.84, menu_row=6, expand_also=("LineEdit",)),
}


def build_svg(p, shape="novrin"):
    sh = SHAPES[shape]
    s = Sheet()
    ring = (p["focus"], sh["ring"], 0)
    edge = (p.get("border", p["edge"]), 1, 0)
    menu_opacity = sh.get("menu_opacity", MENU_OPACITY)
    # Push buttons: a softer outline and an optional gradient where the shape asks for them.
    bedge = (_mix(p["edge"], p["surface"], sh["soft_edge"]), 1, 0) if sh["soft_edge"] else edge
    rb = sh["button"]

    def btn(name, colour, layers):
        g = sh["gradient"]
        grad = (_mix(colour, "#FFFFFF", g), _mix(colour, "#000000", g)) if g else None
        rounded_box(s, name, rb, colour, layers, grad=grad)

    # Push buttons. "focused" is what Kvantum paints for hover and for keyboard focus.
    btn("button-normal", p["surface"], [bedge])
    btn("button-focused", p["hover"], [bedge])
    rounded_box(s, "button-focus", rb, None, [ring])
    btn("button-pressed", p["pressed"], [bedge])
    btn("button-toggled", p["accent"], [(p["accent"], 1, 0)])
    # Tool buttons are flat until used.
    rt = sh["tbutton"]
    rounded_box(s, "tbutton-normal", rt, None, [])
    rounded_box(s, "tbutton-focused", rt, p["hover"], [])
    rounded_box(s, "tbutton-focus", rt, None, [ring])
    rounded_box(s, "tbutton-pressed", rt, p["pressed"], [])
    rounded_box(s, "tbutton-toggled", rt, p["accent"], [])
    # Text fields (also combo boxes and spin boxes). With an underline the focused field keeps
    # its outline and gains an accent line along the bottom instead of a ring.
    rf = sh["field"]
    rl = sh.get("field_draw", rf)
    field_fill = p.get("view", p["surface"])
    rounded_box(s, "lineedit-normal", rl, field_fill, [bedge if sh["underline"] else edge])
    if sh["underline"]:
        rounded_box(s, "lineedit-focused", rl, field_fill, [bedge],
                    bottom=[(p["accent"], sh["underline"])])
    else:
        rounded_box(s, "lineedit-focused", rl, field_fill, [ring])
    # Tabs (selected = accent), and the page frame beneath them.
    for kind in ("tab", "floating-tab"):
        rounded_box(s, f"{kind}-normal", sh["tab"], None, [])
        rounded_box(s, f"{kind}-focused", sh["tab"], p["hover"], [])
        rounded_box(s, f"{kind}-focus", sh["tab"], None, [ring])
        rounded_box(s, f"{kind}-toggled", sh["tab"], p["accent"], [])
    rg = sh["group"]
    frame_only(s, "tabframe-normal", rg, [(p["divider"], 1, 0)])
    frame_only(s, "group-normal", rg, [(p["divider"], 1, 0)])
    frame_only(s, "common-normal", rg, [(p["divider"], 1, 0)])
    frame_only(s, "common-focused", rg, [(p["divider"], 1, 0)])
    # Menus: a slightly see-through surface (blurred by KWin), 1 px edge, a soft shadow; rows
    # with a small radius. menu-normal is the frame Kvantum uses when nothing composites.
    rounded_box(s, "menu-normal", sh["menu"], p["surface"], [edge], fill_opacity=menu_opacity)
    # Kvantum draws the row under the pointer as "toggled" (State_Selected) and one being
    # clicked as "pressed"; both get the row look, and a bare hover gets it too (R8-7).
    for state in ("pressed", "toggled", "focused"):
        pill_row(s, f"menuitem-{state}", MENU_PILL_GAP, MENU_PILL_RX, sh.get("menu_row", MENU_ROW_FRAME),
                 menu_highlight(p))
    # Separators: a 1 px divider line, inset from both ends (Kvantum stretches the element over
    # the row, so the inset is 5 % of the menu's width on each side).
    single(s, "menuitem-separator", 200, MENU_SEPARATOR, lambda ox, oy:
           f'<rect x="{ox + 10}" y="{oy + MENU_SEPARATOR // 2}" width="180" height="1" fill="{p["divider"]}"/>')
    # Submenu arrows: white on the highlighted row, like its text.
    for direction in ("left", "right"):
        for state, colour in (("normal", p["secondary"]), ("focused", MENU_TEXT_SELECTED),
                              ("pressed", MENU_TEXT_SELECTED), ("toggled", MENU_TEXT_SELECTED)):
            single(s, f"menuitem-arrow-{direction}-{state}", 9, 9,
                   lambda ox, oy, d=direction, c=colour: chevron(ox, oy, d, c))
    menu_shadow_pieces(s, "menu-shadow", sh["menu"], MENU_SHADOW, p["surface"], menu_opacity,
                       [edge], p["shadow"], p["menuShadowAlpha"])
    rounded_box(s, "tooltip-normal", rf, p["surface"], [edge],
                fill_opacity=sh.get("tooltip_opacity", 1.0))
    # Item views (sidebar rows, lists): hover, press and selected.
    # Rows sit ROW_GAP px inside their row, so neighbouring selected rows stay apart (R8-9).
    rr = sh.get("row", rf)
    inset_box(s, "itemview-focused", rr, ROW_GAP, p["hover"])
    # Dark themes: a selected or pressed row is the deepened accent under white text.
    inset_box(s, "itemview-pressed", rr, ROW_GAP, selection(p)[0] if is_dark(p) else p["pressed"])
    inset_box(s, "itemview-toggled", rr, ROW_GAP, selection(p)[0])
    # Table headers.
    rounded_box(s, "header-normal", 2, None, [])
    rounded_box(s, "header-focused", 2, p["hover"], [])
    rounded_box(s, "header-pressed", 2, p["pressed"], [])
    single(s, "header-separator", 2, 16, lambda ox, oy: path(
        f"M{fmt(ox + 1)},{fmt(oy + 2)} V{fmt(oy + 14)}", stroke=p["divider"], width=1))

    # Scrollbars: 14 px lane, capsule track, 6 px thumb (8 px on hover and press).
    # Kvantum authors scrollbar elements for a VERTICAL bar and rotates them for horizontal
    # ones: left/right pieces run across the lane, top/bottom pieces are the ends.
    lane = SCROLL_LANE
    half = lane // 2
    single(s, "scrollbargroove-normal", lane, SEG,
           lambda ox, oy: f'<rect x="{ox}" y="{oy}" width="{lane}" height="{SEG}" fill="{p["track"]}"/>')
    single(s, "scrollbargroove-normal-top", lane, half, lambda ox, oy: path(
        f"M{fmt(ox)},{fmt(oy + half)} A{half},{half} 0 0 1 {fmt(ox + lane)},{fmt(oy + half)} Z",
        fill=p["track"]))
    single(s, "scrollbargroove-normal-bottom", lane, half, lambda ox, oy: path(
        f"M{fmt(ox)},{fmt(oy)} A{half},{half} 0 0 0 {fmt(ox + lane)},{fmt(oy)} Z", fill=p["track"]))
    pad = 3                  # transparent pad each side of the thumb across the lane
    cap = 4                  # thumb end length (radius of the widest, hover, state)
    inner = lane - 2 * pad   # 8 px between the pads
    for state, colour, thick in (("normal", p["thumb"], 6), ("focused", p["thumbHover"], 8),
                                 ("pressed", p["thumbPressed"], 8)):
        side = (inner - thick) / 2
        rad = thick / 2
        single(s, f"scrollbarslider-{state}", inner, SEG, lambda ox, oy, c=colour, sd=side, th=thick:
               f'<rect x="{fmt(ox + sd)}" y="{oy}" width="{fmt(th)}" height="{SEG}" fill="{c}"/>')
        single(s, f"scrollbarslider-{state}-top", inner, cap, lambda ox, oy, c=colour, sd=side, th=thick, rad=rad: path(
            f"M{fmt(ox + sd)},{fmt(oy + cap)} A{fmt(rad)},{fmt(rad)} 0 0 1 {fmt(ox + sd + th)},{fmt(oy + cap)} Z",
            fill=c))
        single(s, f"scrollbarslider-{state}-bottom", inner, cap, lambda ox, oy, c=colour, sd=side, th=thick, rad=rad: path(
            f"M{fmt(ox + sd)},{fmt(oy)} A{fmt(rad)},{fmt(rad)} 0 0 0 {fmt(ox + sd + th)},{fmt(oy)} Z",
            fill=c))
        for suffix, w, h in (("left", pad, SEG), ("right", pad, SEG), ("topleft", pad, cap),
                             ("topright", pad, cap), ("bottomleft", pad, cap),
                             ("bottomright", pad, cap)):
            single(s, f"scrollbarslider-{state}-{suffix}", w, h, lambda ox, oy: "")
    # Check boxes (16 px, radius 4) and radio buttons.
    def box_body(fill, stroke, mark=None, ringed=False):
        def body(ox, oy):
            out = (f'<rect x="{ox + 0.5}" y="{oy + 0.5}" width="15" height="15" rx="{fmt(sh["check_rx"])}" '
                   f'fill="{fill}" stroke="{stroke}" stroke-width="1"/>')
            if ringed:
                out = (f'<rect x="{ox + 1}" y="{oy + 1}" width="14" height="14" rx="3" '
                       f'fill="{fill}" stroke="{p["focus"]}" stroke-width="2"/>')
            if mark == "check":
                out += path(f"M{ox + 4},{oy + 8.5} L{ox + 7},{oy + 11.5} L{ox + 12},{oy + 5}",
                            stroke=p["onAccent"], width=2,
                            extra=' stroke-linecap="round" stroke-linejoin="round"')
            elif mark == "dash":
                out += path(f"M{ox + 4},{oy + 8} H{ox + 12}", stroke=p["onAccent"], width=2,
                            extra=' stroke-linecap="round"')
            return out
        return body
    single(s, "checkbox-normal", 16, 16, box_body(p["surface"], p["edge"]))
    single(s, "checkbox-focused", 16, 16, box_body(p["hover"], p["edge"], ringed=True))
    single(s, "checkbox-checked-normal", 16, 16, box_body(p["accent"], p["accent"], "check"))
    single(s, "checkbox-checked-focused", 16, 16,
           box_body(p["accentHover"], p["accent"], "check", ringed=True))
    single(s, "checkbox-tristate-normal", 16, 16, box_body(p["accent"], p["accent"], "dash"))
    single(s, "checkbox-tristate-focused", 16, 16,
           box_body(p["accentHover"], p["accent"], "dash", ringed=True))
    single(s, "radio-normal", 16, 16, lambda ox, oy: circle(ox, oy, 16, p["surface"], p["edge"]))
    single(s, "radio-focused", 16, 16, lambda ox, oy: circle(ox, oy, 16, p["hover"], p["focus"], 2))
    single(s, "radio-checked-normal", 16, 16, lambda ox, oy:
           circle(ox, oy, 16, p["accent"], p["accent"]) + circle(ox, oy, 6, p["onAccent"], inset=5))
    single(s, "radio-checked-focused", 16, 16, lambda ox, oy:
           circle(ox, oy, 16, p["accentHover"], p["focus"], 2) + circle(ox, oy, 6, p["onAccent"], inset=5))

    # Sliders and progress bars: 6 px capsules.
    rounded_box(s, "slider-normal", 3, p["track"], [])
    rounded_box(s, "slider-toggled", 3, p["accent"], [])
    for state, fillc in (("normal", p["accent"]), ("focused", p["accentHover"]),
                         ("pressed", p["accentPressed"])):
        single(s, f"slidercursor-{state}", 16, 16, lambda ox, oy, f=fillc: circle(ox, oy, 16, f))
    single(s, "slidercursor-disabled", 16, 16, lambda ox, oy: circle(ox, oy, 16, p["disabledEdge"]))
    pr = PROGRESS // 2
    rounded_box(s, "progress-normal", pr, _mix(p["background"], p["foreground"], 0.15), [])
    rounded_box(s, "progress-pattern-normal", pr, p["accent"], [])
    rounded_box(s, "progress-pattern-disabled", pr, p["disabledEdge"], [])

    # Arrows and grips (9 px chevrons).
    for direction in ("up", "down", "left", "right"):
        single(s, f"arrow-{direction}-normal", 9, 9,
               lambda ox, oy, d=direction: chevron(ox, oy, d, p["foreground"]))
        single(s, f"arrow-{direction}-pressed", 9, 9,
               lambda ox, oy, d=direction: chevron(ox, oy, d, p["accent"]))
    for kind, mark in (("plus", "M1.5,4.5 H7.5 M4.5,1.5 V7.5"), ("minus", "M1.5,4.5 H7.5")):
        for state, colour in (("normal", p["foreground"]), ("pressed", p["accent"])):
            single(s, f"arrow-{kind}-{state}", 9, 9, lambda ox, oy, m=mark, c=colour: path(
                re_offset(m, ox, oy), stroke=c, width=1.5, extra=' stroke-linecap="round"'))
    for state in ("normal", "focused", "pressed"):
        single(s, f"splitter-grip-{state}", 16, 4, lambda ox, oy: "".join(
            circle(ox + 2 + 4 * i, oy, 4, p["edge"]) for i in range(3)))
        single(s, f"resize-grip-{state}", 13, 13, lambda ox, oy: path(
            f"M{ox + 11},{oy + 2} L{ox + 2},{oy + 11} M{ox + 11},{oy + 6} L{ox + 6},{oy + 11}",
            stroke=p["edge"], width=1.2, extra=' stroke-linecap="round"'))
        single(s, f"grip-{state}", 13, 13, lambda ox, oy: path(
            f"M{ox + 3},{oy + 4} H{ox + 10} M{ox + 3},{oy + 6.5} H{ox + 10} M{ox + 3},{oy + 9} H{ox + 10}",
            stroke=p["edge"], width=1))
    return s


def re_offset(d, ox, oy):
    """Offset a path of absolute M/H/V commands written relative to a cell origin."""
    out = []
    for tok in d.replace("M", " M").replace("H", " H").replace("V", " V").split():
        cmd, val = tok[0], tok[1:]
        if cmd == "M":
            x, y = val.split(",")
            out.append(f"M{fmt(float(x) + ox)},{fmt(float(y) + oy)}")
        elif cmd == "H":
            out.append(f"H{fmt(float(val) + ox)}")
        else:
            out.append(f"V{fmt(float(val) + oy)}")
    return " ".join(out)


KEEP_FOCUS_FRAME = ("PanelButtonCommand", "PanelButtonTool", "Tab", "ToolboxTab", "DropDownButton")


def only_buttons_focus_frame(text):
    """Sections that inherit PanelButtonCommand get no focus frame unless they are buttons or tabs."""
    out = []
    section = None
    for line in text.split("\n"):
        out.append(line)
        if line.startswith("["):
            section = line.strip("[]")
        elif line == "inherits=PanelButtonCommand" and section not in KEEP_FOCUS_FRAME:
            out.append("focusFrame=false")
    return "\n".join(out)


KEEP_EXPANSION = ("PanelButtonCommand", "DropDownButton", "ComboBox")


def only_buttons_expand(text, also=()):
    """Every section that inherits a frame expansion and is not a push button (or in also) resets it."""
    out = []
    section = None
    for line in text.split("\n"):
        out.append(line)
        if line.startswith("["):
            section = line.strip("[]")
        elif line.startswith("inherits=") and section not in KEEP_EXPANSION + tuple(also):
            out.append("frame.expansion=0")
    return "\n".join(out)


def build_kvconfig(name, p, dark, shape="novrin"):
    text = only_buttons_focus_frame(_kvconfig(name, p, dark, SHAPES[shape]))
    return only_buttons_expand(text, SHAPES[shape].get("expand_also", ())) if SHAPES[shape]["expansion"] else text


# Padding (R13). [PanelButtonCommand] sets text.margin=0, which switches text margins off in
# every section that inherits it, so a section's text.margin.* only count where it sets
# text.margin=1 again. Kvantum takes 1 px off each side for tool buttons and caps item views at
# 6 px a side. The values keep Dolphin's rows within +2 px.
LAYOUT_MARGIN = 14
# Dolphin's floating status bar sizes itself to its text plus one average character, then gives
# 2 + 2 * PM_SplitterWidth of it to each side margin (twice on the left), so a wide splitter
# squeezes the text ("1 ...er" at 7 px). 2 px keeps the text whole with a 9-10 pt font and still
# leaves a visible grip between Dolphin's Places panel and its view.
SPLITTER_WIDTH = 2


def _kvconfig(name, p, dark, sh=SHAPES["novrin"]):
    fg, on = p["foreground"], p["onAccent"]
    sel, sel_text = selection(p)
    frame = lambda r: f"frame.top={r}\nframe.bottom={r}\nframe.left={r}\nframe.right={r}\n"
    expansion = f"frame.expansion={sh['expansion']}\n" if sh["expansion"] else ""
    menu_row = sh.get("menu_row", MENU_ROW_FRAME)
    row_frame = (f"frame.top={menu_row}\nframe.bottom={menu_row}\n"
                 f"frame.left={MENU_ROW_SIDE}\nframe.right={MENU_ROW_SIDE}\n")
    return f"""[%General]
author=Novrin
comment=Novrin application style, {name} ({"Dusk" if dark else "Dawn"}); generated by make-kvantum-themes.py. Do not edit.
x11drag=all
alt_mnemonic=true
left_tabs=false
attach_active_tab=false
group_toolbar_buttons=false
spread_progressbar=true
progressbar_thickness={PROGRESS}
composite=true
menu_shadow_depth={MENU_SHADOW}
popup_blurring=true
menu_blur_radius={min(sh["menu"], 10)}
reduce_menu_opacity=0
menu_separator_height={MENU_SEPARATOR}
spread_menuitems=true
tooltip_shadow_depth=0
splitter_width={SPLITTER_WIDTH}
scroll_width={SCROLL_LANE}
scroll_min_extent=28
scroll_arrows=false
combo_as_lineedit=true
inline_spin_indicators=true
slider_width=6
slider_handle_width=16
slider_handle_length=16
check_size=16
toolbar_icon_size=16
animate_states=true
transient_groove=false
transient_scrollbar={"true" if sh["transient"] else "false"}
reduce_window_opacity=0
layout_spacing=8
layout_margin={LAYOUT_MARGIN}

[GeneralColors]
window.color={p["background"]}
base.color={p.get("view", p["surface"])}
alt.base.color={p["subtle"]}
button.color={p["surface"]}
light.color={p["surface"]}
mid.light.color={p["subtle"]}
dark.color={p["edge"]}
mid.color={p["divider"]}
highlight.color={sel}
inactive.highlight.color={sel}
text.color={fg}
window.text.color={fg}
button.text.color={fg}
disabled.text.color={p["disabledText"]}
tooltip.text.color={fg}
highlight.text.color={sel_text}
link.color={p.get("link", p["accent"])}
link.visited.color={p["secondary"]}

[Hacks]
normal_default_pushbutton=true
respect_darkness={"true" if dark else "false"}
transparent_ktitle_label=true

[PanelButtonCommand]
focusFrame=true
frame=true
frame.element=button
{frame(sh["button_frame"])}{expansion}interior=true
interior.element=button
indicator.size=9
indicator.element=arrow
text.normal.color={fg}
text.focus.color={fg}
text.press.color={fg}
text.toggle.color={on}
text.shadow=0
text.margin=0
text.iconspacing=8
text.margin.top=4
text.margin.bottom=4
text.margin.left=12
text.margin.right=12
min_width=+0.5font

[PanelButtonTool]
inherits=PanelButtonCommand
frame.element=tbutton
interior.element=tbutton
text.margin=1
text.margin.top=2
text.margin.bottom=2
text.margin.left=3
text.margin.right=3
min_width=0
{frame(sh["tbutton"])}
[Dock]
inherits=PanelButtonCommand
frame=true
interior=true

[DockTitle]
inherits=PanelButtonCommand
frame=false
interior=false
text.bold=true

[IndicatorSpinBox]
inherits=PanelButtonCommand
indicator.element=arrow
{frame(sh["field"])}indicator.size=9

[RadioButton]
inherits=PanelButtonCommand
frame=false
interior.element=radio

[CheckBox]
inherits=PanelButtonCommand
frame=false
interior.element=checkbox

[GenericFrame]
inherits=PanelButtonCommand
frame=true
interior=false
frame.element=common
interior.element=common
{frame(sh["group"])}
[LineEdit]
inherits=PanelButtonCommand
frame.element=lineedit
interior.element=lineedit
{frame(sh["field"])}text.margin=1
text.margin.top=1
text.margin.bottom=1
text.margin.left=4
text.margin.right=4

[DropDownButton]
inherits=PanelButtonCommand
indicator.element=arrow-down

[IndicatorArrow]
indicator.element=arrow
indicator.size=9

[ToolboxTab]
inherits=PanelButtonCommand

[Tab]
inherits=PanelButtonCommand
interior.element=tab
frame.element=tab
indicator.element=tab
{frame(sh["tab"])}text.margin=1
text.margin.top=1
text.margin.bottom=1
text.margin.left=6
text.margin.right=6
text.toggle.color={on}

[TabFrame]
inherits=PanelButtonCommand
frame.element=tabframe
interior=false
{frame(sh["group"])}
[TreeExpander]
inherits=PanelButtonCommand
frame=false
interior=false
indicator.size=9

[HeaderSection]
inherits=PanelButtonCommand
frame.element=header
interior.element=header
frame.top=2
frame.bottom=2
frame.left=2
frame.right=2
text.margin=1
text.margin.top=2
text.margin.bottom=2
text.margin.left=6
text.margin.right=6

[SizeGrip]
inherits=PanelButtonCommand
frame=false
interior=false
indicator.element=resize-grip
indicator.size=13

[Toolbar]
inherits=PanelButtonCommand
frame=false
interior=false
text.margin=0

[Slider]
inherits=PanelButtonCommand
frame.element=slider
interior.element=slider
{frame(3)}
[SliderCursor]
inherits=PanelButtonCommand
frame=false
interior.element=slidercursor

[Progressbar]
inherits=PanelButtonCommand
frame.element=progress
interior.element=progress
{frame(PROGRESS // 2)}text.margin=0
text.bold=true

[ProgressbarContents]
inherits=PanelButtonCommand
frame=true
frame.element=progress-pattern
interior.element=progress-pattern
{frame(PROGRESS // 2)}
[ItemView]
inherits=PanelButtonCommand
text.margin=1
text.margin.top=6
text.margin.bottom=6
text.margin.left=6
text.margin.right=6
min_width=0
frame.element=itemview
interior.element=itemview
{frame(sh.get("row", sh["field"]))}text.toggle.color={sel_text}
{f"text.press.color={sel_text}{chr(10)}" if is_dark(p) else ""}
[Splitter]
inherits=PanelButtonCommand
frame=false
interior=false
indicator.element=splitter-grip
indicator.size=16

[Scrollbar]
inherits=PanelButtonCommand
indicator.size=9

[ScrollbarSlider]
inherits=PanelButtonCommand
frame.element=scrollbarslider
interior.element=scrollbarslider
frame.top=4
frame.bottom=4
frame.left=3
frame.right=3
indicator.size=0

[ScrollbarGroove]
inherits=PanelButtonCommand
interior.element=scrollbargroove
frame.element=scrollbargroove
frame.top={SCROLL_LANE // 2}
frame.bottom={SCROLL_LANE // 2}
frame.left=0
frame.right=0

[MenuItem]
inherits=PanelButtonCommand
frame=true
frame.element=menuitem
interior.element=menuitem
indicator.element=menuitem
text.normal.color={fg}
text.focus.color={MENU_TEXT_SELECTED}
text.press.color={MENU_TEXT_SELECTED}
text.toggle.color={MENU_TEXT_SELECTED}
text.margin=1
text.margin.top=0
text.margin.bottom=0
text.margin.left=6
text.margin.right=6
{row_frame}
[MenuBarItem]
inherits=PanelButtonCommand
interior.element=menuitem
frame.element=menuitem
text.focus.color={MENU_TEXT_SELECTED}
text.press.color={MENU_TEXT_SELECTED}
text.toggle.color={MENU_TEXT_SELECTED}
{row_frame}
[TitleBar]
inherits=PanelButtonCommand
frame=false
interior=false
text.bold=true

[ComboBox]
inherits=PanelButtonCommand

[Menu]
inherits=PanelButtonCommand
frame.element=menu
interior.element=menu
{frame(sh["menu"])}
[GroupBox]
inherits=GenericFrame
frame=true
frame.element=group
text.shadow=0
text.margin=0
{frame(sh["group"])}
[TabBarFrame]
inherits=GenericFrame
frame=false
interior=false

[ToolTip]
inherits=GenericFrame
{frame(sh["field"])}interior=true
text.shadow=0
text.margin=0
interior.element=tooltip
frame.element=tooltip

[StatusBar]
inherits=GenericFrame
frame=false
interior=false

[Window]
interior=false
"""


def main():
    if len(sys.argv) > 2:
        sys.exit(__doc__)
    default = pathlib.Path(__file__).resolve().parent.parent / "kvantum"
    out = pathlib.Path(sys.argv[1]) if len(sys.argv) == 2 else default
    for name, palette, dark, shape in all_themes():
        sheet = build_svg(palette, shape)
        folder = out / name
        folder.mkdir(parents=True, exist_ok=True)
        (folder / f"{name}.svg").write_text(sheet.svg(), encoding="utf-8", newline="\n")
        (folder / f"{name}.kvconfig").write_text(
            build_kvconfig(name, palette, dark, shape), encoding="utf-8", newline="\n")
        print(f"{name}: {len(sheet.ids)} elements")


if __name__ == "__main__":
    main()
