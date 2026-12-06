#!/usr/bin/env bash
# R8-5: Dolphin's shipped defaults (look/dolphinrc): a compact Places panel, an icon-only toolbar
# and no selection-toggle badges; build.sh merges the file into /etc/xdg and the kde-settings
# profile (merge-ini.py keeps the toolbar group's two-level name) and asserts the result.
# Usage: bash tools/tests/test-dolphin-defaults.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
LOOK="${REPO}/desktop/shell/runtime/look/dolphinrc"
BUILD="${REPO}/desktop/image/build_files/build.sh"
MERGE="${REPO}/desktop/image/build_files/merge-ini.py"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1"; }

{ has "${LOOK}" 'ShowSelectionToggle=false' && has "${LOOK}" '[PlacesPanel]' && has "${LOOK}" 'IconSize=16' \
    && has "${LOOK}" 'Places Icons Static Size=16' && has "${LOOK}" '[MainWindow][Toolbar mainToolBar]' && has "${LOOK}" 'ToolButtonStyle=IconOnly'; }
result "dolphinrc: no selection badges, 16 px Places icons (panel and file dialog), icon-only toolbar" $?
grep -qE '^for cfg in .*\bdolphinrc\b.*; do$' "${BUILD}" && grep -qF -- "for f in /etc/xdg/dolphinrc \"\${PROFILE}/dolphinrc\"; do" "${BUILD}" \
    && grep -q "assert_line \"\${f}\" 'ToolButtonStyle=IconOnly'" "${BUILD}"
result "build.sh merges dolphinrc into both layers and asserts the toolbar style" $?

# merge-ini.py: the target's other keys stay; the two-level toolbar group name survives.
printf '[General]\nVersion=202\n\n[MainWindow][Toolbar mainToolBar]\nIconSize=22\n' > "${WORK}/dolphinrc"
python3 "${MERGE}" "${WORK}/dolphinrc" "${LOOK}"
{ has "${WORK}/dolphinrc" 'Version=202' && has "${WORK}/dolphinrc" 'ShowSelectionToggle=false' && has "${WORK}/dolphinrc" 'IconSize=22' \
    && has "${WORK}/dolphinrc" 'ToolButtonStyle=IconOnly' && has "${WORK}/dolphinrc" '[MainWindow][Toolbar mainToolBar]' \
    && [[ "$(grep -c '^\[MainWindow\]\[Toolbar mainToolBar\]$' "${WORK}/dolphinrc")" -eq 1 ]]; }
result "merged over an existing dolphinrc: its keys kept, one toolbar group" $?

echo "dolphin defaults: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
