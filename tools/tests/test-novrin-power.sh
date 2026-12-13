#!/usr/bin/env bash
# Acceptance cases for novrin-power (battery care, power profile, the person's own clean-up) and
# its root helper, with fake sysfs folders and stand-ins for pkexec, powerprofilesctl, busctl,
# flatpak and journalctl.
# Usage: bash tools/tests/test-novrin-power.sh [path-to-novrin-power] [path-to-novrin-power-helper]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
CLI="${1:-${RUNTIME}/bin/novrin-power}"
HELPER="${2:-${RUNTIME}/libexec/novrin-power-helper}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
# pkexec runs the helper from this tree in place of /usr/libexec/novrin-power-helper.
fake pkexec <<'BODY'
[[ "$1" == /usr/libexec/novrin-power-helper ]] || exit 127
shift
exec bash "${HELPER_SRC}" "$@"
BODY
fake powerprofilesctl <<'BODY'
[[ "$1" == get ]] && echo balanced
BODY
fake flatpak <<'BODY'
exit 0
BODY
fake journalctl <<'BODY'
exit 0
BODY
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" HELPER_SRC="${HELPER}"

machine() {  # machine NAME: a fresh fake root with an adapter on AC; batteries added separately
    R="${WORK}/$1"
    mkdir -p "${R}/sys/class/power_supply/ADP1"
    echo Mains > "${R}/sys/class/power_supply/ADP1/type"
    echo 1 > "${R}/sys/class/power_supply/ADP1/online"
}
battery() {  # battery NAME CAPACITY [THRESHOLD]
    local b="${R}/sys/class/power_supply/$1"
    mkdir -p "${b}"; echo Battery > "${b}/type"; echo System > "${b}/scope"; echo "$2" > "${b}/capacity"
    [[ -n "${3:-}" ]] && echo "$3" > "${b}/charge_control_end_threshold"
    return 0
}
run() { NOVRIN_POWER_TEST_ROOT="${R}" bash "${CLI}" "$@"; }

# --- status -----------------------------------------------------------------------------------
machine laptop; battery BAT0 87 100
out="$(run status)"
[[ "${out}" == $'profile=balanced\nbattery=87\ncharge_limit=100\nac=yes' ]]
result "status prints profile, battery, charge limit and AC as key=value" $?

echo 0 > "${R}/sys/class/power_supply/ADP1/online"
battery hidpp_battery_0 40; echo Device > "${R}/sys/class/power_supply/hidpp_battery_0/scope"
out="$(run status)"
grep -qx 'ac=no' <<< "${out}" && grep -qx 'battery=87' <<< "${out}"
result "status reads AC unplugged, and ignores a wireless mouse's battery" $?

rm "${WORK}/bin/powerprofilesctl"
fake busctl <<'BODY'
[[ "$*" == *"ActiveProfile"* ]] && echo 's "power-saver"'
BODY
out="$(run status)"
grep -qx 'profile=power-saver' <<< "${out}"
result "without powerprofilesctl the profile comes from tuned-ppd over D-Bus" $?

# --- charge-limit -----------------------------------------------------------------------------
: > "${LOG}"
run charge-limit 80 >/dev/null; rc=$?
[[ ${rc} -eq 0 && "$(cat "${R}/sys/class/power_supply/BAT0/charge_control_end_threshold")" == 80 \
    && "$(cat "${R}/etc/novrin/power/charge-limit")" == 80 ]] \
    && grep -qx 'pkexec /usr/libexec/novrin-power-helper charge-limit 80' "${LOG}"
result "charge-limit 80 writes 80 through pkexec and saves it for the next boot" $?

all=0
for bad in 49 101 0 30 abc 8O "" -80 "80 90"; do
    run charge-limit "${bad}" >/dev/null 2>&1; rc=$?
    [[ ${rc} -ne 0 && "$(cat "${R}/sys/class/power_supply/BAT0/charge_control_end_threshold")" == 80 \
        && "$(cat "${R}/etc/novrin/power/charge-limit")" == 80 ]] || { all=1; echo "  accepted: '${bad}'"; }
done
result "values outside 50-100 (and non-numbers) are rejected and change nothing" ${all}

run charge-limit 100 >/dev/null
[[ "$(cat "${R}/sys/class/power_supply/BAT0/charge_control_end_threshold")" == 100 ]]
result "charge-limit 100 goes back to a full charge" $?

echo 80 > "${R}/etc/novrin/power/charge-limit"
NOVRIN_POWER_TEST_ROOT="${R}" bash "${HELPER}" apply
[[ $? -eq 0 && "$(cat "${R}/sys/class/power_supply/BAT0/charge_control_end_threshold")" == 80 ]]
result "the boot service's apply re-writes the saved limit" $?

machine desktop
: > "${LOG}"
out="$(run charge-limit 80 2>&1)"; rc=$?
[[ ${rc} -eq 0 && "${out}" == "novrin-power: no battery; nothing to do" && ! -e "${R}/etc/novrin" ]] \
    && ! grep -q '^pkexec' "${LOG}"
result "no battery: a clean message, exit 0, nothing written and no pkexec" $?
out="$(run status)"
grep -qx 'battery=' <<< "${out}" && grep -qx 'charge_limit=' <<< "${out}"
result "no battery: status leaves battery and charge limit empty" $?
NOVRIN_POWER_TEST_ROOT="${R}" bash "${HELPER}" charge-limit 80 >/dev/null && [[ ! -e "${R}/etc/novrin" ]]
result "no battery: the helper itself also does nothing, exit 0" $?

# A laptop whose battery has no charge_control_end_threshold (powerdevil: thresholds unsupported).
machine nothreshold; battery BAT1 55
: > "${LOG}"
out="$(run charge-limit 80 2>&1)"; rc=$?
[[ ${rc} -eq 3 && "${out}" == *"not supported on this laptop"* \
    && ! -e "${R}/sys/class/power_supply/BAT1/charge_control_end_threshold" && ! -e "${R}/etc/novrin" ]] \
    && ! grep -q '^pkexec' "${LOG}"
result "no threshold file: charge-limit says it is not supported, exits 3, creates nothing, no pkexec" $?
out="$(NOVRIN_POWER_TEST_ROOT="${R}" bash "${HELPER}" charge-limit 80 2>&1)"; rc=$?
[[ ${rc} -eq 3 && "${out}" == *"not supported on this laptop"* \
    && ! -e "${R}/sys/class/power_supply/BAT1/charge_control_end_threshold" && ! -e "${R}/etc/novrin" ]]
result "no threshold file: the helper itself refuses too (exit 3), nothing written or saved" $?
mkdir -p "${R}/etc/novrin/power"; echo 80 > "${R}/etc/novrin/power/charge-limit"
NOVRIN_POWER_TEST_ROOT="${R}" bash "${HELPER}" apply; rc=$?
[[ ${rc} -eq 0 && ! -e "${R}/sys/class/power_supply/BAT1/charge_control_end_threshold" ]]
result "no threshold file: the boot service's apply still does nothing and succeeds" $?
out="$(run status)"
grep -qx 'battery=55' <<< "${out}" && grep -qx 'charge_limit=' <<< "${out}"
result "no threshold file: status shows the battery with an empty charge limit" $?

# The Control Centre's Battery tile: an empty charge_limit disables it and says why.
QML="${RUNTIME}/plasmoids/org.novrin.controlcentre/contents/ui/main.qml"
tile="$(awk 'BEGIN { RS = "\n[[:space:]]*Tile \\{" } /title: i18n\("Limit charge to 80%"\)/' "${QML}")"
grep -qF 'enabled: root.chargeLimit !== ""' <<< "${tile}" \
    && grep -qF 'i18n("Not supported on this laptop")' <<< "${tile}" \
    && grep -qF 'onToggled: if (root.chargeLimit !== "")' <<< "${tile}"
result "Battery tile: disabled with \"Not supported on this laptop\" when there is no charge limit" $?

# --- clean ------------------------------------------------------------------------------------
H="${WORK}/home"
mkdir -p "${H}/.cache/thumbnails/normal" "${H}/.cache/thumbnails/large" "${H}/.cache/other" "${H}/Documents"
old() { echo x > "$1"; touch -d '45 days ago' "$1"; }
old "${H}/.cache/thumbnails/normal/old.png"
old "${H}/.cache/thumbnails/large/old2.png"
echo x > "${H}/.cache/thumbnails/normal/new.png"
old "${H}/.cache/other/old-cache"
old "${H}/Documents/old-doc"
ln -s "${H}/Documents/old-doc" "${H}/.cache/thumbnails/normal/link.png"
touch -h -d '45 days ago' "${H}/.cache/thumbnails/normal/link.png"
: > "${LOG}"
out="$(HOME="${H}" run clean)"; rc=$?
listed="$(sed -n 's/^would remove //p' <<< "${out}" | sort)"
want="$(printf '%s\n' "${H}/.cache/thumbnails/large/old2.png" "${H}/.cache/thumbnails/normal/old.png")"
[[ ${rc} -eq 0 && "${listed}" == "${want}" ]] \
    && grep -q '^would run: flatpak uninstall --user --unused$' <<< "${out}" \
    && grep -q '^would run: journalctl --user --vacuum-time=4weeks$' <<< "${out}"
result "clean is a dry run that lists only thumbnails older than 30 days" $?
[[ -e "${H}/.cache/thumbnails/normal/old.png" && -e "${H}/.cache/thumbnails/large/old2.png" ]] \
    && ! grep -qE '^(flatpak|journalctl) ' "${LOG}"
result "the dry run removes nothing and runs neither flatpak nor journalctl" $?

: > "${LOG}"
HOME="${H}" run clean --apply >/dev/null; rc=$?
[[ ${rc} -eq 0 && ! -e "${H}/.cache/thumbnails/normal/old.png" && ! -e "${H}/.cache/thumbnails/large/old2.png" \
    && -e "${H}/.cache/thumbnails/normal/new.png" && -e "${H}/.cache/other/old-cache" \
    && -e "${H}/Documents/old-doc" && -L "${H}/.cache/thumbnails/normal/link.png" ]]
result "--apply deletes only the old thumbnails (new ones, other caches, links and documents stay)" $?
grep -qx 'flatpak uninstall --user --unused --noninteractive' "${LOG}" \
    && grep -qx 'journalctl --user --vacuum-time=4weeks' "${LOG}"
result "--apply removes this person's unused Flatpak runtimes and vacuums their journal" $?

HOME="${H}" run clean --force >/dev/null 2>&1
[[ $? -eq 2 ]]
result "clean refuses an unknown option" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
