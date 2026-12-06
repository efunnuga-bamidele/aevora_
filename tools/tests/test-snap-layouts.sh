#!/usr/bin/env bash
# Acceptance cases for Aevora Snap Layouts (D10, D11): package metadata, the geometry unit
# tests (node), and that the image build installs the package and enables it.
# Usage: bash tools/tests/test-snap-layouts.sh
# node runs directly (CI); without node, the node:22-alpine image is used through podman.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
PKG_REL="desktop/shell/runtime/kwin-scripts/org.aevora.snaplayouts"
PKG="${ROOT}/${PKG_REL}"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
KWINRC="${ROOT}/desktop/shell/runtime/look/kwinrc"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

# 1. metadata.json
python3 - "${PKG}/metadata.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
assert m["KPackageStructure"] == "KWin/Script", "KPackageStructure"
assert m["X-Plasma-API"] == "declarativescript", "X-Plasma-API"
assert m["X-Plasma-MainScript"] == "ui/main.qml", "X-Plasma-MainScript"
assert m["KPlugin"]["Id"] == "org.aevora.snaplayouts", "Id"
assert m["KPlugin"]["License"] == "GPL-2.0-or-later", "License"
assert m["KPlugin"]["Name"], "Name"
PY
result "metadata.json is a declarative KWin script with the expected id and licence" $?

# 2. geometry unit tests
if command -v node >/dev/null 2>&1; then
    node "${HERE}/snap-layouts.test.js" "${PKG}/contents/code/layouts.js"; rc=$?
else
    podman run --rm --network=none -v "${ROOT}:/w:Z" -w /w docker.io/library/node:22-alpine \
        node tools/tests/snap-layouts.test.js "${PKG_REL}/contents/code/layouts.js"; rc=$?
fi
result "unit tests (zones, hot zone, picker hits, remaining space, candidates, assist decisions)" "${rc}"

# 3. the build installs every file of the package but the manual test notes, and kwinrc enables it
PUT_SRC="put \"\${RUNTIME}/kwin-scripts/org.aevora.snaplayouts/\${f}\""
PUT_LINE="${PUT_SRC} \"/usr/share/kwin/scripts/org.aevora.snaplayouts/\${f}\""
FOR_LINE="$(grep -B1 -F -- "${PUT_SRC}" "${BUILD}" | head -1)"
while IFS= read -r -d '' f; do
    rel="${f#"${PKG}/"}"
    grep -qw -- "${rel}" <<< "${FOR_LINE}"
    result "build.sh installs ${rel}" $?
done < <(find "${PKG}" -type f ! -name TESTING.md -print0)
[[ -s "${PKG}/TESTING.md" ]] && ! grep -qw -- "TESTING.md" <<< "${FOR_LINE}"
result "manual test checklist TESTING.md is in the source but not installed" $?
grep -qF -- "${PUT_LINE}" "${BUILD}"
result "build.sh puts the package under /usr/share/kwin/scripts/org.aevora.snaplayouts" $?
awk '/^\[/{g=$0} g=="[Plugins]" && $0=="org.aevora.snaplayoutsEnabled=true"{found=1} END{exit !found}' "${KWINRC}"
result "kwinrc enables the script under [Plugins]" $?
grep -qxF "assert_line \"\${PROFILE}/kwinrc\" 'org.aevora.snaplayoutsEnabled=true'" "${BUILD}"
result "build.sh checks the default is in the profile kwinrc" $?
grep -qx 'ElectricBorderMaximize=true' "${KWINRC}" && grep -qx 'ElectricBorderTiling=true' "${KWINRC}"
result "drag-to-edge maximise and tiling stay on" $?

echo "snap-layouts: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
