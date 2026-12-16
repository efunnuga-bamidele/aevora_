#!/usr/bin/env bash
# Every app pinned by a layout (applications:<id> in desktop/shell/runtime/layouts/*.js) or by
# Novrin Home's DEFAULT_FAVOURITES is one the image has: an entry the repository ships (under
# desktop/shell/runtime), a Flatpak the image preinstalls, or one of the base image's entries
# listed below. The repository's own pinned entries name an icon the repository ships (or one
# listed below), so the dock and Home never show a placeholder. build.sh checks the same
# against the built image.
# Usage: bash tools/tests/test-pinned-apps.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RT="${HERE}/../../desktop/shell/runtime"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
# From the base image (Aurora, KDE), not from this repository.
BASE_IMAGE=(org.kde.konsole.desktop org.kde.dolphin.desktop systemsettings.desktop
            org.kde.plasma-systemmonitor.desktop org.kde.kate.desktop)
# Packages build.sh installs itself (R20: Google Chrome, the Novrin browser), each entry with the
# dnf line that brings it; build.sh asserts the entry exists in the image.
declare -A IMAGE_PACKAGE=([com.google.Chrome.desktop]=google-chrome-stable)
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
# Icons installed from elsewhere: the Novrin mark (artwork), Bazaar's own (its Flatpak).
OTHER_ICONS=(novrin io.github.kolunmi.Bazaar)

pinned="$( { grep -ho '"applications:[^"]*\.desktop"' "${RT}"/layouts/*.js | sed 's/^"applications:\(.*\)"$/\1/'
    sed -n '/^DEFAULT_FAVOURITES = \[/,/^\]/s/^ *"\([^"]*\.desktop\)",$/\1/p' "${RT}/bin/novrin-home"; } | sort -u)"
[[ "$(wc -l <<< "${pinned}")" -ge 5 ]]
result "pinned apps are found in the layouts and novrin-home ($(wc -l <<< "${pinned}"))" $?

missing=0; icons=0
while IFS= read -r app; do
    shipped="$(find "${RT}" -name "${app}" -type f | head -1)"
    if [[ -n "${shipped}" ]]; then
        icon="$(sed -n 's/^Icon=//p' "${shipped}" | head -1)"
        if [[ -z "$(find "${RT}/icons" "${RT}/echo/icons" -name "${icon}.svg" -o -name "${icon}.png" | head -1)" ]] \
            && [[ " ${OTHER_ICONS[*]} " != *" ${icon} "* ]]; then
            echo "     ${app}: Icon=${icon} isn't shipped"; icons=1
        fi
    elif [[ -n "${IMAGE_PACKAGE[${app}]:-}" ]]; then
        grep -qE "^dnf -y install .* ${IMAGE_PACKAGE[${app}]}\$" "${BUILD}" \
            || { echo "     ${app}: build.sh does not install ${IMAGE_PACKAGE[${app}]}"; missing=1; }
    elif ! grep -qxF "[Flatpak Preinstall ${app%.desktop}]" "${RT}"/flatpak/*.preinstall \
        && [[ " ${BASE_IMAGE[*]} " != *" ${app} "* ]]; then
        echo "     ${app}: not shipped, not a preinstalled Flatpak, not from the base image"; missing=1
    fi
done <<< "${pinned}"
result "every pinned app is shipped, a preinstalled Flatpak or from the base image" "${missing}"
result "every pinned entry the repository ships names an icon that is shipped" "${icons}"

# The Server edition's drops (NOVRIN_SERVER_DROPS, read as build.sh reads it) are apps the layouts pin.
drops="$(sed -n 's/^var NOVRIN_SERVER_DROPS = \[\(.*\)\];$/\1/p' "${RT}/layouts/signature.js" | tr -d '" ' | tr , ' ')"
stale=0
for app in ${drops}; do grep -qxF "${app}" <<< "${pinned}" || { echo "     ${app}: in NOVRIN_SERVER_DROPS, pinned by no layout"; stale=1; }; done
[[ -n "${drops}" && "${stale}" -eq 0 ]]; status=$?
result "NOVRIN_SERVER_DROPS names apps the layouts pin ($(wc -w <<< "${drops}"))" "${status}"

echo "pinned apps: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
