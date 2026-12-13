#!/usr/bin/env bash
# Acceptance cases for novrin-welcome --first-run, with stand-ins for id and kdialog.
# Usage: bash tools/tests/test-novrin-welcome.sh [path-to-novrin-welcome]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/novrin-welcome}"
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
# id -un prints the user named in FAKE_USER; kdialog answers "no" to everything.
fake id <<'BODY'
echo "${FAKE_USER}"
BODY
fake kdialog <<'BODY'
exit 1
BODY
for tool in novrin-layout plasma-apply-colorscheme novrin-bundle; do fake "${tool}" <<'BODY'
exit 0
BODY
done
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}"

run() {  # run USER HOME: the login autostart as that user
    : > "${LOG}"
    FAKE_USER="$1" HOME="$2" XDG_CONFIG_HOME="" bash "${SCRIPT}" --first-run >/dev/null 2>&1
}

mkdir -p "${WORK}/setup-home"
run plasma-setup "${WORK}/setup-home" && ! grep -q '^kdialog' "${LOG}"
result "the setup wizard's user (plasma-setup) sees no welcome" $?
[[ ! -e "${WORK}/setup-home/.config/novrin-welcome-done" ]]
result "nothing is written to the setup user's home" $?

mkdir -p "${WORK}/home"
run alex "${WORK}/home"
grep -q '^kdialog .*--msgbox' "${LOG}"
result "a real user sees the welcome at first login" $?
grep -qxF 'Novrin OS, by BJTM Technologies' "${LOG}"
result "the welcome carries the company line" $?
[[ -e "${WORK}/home/.config/novrin-welcome-done" ]]
result "the welcome is marked done for that user" $?

run alex "${WORK}/home"
! grep -q '^kdialog' "${LOG}"
result "the welcome is not shown again at the next login" $?

# About This System (kcm-about-distrorc) carries the same company line, and the build asserts it.
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
grep -qF "\\nVariant=Novrin OS, by BJTM Technologies\\n' > \"\${about}\"" "${BUILD}" \
    && grep -qxF "assert_line /etc/xdg/kcm-about-distrorc 'Variant=Novrin OS, by BJTM Technologies'" "${BUILD}"
result "About This System shows the company line" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
