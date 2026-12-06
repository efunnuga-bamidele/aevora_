#!/usr/bin/env bash
# Checks the Aevora application style (every generated Kvantum theme).
#  1. The committed themes are exactly what make-kvantum-themes.py produces.
#  2. Each SVG is well-formed XML with unique element ids and no byte-order mark.
#  3. Every element the kvconfig points at exists, in all nine pieces where it is a frame.
#  4. Every theme defines the same elements (Aevora, the accent families, Mac and Eleven).
# Usage: bash tools/tests/test-kvantum-themes.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

python3 "${RUNTIME}/tools/make-kvantum-themes.py" "${WORK}" >/dev/null || { echo "FAIL generator"; exit 1; }
list_themes() { find "$1" -mindepth 1 -maxdepth 1 -type d -name 'Aevora*' -printf '%f\n' | sort; }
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
themes = sorted(d.name for d in root.iterdir() if d.is_dir() and d.name.startswith("Aevora"))
# Aevora, four accent families and the Mac and Eleven styles, each light and dark.
WANT = {"Aevora", "AevoraDark"} | {f + v for f in ("AevoraCoast", "AevoraEmber", "AevoraSage", "AevoraGraphite")
                                   for v in ("", "Dark")} \
       | {f + v for f in ("AevoraMac", "AevoraEleven") for v in ("Dawn", "Dusk")}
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
    # which differs between the Aevora, Mac and Eleven shapes.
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
    for key, value in re.findall(r"^(frame\.element|interior\.element)=(.+)$", cfg, re.M):
        if not any(i.startswith(value + "-") for i in have):
            failures.append(f"{theme}.kvconfig {key}={value} has no matching elements")
for theme, have in id_sets.items():
    if have != id_sets["Aevora"]:
        failures.append(f"{theme} defines different elements from Aevora")
for line in failures:
    print("FAIL", line)
print(f"ok  svg structure, element coverage and parity across {len(themes)} themes" if not failures else "")
sys.exit(1 if failures else 0)
PY
