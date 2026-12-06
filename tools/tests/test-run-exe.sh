#!/usr/bin/env bash
# Acceptance cases for aevora-run-exe, with stand-ins for flatpak and kdialog.
# Usage: bash tools/tests/test-run-exe.sh [path-to-aevora-run-exe]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-run-exe}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS: record the outcome of the condition run just before
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

mkdir -p "${WORK}/bin" "${WORK}/home"
LOG="${WORK}/calls.log"
cat > "${WORK}/bin/flatpak" <<'FAKE'
#!/usr/bin/bash
echo "flatpak $*" >> "${CALLS}"
case "$*" in
  "info --user com.usebottles.bottles") [[ -f "${FAKEROOT}/installed" ]] ;;
  "info --system com.usebottles.bottles") exit 1 ;;
  *"bottles-cli com.usebottles.bottles list bottles"*) [[ -f "${FAKEROOT}/bottle" ]] && echo "Aevora Windows apps"; exit 0 ;;
  *"bottles-cli com.usebottles.bottles new "*) touch "${FAKEROOT}/bottle" ;;
  *) exit 0 ;;
esac
FAKE
cat > "${WORK}/bin/kdialog" <<'FAKE'
#!/usr/bin/bash
echo "kdialog $*" >> "${CALLS}"
[[ "$*" == *warningyesno* ]] && exit "${ANSWER:-0}"
exit 0
FAKE
chmod +x "${WORK}/bin/"*
export PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" XDG_STATE_HOME="${WORK}/home/state" CALLS="${LOG}" FAKEROOT="${WORK}"
printf 'MZ fake' > "${WORK}/setup.exe"
printf 'text' > "${WORK}/notes.txt"

: > "${LOG}"; bash "${SCRIPT}" "${WORK}/notes.txt"; rc=$?
{ [[ ${rc} -eq 2 ]] && ! grep -q "flatpak run" "${LOG}"; }; result "a non-Windows file is refused" $?

: > "${LOG}"; bash "${SCRIPT}" "${WORK}/missing.exe"; rc=$?
{ [[ ${rc} -eq 2 ]]; }; result "a missing file is refused" $?

: > "${LOG}"; bash "${SCRIPT}" "${WORK}/setup.exe"; rc=$?
{ [[ ${rc} -eq 1 ]] && grep -q "kdialog.*sorry" "${LOG}" && ! grep -q "flatpak run" "${LOG}"; }; result "before Bottles is installed, it explains and runs nothing" $?

touch "${WORK}/installed"
: > "${LOG}"; ANSWER=1 bash "${SCRIPT}" "${WORK}/setup.exe"; rc=$?
{ [[ ${rc} -eq 0 ]] && ! grep -q "bottles-cli" "${LOG}" && ! grep -q setup.exe "${WORK}/home/state/aevora/trusted-windows-apps"; }; result "Cancel runs nothing and trusts nothing" $?

: > "${LOG}"; ANSWER=0 bash "${SCRIPT}" "${WORK}/setup.exe"; rc=$?
{ grep -q warningyesno "${LOG}" && grep -q "bottles-cli com.usebottles.bottles new --bottle-name Aevora Windows apps" "${LOG}" && grep -q -- "--filesystem=${WORK}:ro --command=bottles-cli com.usebottles.bottles run --bottle Aevora Windows apps --executable ${WORK}/setup.exe" "${LOG}"; }; result "first Open asks, creates the bottle and runs the program read-only" $?

: > "${LOG}"; bash "${SCRIPT}" "${WORK}/setup.exe"
{ ! grep -q warningyesno "${LOG}" && ! grep -q " new " "${LOG}" && grep -q "run --bottle" "${LOG}"; }; result "second Open does not ask again or recreate the bottle" $?

printf 'MZ changed' > "${WORK}/setup.exe"
: > "${LOG}"; ANSWER=1 bash "${SCRIPT}" "${WORK}/setup.exe"
{ grep -q warningyesno "${LOG}"; }; result "a changed program is asked about again" $?

echo "aevora-run-exe: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
