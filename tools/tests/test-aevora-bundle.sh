#!/usr/bin/env bash
# App kits (engineering, AI, code editor, browser, VS Code). Runs aevora-bundle with stand-ins
# for systemctl, flatpak, kdialog and Konsole; checks a kit installs once the first-start
# preinstall has run (the oneshot service then stays "active (exited)" for good, which used to
# make every kit wait forever), that it still waits while the preinstall is running, that every
# kit lists well-formed Flathub IDs, and that build.sh installs each kit and its menu entry.
# Nothing is downloaded. Usage: bash tools/tests/test-aevora-bundle.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
BUNDLE="${RT}/bin/aevora-bundle"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
CALLS="${WORK}/calls"
mkdir -p "${WORK}/bin"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; printf '%s\n' "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
# systemctl show -p ActiveState --value: the state comes from a file the test changes.
fake systemctl <<'BODY'
if [[ "$1" == show ]]; then cat "${STATEFILE}"; exit 0; fi
[[ "$(cat "${STATEFILE}")" == active || "$(cat "${STATEFILE}")" == activating ]]
BODY
fake flatpak <<'BODY'
[[ "$1" == install && " $* " == *" ${FAIL_ID:-none} "* ]] && exit 1
exit 0
BODY
fake kdialog <<'BODY'
printf '%s\n' ${PICK}
BODY
fake konsole <<'BODY'
exit 0
BODY
fake sleep <<'BODY'
n=$(( $(cat "${SLEEPS}") + 1 )); echo "${n}" > "${SLEEPS}"
[[ "${n}" -ge 2 ]] && echo inactive > "${STATEFILE}"
exit 0
BODY
export CALLS STATEFILE="${WORK}/state" SLEEPS="${WORK}/sleeps" AEVORA_BUNDLES="${RT}/bundles" XDG_RUNTIME_DIR="${WORK}"
run() {  # run STATE ARGS...: aevora-bundle with the fakes, killed after 20 s if it hangs
    : > "${CALLS}"; echo 0 > "${SLEEPS}"; echo "$1" > "${STATEFILE}"; shift
    PATH="${WORK}/bin:${PATH}" timeout 20 bash "${BUNDLE}" "$@" > "${WORK}/out" 2>&1
}

# --- Installing once the first-start preinstall has finished -------------------------------
run active --install engineering org.kicad.KiCad cc.arduino.IDE2 com.dreamsourcelab.DSView
st=$?
[[ "${st}" -eq 0 ]] && grep -qx 'flatpak install --user --noninteractive flathub org.kicad.KiCad' "${CALLS}" \
    && grep -qx 'flatpak install --user --noninteractive flathub com.dreamsourcelab.DSView' "${CALLS}" \
    && ! grep -q 'Waiting for the first-start' "${WORK}/out"
result "engineering kit installs when the preinstall service is 'active (exited)' (it used to hang; exit ${st})" $?

for b in ai developer browser vscode; do
    ids="$(grep -v '^#' "${RT}/bundles/${b}.list" | cut -d'|' -f1 | tr '\n' ' ')"
    # shellcheck disable=SC2086
    run active --install "${b}" ${ids}
    st=$?
    ok=0; [[ "${st}" -eq 0 ]] || ok=1
    for id in ${ids}; do grep -qx "flatpak install --user --noninteractive flathub ${id}" "${CALLS}" || ok=1; done
    result "${b} kit installs every app it lists (exit ${st})" "${ok}"
done

# --- Still waits while the preinstall is really running ------------------------------------
run activating --install ai ai.jan.Jan
st=$?
[[ "${st}" -eq 0 ]] && grep -q 'Waiting for the first-start' "${WORK}/out" && [[ "$(cat "${SLEEPS}")" -ge 2 ]] \
    && grep -qx 'flatpak install --user --noninteractive flathub ai.jan.Jan' "${CALLS}"
result "waits while the first-start preinstall is installing, then installs" $?

# --- Failures are reported, not hidden -------------------------------------------------------
FAIL_ID=cc.arduino.IDE2 run active --install engineering org.kicad.KiCad cc.arduino.IDE2
st=$?
[[ "${st}" -ne 0 ]] && grep -q 'Could not install: cc.arduino.IDE2' "${WORK}/out" \
    && [[ "$(grep -c 'flathub cc.arduino.IDE2' "${CALLS}")" -eq 3 ]]
result "a failed download is retried three times, then named in a clear message (exit ${st})" $?
run active --install engineering org.example.NotInKit
[[ $? -eq 2 ]] && ! grep -q '^flatpak install' "${CALLS}"
result "an app not in the kit is refused before anything is installed" $?

# --- The chooser opens the install in a terminal window -------------------------------------
PICK="org.kicad.KiCad com.dreamsourcelab.DSView" run active --choose engineering
grep -q '^kdialog .*--checklist' "${CALLS}" \
    && grep -qx 'konsole --hold -e /usr/bin/aevora-bundle --install engineering org.kicad.KiCad com.dreamsourcelab.DSView' "${CALLS}"
result "the kit chooser hands the picked apps to a Konsole install" $?

# --- Kit contents and image wiring ------------------------------------------------------------
ok=0
for list in "${RT}"/bundles/*.list; do
    while IFS='|' read -r id desc; do
        [[ -z "${id}" || "${id}" == \#* ]] && continue
        [[ "${id}" =~ ^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,}$ && -n "${desc}" ]] || { echo "  bad line in ${list}: ${id}"; ok=1; }
    done < "${list}"
done
result "every kit line is a Flathub app ID with a description" "${ok}"
! grep -rqi 'org.sigrok.PulseView' "${RT}/bundles" "${RT}/applications"
result "PulseView (not on Flathub, so the engineering kit could never finish) is gone" $?
ok=0
for list in "${RT}"/bundles/*.list; do
    b="$(basename "${list}" .list)"
    grep -qE "^for bundle in .*\b${b}\b.*; do$" "${BUILD}" || { echo "  build.sh does not install ${b}.list"; ok=1; }
done
for entry in "${RT}"/applications/org.aevora.bundle.*.desktop; do
    e="$(basename "${entry}" .desktop)"; e="${e#org.aevora.bundle.}"
    grep -qE "^for entry in .*\b${e}\b.*; do$" "${BUILD}" || { echo "  build.sh does not install ${e} entry"; ok=1; }
    k="$(sed -n 's/^Exec=aevora-bundle --choose //p' "${entry}")"
    [[ -f "${RT}/bundles/${k}.list" ]] || { echo "  ${e} entry opens unknown kit ${k}"; ok=1; }
done
result "build.sh installs every kit and every kit menu entry, and each entry opens a real kit" "${ok}"

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
