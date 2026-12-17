#!/usr/bin/env bash
# Checks the Novrin Plasma styles (novrin, novrin-mac, novrin-eleven, novrin-glass, novrin-lucent): committed output equals
# the generator's, every SVG is well-formed with the nine frame pieces Plasma needs, every style
# ships the same files, and the workspace widget is complete.
# Usage: bash tools/tests/test-plasma-theme.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
python3 "${RUNTIME}/tools/make-plasma-theme.py" "${WORK}" >/dev/null || { echo "FAIL generator"; exit 1; }
STYLES=(novrin novrin-mac novrin-eleven novrin-glass novrin-lucent)
for style in "${STYLES[@]}"; do
    if ! diff -r "${WORK}/${style}" "${RUNTIME}/desktoptheme/${style}" >/dev/null; then
        echo "FAIL committed ${style} differs from make-plasma-theme.py output"; exit 1
    fi
done
[[ "$(find "${WORK}" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | paste -sd,)" == "$(printf '%s\n' "${STYLES[@]}" | sort | paste -sd,)" ]] \
    || { echo "FAIL generator writes a different set of styles"; exit 1; }
[[ "$(find "${RUNTIME}/desktoptheme" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | paste -sd,)" == "$(printf '%s\n' "${STYLES[@]}" | sort | paste -sd,)" ]] \
    || { echo "FAIL committed styles differ from the generator's set"; exit 1; }
echo "ok  committed styles match the generator"
python3 "${RUNTIME}/tools/make-window-frames.py" "${WORK}/frames" >/dev/null || { echo "FAIL frames generator"; exit 1; }
if ! diff -r "${WORK}/frames" "${RUNTIME}/aurorae" >/dev/null; then
    echo "FAIL committed window frames differ from make-window-frames.py output"; exit 1
fi
echo "ok  committed window frames match the generator"
if python3 -c "import PyQt6.QtSvg" 2>/dev/null; then
    for style in "${STYLES[@]}"; do
        python3 "${RUNTIME}/tools/check-svg-pieces.py" "${RUNTIME}/desktoptheme/${style}" || { echo "FAIL ${style} pieces as Qt sees them"; exit 1; }
    done
    echo "ok  every theme piece fits its cell in Qt"
else
    echo "skip Qt piece check (PyQt6 not installed)"
fi
python3 - "${RUNTIME}" <<'PY'
import json, pathlib, sys
import xml.etree.ElementTree as ET
rt = pathlib.Path(sys.argv[1])
fails = []
pieces = ["topleft", "top", "topright", "left", "center", "right", "bottomleft", "bottom", "bottomright"]
STYLES = ["novrin", "novrin-mac", "novrin-eleven", "novrin-glass", "novrin-lucent"]
svgs = [svg for style in STYLES for svg in sorted((rt / "desktoptheme" / style).rglob("*.svg"))]
# Every style ships the same files, so none falls back to a stock theme's frames; ids match.
want = sorted(str(p.relative_to(rt / "desktoptheme/novrin")) for p in (rt / "desktoptheme/novrin").rglob("*"))
for style in STYLES[1:]:
    base = rt / "desktoptheme" / style
    have = sorted(str(p.relative_to(base)) for p in base.rglob("*"))
    if have != want:
        fails.append(f"{style} files differ from novrin's: {sorted(set(want) ^ set(have))[:5]}")
    meta = json.loads((base / "metadata.json").read_text(encoding="utf-8"))
    if meta["KPlugin"]["Id"] != style or not meta["KPlugin"]["Name"].startswith("Novrin"):
        fails.append(f"{style} metadata.json has Id {meta['KPlugin']['Id']!r}, Name {meta['KPlugin']['Name']!r}")
for svg in svgs:
    data = svg.read_bytes()
    if data.startswith(b"\xef\xbb\xbf"):
        fails.append(f"{svg.name} has a byte-order mark")
    ids = {e.get("id") for e in ET.fromstring(data).iter() if e.get("id")}
    # Dock task indicators: one nine-piece frame per task state, no mask (H17).
    prefixes = (["normal-", "minimized-", "hover-", "focus-", "attention-"] if svg.name == "tasks.svg"
                else ["", "mask-"])
    for prefix in prefixes:
        fails += [f"{svg.relative_to(rt)} missing {prefix}{p}" for p in pieces if prefix + p not in ids]
# H13: the window frame's title bar must be square; the rounded-corners effect draws the curve.
for svg in sorted((rt / "aurorae").glob("*/decoration.svg")):
    for e in ET.fromstring(svg.read_bytes()).iter():
        if (e.get("id") or "").endswith(("topleft", "topright")):
            for child in e:
                if child.tag.endswith("path") and "A" in (child.get("d") or ""):
                    fails.append(f"{svg.relative_to(rt)} {e.get('id')} draws its own arc")
# H16: pop-up shadows start at the window's edge on every side (a margin larger than the edge
# piece leaves a bare band, a smaller one puts shadow under the glass) and the corner pieces cut
# out the frame's rounded corner.
def size(el):
    r = next(c for c in el if c.tag.endswith("rect"))
    return float(r.get("width")), float(r.get("height"))
for svg in svgs:
    els = {e.get("id"): e for e in ET.fromstring(svg.read_bytes()).iter() if e.get("id")}
    if "shadow-top" not in els:
        continue
    name = svg.relative_to(rt)
    edge = {"top": size(els["shadow-top"])[1], "bottom": size(els["shadow-bottom"])[1],
            "left": size(els["shadow-left"])[0], "right": size(els["shadow-right"])[0]}
    for side, thick in edge.items():
        m = size(els[f"shadow-hint-{side}-margin"])
        if m != (thick, thick):
            fails.append(f"{name} shadow margin {side} {m} is not the edge thickness {thick}")
    for corner in ("topleft", "topright", "bottomleft", "bottomright"):
        paths = [c for c in els[f"shadow-{corner}"] if c.tag.endswith("path")]
        if not any(" A" in (c.get("d") or "") and c.get("fill-rule") == "evenodd" for c in paths):
            fails.append(f"{name} shadow-{corner} does not follow the rounded corner")
# Release three (Chuwi, 6 Dec): dock icons were tiny. Without margin hints Plasma pads each task
# by the 18 px frame pieces, so every state needs small explicit margins.
for style in STYLES:
    tasks = rt / "desktoptheme" / style / "widgets/tasks.svg"
    els = {e.get("id"): e for e in ET.fromstring(tasks.read_bytes()).iter() if e.get("id")}
    for state in ("normal", "minimized", "hover", "focus", "attention"):
        for side in ("top", "bottom", "left", "right"):
            hint = els.get(f"{state}-hint-{side}-margin")
            if hint is None:
                fails.append(f"{style} tasks.svg {state} has no {side} margin hint (icons get squeezed)")
            elif max(size(hint)) > 6:
                fails.append(f"{style} tasks.svg {state} {side} margin {size(hint)} is over 6 px")
# Eleven (Windows 11 taskbar): a running app shows a short pill under its icon, the focused app a
# wide one; each is the drawn rect in the frame's "bottom" piece (the other child is its bounds).
tasks = rt / "desktoptheme/novrin-eleven/widgets/tasks.svg"
els = {e.get("id"): e for e in ET.fromstring(tasks.read_bytes()).iter() if e.get("id")}
def pill_width(state):
    drawn = [r for r in els[f"{state}-bottom"].iter() if r.tag.endswith("rect") and r.get("rx")]
    return float(drawn[0].get("width")) if drawn else None
for state in ("normal", "minimized", "hover"):
    w = pill_width(state)
    if w is None or w > 8:
        fails.append(f"novrin-eleven tasks.svg {state} pill is {w} px wide, not a short pill (<= 8)")
w = pill_width("focus")
if w is None or w < 14:
    fails.append(f"novrin-eleven tasks.svg focus pill is {w} px wide, not a wide pill (>= 14)")
for state, base in (("focus-hover", "focus"), ("minimized-hover", "minimized"), ("attention-hover", "attention")):
    if f"{state}-bottom" not in els:
        fails.append(f"novrin-eleven tasks.svg has no {state} frame")
    elif pill_width(state) != pill_width(base):
        fails.append(f"novrin-eleven tasks.svg {state} pill is {pill_width(state)} px, not {base}'s {pill_width(base)}")
meta = json.loads((rt / "plasmoids/org.novrin.workspaces/metadata.json").read_text(encoding="utf-8"))
if meta["KPlugin"]["Id"] != "org.novrin.workspaces":
    fails.append("workspaces plasmoid has the wrong id")
if "VirtualDesktopInfo" not in (rt / "plasmoids/org.novrin.workspaces/contents/ui/main.qml").read_text(encoding="utf-8"):
    fails.append("workspaces plasmoid does not read the virtual desktops")
for line in fails:
    print("FAIL", line)
if not fails:
    print("ok  frames complete, widget complete")
sys.exit(1 if fails else 0)
PY