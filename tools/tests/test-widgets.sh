#!/usr/bin/env bash
# The Aevora desktop widgets (Today, System, Ask ECHO; Release thirteen; Weather, Battery and Devices;
# Release twenty-one), statically:
#  - each plasmoid's metadata.json is valid JSON with the right Id, an Applet package and a Name;
#  - their QML takes every colour from the theme: no colour literals (#hex, Qt.rgba/hsla/hsva, named
#    colours other than "transparent");
#  - build.sh installs each one, compares its installed tree with the source and asserts its Id, and
#    those asserts hold for the source;
#  - the placement block is the same in layouts/signature.js, layouts/classic.js and
#    plasma-updates/aevora-2026-12-weather-power.js, and plasma-updates/aevora-2026-12-widgets.js
#    (already run on existing installs) still places only the Release thirteen cards.
# Placement itself is covered by test-widgets.js; the weather code by test-weather.js.
# Usage: bash tools/tests/test-widgets.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RT="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
WIDGETS=(org.aevora.today org.aevora.sysmon org.aevora.askecho org.aevora.weather org.aevora.power-widget)
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

# --- Metadata -----------------------------------------------------------------------------------
for w in "${WIDGETS[@]}"; do
    python3 - "${RT}/plasmoids/${w}/metadata.json" "${w}" <<'EOF'
import json, sys
m = json.load(open(sys.argv[1]))
k = m["KPlugin"]
assert k["Id"] == sys.argv[2], k["Id"]
assert m["KPackageStructure"] == "Plasma/Applet"
assert k["Name"] and k["Icon"] and k["Description"]
EOF
    result "${w}: metadata.json valid, Id ${w}" $?
    test -s "${RT}/plasmoids/${w}/contents/ui/main.qml"
    result "${w}: contents/ui/main.qml present" $?
done

# --- No colour literals in the widgets' QML ---------------------------------------------------------
# Named colours: the SVG/CSS names Qt accepts as a quoted string.
NAMED='"(white|black|red|green|blue|yellow|cyan|magenta|gray|grey|orange|purple|pink|brown|silver|gold|navy|teal|maroon|olive|lime|aqua|fuchsia|indigo|violet|coral|salmon|beige|ivory|khaki|lavender|tomato|crimson|turquoise|darkgray|darkgrey|lightgray|lightgrey|whitesmoke|gainsboro)"'
for w in "${WIDGETS[@]}"; do
    hits=$(grep -rnE -i "#[0-9a-f]{3,8}\b|Qt\.(rgba|hsla|hsva)\(|${NAMED}" "${RT}/plasmoids/${w}" --include='*.qml')
    [[ -z ${hits} ]]
    result "${w}: no colour literals in its QML${hits:+ (${hits})}" $?
done
# The check itself finds each kind of literal.
probe=$(mktemp)
for lit in 'color: "#1e88e5"' 'color: Qt.rgba(1, 0, 0, 1)' 'color: "white"'; do
    echo "${lit}" > "${probe}"
    grep -qE -i "#[0-9a-f]{3,8}\b|Qt\.(rgba|hsla|hsva)\(|${NAMED}" "${probe}"
    result "the colour check finds ${lit}" $?
done
echo 'color: "transparent"' > "${probe}"
! grep -qE -i "#[0-9a-f]{3,8}\b|Qt\.(rgba|hsla|hsva)\(|${NAMED}" "${probe}"
result 'the colour check allows "transparent"' $?
rm -f "${probe}"

# --- build.sh -------------------------------------------------------------------------------------
loop=$(grep -A1 '^for plasmoid in org.aevora.dock ' "${BUILD}" | tr -d '\\\n' | sed 's/; do$//')
for w in "${WIDGETS[@]}"; do
    grep -qx "install_plasmoid ${w}" "${BUILD}"
    result "build.sh installs ${w}" $?
    [[ " ${loop} " == *" ${w} "* ]]
    result "build.sh compares the installed ${w} with its source tree" $?
done
grep -qF 'for plasmoid in org.aevora.today org.aevora.sysmon org.aevora.askecho org.aevora.weather org.aevora.power-widget; do' "${BUILD}" \
    && grep -qE 'grep -q "\\"Id\\": \\"[$][{]plasmoid[}]\\"" "/usr/share/plasma/plasmoids/[$][{]plasmoid[}]/metadata.json"' "${BUILD}"
result "build.sh asserts each widget's Id" $?
# The asserts hold for the source: the Id line as build.sh greps it, the layouts as build.sh
# assembles them (prelude + layout), the update script's last line.
ok=0
for w in "${WIDGETS[@]}"; do
    grep -q "\"Id\": \"${w}\"" "${RT}/plasmoids/${w}/metadata.json" || ok=1
done
result "build.sh's Id asserts hold for the source" "${ok}"
grep -qF "grep -q '\\[\"org.aevora.sysmon\", 230, 13\\]'" "${BUILD}" \
    && grep -qF "grep -q '\\[\"org.aevora.weather\", 190, 21\\]'" "${BUILD}"
result "build.sh asserts the layouts place the widgets" $?
ok=0
for layout in signature.js classic.js; do
    { cat "${RT}/layouts/global-theme-prelude.js" "${RT}/layouts/${layout}" | grep -q '\["org.aevora.sysmon", 230, 13\]' \
        && cat "${RT}/layouts/global-theme-prelude.js" "${RT}/layouts/${layout}" | grep -q '\["org.aevora.weather", 190, 21\]'; } || ok=1
done
result "build.sh's layout assert holds for signature.js and classic.js" "${ok}"
assert=$(grep -o "grep -q '^print(\"aevora-widgets: \" + aevoraAddDesktopWidgets());'" "${BUILD}")
[[ -n ${assert} ]] && grep -q '^print("aevora-widgets: " + aevoraAddDesktopWidgets());' "${RT}/plasma-updates/aevora-2026-12-widgets.js"
result "build.sh asserts the update script, and the assert holds for the source" $?
line='^print("aevora-weather-power: " + aevoraAddDesktopWidgets(21));'
grep -qF "grep -q '${line}'" "${BUILD}" && grep -q "${line}" "${RT}/plasma-updates/aevora-2026-12-weather-power.js"
result "build.sh asserts the weather and power update script, and the assert holds for the source" $?

# --- The placement block is the same in all three scripts ------------------------------------------
block() { sed -n '/^\/\/ --- Aevora desktop widgets (Releases thirteen and twenty-one/,/^\/\/ --- end of the Aevora desktop widgets block ---$/p' "$1"; }
sig=$(block "${RT}/layouts/signature.js")
[[ $(wc -l <<< "${sig}") -gt 20 ]]
result "the placement block is found in signature.js" $?
for f in layouts/classic.js plasma-updates/aevora-2026-12-weather-power.js; do
    [[ "$(block "${RT}/${f}")" == "${sig}" ]]
    result "the placement block in ${f} is the same as in signature.js" $?
done

# Plasma runs each update script once per name: the Release thirteen script has run on existing
# installs, so new cards there must come from the new script, not from edits to this one.
! grep -qE 'org\.aevora\.(weather|power-widget)' "${RT}/plasma-updates/aevora-2026-12-widgets.js" \
    && grep -q '^var AEVORA_WIDGETS = \[\["org.aevora.today", 410\], \["org.aevora.sysmon", 230\], \["org.aevora.askecho", 170\]\];$' \
        "${RT}/plasma-updates/aevora-2026-12-widgets.js"
result "aevora-2026-12-widgets.js still places only the Release thirteen cards" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
