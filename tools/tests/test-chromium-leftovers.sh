#!/usr/bin/env bash
# R22: leftovers of the removed Chromium are cleaned once per person (kconf_update/aevora-chromium-leftovers.py):
# stale flextop launchers, the user mimeinfo.cache, mimeapps.list targets that no longer exist, and
# empty ColorEffects keys in kdeglobals. Run against a scratch home; the real home is never read.
# Usage: bash tools/tests/test-chromium-leftovers.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
SCRIPT="${RT}/kconf_update/aevora-chromium-leftovers.py"
UPD="${RT}/kconf_update/aevora-chromium-leftovers.upd"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
has() { grep -qxF -- "$2" "$1"; }

H="${WORK}/home"
APPS="${H}/.local/share/applications"
CONF="${H}/.config"
FLAT="${WORK}/flatpak"      # stands in for /var/lib/flatpak
SYS="${WORK}/usr-share"     # stands in for /usr/share
BIN="${WORK}/bin"           # PATH holding a recording update-desktop-database
NOBIN="${WORK}/nobin"       # PATH without it
PY="$(command -v python3)"
mkdir -p "${BIN}" "${NOBIN}"
printf '#!/bin/sh\necho "$@" >> "%s/udd.log"\n' "${WORK}" > "${BIN}/update-desktop-database"
chmod +x "${BIN}/update-desktop-database"
run() {  # run PATHDIR: the update as kconf_update would run it, against the scratch home
    env -i PATH="$1" HOME="${H}" XDG_DATA_DIRS="${SYS}" NOVRIN_FLATPAK_DIR="${FLAT}" "${PY}" -I "${SCRIPT}"
}
STAMP="${H}/.local/state/novrin/chromium-leftovers-cleaned"
fresh() {
    rm -rf "${H}" "${FLAT}" "${SYS}" "${WORK}/udd.log"
    mkdir -p "${APPS}" "${CONF}" "${SYS}/applications" "${FLAT}"
    printf '[Desktop Entry]\nName=Firefox\nExec=firefox\n' > "${SYS}/applications/firefox.desktop"
    for n in Netflix Docs; do
        printf '[Desktop Entry]\nName=%s\nExec=flatpak run --command=/app/bin/chromium org.chromium.Chromium --app-id=x\n' "${n}" \
            > "${APPS}/org.chromium.Chromium.flextop.chrome-${n}-Default.desktop"
    done
    # same name shape, Exec does not reference Chromium
    printf '[Desktop Entry]\nName=Other\nExec=google-chrome-stable --app-id=y\n' > "${APPS}/org.chromium.Chromium.flextop.chrome-Other-Default.desktop"
    printf '[Desktop Entry]\nName=Claude Code\nExec=novrin-claude-code\n' > "${APPS}/novrin-claude-code.desktop"
    printf '[Desktop Entry]\nName=Claude\nExec=claude\n' > "${APPS}/claude.desktop"
    printf '[MIME Cache]\napplication/pdf=org.chromium.Chromium.desktop;\nimage/png=org.chromium.Chromium.desktop;\n' > "${APPS}/mimeinfo.cache"
    cat > "${CONF}/mimeapps.list" <<'EOT'
[Default Applications]
application/pdf=org.chromium.Chromium.desktop;
x-scheme-handler/http=chromium-browser.desktop;firefox.desktop;
text/html=firefox.desktop;
image/png=org.chromium.Chromium.desktop;
image/jpeg=missing-other.desktop;

[Added Associations]
application/pdf=org.chromium.Chromium.desktop;firefox.desktop;
text/plain=gedit.desktop;

[Removed Associations]
video/mp4=org.chromium.Chromium.desktop;
EOT
    cat > "${CONF}/kdeglobals" <<'EOT'
[ColorEffects:Disabled]
Enable=
ContrastAmount=
ColorAmount=0.25

[ColorEffects:Inactive]
ChangeSelectionColor=
Enable=true
IntensityAmount=

[General]
ColorScheme=
Name=Novrin
EOT
}
snap() { (cd "${H}" && find . -type f -not -path './.local/state/*' | sort | xargs sha256sum); }

# --- Chromium gone ------------------------------------------------------------------------
fresh
run "${BIN}"; st=$?
result "the update exits 0" "${st}"
[[ ! -e "${APPS}/org.chromium.Chromium.flextop.chrome-Netflix-Default.desktop" && ! -e "${APPS}/org.chromium.Chromium.flextop.chrome-Docs-Default.desktop" ]]
result "stale flextop launchers that run Chromium are removed" "$?"
[[ -e "${APPS}/org.chromium.Chromium.flextop.chrome-Other-Default.desktop" ]]
result "a flextop-named launcher whose Exec is not Chromium is kept" "$?"
has "${APPS}/novrin-claude-code.desktop" 'Exec=novrin-claude-code' && has "${APPS}/claude.desktop" 'Exec=claude'
result "the user's own launchers are untouched" "$?"
[[ -s "${WORK}/udd.log" ]] && grep -qF -- "${APPS}" "${WORK}/udd.log" && [[ -e "${APPS}/mimeinfo.cache" ]]
result "the user mimeinfo.cache is refreshed with update-desktop-database (kept, not deleted)" "$?"
M="${CONF}/mimeapps.list"
! has "${M}" 'application/pdf=org.chromium.Chromium.desktop;' && ! has "${M}" 'image/png=org.chromium.Chromium.desktop;' \
    && ! grep -q 'chromium-browser' "${M}"
result "mimeapps: lines whose only target is a missing Chromium are dropped" "$?"
has "${M}" 'x-scheme-handler/http=firefox.desktop;' && has "${M}" 'application/pdf=firefox.desktop;'
result "mimeapps: other targets on a shared line stay" "$?"
has "${M}" 'text/html=firefox.desktop;' && has "${M}" 'image/jpeg=missing-other.desktop;' && has "${M}" 'text/plain=gedit.desktop;' \
    && has "${M}" 'video/mp4=org.chromium.Chromium.desktop;' && has "${M}" '[Removed Associations]'
result "mimeapps: other lines, other missing targets and other sections are untouched" "$?"
K="${CONF}/kdeglobals"
! grep -qE '^(Enable|ContrastAmount|ChangeSelectionColor|IntensityAmount)=$' "${K}"
result "kdeglobals: empty keys in the two ColorEffects sections are stripped" "$?"
has "${K}" 'ColorAmount=0.25' && has "${K}" 'Enable=true' && has "${K}" 'ColorScheme=' && has "${K}" 'Name=Novrin'
result "kdeglobals: non-empty keys, and empty keys in other sections, are kept" "$?"
[[ -f "${STAMP}" ]]
result "the stamp is written after a clean run" "$?"
before="$(snap)"; rm -f "${WORK}/udd.log"
run "${BIN}"; st=$?
[[ "${st}" -eq 0 && "$(snap)" == "${before}" && ! -e "${WORK}/udd.log" ]]
result "a second run is a no-op" "$?"
rm -f "${STAMP}"
run "${BIN}" && [[ "$(snap)" == "${before}" ]]
result "and without the stamp it still changes nothing more (idempotent)" "$?"

# --- Chromium installed ---------------------------------------------------------------------
fresh; mkdir -p "${FLAT}/app/org.chromium.Chromium"
run "${BIN}"
[[ -e "${APPS}/org.chromium.Chromium.flextop.chrome-Netflix-Default.desktop" ]]
result "flextop launchers are kept when the Chromium Flatpak is installed (system)" "$?"
fresh; mkdir -p "${H}/.local/share/flatpak/app/org.chromium.Chromium"
run "${BIN}"
[[ -e "${APPS}/org.chromium.Chromium.flextop.chrome-Netflix-Default.desktop" ]]
result "flextop launchers are kept when the Chromium Flatpak is installed (user)" "$?"
fresh; XD="${WORK}/xdg-data"; rm -rf "${XD}"; mkdir -p "${XD}/flatpak/app/org.chromium.Chromium" "${XD}/applications"
cp "${APPS}/org.chromium.Chromium.flextop.chrome-Netflix-Default.desktop" "${XD}/applications/"
env -i PATH="${BIN}" HOME="${H}" XDG_DATA_HOME="${XD}" XDG_DATA_DIRS="${SYS}" NOVRIN_FLATPAK_DIR="${FLAT}" "${PY}" -I "${SCRIPT}"
[[ -e "${XD}/applications/org.chromium.Chromium.flextop.chrome-Netflix-Default.desktop" ]]
result "flextop launchers are kept when the Chromium Flatpak is installed (user, under XDG_DATA_HOME)" "$?"
fresh; FBIN="${WORK}/flatpak-bin"; mkdir -p "${FBIN}"
printf '#!/bin/sh
[ "$*" = "info --user org.chromium.Chromium" ]
' > "${FBIN}/flatpak"; chmod +x "${FBIN}/flatpak"
run "${FBIN}:${BIN}"
[[ -e "${APPS}/org.chromium.Chromium.flextop.chrome-Netflix-Default.desktop" ]]
result "flextop launchers are kept when flatpak info --user finds Chromium elsewhere" "$?"

# --- Chromium launcher still exists: mimeapps stays ---------------------------------------
fresh; printf '[Desktop Entry]\nName=Chromium\nExec=chromium\n' > "${SYS}/applications/org.chromium.Chromium.desktop"
run "${BIN}"
has "${CONF}/mimeapps.list" 'application/pdf=org.chromium.Chromium.desktop;' && ! grep -q 'chromium-browser' "${CONF}/mimeapps.list"
result "mimeapps: a target that still exists is kept, a missing one on another name is dropped" "$?"

# --- No update-desktop-database ---------------------------------------------------------------
fresh
run "${NOBIN}"
[[ ! -e "${APPS}/mimeinfo.cache" ]]
result "without update-desktop-database the stale user mimeinfo.cache is deleted" "$?"

# --- Nothing to do, and a failure keeps no stamp -----------------------------------------------
fresh; rm -rf "${APPS}" "${CONF}"
run "${BIN}" && [[ -f "${STAMP}" ]]
result "no applications folder and no config: exits 0 and stamps" "$?"
fresh; chmod 0500 "${APPS}"
run "${BIN}" 2>/dev/null; st=$?
chmod 0700 "${APPS}"
[[ "${st}" -eq 1 && ! -e "${STAMP}" ]]
result "an error exits 1 and writes no stamp" "$?"

# --- Registered -------------------------------------------------------------------------------
grep -q 'aevora-2026-12-chromium-leftovers' "${UPD}" && grep -q 'aevora-chromium-leftovers.py,python3' "${UPD}"
result "the .upd has its own id and runs the script with python3" "$?"
grep -qF 'kconf_update/aevora-chromium-leftovers.upd" /usr/share/kconf_update/aevora-chromium-leftovers.upd' "${BUILD}" \
    && grep -qF 'kconf_update/aevora-chromium-leftovers.py" /usr/share/kconf_update/aevora-chromium-leftovers.py' "${BUILD}"
result "build.sh installs both files" "$?"
grep -qF 'test -s /usr/share/kconf_update/aevora-chromium-leftovers.upd' "${BUILD}"
result "build.sh asserts they are installed" "$?"

echo "${pass} passed, ${fail} failed"
exit $((fail > 0))
