#!/usr/bin/env bash
# Checks the Aevora Plasma theme: committed output equals the generator's, every SVG is
# well-formed with the nine frame pieces Plasma needs, and the workspace widget is complete.
# Usage: bash tools/tests/test-plasma-theme.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
python3 "${RUNTIME}/tools/make-plasma-theme.py" "${WORK}" >/dev/null || { echo "FAIL generator"; exit 1; }
if ! diff -r "${WORK}/aevora" "${RUNTIME}/desktoptheme/aevora" >/dev/null; then
    echo "FAIL committed theme differs from make-plasma-theme.py output"; exit 1
fi
echo "ok  committed theme matches the generator"
python3 "${RUNTIME}/tools/make-window-frames.py" "${WORK}/frames" >/dev/null || { echo "FAIL frames generator"; exit 1; }
if ! diff -r "${WORK}/frames" "${RUNTIME}/aurorae" >/dev/null; then
    echo "FAIL committed window frames differ from make-window-frames.py output"; exit 1
fi
echo "ok  committed window frames match the generator"
if python3 -c "import PyQt6.QtSvg" 2>/dev/null; then
    python3 "${RUNTIME}/tools/check-svg-pieces.py" "${RUNTIME}/desktoptheme/aevora" || { echo "FAIL theme pieces as Qt sees them"; exit 1; }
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
for svg in sorted((rt / "desktoptheme/aevora").rglob("*.svg")):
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
meta = json.loads((rt / "plasmoids/org.aevora.workspaces/metadata.json").read_text(encoding="utf-8"))
if meta["KPlugin"]["Id"] != "org.aevora.workspaces":
    fails.append("workspaces plasmoid has the wrong id")
if "VirtualDesktopInfo" not in (rt / "plasmoids/org.aevora.workspaces/contents/ui/main.qml").read_text(encoding="utf-8"):
    fails.append("workspaces plasmoid does not read the virtual desktops")
for line in fails:
    print("FAIL", line)
if not fails:
    print("ok  frames complete, widget complete")
sys.exit(1 if fails else 0)
PY