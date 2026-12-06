#!/usr/bin/env bash
# Checks the Aevora pointer styles (cursor themes in desktop/shell/runtime/cursors).
#  1. The committed sources are exactly what make-cursors.py writes.
#  2. Every theme has every cursor name KDE's Breeze theme has, drawn (SVG frames with a valid
#     metadata.json, the Plasma 6 scalable-cursor format) or as an alias that resolves to a drawn
#     cursor; busy cursors are animated; index.theme names an Aevora theme.
#  3. Where rsvg-convert is installed: the Xcursor files the image build makes exist for every
#     name, at every size, with the same frame count as the SVG source.
# Usage: bash tools/tests/test-cursors.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
TOOL="${RUNTIME}/tools/make-cursors.py"
SRC="${RUNTIME}/cursors"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
THEMES=(AevoraCursors AevoraCursorsDark AevoraMacCursors AevoraElevenCursors)

[[ -d "${SRC}" ]] || { echo "FAIL no cursor themes in ${SRC}"; exit 1; }
python3 "${TOOL}" "${WORK}/src" >/dev/null || { echo "FAIL generator"; exit 1; }
if ! diff -r "${WORK}/src" "${SRC}" >/dev/null; then
    echo "FAIL committed cursors differ from make-cursors.py output; re-run it"; exit 1
fi
echo "ok  committed cursors match the generator"

# Breeze's cursor names (KDE/breeze, cursors/Breeze/Breeze/cursors_scalable): 115 names.
REQUIRED="00000000000000020006000e7e9ffc3f 00008160000006810000408080010102
03b6e0fcb3499374a867c041f52298f0 08e8e1c95fe2fc01f976f1e063a24ccd 1081e37283d90000800003c07f3ef6bf
3085a0e285430894940527032f8b26df 3ecb610c1bf2410f44200f48c40d3599 4498f0e0c1937ffe01fd06f973665830
5c6cd98b3f3ebcb1f9c7f1c204630408 6407b0e94181790501fd1e167b474872 640fb0e74195791501fd1ed57b41487f
9081237383d90e509aa00f00170e968f 9d800788f1b08800ae810202380a0822 a2a266d0498c3104214a47bd64ab0fc8
alias all-scroll arrow b66166c04f8c3109214a4fbd64a50fc8 bottom_left_corner bottom_right_corner
bottom_side cell center_ptr circle closedhand col-resize color-picker context-menu copy cross
crossed_circle crosshair d9ce0ab605698f320427677b458ad60b default dnd-copy dnd-move dnd-no-drop
dnd-none down-arrow draft e-resize e29285e634086352946a0e7090d73106 ew-resize
fcf21c00b30f7e3f83fe0dfd12e71cff fleur forbidden grab grabbing h_double_arrow half-busy hand1 hand2
help ibeam left-arrow left_ptr left_ptr_help left_ptr_watch left_side link move n-resize ne-resize
nesw-resize no-drop not-allowed ns-resize nw-resize nwse-resize openhand pencil pirate plus pointer
pointing_hand progress question_arrow right-arrow right_ptr right_side row-resize s-resize
sb_h_double_arrow sb_v_double_arrow se-resize size-bdiag size-fdiag size-hor size-ver size_all
size_bdiag size_fdiag size_hor size_ver split_h split_v sw-resize tcross text top_left_arrow
top_left_corner top_right_corner top_side up-arrow v_double_arrow vertical-text w-resize wait watch
wayland-cursor whats_this x-cursor xterm zoom-in zoom-out"

python3 - "${SRC}" "${REQUIRED}" "${THEMES[@]}" <<'PY' || exit 1
import json, pathlib, sys
import xml.etree.ElementTree as ET
src, required, themes = pathlib.Path(sys.argv[1]), set(sys.argv[2].split()), sys.argv[3:]
fails = []
if len(required) != 115:
    fails.append(f"required list has {len(required)} names, not 115")
aliases = {}
for line in (src / "aliases.list").read_text(encoding="utf-8").splitlines():
    alias, target = line.split()
    if alias in aliases:
        fails.append(f"alias {alias} listed twice")
    aliases[alias] = target
found = sorted(d.name for d in src.iterdir() if d.is_dir())
if found != sorted(themes):
    fails.append(f"cursor themes {found}, expected {sorted(themes)}")
for theme in themes:
    root = src / theme
    index = (root / "index.theme").read_text(encoding="utf-8").splitlines()
    names = [l.split("=", 1)[1] for l in index if l.startswith("Name=")]
    if not index or index[0] != "[Icon Theme]" or len(names) != 1 or not names[0].startswith("Aevora"):
        fails.append(f"{theme}/index.theme is not an [Icon Theme] named Aevora...")
    scal = root / "cursors_scalable"
    drawn = set()
    for d in sorted(scal.iterdir()):
        if d.is_symlink() or not d.is_dir():
            fails.append(f"{theme}: {d.name} is not a plain folder (aliases belong in aliases.list)")
            continue
        drawn.add(d.name)
        try:
            meta = json.loads((d / "metadata.json").read_text(encoding="utf-8"))
        except (OSError, ValueError) as e:
            fails.append(f"{theme}/{d.name}: metadata.json unreadable: {e}")
            continue
        if not isinstance(meta, list) or not meta:
            fails.append(f"{theme}/{d.name}: metadata.json is not a non-empty list")
            continue
        files = set()
        for entry in meta:
            keys = {"filename", "hotspot_x", "hotspot_y", "nominal_size"} | ({"delay"} if len(meta) > 1 else set())
            if set(entry) != keys:
                fails.append(f"{theme}/{d.name}: frame keys {sorted(entry)}, expected {sorted(keys)}")
                continue
            if not all(isinstance(entry[k], (int, float)) for k in keys - {"filename"}) \
                    or entry["nominal_size"] <= 0 or entry.get("delay", 1) <= 0:
                fails.append(f"{theme}/{d.name}: bad numbers in {entry}")
            svg = d / entry["filename"]
            files.add(entry["filename"])
            try:
                tree = ET.parse(svg).getroot()
            except (OSError, ET.ParseError) as e:
                fails.append(f"{theme}/{d.name}: {entry['filename']} unreadable: {e}")
                continue
            w, h = float(tree.get("width", 0)), float(tree.get("height", 0))
            if not (0 <= entry["hotspot_x"] < w and 0 <= entry["hotspot_y"] < h):
                fails.append(f"{theme}/{d.name}: hotspot outside the {w}x{h} canvas")
        extra = {p.name for p in d.iterdir()} - files - {"metadata.json"}
        if extra:
            fails.append(f"{theme}/{d.name}: files not in metadata.json: {sorted(extra)}")
    for busy in ("wait", "progress"):
        if busy in drawn and len(json.loads((scal / busy / "metadata.json").read_text())) < 2:
            fails.append(f"{theme}: {busy} is not animated")
    clash = drawn & set(aliases)
    if clash:
        fails.append(f"{theme}: names both drawn and aliased: {sorted(clash)}")

    def resolve(name, seen=()):
        if name in drawn:
            return name
        if name in aliases and name not in seen:
            return resolve(aliases[name], seen + (name,))
        return None
    missing = sorted(n for n in required if resolve(n) is None)
    if missing:
        fails.append(f"{theme}: missing or unresolved cursors: {missing[:8]}{' ...' if len(missing) > 8 else ''}")
    unknown = sorted((drawn | set(aliases)) - required)
    if unknown:
        fails.append(f"{theme}: names outside the required set: {unknown[:8]}")
for line in fails:
    print("FAIL", line)
if not fails:
    print(f"ok  {len(themes)} themes: all {len(required)} cursor names drawn or aliased, metadata valid, busy cursors animated")
sys.exit(1 if fails else 0)
PY

if ! command -v rsvg-convert >/dev/null; then
    echo "skip Xcursor build (rsvg-convert not installed)"
    exit 0
fi
for theme in "${THEMES[@]}"; do
    cp -r "${SRC}/${theme}" "${WORK}/${theme}"
    while read -r alias target; do
        ln -s "${target}" "${WORK}/${theme}/cursors_scalable/${alias}"
    done < "${SRC}/aliases.list"
    python3 "${TOOL}" --xcursor "${WORK}/${theme}" >/dev/null || { echo "FAIL Xcursor build for ${theme}"; exit 1; }
done
python3 - "${WORK}" "${REQUIRED}" "${THEMES[@]}" <<'PY'
import json, os, struct, sys
work, required, themes = sys.argv[1], sys.argv[2].split(), sys.argv[3:]
fails = []
for theme in themes:
    for name in required:
        path = os.path.join(work, theme, "cursors", name)
        if not os.path.exists(path):  # follows links
            fails.append(f"{theme}: no Xcursor {name}")
            continue
        data = open(path, "rb").read()
        magic, _, _, ntoc = struct.unpack("<4sIII", data[:16])
        if magic != b"Xcur":
            fails.append(f"{theme}: {name} is not an Xcursor file")
            continue
        sizes = {}
        for i in range(ntoc):
            kind, nominal, pos = struct.unpack("<III", data[16 + 12 * i:28 + 12 * i])
            w, h = struct.unpack("<II", data[pos + 16:pos + 24])
            if kind != 0xFFFD0002 or len(data) < pos + 36 + 4 * w * h:
                fails.append(f"{theme}: {name} has a broken image entry")
            sizes[nominal] = sizes.get(nominal, 0) + 1
        real = os.path.realpath(os.path.join(work, theme, "cursors_scalable", name))
        frames = len(json.load(open(os.path.join(real, "metadata.json"))))
        if sorted(sizes) != [24, 30, 36, 48, 60, 72, 96] or set(sizes.values()) != {frames}:
            fails.append(f"{theme}: {name} sizes/frames {sizes}, expected {frames} frame(s) at each size")
for line in fails[:20]:
    print("FAIL", line)
if not fails:
    print(f"ok  Xcursor files for every name in {len(themes)} themes, 7 sizes, animation kept")
sys.exit(1 if fails else 0)
PY
