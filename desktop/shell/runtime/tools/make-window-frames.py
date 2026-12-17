#!/usr/bin/env python3
"""Generate the Novrin window frames (KWin Aurorae decorations NovrinDawn, NovrinDusk, NovrinGlass,
NovrinLucent and NovrinLucentDark).

Usage: make-window-frames.py <output-dir>

Writes <output-dir>/NovrinDawn and <output-dir>/NovrinDusk, each with metadata.desktop,
<name>rc, decoration.svg and close/minimize/maximize/restore button SVGs. The title bar is
the window colour with a hairline under it; window buttons are three small round lights
on the left (close, minimise, maximise) whose symbols show on hover. The frame itself is
square: corners and shadows come from the rounded-corners effect already in the image.
Original Novrin work; output is deterministic (UTF-8, LF, no BOM).
"""
import os
import sys

THEMES = {
    "NovrinDawn": dict(bar="#f5f5f7", bar_inactive="#ececef", text="#1d1d1f", text_inactive="#8a8a90",
                       line="#1d1d1f", line_op=0.08, glyph="#3a2a20", idle="#c9c9cf"),
    "NovrinDusk": dict(bar="#1f1f23", bar_inactive="#19191c", text="#f5f5f7", text_inactive="#8e8e95",
                       line="#ffffff", line_op=0.08, glyph="#2a1a12", idle="#4a4a52"),
    # R39-2, the Novrin Glass looks: a dark, neutral glass tint (one frame for all four colour
    # styles) that KWin blurs through, a white 1 px inset highlight along the top, Dusk's lights.
    "NovrinGlass": dict(bar="#10121c", bar_inactive="#0d0e16", text="#eef2ff", text_inactive="#8f94a8",
                        line="#ffffff", line_op=0.11, glyph="#2a1a12", idle="#454a5c",
                        bar_op=0.55, top_hi=0.22),
}
LIGHTS = {"close": "#ff6b5e", "minimize": "#f5b83d", "maximize": "#37c26a", "restore": "#37c26a"}
R = 14          # matches the rounded-corners radius in kwinrc
TITLE = 22      # title text area height
EDGE = 7        # space above and below the title area
SIZE = 14       # button diameter
BAR_OPACITY = 0.65  # title bar glass (R8-10, Dele 6 Dec: "the glass like feeling"); KWin blurs behind
# Release A, Novrin Lucent: the title bar is the window colour of its scheme, opaque, with no line
# under it, so title bar and toolbar read as one strip. Buttons are Novrin's gems on the right.
LUCENT = {
    "NovrinLucent": dict(bar="#f7f8fc", bar_inactive="#f7f8fc", text="#121626", text_inactive="#7a8099",
                         clear=("#101840", 0.10, 0.05), clear_glyph=("#4a5275", 0.55)),
    "NovrinLucentDark": dict(bar="#1b1f2e", bar_inactive="#1b1f2e", text="#eef1fa", text_inactive="#8a90a6",
                             clear=("#ffffff", 0.22, 0.06), clear_glyph=("#ffffff", 0.55)),
}
LUCENT_R = 16      # top corner radius; the rounded-corners effect (kwinrc) cuts the curve, as H13
GEM = 18           # gem size; each button cell is GEM + 2 * GEM_PAD so the gem's shadow fits inside
GEM_PAD = 2
GEM_RX = 6
GEM_GAP = 8        # visible space between gems (ButtonSpacing = GEM_GAP - 2 * GEM_PAD)
# Gem colours c1 (top-left light), c2, c3 (bottom-right dark); restore wears maximise's.
GEMS = {"minimize": ("#a5f3e4", "#14b8a6", "#0b4f57"), "maximize": ("#b4c6ff", "#3e5ee0", "#16206b"),
        "restore": ("#b4c6ff", "#3e5ee0", "#16206b"), "close": ("#ffc2b8", "#ec5a5a", "#8e1f36")}
# White glyphs drawn in a 10 x 10 box, stroke 1.6. Restore: two small arrows pointing inwards.
GLYPHS = {"minimize": "M2.5 5h5", "maximize": "M2.6 7.4 7.4 2.6M4.6 2.6h2.8v2.8",
          "restore": "M1.8 8.2 4.4 5.6M2.2 5.6h2.2v2.2M8.2 1.8 5.6 4.4M5.6 2.2v2.2h2.2",
          "close": "M2.6 2.6l4.8 4.8M7.4 2.6 2.6 7.4"}
PIECES = ["topleft", "top", "topright", "left", "center", "right", "bottomleft", "bottom", "bottomright"]


def f(x):
    return ("%.3f" % x).rstrip("0").rstrip(".")


def group(eid, x, y, w, h, body=""):
    return (f'<g id="{eid}"><rect x="{f(x)}" y="{f(y)}" width="{f(w)}" height="{f(h)}" '
            f'fill="none" stroke="none"/>{body}</g>')


def decoration(t):
    """Nine-piece frame per state. Top pieces are the title bar height; side and bottom
    borders are zero-width in the rc, but the elements must exist."""
    h = TITLE + 2 * EDGE
    parts = []
    y = 0
    # Glass title bars (R8-10): the bar is see-through and KWin blurs what lies behind it. Aurorae
    # asks for that blur only when the theme has "mask-" pieces, which give the blurred area.
    bar_op = f' fill-opacity="{f(t.get("bar_op", BAR_OPACITY))}"'
    for prefix, fill, op, line in (("decoration-", t["bar"], bar_op, True),
                                   ("decoration-inactive-", t["bar_inactive"], bar_op, True),
                                   ("mask-", "#000000", "", False)):
        x = 0
        # All three top pieces are plain squares (H13): the rounded-corners effect cuts the
        # one curve. An arc drawn here as well leaves a dark fringe where the shadow shows
        # through its anti-aliased edge pixels.
        for i, piece in enumerate(["topleft", "top", "topright"]):
            px = x + i * R
            hairline = (f'<rect x="{f(px)}" y="{f(y + h - 1)}" width="{R}" height="1" fill="{t["line"]}" '
                        f'fill-opacity="{f(t["line_op"])}"/>') if line else ""
            if line and t.get("top_hi"):
                hairline += (f'<rect x="{f(px)}" y="{f(y)}" width="{R}" height="1" fill="#ffffff" '
                             f'fill-opacity="{f(t["top_hi"])}"/>')
            parts.append(group(prefix + piece, px, y, R, h,
                               f'<rect x="{f(px)}" y="{f(y)}" width="{R}" height="{h}" fill="{fill}"{op}/>'
                               + hairline))
        # zero-size borders: present but empty, filled with the bar colour if ever shown
        yb = y + h
        for i, piece in enumerate(["left", "center", "right", "bottomleft", "bottom", "bottomright"]):
            px = x + (i % 3) * R
            py = yb + (i // 3) * R
            parts.append(group(prefix + piece, px, py, R, R,
                               f'<rect x="{f(px)}" y="{f(py)}" width="{R}" height="{R}" fill="{fill}"{op}/>'))
        y = yb + 2 * R + 8
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{3 * R}" height="{f(y)}" viewBox="0 0 {3 * R} {f(y)}">\n'
            "<!-- Novrin window frame. Generated by make-window-frames.py. -->\n"
            + "\n".join(parts) + "\n</svg>\n")


def glyph(kind, cx, cy, colour):
    s = 3.2
    stroke = f'stroke="{colour}" stroke-width="1.4" stroke-linecap="round" fill="none"'
    if kind == "close":
        return (f'<path {stroke} d="M{f(cx - s)},{f(cy - s)} L{f(cx + s)},{f(cy + s)} '
                f'M{f(cx + s)},{f(cy - s)} L{f(cx - s)},{f(cy + s)}"/>')
    if kind == "minimize":
        return f'<path {stroke} d="M{f(cx - s)},{f(cy)} H{f(cx + s)}"/>'
    if kind == "maximize":
        return (f'<path fill="{colour}" d="M{f(cx - s)},{f(cy - s)} H{f(cx + s * 0.5)} L{f(cx - s)},{f(cy + s * 0.5)} Z"/>'
                f'<path fill="{colour}" d="M{f(cx + s)},{f(cy + s)} H{f(cx - s * 0.5)} L{f(cx + s)},{f(cy - s * 0.5)} Z"/>')
    # restore: the same two triangles pointing inwards
    k = 3.4
    return (f'<path fill="{colour}" d="M{f(cx - 0.8)},{f(cy - 0.8)} H{f(cx - 0.8 - k)} L{f(cx - 0.8)},{f(cy - 0.8 - k)} Z"/>'
            f'<path fill="{colour}" d="M{f(cx + 0.8)},{f(cy + 0.8)} H{f(cx + 0.8 + k)} L{f(cx + 0.8)},{f(cy + 0.8 + k)} Z"/>')


def button(kind, t):
    """States: active, hover, pressed, inactive (window not focused), deactivated
    (button unavailable), each also with an -inactive variant for unfocused windows."""
    light = LIGHTS[kind]
    states = [
        ("active", light, False, 1.0), ("hover", light, True, 1.0), ("pressed", light, True, 0.75),
        ("deactivated", t["idle"], False, 1.0), ("inactive", t["idle"], False, 1.0),
        ("hover-inactive", light, True, 1.0), ("pressed-inactive", light, True, 0.75),
        ("deactivated-inactive", t["idle"], False, 1.0),
    ]
    parts = []
    x = 0
    for name, fill, show, bright in states:
        cx, cy = x + SIZE / 2, SIZE / 2
        body = (f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{f(SIZE / 2 - 0.5)}" fill="{fill}" fill-opacity="{f(bright)}"/>'
                f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{f(SIZE / 2 - 0.5)}" fill="none" stroke="#000000" '
                f'stroke-opacity="0.12" stroke-width="1"/>')
        if show:
            body += glyph(kind, cx, cy, t["glyph"])
        parts.append(group(f"{name}-center", x, 0, SIZE, SIZE, body))
        x += SIZE + 4
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{f(x)}" height="{SIZE}" viewBox="0 0 {f(x)} {SIZE}">\n'
            f"<!-- Novrin window button: {kind}. Generated by make-window-frames.py. -->\n"
            + "\n".join(parts) + "\n</svg>\n")


def lighten(c, t):
    """c moved towards white (t > 0) or black (t < 0) by |t|, per sRGB channel."""
    h = c.lstrip("#")
    ch = [int(h[i:i + 2], 16) for i in (0, 2, 4)]
    end = 255 if t > 0 else 0
    return "#" + "".join(f"{round(x + (end - x) * abs(t)):02x}" for x in ch)


def lucent_decoration(t):
    """Opaque bar in the window colour, no separator line, square top pieces (see LUCENT_R)."""
    r, h = LUCENT_R, TITLE + 2 * EDGE
    parts, y = [], 0
    for prefix, fill in (("decoration-", t["bar"]), ("decoration-inactive-", t["bar_inactive"]),
                         ("mask-", "#000000")):
        for i, piece in enumerate(["topleft", "top", "topright"]):
            parts.append(group(prefix + piece, i * r, y, r, h,
                               f'<rect x="{i * r}" y="{y}" width="{r}" height="{h}" fill="{fill}"/>'))
        yb = y + h
        for i, piece in enumerate(["left", "center", "right", "bottomleft", "bottom", "bottomright"]):
            px, py = (i % 3) * r, yb + (i // 3) * r
            parts.append(group(prefix + piece, px, py, r, r,
                               f'<rect x="{px}" y="{py}" width="{r}" height="{r}" fill="{fill}"/>'))
        y = yb + 2 * r + 8
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{3 * r}" height="{y}" viewBox="0 0 {3 * r} {y}">\n'
            "<!-- Novrin Lucent window frame. Generated by make-window-frames.py. -->\n"
            + "\n".join(parts) + "\n</svg>\n")


def gem(gid, x, kind, look, t):
    """One gem in a (GEM + 2 * GEM_PAD) square cell at x. look: (c1, c2, c3) or "clear"."""
    gx, gy, s, rx = x + GEM_PAD, GEM_PAD, GEM, GEM_RX
    box = f'x="{f(gx)}" y="{f(gy)}" width="{s}" height="{s}" rx="{rx}"'
    if look == "clear":
        colour, top, bottom = t["clear"]
        glyph_c, glyph_op = t["clear_glyph"]
        body_stops = (f'<stop offset="0" stop-color="{colour}" stop-opacity="{f(top)}"/>'
                      f'<stop offset="1" stop-color="{colour}" stop-opacity="{f(bottom)}"/>')
        shine, glow, shadow = 0.35, None, None
    else:
        c1, c2, c3 = look
        body_stops = (f'<stop offset="0" stop-color="{c1}"/><stop offset="0.5" stop-color="{c2}"/>'
                      f'<stop offset="1" stop-color="{c3}"/>')
        glyph_c, glyph_op, shine, glow, shadow = "#ffffff", 1.0, 1.0, c1, c2
    defs = (f'<linearGradient id="{gid}-body" gradientUnits="userSpaceOnUse" x1="{f(gx)}" y1="{f(gy)}" '
            f'x2="{f(gx + s)}" y2="{f(gy + s)}">{body_stops}</linearGradient>'
            f'<linearGradient id="{gid}-shine" gradientUnits="userSpaceOnUse" x1="0" y1="{f(gy)}" x2="0" '
            f'y2="{f(gy + s / 2)}"><stop offset="0" stop-color="#ffffff" stop-opacity="{f(0.80 * shine)}"/>'
            f'<stop offset="1" stop-color="#ffffff" stop-opacity="{f(0.06 * shine)}"/></linearGradient>')
    out = []
    if shadow:   # a small shadow in the gem's own colour, inside the cell
        out.append(f'<rect x="{f(gx + 0.5)}" y="{f(gy + 1.2)}" width="{s - 1}" height="{s}" rx="{rx}" '
                   f'fill="{shadow}" fill-opacity="0.35"/>')
    out.append(f'<rect {box} fill="url(#{gid}-body)"/>')
    if glow:     # soft inner glow at the bottom in c1
        defs += (f'<radialGradient id="{gid}-glow" gradientUnits="userSpaceOnUse" cx="{f(gx + s / 2)}" '
                 f'cy="{f(gy + s)}" r="{f(s * 0.55)}"><stop offset="0" stop-color="{glow}" stop-opacity="0.75"/>'
                 f'<stop offset="1" stop-color="{glow}" stop-opacity="0"/></radialGradient>')
        out.append(f'<rect {box} fill="url(#{gid}-glow)"/>')
    # crescent shine across the top half: an ellipse cut by the gem's top half
    out.append(f'<path fill="url(#{gid}-shine)" d="M{f(gx + 2)},{f(gy + s * 0.48)} '
               f'C{f(gx + 2)},{f(gy + 1)} {f(gx + s - 2)},{f(gy + 1)} {f(gx + s - 2)},{f(gy + s * 0.48)} '
               f'C{f(gx + s * 0.7)},{f(gy + s * 0.36)} {f(gx + s * 0.3)},{f(gy + s * 0.36)} {f(gx + 2)},{f(gy + s * 0.48)} Z"/>')
    out.append(f'<rect x="{f(gx + 0.5)}" y="{f(gy + 0.5)}" width="{s - 1}" height="{s - 1}" rx="{rx - 0.5}" '
               f'fill="none" stroke="#ffffff" stroke-opacity="0.3" stroke-width="1"/>')
    out.append(f'<g transform="translate({f(gx + 4)},{f(gy + 4)})"><path d="{GLYPHS[kind]}" fill="none" '
               f'stroke="{glyph_c}" stroke-opacity="{f(glyph_op)}" stroke-width="1.6" stroke-linecap="round" '
               f'stroke-linejoin="round"/></g>')
    return defs, "".join(out)


def lucent_button(kind, t):
    """Gem states: hover is 8 % lighter, pressed darker; an unfocused window's gems are clear glass."""
    c = GEMS[kind]
    hover = tuple(lighten(v, 0.08) for v in c)
    pressed = tuple(lighten(v, -0.18) for v in c)
    states = [("active", c), ("hover", hover), ("pressed", pressed), ("deactivated", "clear"),
              ("inactive", "clear"), ("hover-inactive", hover), ("pressed-inactive", pressed),
              ("deactivated-inactive", "clear")]
    cell = GEM + 2 * GEM_PAD
    defs, parts, x = [], [], 0
    for name, look in states:
        d, body = gem(f"g{len(parts)}", x, kind, look, t)
        defs.append(d)
        parts.append(group(f"{name}-center", x, 0, cell, cell, body))
        x += cell + 4
    return ('<?xml version="1.0" encoding="UTF-8"?>\n'
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{x}" height="{cell}" viewBox="0 0 {x} {cell}">\n'
            f"<!-- Novrin Lucent window button: {kind} gem. Original Novrin art. Generated by make-window-frames.py. -->\n"
            f'<defs>{"".join(defs)}</defs>\n' + "\n".join(parts) + "\n</svg>\n")


def lucent_rc(t):
    cell = GEM + 2 * GEM_PAD
    return rc(t).replace("TitleAlignment=Center", "TitleAlignment=Center").replace(
        f"ButtonWidth={SIZE}\nButtonHeight={SIZE}\nButtonSpacing=8\nButtonMarginTop={(TITLE - SIZE) // 2}",
        f"ButtonWidth={cell}\nButtonHeight={cell}\nButtonSpacing={GEM_GAP - 2 * GEM_PAD}\nButtonMarginTop={(TITLE - cell) // 2}")


def rc(t):
    return f"""[General]
ActiveTextColor={t["text"]}
InactiveTextColor={t["text_inactive"]}
TitleAlignment=Center
TitleVerticalAlignment=Center
Animation=120
ActiveCompositedShadow=false
Shadow=false

[Layout]
BorderLeft=0
BorderRight=0
BorderBottom=0
TitleEdgeTop={EDGE}
TitleEdgeBottom={EDGE}
TitleEdgeLeft=12
TitleEdgeRight=12
TitleEdgeTopMaximized={EDGE}
TitleEdgeBottomMaximized={EDGE}
TitleEdgeLeftMaximized=12
TitleEdgeRightMaximized=12
TitleBorderLeft=8
TitleBorderRight=8
TitleHeight={TITLE}
ButtonWidth={SIZE}
ButtonHeight={SIZE}
ButtonSpacing=8
ButtonMarginTop={(TITLE - SIZE) // 2}
ExplicitButtonSpacer=8
PaddingTop=0
PaddingBottom=0
PaddingLeft=0
PaddingRight=0
"""


def metadata(name):
    label = {"NovrinDawn": "Novrin Dawn", "NovrinDusk": "Novrin Dusk", "NovrinGlass": "Novrin Glass",
             "NovrinLucent": "Novrin Lucent", "NovrinLucentDark": "Novrin Lucent Dark"}[name]
    return f"""[Desktop Entry]
Name={label}
Comment=Novrin window frame
X-KDE-PluginInfo-Author=Novrin project
X-KDE-PluginInfo-Name={name}
X-KDE-PluginInfo-Version=0.1
X-KDE-PluginInfo-License=GPL-2.0-or-later
X-KDE-PluginInfo-EnabledByDefault=true
"""


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__.strip().splitlines()[2])
    for name, t in THEMES.items():
        root = os.path.join(sys.argv[1], name)
        write(os.path.join(root, "metadata.desktop"), metadata(name))
        write(os.path.join(root, f"{name}rc"), rc(t))
        write(os.path.join(root, "decoration.svg"), decoration(t))
        for kind in ("close", "minimize", "maximize", "restore"):
            write(os.path.join(root, f"{kind}.svg"), button(kind, t))
    for name, t in LUCENT.items():
        root = os.path.join(sys.argv[1], name)
        write(os.path.join(root, "metadata.desktop"), metadata(name))
        write(os.path.join(root, f"{name}rc"), lucent_rc(t))
        write(os.path.join(root, "decoration.svg"), lucent_decoration(t))
        for kind in ("close", "minimize", "maximize", "restore"):
            write(os.path.join(root, f"{kind}.svg"), lucent_button(kind, t))
    print("window frames: " + ", ".join([*THEMES, *LUCENT]))


if __name__ == "__main__":
    main()
