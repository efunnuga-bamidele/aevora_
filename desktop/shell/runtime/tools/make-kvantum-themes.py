#!/usr/bin/env python3
"""Generate the Aevora application style (Kvantum themes for every Aevora theme).

Usage: make-kvantum-themes.py <output-dir>

Source of values: design/components/application-style/README.md (ChatGPT, message 044,
governance commit 33cee15). Every shape here is original Aevora geometry written for this
script; no artwork from any Kvantum theme is used. Kvantum itself is GPL-3.0-or-later (D20).
The output is two folders, <Name>/<Name>.kvconfig and <Name>/<Name>.svg, ready for
/usr/share/Kvantum. Re-run this script rather than editing the output by hand.
"""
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

THEME_NAMES = {"Dawn": "Aevora", "Dusk": "AevoraDark"}

# Accent families for the other Aevora themes (design/tokens.json "themes" and "accents").
# Each family gets a light theme <Family> and a dark theme <Family>Dark built on the Dawn and
# Dusk palettes; only the accent and the colours tinted by it change. "Aevora" (blue) is the
# Dawn/Dusk pair above, kept exactly as specified.
FAMILIES = {
    "AevoraCoast": {"light": "#0F766E", "dark": "#5EC4B8"},     # Coast: teal (#0F766E in tokens)
    "AevoraEmber": {"light": "#B8560E", "dark": "#F2A65A"},     # Ember: accents.orange
    "AevoraSage": {"light": "#465B50", "dark": "#A8B9AB"},      # Sage: accents.sage
    "AevoraGraphite": {"light": "#5B6170", "dark": "#D1D5DB"},  # Graphite: accents.graphite
}


def _mix(a, b, t):
    """Blend colour a towards colour b by t (0..1); #RRGGBB in and out."""
    ca = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
    cb = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{round(x + (y - x) * t):02X}" for x, y in zip(ca, cb))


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


def all_themes():
    """(name, palette, is_dark) for every theme this script writes, in a fixed order."""
    out = [(THEME_NAMES[mode], PALETTES[mode], mode == "Dusk") for mode in ("Dawn", "Dusk")]
    for family, accents in FAMILIES.items():
        out.append((family, family_palette("Dawn", accents["light"]), False))
        out.append((family + "Dark", family_palette("Dusk", accents["dark"]), True))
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


def rounded_box(sheet, name, r, fill=None, layers=(), fill_opacity=1.0):
    """A rounded rectangle of radius r as the nine pieces Kvantum stretches to any size.

    `layers` are (colour, width, inset) strokes drawn from the outer edge inwards.
    Frame width on every side equals r, so set frame.* = r in the kvconfig.
    """
    def paint_fill(ox, oy, w, h):
        if not fill:
            return ""
        op = "" if fill_opacity >= 1 else f' fill-opacity="{fill_opacity:g}"'
        return f'<rect x="{ox}" y="{oy}" width="{w}" height="{h}" fill="{fill}"{op}/>'

    sheet.cell(name, SEG, SEG, lambda ox, oy: paint_fill(ox, oy, SEG, SEG))
    for kind, suffix in (("tl", "topleft"), ("tr", "topright"), ("bl", "bottomleft"),
                         ("br", "bottomright")):
        def body(ox, oy, kind=kind):
            fill_d, stroke_d = corner(kind, r, ox, oy)
            out = path(fill_d(), fill=fill) if fill else ""
            if fill and fill_opacity < 1:
                out = path(fill_d(), fill=fill, extra=f' fill-opacity="{fill_opacity:g}"')
            for colour, width, inset in layers:
                out += path(stroke_d(inset + width / 2, width), fill=colour)
            return out
        sheet.cell(f"{name}-{suffix}", r, r, body)

    def edge(suffix, w, h, rect):
        def body(ox, oy):
            out = paint_fill(ox, oy, w, h)
            for colour, width, inset in layers:
                x, y, rw, rh = rect(ox, oy, inset, width)
                out += f'<rect x="{fmt(x)}" y="{fmt(y)}" width="{fmt(rw)}" height="{fmt(rh)}" fill="{colour}"/>'
            return out
        sheet.cell(f"{name}-{suffix}", w, h, body)

    edge("top", SEG, r, lambda ox, oy, i, wd: (ox, oy + i, SEG, wd))
    edge("bottom", SEG, r, lambda ox, oy, i, wd: (ox, oy + r - i - wd, SEG, wd))
    edge("left", r, SEG, lambda ox, oy, i, wd: (ox + i, oy, wd, SEG))
    edge("right", r, SEG, lambda ox, oy, i, wd: (ox + r - i - wd, oy, wd, SEG))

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


def shadow_pieces(sheet, name, depth, colour, alpha):
    """Soft shadow ring around a menu: radial corners and linear edges, no filters."""
    sheet.defs.append(
        f'<radialGradient id="{name}-rg" gradientUnits="objectBoundingBox" cx="0.5" cy="0.5" r="0.5">'
        f'<stop offset="0.45" stop-color="{colour}" stop-opacity="{alpha * 0.5:g}"/>'
        f'<stop offset="1" stop-color="{colour}" stop-opacity="0"/></radialGradient>')

    def lin(suffix, x1, y1, x2, y2):
        sheet.defs.append(
            f'<linearGradient id="{name}-{suffix}-lg" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">'
            f'<stop offset="0" stop-color="{colour}" stop-opacity="0"/>'
            f'<stop offset="1" stop-color="{colour}" stop-opacity="{alpha * 0.5:g}"/></linearGradient>')
    for suffix, (x1, y1, x2, y2) in {"top": (0, 0, 0, 1), "bottom": (0, 1, 0, 0),
                                     "left": (0, 0, 1, 0), "right": (1, 0, 0, 0)}.items():
        lin(suffix, x1, y1, x2, y2)
    d = depth

    def rect_body(suffix, w, h):
        return lambda ox, oy: (f'<rect x="{ox}" y="{oy}" width="{w}" height="{h}" '
                               f'fill="url(#{name}-{suffix}-lg)"/>')
    sheet.cell(f"{name}-top", SEG, d, rect_body("top", SEG, d))
    sheet.cell(f"{name}-bottom", SEG, d, rect_body("bottom", SEG, d))
    sheet.cell(f"{name}-left", d, SEG, rect_body("left", d, SEG))
    sheet.cell(f"{name}-right", d, SEG, rect_body("right", d, SEG))
    for suffix in ("topleft", "topright", "bottomleft", "bottomright"):
        cx = d if "left" in suffix else 0
        cy = d if "top" in suffix else 0

        def body(ox, oy, cx=cx, cy=cy):
            sheet.defs.append(
                f'<radialGradient id="{name}-{suffix}-rg{ox}x{oy}" gradientUnits="userSpaceOnUse" '
                f'cx="{ox + cx}" cy="{oy + cy}" r="{d}">'
                f'<stop offset="0" stop-color="{colour}" stop-opacity="{alpha * 0.5:g}"/>'
                f'<stop offset="1" stop-color="{colour}" stop-opacity="0"/></radialGradient>')
            return (f'<rect x="{ox}" y="{oy}" width="{d}" height="{d}" '
                    f'fill="url(#{name}-{suffix}-rg{ox}x{oy})"/>')
        sheet.cell(f"{name}-{suffix}", d, d, body)


# Corner radii from the spec (logical px). Kvantum's frame width equals the radius.
# Kvantum sets a control's height to text + 2 x frame width, so a 10 px button radius would give
# 36 px; 8 px keeps the spec's 32 px height (recorded as a deviation in message 045).
R_BUTTON, R_FIELD, R_TAB, R_MENU, R_ITEM, R_GROUP = 8, 8, 8, 12, 6, 8
SCROLL_LANE = 14


def build_svg(p):
    s = Sheet()
    ring = (p["focus"], 2, 0)
    edge = (p["edge"], 1, 0)

    # Push buttons. "focused" is what Kvantum paints for hover and for keyboard focus.
    rounded_box(s, "button-normal", R_BUTTON, p["surface"], [edge])
    rounded_box(s, "button-focused", R_BUTTON, p["hover"], [edge])
    rounded_box(s, "button-focus", R_BUTTON, None, [ring])
    rounded_box(s, "button-pressed", R_BUTTON, p["pressed"], [edge])
    rounded_box(s, "button-toggled", R_BUTTON, p["accent"], [(p["accent"], 1, 0)])
    # Tool buttons are flat until used.
    rounded_box(s, "tbutton-normal", R_ITEM + 2, None, [])
    rounded_box(s, "tbutton-focused", R_ITEM + 2, p["hover"], [])
    rounded_box(s, "tbutton-focus", R_ITEM + 2, None, [ring])
    rounded_box(s, "tbutton-pressed", R_ITEM + 2, p["pressed"], [])
    rounded_box(s, "tbutton-toggled", R_ITEM + 2, p["accent"], [])
    # Text fields (also combo boxes and spin boxes).
    rounded_box(s, "lineedit-normal", R_FIELD, p["surface"], [edge])
    rounded_box(s, "lineedit-focused", R_FIELD, p["surface"], [ring])
    # Tabs (selected = accent), and the page frame beneath them.
    for kind in ("tab", "floating-tab"):
        rounded_box(s, f"{kind}-normal", R_TAB, None, [])
        rounded_box(s, f"{kind}-focused", R_TAB, p["hover"], [])
        rounded_box(s, f"{kind}-focus", R_TAB, None, [ring])
        rounded_box(s, f"{kind}-toggled", R_TAB, p["accent"], [])
    frame_only(s, "tabframe-normal", R_GROUP, [(p["divider"], 1, 0)])
    frame_only(s, "group-normal", R_GROUP, [(p["divider"], 1, 0)])
    frame_only(s, "common-normal", R_GROUP, [(p["divider"], 1, 0)])
    frame_only(s, "common-focused", R_GROUP, [(p["divider"], 1, 0)])
    # Menus: opaque surface, 1 px edge; rows with a 6 px radius.
    rounded_box(s, "menu-normal", R_MENU, p["surface"], [edge])
    rounded_box(s, "menuitem-pressed", R_ITEM, p["hover"], [ring])
    rounded_box(s, "menuitem-toggled", R_ITEM, None, [])
    shadow_pieces(s, "menu-shadow", 9, p["shadow"], p["menuShadowAlpha"])
    rounded_box(s, "tooltip-normal", R_FIELD, p["surface"], [edge])
    # Item views (sidebar rows, lists): hover, press and selected.
    rounded_box(s, "itemview-focused", R_FIELD, p["hover"], [])
    rounded_box(s, "itemview-pressed", R_FIELD, p["pressed"], [])
    rounded_box(s, "itemview-toggled", R_FIELD, p["accent"], [])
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
            out = (f'<rect x="{ox + 0.5}" y="{oy + 0.5}" width="15" height="15" rx="3.5" '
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
    rounded_box(s, "progress-normal", 3, p["track"], [])
    rounded_box(s, "progress-pattern-normal", 3, p["accent"], [])
    rounded_box(s, "progress-pattern-disabled", 3, p["disabledEdge"], [])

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


def build_kvconfig(name, p, dark):
    return only_buttons_focus_frame(_kvconfig(name, p, dark))


def _kvconfig(name, p, dark):
    fg, on = p["foreground"], p["onAccent"]
    frame = lambda r: f"frame.top={r}\nframe.bottom={r}\nframe.left={r}\nframe.right={r}\n"
    return f"""[%General]
author=Aevora
comment=Aevora application style, {name} ({"Dusk" if dark else "Dawn"}); generated by make-kvantum-themes.py. Do not edit.
x11drag=all
alt_mnemonic=true
left_tabs=false
attach_active_tab=false
group_toolbar_buttons=false
spread_progressbar=true
progressbar_thickness=6
composite=true
menu_shadow_depth=9
spread_menuitems=true
tooltip_shadow_depth=0
splitter_width=7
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
transient_scrollbar=false
reduce_window_opacity=0
reduce_menu_opacity=0
layout_spacing=8
layout_margin=12

[GeneralColors]
window.color={p["background"]}
base.color={p["surface"]}
alt.base.color={p["subtle"]}
button.color={p["surface"]}
light.color={p["surface"]}
mid.light.color={p["subtle"]}
dark.color={p["edge"]}
mid.color={p["divider"]}
highlight.color={p["accent"]}
inactive.highlight.color={p["accent"]}
text.color={fg}
window.text.color={fg}
button.text.color={fg}
disabled.text.color={p["disabledText"]}
tooltip.text.color={fg}
highlight.text.color={on}
link.color={p["accent"]}
link.visited.color={p["secondary"]}

[Hacks]
normal_default_pushbutton=true
respect_darkness={"true" if dark else "false"}
transparent_ktitle_label=true

[PanelButtonCommand]
focusFrame=true
frame=true
frame.element=button
{frame(R_BUTTON)}interior=true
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
text.margin.left=6
text.margin.right=6
min_width=0
{frame(R_ITEM + 2)}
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
{frame(R_FIELD)}indicator.size=9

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
{frame(R_GROUP)}
[LineEdit]
inherits=PanelButtonCommand
frame.element=lineedit
interior.element=lineedit
{frame(R_FIELD)}text.margin.left=2
text.margin.right=2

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
{frame(R_TAB)}text.margin.left=4
text.margin.right=4
text.toggle.color={on}

[TabFrame]
inherits=PanelButtonCommand
frame.element=tabframe
interior=false
{frame(R_GROUP)}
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
text.margin.top=4
text.margin.bottom=4
text.margin.left=8
text.margin.right=8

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
{frame(3)}text.margin=0
text.bold=true

[ProgressbarContents]
inherits=PanelButtonCommand
frame=true
frame.element=progress-pattern
interior.element=progress-pattern
{frame(3)}
[ItemView]
inherits=PanelButtonCommand
text.margin=1
text.margin.top=5
text.margin.bottom=5
text.margin.left=8
text.margin.right=8
min_width=0
frame.element=itemview
interior.element=itemview
{frame(R_FIELD)}text.toggle.color={on}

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
text.focus.color={fg}
text.margin.top=2
text.margin.bottom=2
text.margin.left=4
text.margin.right=4
{frame(R_ITEM)}
[MenuBarItem]
inherits=PanelButtonCommand
interior.element=menuitem
frame.element=menuitem
{frame(R_ITEM)}text.margin.left=6
text.margin.right=6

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
{frame(R_MENU)}
[GroupBox]
inherits=GenericFrame
frame=true
frame.element=group
text.shadow=0
text.margin=0
{frame(R_GROUP)}
[TabBarFrame]
inherits=GenericFrame
frame=false
interior=false

[ToolTip]
inherits=GenericFrame
{frame(R_FIELD)}interior=true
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
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = pathlib.Path(sys.argv[1])
    for name, palette, dark in all_themes():
        sheet = build_svg(palette)
        folder = out / name
        folder.mkdir(parents=True, exist_ok=True)
        (folder / f"{name}.svg").write_text(sheet.svg(), encoding="utf-8", newline="\n")
        (folder / f"{name}.kvconfig").write_text(
            build_kvconfig(name, palette, dark), encoding="utf-8", newline="\n")
        print(f"{name}: {len(sheet.ids)} elements")


if __name__ == "__main__":
    main()
