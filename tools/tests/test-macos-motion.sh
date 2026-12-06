#!/usr/bin/env bash
# R5-motion: macOS-like motion defaults. Checks the source files the image build installs:
# look/kwinrc (KWin effects, Overview corner), look/klaunchrc (launch feedback), the Meta+Tab
# kconf_update script, and that build.sh installs and asserts them.
# Usage: bash tools/tests/test-macos-motion.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
# ini_has FILE GROUP KEY VALUE: exact key in the named group (comments ignored)
ini_has() {
    python3 - "$@" <<'PY'
import configparser, sys
f, g, k, v = sys.argv[1:5]
c = configparser.ConfigParser(interpolation=None, strict=False, delimiters=("=",))
c.optionxform = str
c.read(f, encoding="utf-8")
sys.exit(0 if c.has_option(g, k) and c.get(g, k) == v else 1)
PY
}
KWINRC="${RT}/look/kwinrc"
KLAUNCH="${RT}/look/klaunchrc"

for kv in magiclampEnabled=true squashEnabled=false scaleEnabled=true fadeEnabled=false \
    overviewEnabled=true slideEnabled=true slidingpopupsEnabled=true fadingpopupsEnabled=true \
    startupfeedbackEnabled=true; do
    ini_has "${KWINRC}" Plugins "${kv%%=*}" "${kv#*=}"
    result "kwinrc [Plugins] ${kv}" $?
done
ini_has "${KWINRC}" Effect-overview BorderActivate 7
result "kwinrc Overview stays on the top-left corner (7)" $?
ini_has "${KWINRC}" ElectricBorders BottomRight ShowDesktop
result "kwinrc bottom right still shows the desktop" $?
! grep -v "^#" "${KWINRC}" | grep -q "AnimationDurationFactor"
result "animation speed left alone (no AnimationDurationFactor)" $?

ini_has "${KLAUNCH}" BusyCursorSettings Bouncing true
result "klaunchrc [BusyCursorSettings] Bouncing=true" $?
ini_has "${KLAUNCH}" FeedbackStyle BusyCursor true
result "klaunchrc [FeedbackStyle] BusyCursor=true" $?
ini_has "${KLAUNCH}" FeedbackStyle TaskbarButton true
result "klaunchrc [FeedbackStyle] TaskbarButton=true" $?

# Meta+Tab: the update script gives Overview Meta+Tab and keeps Alt+Tab for window switching,
# but changes nothing when the person set either shortcut.
UPD="${RT}/kconf_update/aevora-motion-shortcuts"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/motion.XXXXXX")"
trap 'rm -rf "${tmp}"' EXIT
printf '[kwin]\nOverview=Meta+W,Meta+W,Toggle Overview\nWalk Through Windows=Meta+Tab\\tAlt+Tab,Meta+Tab\\tAlt+Tab,Walk Through Windows\n' > "${tmp}/kglobalshortcutsrc"
XDG_CONFIG_HOME="${tmp}" python3 "${UPD}.py"
grep -qxF 'Overview=Meta+Tab,Meta+W,Toggle Overview' "${tmp}/kglobalshortcutsrc" \
    && grep -qxF 'Walk Through Windows=Alt+Tab,Meta+Tab\tAlt+Tab,Walk Through Windows' "${tmp}/kglobalshortcutsrc"
result "update script: stock shortcuts become Overview=Meta+Tab, Walk=Alt+Tab" $?
printf '[kwin]\nOverview=Meta+W,Meta+W,Toggle Overview\nWalk Through Windows=Alt+Tab\\tMeta+Tab,Alt+Tab\\tMeta+Tab,Walk Through Windows\n' > "${tmp}/kglobalshortcutsrc"
XDG_CONFIG_HOME="${tmp}" python3 "${UPD}.py"
grep -qxF 'Overview=Meta+Tab,Meta+W,Toggle Overview' "${tmp}/kglobalshortcutsrc" \
    && grep -qxF 'Walk Through Windows=Alt+Tab,Meta+Tab\tAlt+Tab,Walk Through Windows' "${tmp}/kglobalshortcutsrc"
result "update script: Plasma 6.8's stock order (Alt+Tab first) counts as stock too (R8-8)" $?
printf '[kwin]\nOverview=Meta+Space,Meta+W,Toggle Overview\n' > "${tmp}/kglobalshortcutsrc"
XDG_CONFIG_HOME="${tmp}" python3 "${UPD}.py"
[[ "$(cat "${tmp}/kglobalshortcutsrc")" == $'[kwin]\nOverview=Meta+Space,Meta+W,Toggle Overview' ]]
result "update script: a shortcut the person set is left alone" $?
grep -qxF 'Script=aevora-motion-shortcuts.py,python3' "${UPD}.upd" && grep -qxF 'Version=6' "${UPD}.upd"
result "update file names the script and Version=6" $?

# The image build merges the files and asserts the result.
grep -q 'for cfg in kwinrc breezerc klaunchrc kcminputrc' "${BUILD}"
result "build.sh merges look/klaunchrc" $?
grep -q 'kconf_update/aevora-motion-shortcuts.upd' "${BUILD}" && grep -q 'kconf_update/aevora-motion-shortcuts.py' "${BUILD}"
result "build.sh installs the kconf_update files" $?
for kv in magiclampEnabled=true squashEnabled=false scaleEnabled=true fadeEnabled=false overviewEnabled=true \
    slideEnabled=true slidingpopupsEnabled=true fadingpopupsEnabled=true startupfeedbackEnabled=true \
    Bouncing=true BusyCursor=true TaskbarButton=true; do
    grep -q "^    .*${kv}\|^    ${kv}\| ${kv}[ ;]" "${BUILD}"
    result "build.sh asserts ${kv}" $?
done

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 && "${pass}" -gt 0 ]]
