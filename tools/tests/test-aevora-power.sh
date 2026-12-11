#!/usr/bin/env bash
# Acceptance cases for aevora-power (battery care, power profile, the person's own clean-up) and
# its root helper, with fake sysfs folders and stand-ins for pkexec, powerprofilesctl, busctl,
# flatpak and journalctl.
# Usage: bash tools/tests/test-aevora-power.sh [path-to-aevora-power] [path-to-aevora-power-helper]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
CLI="${1:-${RUNTIME}/bin/aevora-power}"
HELPER="${2:-${RUNTIME}/libexec/aevora-power-helper}"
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
# pkexec runs the helper from this tree in place of /usr/libexec/aevora-power-helper.
fake pkexec <<'BODY'
[[ "$1" == /usr/libexec/aevora-power-helper ]] || exit 127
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
run() { AEVORA_POWER_TEST_ROOT="${R}" bash "${CLI}" "$@"; }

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
    && "$(cat "${R}/etc/aevora/power/charge-limit")" == 80 ]] \
    && grep -qx 'pkexec /usr/libexec/aevora-power-helper charge-limit 80' "${LOG}"
result "charge-limit 80 writes 80 through pkexec and saves it for the next boot" $?

all=0
for bad in 49 101 0 30 abc 8O "" -80 "80 90"; do
    run charge-limit "${bad}" >/dev/null 2>&1; rc=$?
    [[ ${rc} -ne 0 && "$(cat "${R}/sys/class/power_supply/BAT0/charge_control_end_threshold")" == 80 \
        && "$(cat "${R}/etc/aevora/power/charge-limit")" == 80 ]] || { all=1; echo "  accepted: '${bad}'"; }
done
result "values outside 50-100 (and non-numbers) are rejected and change nothing" ${all}

run charge-limit 100 >/dev/null
[[ "$(cat "${R}/sys/class/power_supply/BAT0/charge_control_end_threshold")" == 100 ]]
result "charge-limit 100 goes back to a full charge" $?

echo 80 > "${R}/etc/aevora/power/charge-limit"
AEVORA_POWER_TEST_ROOT="${R}" bash "${HELPER}" apply
[[ $? -eq 0 && "$(cat "${R}/sys/class/power_supply/BAT0/charge_control_end_threshold")" == 80 ]]
result "the boot service's apply re-writes the saved limit" $?

machine desktop
: > "${LOG}"
out="$(run charge-limit 80 2>&1)"; rc=$?
[[ ${rc} -eq 0 && "${out}" == "aevora-power: no battery; nothing to do" && ! -e "${R}/etc/aevora" ]] \
    && ! grep -q '^pkexec' "${LOG}"
result "no battery: a clean message, exit 0, nothing written and no pkexec" $?
out="$(run status)"
grep -qx 'battery=' <<< "${out}" && grep -qx 'charge_limit=' <<< "${out}"
result "no battery: status leaves battery and charge limit empty" $?
AEVORA_POWER_TEST_ROOT="${R}" bash "${HELPER}" charge-limit 80 >/dev/null && [[ ! -e "${R}/etc/aevora" ]]
result "no battery: the helper itself also does nothing, exit 0" $?

machine nothreshold; battery BAT1 55
out="$(run charge-limit 80 2>&1)"; rc=$?
[[ ${rc} -eq 0 && "${out}" == *"no charge limit setting"* && ! -e "${R}/sys/class/power_supply/BAT1/charge_control_end_threshold" ]]
result "a battery without a threshold file: a clean message, exit 0, nothing created" $?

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
