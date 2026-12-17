#!/usr/bin/env bash
# Checks the Novrin application style (every generated Kvantum theme).
#  1. The committed themes are exactly what make-kvantum-themes.py produces.
#  2. Each SVG is well-formed XML with unique element ids and no byte-order mark.
#  3. Every element the kvconfig points at exists, in all nine pieces where it is a frame.
#  4. Every theme defines the same elements (Novrin, the accent families, Mac, Eleven, Glass and Lucent).
#  5. build.sh installs every committed theme, and <Theme>Dark aliases resolve (as build.sh makes them).
#  6. R13: macOS-like context menus, roomier text margins and 8 px capsule progress bars.
# Usage: bash tools/tests/test-kvantum-themes.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

python3 "${RUNTIME}/tools/make-kvantum-themes.py" "${WORK}" >/dev/null || { echo "FAIL generator"; exit 1; }
list_themes() { find "$1" -mindepth 1 -maxdepth 1 -type d -name 'Novrin*' -printf '%f\n' | sort; }
for theme in $(list_themes "${WORK}"); do
    for ext in svg kvconfig; do
        if ! cmp -s "${WORK}/${theme}/${theme}.${ext}" "${RUNTIME}/kvantum/${theme}/${theme}.${ext}"; then
            echo "FAIL ${theme}.${ext} differs from the generator output; re-run make-kvantum-themes.py"
            exit 1
        fi
    done
done
[[ "$(list_themes "${WORK}" | paste -sd,)" == "$(list_themes "${RUNTIME}/kvantum" | paste -sd,)" ]] || { echo "FAIL committed theme set differs from the generator"; exit 1; }
echo "ok  committed themes match the generator"

# 5. build.sh's install block (from clearing /usr/share/Kvantum to the alias loop) names every
# committed theme, so none is left out of the image (R39-2 added the four NovrinGlass themes).
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
sed -n '\|^find /usr/share/Kvantum -mindepth 1|,/^# <Theme>Dark aliases/p' "${BUILD}" > "${WORK}/install-block.sh"
missing=""
for theme in $(list_themes "${RUNTIME}/kvantum"); do
    grep -qw -- "${theme}" "${WORK}/install-block.sh" || missing+=" ${theme}"
done
[[ -z "${missing}" ]] || { echo "FAIL build.sh does not install Kvantum theme(s):${missing}"; exit 1; }
echo "ok  build.sh installs every committed Kvantum theme"

# <Theme>Dark aliases (R7-1): the block build.sh runs, on a scratch Kvantum folder. kvantum-dark
# looks for <theme>Dark: it must resolve, with a non-empty kvconfig and svg, for every theme.
KVROOT="${WORK}/kv-root"; mkdir -p "${KVROOT}"
mapfile -t KV_THEMES < <(list_themes "${RUNTIME}/kvantum"); KV_ALIASES=()
for t in "${KV_THEMES[@]}"; do cp -R "${RUNTIME}/kvantum/${t}" "${KVROOT}/${t}"; done
sed -n '/^# <Theme>Dark aliases/,/^KV_THEMES+=(/p' "${BUILD}" | sed "s|/usr/share/Kvantum|${KVROOT}|g" > "${WORK}/alias-block.sh"
[[ -s "${WORK}/alias-block.sh" ]] || { echo "FAIL build.sh has no <Theme>Dark alias block"; exit 1; }
# shellcheck disable=SC1091
source "${WORK}/alias-block.sh"
fails=0
for t in "${KV_THEMES[@]}"; do
    [[ "${t}" == *Dark ]] && continue
    d="${KVROOT}/${t}Dark"
    if [[ ! -s "${d}/${t}Dark.kvconfig" || ! -s "${d}/${t}Dark.svg" ]]; then echo "FAIL kvantum-dark would miss ${t}Dark"; fails=1; fi
done
[[ "$(cmp "${KVROOT}/NovrinMacDuskDark/NovrinMacDuskDark.svg" "${KVROOT}/NovrinMacDusk/NovrinMacDusk.svg" && echo same)" == same \
   && "$(cmp "${KVROOT}/NovrinMacDawnDark/NovrinMacDawnDark.kvconfig" "${KVROOT}/NovrinMacDusk/NovrinMacDusk.kvconfig" && echo same)" == same \
   && "$(cmp "${KVROOT}/NovrinElevenDawnDark/NovrinElevenDawnDark.svg" "${KVROOT}/NovrinElevenDusk/NovrinElevenDusk.svg" && echo same)" == same \
   && " ${KV_ALIASES[*]} " == *" NovrinMacDawnDark:NovrinMacDusk "* && " ${KV_ALIASES[*]} " == *" NovrinElevenDuskDark:NovrinElevenDusk "* ]] \
    || { echo "FAIL a Dark alias doesn't resolve to its Dusk theme, or build.sh's KV_ALIASES list misses one"; fails=1; }
[[ -L "${KVROOT}/NovrinDark" || ! -f "${KVROOT}/NovrinDark/NovrinDark.kvconfig" || -L "${KVROOT}/NovrinDark/NovrinDark.kvconfig" ]] \
    && { echo "FAIL a real dark theme (NovrinDark) was replaced by an alias"; fails=1; }
mkdir -p "${WORK}/prune-root/usr/share"; cp -R "${KVROOT}" "${WORK}/prune-root/usr/share/Kvantum"
python3 "${HERE}/../../desktop/image/build_files/prune-looks.py" "${WORK}/prune-root" >/dev/null 2>&1
[[ -s "${WORK}/prune-root/usr/share/Kvantum/NovrinMacDuskDark/NovrinMacDuskDark.svg" ]] \
    || { echo "FAIL prune-looks removed a Dark alias"; fails=1; }
(( fails == 0 )) || exit 1
echo "ok  every Novrin Kvantum theme has a <Theme>Dark that kvantum-dark finds, and prune-looks keeps them"

python3 - "${RUNTIME}/kvantum" <<'PY'
import pathlib, re, sys
import xml.etree.ElementTree as ET

root = pathlib.Path(sys.argv[1])
PIECES = ("topleft", "top", "topright", "left", "right", "bottomleft", "bottom", "bottomright")
# Elements drawn as nine pieces plus an interior, and single elements, that the kvconfig uses.
FRAMED = ["button-normal", "button-focused", "button-pressed", "button-toggled", "button-focus",
          "tbutton-normal", "tbutton-focused", "tbutton-pressed", "tbutton-toggled", "tbutton-focus",
          "lineedit-normal", "lineedit-focused",
          "tab-normal", "tab-focused", "tab-toggled", "tab-focus",
          "floating-tab-normal", "floating-tab-focused", "floating-tab-toggled", "floating-tab-focus",
          "tabframe-normal", "group-normal", "common-normal", "common-focused",
          "menu-normal", "menuitem-pressed", "menuitem-toggled", "tooltip-normal",
          "itemview-focused", "itemview-pressed", "itemview-toggled",
          "header-normal", "header-focused", "header-pressed",
          "slider-normal", "slider-toggled", "progress-normal", "progress-pattern-normal"]
SINGLE = ["checkbox-normal", "checkbox-focused", "checkbox-checked-normal", "checkbox-checked-focused",
          "radio-normal", "radio-focused", "radio-checked-normal", "radio-checked-focused",
          "slidercursor-normal", "slidercursor-focused", "slidercursor-pressed",
          "arrow-up-normal", "arrow-down-normal", "arrow-left-normal", "arrow-right-normal",
          "scrollbargroove-normal", "scrollbargroove-normal-top", "scrollbargroove-normal-bottom",
          "scrollbarslider-normal", "scrollbarslider-focused", "scrollbarslider-pressed",
          "scrollbarslider-normal-top", "scrollbarslider-normal-bottom"]
failures = []
id_sets = {}
themes = sorted(d.name for d in root.iterdir() if d.is_dir() and d.name.startswith("Novrin"))
# Novrin, four accent families and the Mac and Eleven styles, each light and dark, and the four
# (dark) Novrin Glass colour styles (R39-2), and Novrin Lucent light and dark (Release A).
WANT = {"Novrin", "NovrinDark"} | {f + v for f in ("NovrinCoast", "NovrinEmber", "NovrinSage", "NovrinGraphite")
                                   for v in ("", "Dark")} \
       | {f + v for f in ("NovrinMac", "NovrinEleven") for v in ("Dawn", "Dusk")} \
       | {"NovrinGlass" + s for s in ("Navy", "Violet", "Emerald", "Ember")} \
       | {"NovrinLucent", "NovrinLucentDark"}
if set(themes) != WANT:
    failures.append(f"expected themes {sorted(WANT)}, found {themes}")
for theme in themes:
    svg = root / theme / f"{theme}.svg"
    data = svg.read_bytes()
    if data.startswith(b"\xef\xbb\xbf"):
        failures.append(f"{theme}.svg has a byte-order mark")
    tree = ET.fromstring(data)  # raises if not well-formed
    ids = [e.get("id") for e in tree.iter() if e.get("id")]
    dupes = {i for i in ids if ids.count(i) > 1}
    if dupes:
        failures.append(f"{theme}.svg duplicate ids: {sorted(dupes)[:5]}")
    have = set(ids)
    # Parity is over the drawable elements; gradient ids in <defs> depend on the cell layout,
    # which differs between the Novrin, Mac and Eleven shapes.
    id_sets[theme] = {e.get("id") for e in tree.iter() if e.get("id") and e.tag.endswith("}g")}
    for name in FRAMED:
        for piece in ("",) + tuple("-" + p for p in PIECES):
            if name + piece not in have:
                failures.append(f"{theme}.svg missing {name}{piece}")
    for name in SINGLE:
        if name not in have:
            failures.append(f"{theme}.svg missing {name}")
    cfg = (root / theme / f"{theme}.kvconfig").read_text(encoding="utf-8")
    if cfg.startswith("﻿"):
        failures.append(f"{theme}.kvconfig has a byte-order mark")
    # Menu shadow (R8-6): with menu_shadow_depth > 0 Kvantum draws a menu from the menu-shadow
    # pieces and skips the menu-normal frame. Each piece must be shadow (its hint) plus the menu's
    # own frame, or menus come out square with no visible shadow.
    def cell(eid):
        g = next((e for e in tree.iter() if e.get("id") == eid), None)
        r = next(iter(g), None) if g is not None else None
        return (float(r.get("width")), float(r.get("height"))) if r is not None else None
    depth = int(re.search(r"^menu_shadow_depth=(\d+)$", cfg, re.M).group(1))
    menu = cfg[cfg.index("\n[Menu]\n"):]
    mframe = {k: int(v) for k, v in re.findall(r"^frame\.(top|bottom|left|right)=(\d+)$", menu.split("\n\n[")[0], re.M)}
    for side, axis in (("left", 0), ("right", 0), ("top", 1), ("bottom", 1)):
        hint, piece = cell(f"menu-shadow-hint-{side}"), cell(f"menu-shadow-{side}")
        if hint is None or piece is None:
            failures.append(f"{theme}.svg missing menu-shadow-{side} or its hint")
        elif hint[axis] != depth or piece[axis] != depth + mframe.get(side, -1):
            failures.append(f"{theme}.svg menu-shadow-{side} is {piece[axis]:g} px with a {hint[axis]:g} px hint; "
                            f"want {depth} + frame {mframe.get(side)}")
    # Menu rows (R8-7): Kvantum draws the row under the pointer as menuitem-toggled. Its centre
    # must paint something, or the row's text colour (white on accent themes) lands on the
    # bare menu surface.
    for state in ("toggled", "pressed", "focused"):
        g = next((e for e in tree.iter() if e.get("id") == f"menuitem-{state}"), None)
        shapes = [] if g is None else [e for e in list(g)[1:] if e.get("fill") not in (None, "none")]
        if not shapes:
            failures.append(f"{theme}.svg menuitem-{state} draws no fill; hovered menu text would sit on the bare menu")
    # List rows (R8-9): a row's highlight keeps a transparent margin inside its piece, so two
    # selected rows next to each other do not merge into one block.
    for state in ("focused", "pressed", "toggled"):
        for side, attr in (("top", "y"), ("bottom", "y"), ("left", "x"), ("right", "x")):
            g = next((e for e in tree.iter() if e.get("id") == f"itemview-{state}-{side}"), None)
            kids = [] if g is None else list(g)
            if len(kids) < 2:
                failures.append(f"{theme}.svg itemview-{state}-{side} missing or empty")
                continue
            box, shape = kids[0], kids[1]
            if side in ("top", "left"):
                inset = float(shape.get(attr)) - float(box.get(attr))
            else:
                size = "height" if attr == "y" else "width"
                inset = (float(box.get(attr)) + float(box.get(size))) - (float(shape.get(attr)) + float(shape.get(size)))
            if inset < 1:
                failures.append(f"{theme}.svg itemview-{state}-{side} fills to the edge; selected rows would touch")
    for key, value in re.findall(r"^(frame\.element|interior\.element)=(.+)$", cfg, re.M):
        if not any(i.startswith(value + "-") for i in have):
            failures.append(f"{theme}.kvconfig {key}={value} has no matching elements")
for theme, have in id_sets.items():
    if have != id_sets["Novrin"]:
        failures.append(f"{theme} defines different elements from Novrin")
for line in failures:
    print("FAIL", line)
print(f"ok  svg structure, element coverage and parity across {len(themes)} themes" if not failures else "")
sys.exit(1 if failures else 0)
PY
status=$?

# 6. R13 Qt style values, in every theme: macOS-like context menus.
python3 - "${RUNTIME}/kvantum" <<'PY' || status=1
import pathlib, re, sys
import xml.etree.ElementTree as ET

root = pathlib.Path(sys.argv[1])
failures = []


def section(cfg, name):
    cfg = "\n" + cfg
    start = cfg.index(f"\n[{name}]\n")
    return cfg[start:].split("\n\n[")[0]


def key(text, k):
    m = re.search(rf"^{re.escape(k)}=(.*)$", text, re.M)
    return m.group(1) if m else None


def lum(c):
    def ch(i):
        v = int(c[i:i + 2], 16) / 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(1) + 0.7152 * ch(3) + 0.0722 * ch(5)


def shade(c, t):
    """c mixed towards black by t, as the generator darkens an accent."""
    return "#" + "".join(f"{round(int(c[i:i + 2], 16) * (1 - t)):02X}" for i in (1, 3, 5))


def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


themes = sorted(d.name for d in root.iterdir() if d.is_dir() and d.name.startswith("Novrin"))
for theme in themes:
    cfg = (root / theme / f"{theme}.kvconfig").read_text(encoding="utf-8")
    tree = ET.fromstring((root / theme / f"{theme}.svg").read_bytes())
    els = {e.get("id"): e for e in tree.iter() if e.get("id")}
    general = section(cfg, "%General")

    def want(text, k, v, where):
        if key(text, k) != v:
            failures.append(f"{theme} [{where}] {k}={key(text, k)}, want {v}")

    def shapes(eid):
        g = els.get(eid)
        return [] if g is None else list(g)[1:]

    # Menus: translucent and blurred, corners of 10 px with a blur region of the same radius.
    # Novrin Lucent (Release A) draws 13 px menu corners and 28 px rows (2 x 6 px frames).
    lucent = theme.startswith("NovrinLucent")
    mr, row = ("13", "6") if lucent else ("10", "4")
    for k, v in (("composite", "true"), ("popup_blurring", "true"), ("menu_blur_radius", "10"),
                 ("reduce_menu_opacity", "0"), ("spread_menuitems", "true"), ("menu_separator_height", "9")):
        want(general, k, v, "%General")
    menu = section(cfg, "Menu")
    for side in ("top", "bottom", "left", "right"):
        want(menu, f"frame.{side}", mr, "Menu")
    opac = [float(e.get("fill-opacity", 1)) for e in shapes("menu-normal")]
    if not opac or not 0.8 <= max(opac) < 1:
        failures.append(f"{theme}.svg menu-normal is not translucent ({opac})")
    if not shapes("menu-shadow-top"):
        failures.append(f"{theme}.svg menu-shadow-top draws no shadow")
    # Rows: 24 px (16 px font + 2 x 4 px frame; Lucent 28 px), the text 6 px in from the pill.
    item = section(cfg, "MenuItem")
    for k, v in (("frame.top", row), ("frame.bottom", row), ("frame.left", "10"), ("frame.right", "10"),
                 ("text.margin", "1"), ("text.margin.top", "0"), ("text.margin.bottom", "0"),
                 ("text.margin.left", "6"), ("text.margin.right", "6"),
                 ("text.focus.color", "#FFFFFF"), ("text.toggle.color", "#FFFFFF"), ("text.press.color", "#FFFFFF")):
        want(item, k, v, "MenuItem")
    # Hover: an accent pill, 5 px in from the menu's sides, readable under white text.
    # The accent is link.color: dark themes' highlight.color is their deepened selection fill.
    # The glass themes' links are the light highlight (R39-2), so theirs is highlight.color.
    accent = key(cfg, "highlight.color" if theme.startswith("NovrinGlass") else "link.color")
    for state in ("toggled", "focused", "pressed"):
        for piece in ("", "-topleft", "-top", "-topright", "-left", "-right", "-bottomleft", "-bottom", "-bottomright"):
            if f"menuitem-{state}{piece}" not in els:
                failures.append(f"{theme}.svg missing menuitem-{state}{piece}")
        fills = {e.get("fill") for e in shapes(f"menuitem-{state}")}
        if len(fills) != 1 or contrast(next(iter(fills)), "#FFFFFF") < 4.5:
            failures.append(f"{theme}.svg menuitem-{state} fill {fills} is not a highlight white text reads on")
        elif next(iter(fills)) not in {shade(accent, k / 20) for k in range(21)}:
            failures.append(f"{theme}.svg menuitem-{state} fill {fills} is not a shade of the accent ({accent})")
        g = els.get(f"menuitem-{state}-left")
        if g is None or len(g) < 2 or float(g[1].get("x")) - float(g[0].get("x")) != 5 \
                or float(g[0].get("width")) != 10:
            failures.append(f"{theme}.svg menuitem-{state}-left is not a 5 px gap + 5 px pill side")
        g = els.get(f"menuitem-{state}-topleft")
        if g is None or f"A5,{row}" not in "".join(e.get("d", "") for e in g):
            failures.append(f"{theme}.svg menuitem-{state}-topleft is not a 5 x {row} px rounded corner")
    # Separators: a thin line inset from both ends, in the separator's 9 px row.
    g = els.get("menuitem-separator")
    if g is None or len(g) < 2 or float(g[1].get("height")) != 1 or float(g[0].get("height")) != 9 \
            or float(g[1].get("x")) - float(g[0].get("x")) < 5 or float(g[1].get("width")) >= float(g[0].get("width")):
        failures.append(f"{theme}.svg menuitem-separator is not a 1 px line inset in a 9 px row")
    # Submenu arrows: their own elements, white on the highlighted row.
    for d in ("left", "right"):
        for state in ("normal", "focused", "toggled", "pressed"):
            if f"menuitem-arrow-{d}-{state}" not in els:
                failures.append(f"{theme}.svg missing menuitem-arrow-{d}-{state}")
        if not any(e.get("stroke") == "#FFFFFF" for e in shapes(f"menuitem-arrow-{d}-toggled")):
            failures.append(f"{theme}.svg menuitem-arrow-{d}-toggled is not white")
    # Padding: text margins switched on (text.margin=1) where controls were cramped, at
    # modest values (item views at Kvantum's 6 px cap, so Dolphin rows grow by 2 px only).
    want(general, "layout_margin", "14", "%General")
    want(general, "layout_spacing", "8", "%General")
    # Dolphin's floating status bar is its text + one average character (about 6 px at 9 pt)
    # wide, less 2 + 2 * splitter_width on the left: wider splitters cut "1 folder" to "1 ...er".
    if not 2 + 2 * int(key(general, "splitter_width") or 99) <= 6:
        failures.append(f"{theme}.kvconfig splitter_width {key(general, 'splitter_width')} squeezes "
                        "Dolphin's floating status bar text (needs 2 + 2 * width <= 6)")
    for sec, (top, side) in {"LineEdit": ("1", "4"), "ItemView": ("6", "6"), "Tab": ("1", "6"),
                             "HeaderSection": ("2", "6"), "PanelButtonTool": ("2", "3")}.items():
        text = section(cfg, sec)
        for k, v in (("text.margin", "1"), ("text.margin.top", top), ("text.margin.bottom", top),
                     ("text.margin.left", side), ("text.margin.right", side)):
            want(text, k, v, sec)
    want(section(cfg, "PanelButtonCommand"), "text.margin", "0", "PanelButtonCommand")
    # Progress bars (and KCapacityBar): 8 px capsules, an accent fill on a visible but subtle track.
    want(general, "progressbar_thickness", "8", "%General")
    for sec in ("Progressbar", "ProgressbarContents"):
        for side in ("top", "bottom", "left", "right"):
            want(section(cfg, sec), f"frame.{side}", "4", sec)
    for eid in ("progress-normal", "progress-pattern-normal"):
        for piece in ("-topleft", "-top", "-topright", "-left", "-right", "-bottomleft", "-bottom", "-bottomright"):
            if eid + piece not in els:
                failures.append(f"{theme}.svg missing {eid}{piece}")
        g = els.get(eid + "-topleft")
        if g is None or float(g[0].get("width")) != 4 or "A4,4" not in "".join(e.get("d", "") for e in g):
            failures.append(f"{theme}.svg {eid}-topleft is not a 4 px round corner")
    track = {e.get("fill") for e in shapes("progress-normal")}
    fill = {e.get("fill") for e in shapes("progress-pattern-normal")}
    window = key(cfg, "window.color")
    if fill != {accent}:
        failures.append(f"{theme}.svg progress fill {fill} is not the accent {accent}")
    if len(track) != 1 or not 1.2 <= contrast(next(iter(track)), window) <= 2.0:
        failures.append(f"{theme}.svg progress track {track} is not a subtle track on {window}")
    # Selected rows in dark themes (R13): white text on a fill white reads on at 4.5:1. KIO's Places
    # panel draws a selected row's text in the normal (light) text colour when the window is
    # inactive, and Kvantum paints itemview-pressed under a selected row in a focused view, so
    # dark text on the light accent, or light text on the pale pressed tint, was unreadable.
    if lum(window) < 0.5:
        for k in ("text.toggle.color", "text.press.color"):
            want(section(cfg, "ItemView"), k, "#FFFFFF", "ItemView")
        want(section(cfg, "GeneralColors"), "highlight.text.color", "#FFFFFF", "GeneralColors")
        for eid in ("itemview-pressed", "itemview-toggled"):
            fills = {e.get("fill") for e in shapes(eid)}
            if len(fills) != 1 or contrast(next(iter(fills)), "#FFFFFF") < 4.5:
                failures.append(f"{theme}.svg {eid} fill {fills} is under 4.5:1 with white selection text")
        if contrast(key(cfg, "highlight.color"), "#FFFFFF") < 4.5:
            failures.append(f"{theme}.kvconfig highlight.color {key(cfg, 'highlight.color')} is under 4.5:1 with white")
for line in failures:
    print("FAIL", line)
print(f"ok  R13 menu, padding and progress bar values across {len(themes)} themes" if not failures else "")
sys.exit(1 if failures else 0)
PY

# 7. R39-2: links are readable. In every dark theme, link.color is 4.5:1 or better against the
# window and base colours it is drawn on (the glass themes' links were the deepened accent).
python3 - "${RUNTIME}/kvantum" <<'PY' || status=1
import pathlib, re, sys

failures, n = [], 0


def lum(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    c = [v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def contrast(a, b):
    hi, lo = sorted((lum(a), lum(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


for kv in sorted(pathlib.Path(sys.argv[1]).glob("*/*.kvconfig")):
    cfg = kv.read_text(encoding="utf-8")
    if "respect_darkness=true" not in cfg:
        continue
    n += 1
    get = lambda k: re.search(rf"^{re.escape(k)}=(#[0-9A-Fa-f]{{6}})$", cfg, re.M).group(1)
    link = get("link.color")
    for bg in ("window.color", "base.color"):
        if contrast(link, get(bg)) < 4.5:
            failures.append(f"{kv.stem} link.color {link} is under 4.5:1 on {bg} {get(bg)}")
for line in failures:
    print("FAIL", line)
print(f"ok  link.color is 4.5:1 on window and base in {n} dark themes" if not failures else "")
sys.exit(1 if failures else 0)
PY
exit "${status}"
