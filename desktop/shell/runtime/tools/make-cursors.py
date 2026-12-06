#!/usr/bin/env python3
"""Generate the Aevora pointer styles (cursor themes).

Usage:
  make-cursors.py <output-dir>          write the SVG sources (committed in runtime/cursors)
  make-cursors.py --xcursor <theme-dir> write <theme-dir>/cursors (Xcursor) from
                                        <theme-dir>/cursors_scalable (image build time)

Source mode writes, for every theme in THEMES, <output-dir>/<Id>/index.theme and
<Id>/cursors_scalable/<name>/ with one SVG per frame and a metadata.json in the format KWin
reads (Plasma 6 scalable cursors: filename, nominal_size, hotspot_x/y, and delay for
animated frames). Aliases are not written as links (the image build installs only regular
files); <output-dir>/aliases.list names them, "alias target" per line, and the build makes
the links. Every name in Breeze's cursor set is either drawn here or an alias, so nothing
falls back to another theme.

Xcursor mode renders each SVG frame with rsvg-convert at the sizes in XCURSOR_SIZES and writes
the Xcursor files itself (no xcursorgen), for XWayland and older programs. Links already in
cursors_scalable are copied as links into cursors.

Every shape is original Aevora geometry written for this script. Output is deterministic.
"""
import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import zlib

CANVAS = 32        # SVG canvas (px at the nominal size)
NOMINAL = 24       # nominal size of the canvas, as in KDE's cursor themes
FRAMES = 12        # frames of an animated cursor
DELAY = 50         # ms per frame
XCURSOR_SIZES = (24, 30, 36, 48, 60, 72, 96)

# Pointer styles. main/outline: the body of arrows, I-beams and arrows of resize cursors;
# hand/hand_outline: the hand cursors; ow: outline width; shadow: drop-shadow opacity;
# arrow: arrow outline variant; spinner: "arc" (one turning arc), "dots" (turning segments).
THEMES = {
    "AevoraCursors": dict(name="Aevora", comment="Aevora pointer: dark with a light outline",
                          main="#1D1D1F", outline="#FFFFFF", hand="#1D1D1F", hand_outline="#FFFFFF",
                          ow=1.5, shadow=0.22, arrow="aevora", spinner="arc", accent="#2F6FEB"),
    "AevoraCursorsDark": dict(name="Aevora Dark", comment="Aevora pointer: light with a dark outline",
                              main="#FFFFFF", outline="#1D1D1F", hand="#FFFFFF", hand_outline="#1D1D1F",
                              ow=1.5, shadow=0.22, arrow="aevora", spinner="arc", accent="#7AA7FF"),
    "AevoraMacCursors": dict(name="Aevora Mac", comment="Aevora pointer: black arrow with a white border, white hand",
                             main="#000000", outline="#FFFFFF", hand="#FFFFFF", hand_outline="#000000",
                             ow=1.6, shadow=0.30, arrow="mac", spinner="dots", accent="#2F6FEB"),
    "AevoraElevenCursors": dict(name="Aevora Eleven", comment="Aevora pointer: white with a black outline, flat",
                                main="#FFFFFF", outline="#000000", hand="#FFFFFF", hand_outline="#000000",
                                ow=1.1, shadow=0.0, arrow="eleven", spinner="arc", accent="#0F6CBD"),
}

# Every cursor name Breeze ships (KDE/breeze, cursors/Breeze/Breeze/cursors_scalable): the
# names drawn below plus ALIASES must cover it exactly.
ALIASES = {
    # arrows
    "arrow": "default", "left_ptr": "default", "top_left_arrow": "default",
    "size-bdiag": "default", "size-fdiag": "default", "size-hor": "default", "size-ver": "default",
    "wayland-cursor": "default",
    # links, copies, help, busy
    "link": "alias", "3085a0e285430894940527032f8b26df": "alias",
    "640fb0e74195791501fd1ed57b41487f": "alias", "a2a266d0498c3104214a47bd64ab0fc8": "alias",
    "dnd-copy": "copy", "1081e37283d90000800003c07f3ef6bf": "copy",
    "6407b0e94181790501fd1e167b474872": "copy", "b66166c04f8c3109214a4fbd64a50fc8": "copy",
    "left_ptr_help": "help", "question_arrow": "help", "whats_this": "help",
    "5c6cd98b3f3ebcb1f9c7f1c204630408": "help", "d9ce0ab605698f320427677b458ad60b": "help",
    "half-busy": "progress", "left_ptr_watch": "progress",
    "00000000000000020006000e7e9ffc3f": "progress", "08e8e1c95fe2fc01f976f1e063a24ccd": "progress",
    "3ecb610c1bf2410f44200f48c40d3599": "progress",
    "watch": "wait",
    # hands
    "hand1": "pointer", "hand2": "pointer", "pointing_hand": "pointer",
    "9d800788f1b08800ae810202380a0822": "pointer", "e29285e634086352946a0e7090d73106": "pointer",
    "grab": "openhand", "closedhand": "dnd-move", "grabbing": "closedhand", "move": "dnd-move",
    "dnd-none": "dnd-move", "4498f0e0c1937ffe01fd06f973665830": "dnd-move",
    "9081237383d90e509aa00f00170e968f": "dnd-move", "fcf21c00b30f7e3f83fe0dfd12e71cff": "dnd-move",
    # text, precision, forbidden
    "ibeam": "text", "xterm": "text",
    "cross": "crosshair", "tcross": "crosshair", "plus": "cell",
    "circle": "not-allowed", "crossed_circle": "not-allowed", "03b6e0fcb3499374a867c041f52298f0": "circle",
    "forbidden": "no-drop",
    "draft": "pencil", "pirate": "x-cursor", "all-scroll": "fleur", "size_all": "fleur",
    # resizing
    "e-resize": "size_hor", "w-resize": "size_hor", "ew-resize": "size_hor",
    "h_double_arrow": "size_hor", "sb_h_double_arrow": "size_hor",
    "n-resize": "size_ver", "s-resize": "size_ver", "ns-resize": "size_ver",
    "v_double_arrow": "size_ver", "sb_v_double_arrow": "size_ver",
    "00008160000006810000408080010102": "size_ver",
    "ne-resize": "size_bdiag", "sw-resize": "size_bdiag", "nesw-resize": "size_bdiag",
    "nw-resize": "size_fdiag", "se-resize": "size_fdiag", "nwse-resize": "size_fdiag",
    "split_h": "col-resize", "split_v": "row-resize",
}


def f(x):
    return ("%.2f" % x).rstrip("0").rstrip(".")


def rot(pt, deg, c=(16, 16)):
    a = math.radians(deg)
    x, y = pt[0] - c[0], pt[1] - c[1]
    return (c[0] + x * math.cos(a) - y * math.sin(a), c[1] + x * math.sin(a) + y * math.cos(a))


def poly(points):
    return "M" + " L".join(f"{f(x)},{f(y)}" for x, y in points) + " Z"


def rrect(x, y, w, h, r):
    return (f"M{f(x + r)},{f(y)} H{f(x + w - r)} A{f(r)},{f(r)} 0 0 1 {f(x + w)},{f(y + r)} "
            f"V{f(y + h - r)} A{f(r)},{f(r)} 0 0 1 {f(x + w - r)},{f(y + h)} H{f(x + r)} "
            f"A{f(r)},{f(r)} 0 0 1 {f(x)},{f(y + h - r)} V{f(y + r)} A{f(r)},{f(r)} 0 0 1 {f(x + r)},{f(y)} Z")


def circle(cx, cy, r):
    return (f"M{f(cx - r)},{f(cy)} A{f(r)},{f(r)} 0 1 0 {f(cx + r)},{f(cy)} "
            f"A{f(r)},{f(r)} 0 1 0 {f(cx - r)},{f(cy)} Z")


# A part is (kind, d, role, width): kind "fill" or "line" (a stroked path of `width`);
# role picks the colour. A group's parts are outlined together, then filled.
def P(d, role="main", kind="fill", width=0):
    return (kind, d, role, width)


ARROWS = {  # tip first; tip is the hotspot
    "aevora": [(4, 3.5), (4, 23), (8.7, 18.7), (11.8, 25.6), (14.9, 24.2), (11.9, 17.5), (18.2, 17.5)],
    "mac": [(5, 3), (5, 23.5), (9.6, 19.3), (12.6, 26), (15.6, 24.7), (12.7, 18.2), (18.6, 18.2)],
    "eleven": [(4, 3.5), (4, 24), (9, 19.3), (12.2, 26.2), (15.1, 24.9), (12, 18.2), (18.8, 18.2)],
}


def arrow(style, mirror=False):
    pts = ARROWS[style["arrow"]]
    if mirror:
        pts = [(CANVAS - x, y) for x, y in pts]
    return [P(poly(pts))], pts[0]


def badge(role, glyph):
    """A small round badge at the lower right of an arrow, with a white glyph."""
    cx, cy, r = 23.5, 23.5, 6
    return [[P(circle(cx, cy, r), role)], glyph(cx, cy)]


def glyph_plus(cx, cy):
    return [P(f"M{f(cx - 3)},{f(cy)} H{f(cx + 3)} M{f(cx)},{f(cy - 3)} V{f(cy + 3)}", "glyph", "line", 1.6)]


def glyph_question(cx, cy):
    return [P(f"M{f(cx - 2.2)},{f(cy - 1.6)} A2.2,2.2 0 1 1 {f(cx + 0.9)},{f(cy + 0.4)} "
              f"Q{f(cx)},{f(cy + 0.9)} {f(cx)},{f(cy + 1.4)}", "glyph", "line", 1.5),
            P(circle(cx, cy + 3.4, 0.9), "glyph")]


def glyph_link(cx, cy):
    return [P(f"M{f(cx - 2.6)},{f(cy + 2.6)} Q{f(cx - 2.6)},{f(cy - 2)} {f(cx + 2.2)},{f(cy - 2)} "
              f"M{f(cx + 0.4)},{f(cy - 3.8)} L{f(cx + 2.4)},{f(cy - 2)} L{f(cx + 0.4)},{f(cy - 0.2)}",
              "glyph", "line", 1.5)]


def glyph_menu(cx, cy):
    return [P(f"M{f(cx - 3)},{f(cy - 2.2)} H{f(cx + 3)} M{f(cx - 3)},{f(cy)} H{f(cx + 3)} "
              f"M{f(cx - 3)},{f(cy + 2.2)} H{f(cx + 3)}", "glyph", "line", 1.2)]


def glyph_slash(cx, cy):
    return [P(f"M{f(cx - 2.8)},{f(cy + 2.8)} L{f(cx + 2.8)},{f(cy - 2.8)}", "glyph", "line", 1.6)]


def double_arrow(deg, length=22, shaft=2.6, head=9.5, head_len=6.5):
    """A two-headed arrow through the centre, horizontal turned by deg."""
    h, s, L = head / 2, shaft / 2, length / 2
    pts = [(-L, 0), (-L + head_len, -h), (-L + head_len, -s), (L - head_len, -s), (L - head_len, -h),
           (L, 0), (L - head_len, h), (L - head_len, s), (-L + head_len, s), (-L + head_len, h)]
    return poly([rot((16 + x, 16 + y), deg) for x, y in pts])


def split_arrow(deg):
    """Two arrows pointing apart from a pair of bars (column and row resizing)."""
    s, h = 1.3, 4.75
    left = [(4, 16), (10.5, 16 - h), (10.5, 16 - s), (13, 16 - s), (13, 16 + s), (10.5, 16 + s), (10.5, 16 + h)]
    right = [(32 - x, y) for x, y in left]
    bars = [[(13.8, 8), (15.2, 8), (15.2, 24), (13.8, 24)], [(16.8, 8), (18.2, 8), (18.2, 24), (16.8, 24)]]
    return [P(poly([rot(p, deg) for p in shape])) for shape in (left, right) + tuple(bars)]


def side_arrow(deg):
    """An arrow pointing at a bar on the left, turned by deg; the hotspot is on the bar."""
    h, s = 4.75, 1.3
    pts = [(7.5, 16), (14, 16 - h), (14, 16 - s), (26, 16 - s), (26, 16 + s), (14, 16 + s), (14, 16 + h)]
    bar = [(4, 7), (6, 7), (6, 25), (4, 25)]
    return [P(poly([rot(p, deg) for p in pts])), P(poly([rot(p, deg) for p in bar]))], rot((5, 16), deg)


def corner_arrow(deg):
    """An arrow pointing into the top-left corner at an L bracket, turned by deg."""
    h, s = 4.75, 1.3
    pts = [(7.5, 16), (14, 16 - h), (14, 16 - s), (24, 16 - s), (24, 16 + s), (14, 16 + s), (14, 16 + h)]
    pts = [rot(p, 45) for p in pts]
    pts = [(x - 2.5, y - 2.5) for x, y in pts]
    bracket = [(4, 4), (16, 4), (16, 6), (6, 6), (6, 16), (4, 16)]
    return ([P(poly([rot(p, deg) for p in pts])), P(poly([rot(p, deg) for p in bracket]))],
            rot((5, 5), deg))


def single_arrow(deg):
    """A large arrow pointing up, turned by deg; the hotspot is its tip."""
    pts = [(16, 4), (25, 13.5), (19.2, 13.5), (19.2, 27), (12.8, 27), (12.8, 13.5), (7, 13.5)]
    return [P(poly([rot(p, deg) for p in pts]))], rot((16, 4), deg)


def ibeam(style):
    """The text cursor: a bar with curved serifs; the hotspot is its middle."""
    w = 1.4 if style["arrow"] == "eleven" else 1.6
    d = ("M12.5,6 Q16,6 16,8.5 Q16,6 19.5,6 M16,8.5 V23.5 M12.5,26 Q16,26 16,23.5 Q16,26 19.5,26 "
         "M13.5,16 H18.5")
    return [P(d, "main", "line", w)], (16, 16)


def hand_pointing():
    fingers = [P(rrect(11, 2.5, 4.6, 15, 2.3), "hand"), P(rrect(15.4, 9.5, 4.2, 9, 2.1), "hand"),
               P(rrect(19.3, 11, 4, 8.5, 2), "hand")]
    palm = [P(rrect(8.5, 14, 16, 13.5, 5), "hand"),
            P(f"M{f(11.5)},{f(22)} L6.3,17.6 A2,2 0 0 1 9,14.8 L13,18.5 Z", "hand")]
    return [fingers, palm], (13.3, 3)


def hand_open():
    fingers = [P(rrect(9.3, 4.5, 3.8, 14, 1.9), "hand"), P(rrect(13.1, 2.5, 3.8, 15.5, 1.9), "hand"),
               P(rrect(16.9, 3.5, 3.8, 14.5, 1.9), "hand"), P(rrect(20.7, 7, 3.6, 11.5, 1.8), "hand")]
    palm = [P(rrect(8.5, 15.5, 16, 12, 5), "hand"),
            P("M10.5,23 L4.6,16.6 A2,2 0 0 1 7.6,14 L12.5,19 Z", "hand")]
    return [fingers, palm], (16, 16)


def hand_closed():
    knuckles = [P(rrect(9.5, 11, 3.8, 6.5, 1.9), "hand"), P(rrect(13.2, 10, 3.8, 7, 1.9), "hand"),
                P(rrect(16.9, 10.5, 3.8, 7, 1.9), "hand"), P(rrect(20.6, 12, 3.6, 6, 1.8), "hand")]
    palm = [P(rrect(8.5, 14.5, 16, 12.5, 5), "hand"),
            P("M11,22 L7.3,18 A2,2 0 0 1 10,15.4 L13,18.5 Z", "hand")]
    return [knuckles, palm], (16, 16)


def spinner(style, frame, cx, cy, r, w):
    """One frame of the busy indicator: a turning arc or a ring of fading segments."""
    turn = 360 * frame / FRAMES
    if style["spinner"] == "arc":
        a0, a1 = math.radians(turn - 90), math.radians(turn + 30)
        p0 = (cx + r * math.cos(a0), cy + r * math.sin(a0))
        p1 = (cx + r * math.cos(a1), cy + r * math.sin(a1))
        return [[P(circle(cx, cy, r), "track", "line", w)],  # faint ring under the turning arc
                [P(f"M{f(p0[0])},{f(p0[1])} A{f(r)},{f(r)} 0 0 1 {f(p1[0])},{f(p1[1])}", "accent", "line", w)]]
    parts = []
    hues = ["#2F6FEB", "#0F9D8F", "#3FA34D", "#E0A100", "#E8613C", "#D93877", "#8A4FD8", "#3D63D8"]
    for i in range(8):
        a = math.radians(turn + i * 45 - 90)
        b = math.radians(turn + (i + 1) * 45 - 90)
        q0, q1 = (cx + r * math.cos(a), cy + r * math.sin(a)), (cx + r * math.cos(b), cy + r * math.sin(b))
        parts.append(P(f"M{f(cx)},{f(cy)} L{f(q0[0])},{f(q0[1])} A{f(r)},{f(r)} 0 0 1 {f(q1[0])},{f(q1[1])} Z",
                       hues[i]))
    return [parts]


def cursors(style):
    """name -> (frames, hotspot); each frame is a list of groups of parts."""
    out = {}
    body, tip = arrow(style)
    out["default"] = ([[body]], tip)
    out["right_ptr"] = ([[arrow(style, mirror=True)[0]]], arrow(style, mirror=True)[1])
    for name, role, glyph in (("help", "accent", glyph_question), ("copy", "positive", glyph_plus),
                              ("alias", "accent", glyph_link), ("context-menu", "accent", glyph_menu),
                              ("no-drop", "danger", glyph_slash), ("dnd-no-drop", "danger", glyph_slash)):
        out[name] = ([[body] + badge(role, glyph)], tip)
    out["center_ptr"] = ([[[P(poly([(16, 3.5), (23, 20), (16, 16.5), (9, 20)]))]]], (16, 3.5))
    for name, deg in (("up-arrow", 0), ("right-arrow", 90), ("down-arrow", 180), ("left-arrow", 270)):
        parts, hot = single_arrow(deg)
        out[name] = ([[parts]], hot)
    out["wait"] = ([spinner(style, i, 16, 16, 8, 2.6) for i in range(FRAMES)], (16, 16))
    out["progress"] = ([[body] + spinner(style, i, 23.5, 23.5, 4.8, 2) for i in range(FRAMES)], tip)
    for name, d in (("size_hor", 0), ("size_ver", 90), ("size_fdiag", 45), ("size_bdiag", -45)):
        out[name] = ([[[P(double_arrow(d))]]], (16, 16))
    out["col-resize"] = ([[split_arrow(0)]], (16, 16))
    out["row-resize"] = ([[split_arrow(90)]], (16, 16))
    for name, deg in (("left_side", 0), ("top_side", 90), ("right_side", 180), ("bottom_side", 270)):
        parts, hot = side_arrow(deg)
        out[name] = ([[parts]], hot)
    for name, deg in (("top_left_corner", 0), ("top_right_corner", 90), ("bottom_right_corner", 180),
                      ("bottom_left_corner", 270)):
        parts, hot = corner_arrow(deg)
        out[name] = ([[parts]], hot)
    s, h, hl = 1.3, 4, 5  # smaller heads than the two-way arrows, so the arms stay apart
    quarter = [(16 - s, 3 + hl), (16 - h, 3 + hl), (16, 3), (16 + h, 3 + hl), (16 + s, 3 + hl), (16 + s, 16 - s)]
    out["fleur"] = ([[[P(poly([rot(pt, deg) for deg in (0, 90, 180, 270) for pt in quarter]))]]], (16, 16))
    beam, hot = ibeam(style)
    out["text"] = ([[beam]], hot)
    out["vertical-text"] = ([[beam]], hot)  # drawn turned a quarter (write_sources)
    out["crosshair"] = ([[[P("M16,4 V13 M16,19 V28 M4,16 H13 M19,16 H28", "main", "line", 1.6)]]], (16, 16))
    out["cell"] = ([[[P(poly([(13.5, 6), (18.5, 6), (18.5, 13.5), (26, 13.5), (26, 18.5), (18.5, 18.5),
                              (18.5, 26), (13.5, 26), (13.5, 18.5), (6, 18.5), (6, 13.5), (13.5, 13.5)]))]]], (16, 16))
    out["x-cursor"] = ([[[P("M8,8 L24,24 M24,8 L8,24", "main", "line", 3.2)]]], (16, 16))
    out["not-allowed"] = ([[[P(circle(16, 16, 9.5), "danger", "line", 3), P("M9.3,22.7 L22.7,9.3", "danger", "line", 3)]]],
                          (16, 16))
    for name, hand in (("pointer", hand_pointing), ("openhand", hand_open), ("dnd-move", hand_closed)):
        groups, hot = hand()
        out[name] = ([groups], hot)
    pencil = [P(poly([(4, 28), (5.5, 21.5), (21.5, 5.5), (26.5, 10.5), (10.5, 26.5)])),
              P("M19,8 L24,13", "outline", "line", 1.2)]
    out["pencil"] = ([[pencil]], (4, 28))
    dropper = [P(poly([(4, 28), (4.8, 24.2), (16, 13), (19, 16), (7.8, 27.2)])),
               P(circle(22, 10, 5.2)),
               P(poly([(14.5, 13.5), (18.5, 9.5), (22.5, 13.5), (18.5, 17.5)]))]
    out["color-picker"] = ([[dropper]], (4, 28))
    lens = [P(circle(13, 13, 8), "main", "line", 2.6),
            P("M19,19 L26.5,26.5", "main", "line", 3.6)]
    out["zoom-in"] = ([[lens, [P("M9.5,13 H16.5 M13,9.5 V16.5", "main", "line", 1.8)]]], (13, 13))
    out["zoom-out"] = ([[lens, [P("M9.5,13 H16.5", "main", "line", 1.8)]]], (13, 13))
    return out


ROLES = {"positive": "#26A269", "danger": "#D93838", "glyph": "#FFFFFF"}


def colour(role, style):
    if role == "main":
        return style["main"]
    if role == "hand":
        return style["hand"]
    if role == "accent":
        return style["accent"]
    if role == "track":
        return style["main"]
    if role == "outline":
        return style["outline"]
    return ROLES.get(role, role)


def outline_of(role, style):
    return style["hand_outline"] if role == "hand" else style["outline"]


def draw(kind, d, paint, width, extra=""):
    """A filled path, or a stroked one of `width` with round ends."""
    if kind == "fill":
        return f'<path d="{d}" fill="{paint}"{extra}/>'
    return (f'<path d="{d}" fill="none" stroke="{paint}" stroke-width="{f(width)}" '
            f'stroke-linecap="round" stroke-linejoin="round"{extra}/>')


def svg(groups, style, transform=""):
    ow = style["ow"]
    body = []
    if style["shadow"]:
        sh = []
        for group in groups:
            for kind, d, role, width in group:
                if role == "glyph":
                    continue
                w = (width if kind == "line" else 0) + 2 * ow + 1.2
                sh.append(f'<path d="{d}" fill="{"#000000" if kind == "fill" else "none"}" stroke="#000000" '
                          f'stroke-width="{f(w)}" stroke-linejoin="round" stroke-linecap="round"/>')
        body.append(f'<g opacity="{f(style["shadow"])}" transform="translate(0.6,1.2)">{"".join(sh)}</g>')
    for group in groups:
        for kind, d, role, width in group:
            if role == "glyph":
                continue
            w = (width if kind == "line" else 0) + 2 * ow
            body.append(draw("line", d, outline_of(role, style), w)
                        .replace('fill="none"', f'fill="{outline_of(role, style)}"' if kind == "fill" else 'fill="none"'))
        for kind, d, role, width in group:
            body.append(draw(kind, d, colour(role, style), width,
                             ' stroke-opacity="0.3"' if role == "track" else ""))
    inner = "".join(body)
    if transform:
        inner = f'<g transform="{transform}">{inner}</g>'
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{CANVAS}" height="{CANVAS}" '
            f'viewBox="0 0 {CANVAS} {CANVAS}">{inner}</svg>\n')


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def write_sources(out):
    for theme, style in THEMES.items():
        root = os.path.join(out, theme)
        write(os.path.join(root, "index.theme"),
              f"[Icon Theme]\nName={style['name']}\nComment={style['comment']}\n")
        drawn = cursors(style)
        for name in sorted(drawn):
            frames, (hx, hy) = drawn[name]
            meta = []
            for i, groups in enumerate(frames):
                fn = f"{name}.svg" if len(frames) == 1 else f"{name}-{i + 1:02d}.svg"
                transform = "rotate(90 16 16)" if name == "vertical-text" else ""
                write(os.path.join(root, "cursors_scalable", name, fn), svg(groups, style, transform))
                entry = {"filename": fn, "hotspot_x": round(hx, 2), "hotspot_y": round(hy, 2),
                         "nominal_size": NOMINAL}
                if len(frames) > 1:
                    entry["delay"] = DELAY
                meta.append(entry)
            write(os.path.join(root, "cursors_scalable", name, "metadata.json"),
                  json.dumps(meta, indent=4, sort_keys=True) + "\n")
        print(f"{theme}: {len(drawn)} cursors, {len(ALIASES)} aliases")
    write(os.path.join(out, "aliases.list"),
          "".join(f"{a} {t}\n" for a, t in sorted(ALIASES.items())))


# --- Xcursor ------------------------------------------------------------------------------

def read_png(path):
    """Decode an 8-bit RGBA, non-interlaced PNG (what rsvg-convert writes) to rows of RGBA."""
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path}: not a PNG")
    pos, idat, width = 8, b"", 0
    while pos < len(data):
        length, ctype = struct.unpack(">I4s", data[pos:pos + 8])
        chunk = data[pos + 8:pos + 8 + length]
        if ctype == b"IHDR":
            width, height, depth, ctype_, _, _, interlace = struct.unpack(">IIBBBBB", chunk)
            if (depth, ctype_, interlace) != (8, 6, 0):
                raise ValueError(f"{path}: expected 8-bit RGBA, not interlaced")
        elif ctype == b"IDAT":
            idat += chunk
        pos += 12 + length
    raw = zlib.decompress(idat)
    stride, bpp = width * 4, 4
    rows, prev = [], bytearray(stride)
    for y in range(height):
        ft = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if ft == 1:
                line[i] = (line[i] + a) & 255
            elif ft == 2:
                line[i] = (line[i] + b) & 255
            elif ft == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif ft == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(bytes(line))
        prev = line
    return width, height, rows


def xcursor_bytes(images):
    """images: (nominal, width, height, xhot, yhot, delay, rows of RGBA) -> Xcursor file."""
    ntoc = len(images)
    header = struct.pack("<4sIII", b"Xcur", 16, 0x10000, ntoc)
    toc, chunks, pos = b"", b"", 16 + 12 * ntoc
    for nominal, w, h, xh, yh, delay, rows in images:
        pixels = bytearray()
        for row in rows:
            for i in range(0, len(row), 4):
                r, g, b, a = row[i:i + 4]
                # ARGB, premultiplied, little-endian CARD32
                pixels += struct.pack("<I", (a << 24) | ((r * a + 127) // 255 << 16)
                                      | ((g * a + 127) // 255 << 8) | ((b * a + 127) // 255))
        chunk = struct.pack("<IIIIIIIII", 36, 0xFFFD0002, nominal, 1, w, h, xh, yh, delay) + bytes(pixels)
        toc += struct.pack("<III", 0xFFFD0002, nominal, pos)
        chunks += chunk
        pos += len(chunk)
    return header + toc + chunks


def write_xcursors(theme_dir):
    scal = os.path.join(theme_dir, "cursors_scalable")
    dest = os.path.join(theme_dir, "cursors")
    os.makedirs(dest, exist_ok=True)
    count = links = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name in sorted(os.listdir(scal)):
            src = os.path.join(scal, name)
            if os.path.islink(src):
                os.symlink(os.readlink(src), os.path.join(dest, name))
                links += 1
                continue
            meta = json.load(open(os.path.join(src, "metadata.json"), encoding="utf-8"))
            images = []
            for size in XCURSOR_SIZES:
                for entry in meta:
                    scale = size / entry["nominal_size"]
                    png = os.path.join(tmp, "frame.png")
                    w = h = int(CANVAS * scale)
                    subprocess.run(["rsvg-convert", "-w", str(w), "-h", str(h), "-f", "png", "-o", png,
                                    os.path.join(src, entry["filename"])], check=True)
                    pw, ph, rows = read_png(png)
                    images.append((size, pw, ph, min(pw - 1, int(entry["hotspot_x"] * scale)),
                                   min(ph - 1, int(entry["hotspot_y"] * scale)),
                                   int(entry.get("delay", 0)), rows))
            with open(os.path.join(dest, name), "wb") as fh:
                fh.write(xcursor_bytes(images))
            count += 1
    print(f"{os.path.basename(theme_dir.rstrip('/'))}: {count} Xcursor files, {links} links")


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--xcursor":
        write_xcursors(sys.argv[2])
    elif len(sys.argv) == 2 and not sys.argv[1].startswith("-"):
        write_sources(sys.argv[1])
    else:
        sys.exit(__doc__.strip().split("\n\n")[1])


if __name__ == "__main__":
    main()
