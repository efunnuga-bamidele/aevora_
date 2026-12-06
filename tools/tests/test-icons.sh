#!/usr/bin/env bash
# Checks the Aevora icon themes: committed output equals make-icons.py's, every SVG is
# well-formed without a byte-order mark, both themes carry the same icons, and each theme
# falls back to the right Breeze variant.
# Usage: bash tools/tests/test-icons.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
python3 "${RUNTIME}/tools/make-icons.py" "${WORK}" >/dev/null || { echo "FAIL generator"; exit 1; }
if ! diff -r "${WORK}" "${RUNTIME}/icons" >/dev/null; then
    echo "FAIL committed icons differ from make-icons.py output"; exit 1
fi
echo "ok  committed icons match the generator"
python3 - "${RUNTIME}/icons" <<'PY'
import pathlib, sys
import xml.etree.ElementTree as ET
root = pathlib.Path(sys.argv[1])
fails = []
sets = {}
for theme in ("Aevora", "AevoraDark"):
    files = sorted(p.relative_to(root / theme) for p in (root / theme / "scalable").rglob("*.svg"))
    sets[theme] = files
    for rel in files:
        data = (root / theme / rel).read_bytes()
        if data.startswith(b"\xef\xbb\xbf"):
            fails.append(f"{theme}/{rel} has a byte-order mark")
        ET.fromstring(data)
    for must in ("scalable/places/folder.svg", "scalable/places/user-home.svg", "scalable/apps/org.aevora.files.svg"):
        if pathlib.Path(must) not in files:
            fails.append(f"{theme} lacks {must}")
if sets["Aevora"] != sets["AevoraDark"]:
    fails.append("Aevora and AevoraDark carry different icons")
if "Inherits=breeze," not in (root / "Aevora/index.theme").read_text():
    fails.append("Aevora must fall back to breeze")
if "Inherits=breeze-dark," not in (root / "AevoraDark/index.theme").read_text():
    fails.append("AevoraDark must fall back to breeze-dark")
for f in fails:
    print("FAIL", f)
print("ok  icons well-formed, themes match, fallbacks right" if not fails else "")
sys.exit(1 if fails else 0)
PY