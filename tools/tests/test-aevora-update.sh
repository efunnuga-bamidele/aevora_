#!/usr/bin/env bash
# Acceptance cases for aevora-update (Aevora Updates), with stand-ins for systemctl,
# rpm-ostree and notify-send. Usage: bash tools/tests/test-aevora-update.sh [path-to-aevora-update]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-update}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/home" "${WORK}/fake"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
# systemctl: "cat" succeeds when uupd exists, "is-enabled" and "is-active" read fake files.
fake systemctl <<'BODY'
case "$1" in
    cat) [[ -e "${F}/has-uupd" ]] ;;
    is-enabled) cat "${F}/enabled" 2>/dev/null || echo enabled ;;
    is-active) cat "${F}/active" 2>/dev/null || echo inactive ;;
    *) exit 0 ;;
esac
BODY
fake rpm-ostree <<'BODY'
cat "${F}/status.json"
BODY
fake notify-send <<'BODY'
cat "${F}/answer" 2>/dev/null
BODY
export PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" XDG_STATE_HOME="${WORK}/home/state" CALLS="${LOG}" F="${WORK}/fake"
F="${WORK}/fake"
staged='{"deployments":[{"staged":true,"booted":false,"version":"45.20261206.0","checksum":"abc123"},{"booted":true,"version":"45.20261124.1","checksum":"old"}]}'
booted='{"deployments":[{"booted":true,"version":"45.20261124.1","checksum":"old"}]}'

touch "${F}/has-uupd"; echo enabled > "${F}/enabled"; echo "${booted}" > "${F}/status.json"
out="$(bash "${SCRIPT}" status)"
{ grep -qx 'auto=on' <<< "${out}" && grep -qx 'staged=no' <<< "${out}" && grep -qx 'state=idle' <<< "${out}"; }
result "status: automatic on, nothing staged, idle" $?

echo masked > "${F}/enabled"
grep -qx 'auto=off' <<< "$(bash "${SCRIPT}" status)"; result "a masked timer reads as automatic off" $?

rm -f "${F}/has-uupd"
grep -qx 'auto=' <<< "$(bash "${SCRIPT}" status)"; result "no uupd on the system: the switch is hidden (auto empty)" $?
touch "${F}/has-uupd"; echo enabled > "${F}/enabled"

echo "${staged}" > "${F}/status.json"
out="$(bash "${SCRIPT}" status)"
{ grep -qx 'staged=yes' <<< "${out}" && grep -qx 'version=45.20261206.0' <<< "${out}"; }
result "a staged update is reported with its version" $?

echo activating > "${F}/active"
grep -qx 'state=checking' <<< "$(bash "${SCRIPT}" status)"; result "a running download reads as checking" $?
rm -f "${F}/active"

: > "${LOG}"; bash "${SCRIPT}" auto off
grep -qx 'systemctl start aevora-update-auto-off.service' "${LOG}"; result "auto off starts the off unit (no sudo)" $?
: > "${LOG}"; bash "${SCRIPT}" auto on
grep -qx 'systemctl start aevora-update-auto-on.service' "${LOG}"; result "auto on starts the on unit" $?
: > "${LOG}"; bash "${SCRIPT}" auto maybe 2>/dev/null; rc=$?
{ [[ ${rc} -eq 2 ]] && ! grep -q 'systemctl start' "${LOG}"; }; result "an unknown auto value is refused and nothing starts" $?

: > "${LOG}"; rm -rf "${WORK}/home/state"; echo restart > "${F}/answer"
bash "${SCRIPT}" notify
{ grep -q '^notify-send .*Restart now' "${LOG}" && grep -qx 'systemctl reboot' "${LOG}"; }
result "a staged update is announced and Restart now restarts" $?

: > "${LOG}"; bash "${SCRIPT}" notify
! grep -q 'notify-send' "${LOG}"; result "the same update is announced only once" $?

: > "${LOG}"; rm -rf "${WORK}/home/state"; echo later > "${F}/answer"
bash "${SCRIPT}" notify
{ grep -q 'notify-send' "${LOG}" && ! grep -q 'systemctl reboot' "${LOG}"; }; result "Later does not restart" $?

: > "${LOG}"; rm -rf "${WORK}/home/state"; echo "${booted}" > "${F}/status.json"
bash "${SCRIPT}" notify
! grep -q 'notify-send' "${LOG}"; result "nothing staged: no notification" $?

: > "${LOG}"; rm -rf "${WORK}/home/state"; echo "${staged}" > "${F}/status.json"; echo later > "${F}/answer"
bash "${SCRIPT}" check
{ grep -qx 'systemctl start uupd.service' "${LOG}" && grep -q 'notify-send' "${LOG}"; }
result "check downloads now, then offers the restart" $?

for t in systemctl rpm-ostree; do fake "$t" <<< 'sleep 30'; done
start=$(date +%s); bash "${SCRIPT}" status >/dev/null; took=$(( $(date +%s) - start ))
if [[ ${took} -le 12 ]]; then ok=0; else ok=1; fi
result "status returns even when the services hang (${took} s)" "${ok}"

grep -qx 'ConditionUser=!plasma-setup' "${HERE}/../../desktop/shell/runtime/systemd/aevora-update-notify.service"
result "no restart offer in the first-run setup session" $?

echo "aevora-update: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
