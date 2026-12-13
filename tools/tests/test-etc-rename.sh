#!/usr/bin/env bash
# Acceptance cases for novrin-etc-rename: settings the Aevora to Novrin rename left in /etc/aevora
# move to /etc/novrin at boot, unless the person changed them since (then the old copy is stale),
# and the build wiring that runs it before the VPN kill switch.
# Usage: bash tools/tests/test-etc-rename.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
SCRIPT="${RUNTIME}/compat/novrin-etc-rename"
UNIT="${RUNTIME}/compat/novrin-etc-rename.service"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
PREMERGE="${HERE}/../../.github/workflows/premerge.yml"
README="${RUNTIME}/compat/README"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
fresh() {  # fresh CASE: an empty test root; prints its path
    local r="${WORK}/$1"
    rm -rf "${r}"; mkdir -p "${r}/etc"
    echo "${r}"
}
run() {  # run ROOT [ARGS...]: the script against that root; stderr in ROOT.err, status in ROOT.rc
    local r="$1"; shift
    NOVRIN_ETC_TEST_ROOT="${r}" bash "${SCRIPT}" "$@" 2> "${r}.err"
    echo $? > "${r}.rc"
}
rc() { cat "$1.rc"; }
mode() { stat -c %a "$1"; }
old_all() {  # old_all ROOT: every known leftover, valid
    mkdir -p "$1/etc/aevora/vpn" "$1/etc/aevora/shield-net"
    printf 'provider=nordvpn\ntarget=United_Kingdom\n' > "$1/etc/aevora/vpn/autoconnect"
    : > "$1/etc/aevora/vpn/killswitch-on"
    : > "$1/etc/aevora/shield-net/open-wifi-public-off"
}
tree() { (cd "$1" && find . -printf '%p %m\n' | sort); }

R="$(fresh moves_all)"; old_all "${R}"; run "${R}"
[[ "$(rc "${R}")" -eq 0 ]] \
    && [[ "$(cat "${R}/etc/novrin/vpn/autoconnect")" == "$(printf 'provider=nordvpn\ntarget=United_Kingdom')" ]] \
    && [[ -f "${R}/etc/novrin/vpn/killswitch-on" && -f "${R}/etc/novrin/shield-net/open-wifi-public-off" ]] \
    && [[ "$(mode "${R}/etc/novrin/vpn/autoconnect")" == 644 && "$(mode "${R}/etc/novrin/vpn/killswitch-on")" == 644 ]] \
    && [[ "$(mode "${R}/etc/novrin/shield-net/open-wifi-public-off")" == 644 ]] \
    && [[ "$(mode "${R}/etc/novrin/vpn")" == 755 && "$(mode "${R}/etc/novrin/shield-net")" == 755 ]] \
    && [[ ! -e "${R}/etc/aevora" ]]
result "moves_all_when_new_absent: every leftover moves, 0644 in 0755 folders, /etc/aevora goes" $?

[[ -d "${R}/etc/novrin" && -z "$(find "${R}/etc/novrin" -name '.*')" ]]
result "no_partial_file: no temporary file is left behind" $?

T1="$(tree "${R}")"; run "${R}"
[[ "$(rc "${R}")" -eq 0 && "$(tree "${R}")" == "${T1}" ]]
result "idempotent: a second run changes nothing" $?

R="$(fresh stale)"; mkdir -p "${R}/etc/novrin/vpn" "${R}/etc/aevora/vpn"; : > "${R}/etc/aevora/vpn/killswitch-on"
run "${R}"
[[ "$(rc "${R}")" -eq 0 && ! -e "${R}/etc/novrin/vpn/killswitch-on" && ! -e "${R}/etc/aevora" ]] \
    && grep -q stale "${R}.err"
result "stale_flag_removed: a kill switch turned off after the rename stays off" $?

R="$(fresh per_folder)"; mkdir -p "${R}/etc/novrin/vpn" "${R}/etc/aevora/shield-net"
: > "${R}/etc/aevora/shield-net/open-wifi-public-off"; run "${R}"
[[ "$(rc "${R}")" -eq 0 && -f "${R}/etc/novrin/shield-net/open-wifi-public-off" ]] \
    && [[ -z "$(ls -A "${R}/etc/novrin/vpn")" ]]
result "stale_per_folder: each folder is judged on its own" $?

keeps() {  # keeps CASE CONTENT: an autoconnect with CONTENT is left in place, not moved
    local r; r="$(fresh "$1")"; mkdir -p "${r}/etc/aevora/vpn"
    printf '%b' "$2" > "${r}/etc/aevora/vpn/autoconnect"; run "${r}"
    [[ "$(rc "${r}")" -eq 0 && -f "${r}/etc/aevora/vpn/autoconnect" && ! -e "${r}/etc/novrin/vpn/autoconnect" ]]
}
keeps invalid 'provider=evil\ntarget=x\n'
result "invalid_autoconnect_kept: an unknown provider is not moved" $?
keeps badtarget 'provider=nordvpn\ntarget=../../x\n'
result "bad_target_kept: a target outside the dispatcher's pattern is not moved" $?
keeps surf 'provider=surfshark\n'
result "surfshark_needs_target: Surfshark without a profile is not moved" $?

R="$(fresh nord_empty)"; mkdir -p "${R}/etc/aevora/vpn"; printf 'provider=nordvpn\ntarget=\n' > "${R}/etc/aevora/vpn/autoconnect"
run "${R}"
[[ "$(rc "${R}")" -eq 0 && -f "${R}/etc/novrin/vpn/autoconnect" && ! -e "${R}/etc/aevora" ]]
result "nordvpn_empty_target_moves: NordVPN with no country (fastest) moves" $?

R="$(fresh unknown)"; old_all "${R}"; echo hi > "${R}/etc/aevora/vpn/notes"; run "${R}"
[[ "$(rc "${R}")" -eq 0 && -f "${R}/etc/novrin/vpn/autoconnect" && "$(cat "${R}/etc/aevora/vpn/notes")" == hi ]]
result "unknown_file_kept: an unexpected file is left, and so is its folder" $?

R="$(fresh link)"; mkdir -p "${R}/etc/aevora/vpn"; echo secret > "${WORK}/secret"
ln -s "${WORK}/secret" "${R}/etc/aevora/vpn/autoconnect"; run "${R}"
[[ "$(rc "${R}")" -eq 0 && -L "${R}/etc/aevora/vpn/autoconnect" && ! -e "${R}/etc/novrin/vpn/autoconnect" ]] \
    && [[ "$(cat "${WORK}/secret")" == secret ]] && grep -q 'not a regular file' "${R}.err"
result "symlink_not_followed: a link is never read or moved" $?

R="$(fresh link_stale)"; mkdir -p "${R}/etc/novrin/vpn" "${R}/etc/aevora/vpn"
ln -s "${WORK}/secret" "${R}/etc/aevora/vpn/killswitch-on"; run "${R}"
[[ "$(rc "${R}")" -eq 0 && -L "${R}/etc/aevora/vpn/killswitch-on" && "$(cat "${WORK}/secret")" == secret ]]
result "symlink_not_removed_as_stale: a link is not touched on the stale path either" $?

R="$(fresh resume)"; mkdir -p "${R}/etc/novrin/vpn.new" "${R}/etc/aevora/vpn"
printf 'provider=nordvpn\ntarget=Germany\n' > "${R}/etc/novrin/vpn.new/autoconnect"; : > "${R}/etc/aevora/vpn/killswitch-on"
run "${R}"
[[ "$(rc "${R}")" -eq 0 && -f "${R}/etc/novrin/vpn/autoconnect" && -f "${R}/etc/novrin/vpn/killswitch-on" ]] \
    && [[ ! -e "${R}/etc/novrin/vpn.new" && ! -e "${R}/etc/aevora" ]]
result "interrupted_run_resumes: a half-finished move completes instead of counting as the person's change" $?

R="$(fresh failed_move)"; old_all "${R}"; chmod 000 "${R}/etc/aevora/vpn/killswitch-on"; run "${R}"
first="$(rc "${R}")"
[[ "${first}" -eq 1 && ! -e "${R}/etc/novrin/vpn" && -e "${R}/etc/aevora/vpn/killswitch-on" ]]; held=$?
chmod 644 "${R}/etc/aevora/vpn/killswitch-on"; run "${R}"
[[ ${held} -eq 0 && "$(rc "${R}")" -eq 0 && -f "${R}/etc/novrin/vpn/killswitch-on" && -f "${R}/etc/novrin/vpn/autoconnect" ]]
result "failed_move_retried: a failed move keeps the folder unfinished, so the next boot retries instead of calling it stale" $?

R="$(fresh nothing)"; run "${R}"
[[ "$(rc "${R}")" -eq 0 && ! -s "${R}.err" && -z "$(ls -A "${R}/etc")" ]]
result "nothing_to_do: no /etc/aevora, no output, nothing made" $?

R="$(fresh usage)"; run "${R}" extra
[[ "$(rc "${R}")" -eq 2 ]]
result "usage: an argument is refused with status 2" $?

grep -qF "[[ -n \"\${NOVRIN_ETC_TEST_ROOT:-}\" && \"\${EUID}\" -ne 0 ]]" "${SCRIPT}"
result "root_ignores_test_root: a root process never honours the test root" $?

for line in ConditionPathExists=/etc/aevora DefaultDependencies=no After=local-fs.target \
    "Before=novrin-vpn-killswitch.service network-pre.target" Type=oneshot \
    ExecStart=/usr/libexec/novrin-etc-rename WantedBy=multi-user.target; do
    grep -qxF "${line}" "${UNIT}" 2>/dev/null || { echo "    unit lacks ${line}"; missing=1; }
done
result "the boot unit runs once /etc/aevora exists, before the kill switch and the network" "${missing:-0}"

grep -qxF "put_exec \"\${RUNTIME}/compat/novrin-etc-rename\" /usr/libexec/novrin-etc-rename" "${BUILD}" \
    && grep -qxF "put \"\${RUNTIME}/compat/novrin-etc-rename.service\" /usr/lib/systemd/system/novrin-etc-rename.service" "${BUILD}" \
    && grep -qx 'systemctl enable novrin-etc-rename.service' "${BUILD}" \
    && grep -qF 'systemctl is-enabled novrin-etc-rename.service' "${BUILD}"
result "build.sh installs the script and unit, enables the unit and checks it" $?

grep -qF 'bash tools/tests/test-etc-rename.sh' "${PREMERGE}" \
    && grep -qF 'desktop/shell/runtime/compat/novrin-etc-rename' "${PREMERGE}"
result "premerge runs these tests and lints the script" $?

grep -qF 'novrin-etc-rename' "${README}"
result "compat/README says when the migration can go" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
