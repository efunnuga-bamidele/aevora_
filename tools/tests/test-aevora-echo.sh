#!/usr/bin/env bash
# Acceptance cases for aevora-echo (ECHO through Waydroid), with stand-ins for waydroid,
# kdialog, pkexec, notify-send and wl-copy. Usage: bash tools/tests/test-aevora-echo.sh [path-to-aevora-echo]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-echo}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/fake"
LOG="${WORK}/calls.log"
F="${WORK}/fake"
fake() {  # fake NAME < body: a stand-in that logs its arguments on one line, then runs the body
    { echo '#!/usr/bin/bash'; printf '%s\n' "line=\"$1 \$*\"; echo \"\${line//\$'\\n'/ }\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
# waydroid: state lives in files under ${F}. "apps" holds "Name|package" lines; an install
# records the exact path it was given and adds the app named in ${F}/apk-installs.
fake waydroid <<'BODY'
case "$1 ${2:-}" in
    "status "*)
        if [[ ! -e "${F}/initialised" ]]; then echo 'Waydroid is not initialized, run "waydroid init"'
        elif [[ -e "${F}/session" ]]; then printf 'Session:\tRUNNING\nContainer:\tRUNNING\n'
        else printf 'Session:\tSTOPPED\nVendor type:\tMAINLINE\n'; fi ;;
    "init "*) touch "${F}/initialised" ;;
    "session start")  # the session outlives aevora-echo, so it must not keep its lock open
        grep -q 'echo\.lock' <<< "$(ls -l "/proc/$$/fd")" && touch "${F}/session-holds-lock"
        touch "${F}/session" ;;
    "app list")
        [[ -e "${F}/session" ]] || exit 0
        while IFS='|' read -r name pkg; do
            printf 'Name: %s\npackageName: %s\ncategories:\n\tandroid.intent.category.LAUNCHER\n' "${name}" "${pkg}"
        done < "${F}/apps" ;;
    "app install")
        printf '%s' "$3" > "${F}/install-arg"
        [[ -f "$3" && -s "${F}/apk-installs" ]] && cat "${F}/apk-installs" >> "${F}/apps"
        exit 0 ;;
esac
exit 0
BODY
# pkexec: runs the command unless ${F}/pkexec-refuse exists (as when the password prompt is dismissed).
fake pkexec <<'BODY'
[[ -e "${F}/pkexec-refuse" ]] && exit 126
"$@"
BODY
# kdialog: a yes/no answer comes from ${F}/answer-<yes label> (yes or no; no when missing);
# a file chooser prints ${F}/pick.
fake kdialog <<'BODY'
args=("$@"); label=""
for ((i = 0; i < ${#args[@]}; i++)); do [[ "${args[i]}" == --yes-label ]] && label="${args[i+1]}"; done
for a in "$@"; do
    case "${a}" in
        --yesno) [[ "$(cat "${F}/answer-${label// /_}" 2>/dev/null)" == yes ]]; exit ;;
        --getopenfilename) [[ -e "${F}/pick" ]] || exit 1; cat "${F}/pick"; exit 0 ;;
    esac
done
exit 0
BODY
fake notify-send <<< 'exit 0'
fake wl-copy <<< 'exit 0'
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" F AEVORA_ECHO_WAIT=2

reset() {  # a fresh person and a fresh Android layer
    rm -rf "${WORK:?}/home" "${F:?}"; mkdir -p "${WORK}/home/Downloads" "${F}"
    printf 'Settings|com.android.settings\n' > "${F}/apps"
    printf 'Aevora ECHO|org.aevora.echo\n' > "${F}/apk-installs"
    export HOME="${WORK}/home"
    unset XDG_CONFIG_HOME XDG_STATE_HOME
    : > "${LOG}"
}
logged() { grep -qxF -- "$1" "${LOG}"; }
CONF="${WORK}/home/.config/aevora/echo.conf"

# 1. Not set up: the person is asked, and Waydroid is set up through pkexec.
reset; echo yes > "${F}/answer-Set_up"; echo yes > "${F}/answer-Install"
touch "${WORK}/home/Downloads/Aevora ECHO.apk"
bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q '^kdialog .*about 1 GB' "${LOG}" && logged "pkexec ${WORK}/bin/waydroid init"; }
result "not set up: explains the download, asks, then runs waydroid init through pkexec" $?
asked="$(grep -n '^kdialog .*Set up' "${LOG}" | cut -d: -f1 | head -1)"
prompted="$(grep -n '^pkexec' "${LOG}" | cut -d: -f1 | head -1)"
if [[ -n "${asked}" && -n "${prompted}" && "${asked}" -lt "${prompted}" ]]; then ok=0; else ok=1; fi
result "the question comes before the password prompt" "${ok}"
{ logged "waydroid session start" && logged "waydroid app launch org.aevora.echo"; }
result "after setup: the session starts, ECHO is installed and opened" $?
if [[ -e "${F}/session" && ! -e "${F}/session-holds-lock" ]]; then ok=0; else ok=1; fi
result "the Android session does not hold aevora-echo's lock" "${ok}"

# A second click while the first is still busy: says so, starts nothing.
reset; echo yes > "${F}/answer-Set_up"; mkdir -p "${WORK}/home/.local/state/aevora"
flock "${WORK}/home/.local/state/aevora/echo.lock" bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q '^notify-send .*getting ready' "${LOG}" && ! grep -q -e '^kdialog' -e '^pkexec' -e '^waydroid' "${LOG}"; }
result "a second click while ECHO is getting ready starts nothing" $?

# 2. Declined: nothing runs.
reset; echo no > "${F}/answer-Set_up"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -eq 0 ]] && ! grep -q -e '^pkexec' -e '^waydroid init' -e '^waydroid session' -e '^waydroid app' "${LOG}"; }
result "declined: no setup, no session, nothing installed or opened" $?

# The password prompt dismissed: stops quietly, nothing else runs.
reset; echo yes > "${F}/answer-Set_up"; touch "${F}/pkexec-refuse"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -eq 0 ]] && grep -q '^notify-send .*cancelled' "${LOG}" && ! grep -q '^waydroid session' "${LOG}"; }
result "password prompt dismissed: says so and stops" $?

# 3. The APK is passed to waydroid exactly, even with spaces and quotes in its path.
reset; touch "${F}/initialised"; echo yes > "${F}/answer-Choose_file"; echo yes > "${F}/answer-Install"
odd="${WORK}/home/My \"odd\" folder/it's ECHO (v2).apk"
mkdir -p "$(dirname "${odd}")"; touch "${odd}"; printf '%s\n' "${odd}" > "${F}/pick"
bash "${SCRIPT}" >/dev/null 2>&1
if [[ "$(cat "${F}/install-arg" 2>/dev/null)" == "${odd}" ]]; then ok=0; else ok=1; fi
result "a chosen APK is installed from exactly that path (spaces and quotes kept)" "${ok}"
grep -qF "${odd}" <<< "$(grep '^kdialog .*Install ECHO from this file?' "${LOG}")"
result "the file is shown and the person is asked before installing" $?
logged "waydroid app launch org.aevora.echo"; result "ECHO opens after the install" $?

# Default file in Downloads, but the person says not now: nothing is installed.
reset; touch "${F}/initialised"; echo no > "${F}/answer-Install"
touch "${WORK}/home/Downloads/Aevora ECHO.apk"
bash "${SCRIPT}" >/dev/null 2>&1
{ ! grep -q '^waydroid app install' "${LOG}" && ! grep -q '^waydroid app launch' "${LOG}"; }
result "the default APK is not installed without a yes" $?

# Any *ECHO*.apk in Downloads is offered when the default name is missing.
reset; touch "${F}/initialised"; echo yes > "${F}/answer-Install"
touch "${WORK}/home/Downloads/aevora-echo-1.2.apk"
bash "${SCRIPT}" >/dev/null 2>&1
if [[ "$(cat "${F}/install-arg" 2>/dev/null)" == "${WORK}/home/Downloads/aevora-echo-1.2.apk" ]]; then ok=0; else ok=1; fi
result "another *ECHO*.apk in Downloads is offered" "${ok}"

# 4. Already installed and remembered: opens directly, no questions.
reset; touch "${F}/initialised" "${F}/session"
printf 'Aevora ECHO|org.aevora.echo\n' >> "${F}/apps"
mkdir -p "$(dirname "${CONF}")"; echo 'package=org.aevora.echo' > "${CONF}"
bash "${SCRIPT}" >/dev/null 2>&1
{ logged "waydroid app launch org.aevora.echo" && ! grep -q -e '^kdialog' -e '^pkexec' -e '^waydroid app install' -e '^waydroid session' "${LOG}"; }
result "already installed: opens ECHO straight away" $?

# 5. No APK anywhere: a clear message, and nothing is installed.
reset; touch "${F}/initialised"; echo no > "${F}/answer-Choose_file"
bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q "^kdialog .*wasn't found in your Downloads folder.*Aevora ECHO.apk" "${LOG}" && ! grep -q '^waydroid app install' "${LOG}"; }
result "no APK found: says so plainly and installs nothing" $?

# 6. The package id is found at install time and remembered.
reset; touch "${F}/initialised"; echo yes > "${F}/answer-Install"
printf 'ECHO by Aevora|com.example.offline\n' > "${F}/apk-installs"
touch "${WORK}/home/Downloads/Aevora ECHO.apk"
bash "${SCRIPT}" >/dev/null 2>&1
{ grep -qx 'package=com.example.offline' "${CONF}" 2>/dev/null && logged "waydroid app launch com.example.offline"; }
result "the new package id is remembered in ~/.config/aevora/echo.conf" $?
: > "${LOG}"; bash "${SCRIPT}" >/dev/null 2>&1
{ logged "waydroid app launch com.example.offline" && ! grep -q '^waydroid app install' "${LOG}"; }
result "next time ECHO opens with the remembered id" $?

# An install that adds nothing: says so, remembers nothing.
reset; touch "${F}/initialised"; echo yes > "${F}/answer-Install"; : > "${F}/apk-installs"
touch "${WORK}/home/Downloads/Aevora ECHO.apk"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*couldn't be installed" "${LOG}" && [[ ! -e "${CONF}" ]] && ! grep -q '^waydroid app launch' "${LOG}"; }
result "a failed install says so and opens nothing" $?

# A question from Home is copied for pasting.
reset; touch "${F}/initialised" "${F}/session"; printf 'Aevora ECHO|org.aevora.echo\n' >> "${F}/apps"
bash "${SCRIPT}" "is 5 bar; ok?" >/dev/null 2>&1
{ logged "wl-copy -- is 5 bar; ok?" && logged "waydroid app launch org.aevora.echo"; }
result "a question is copied and ECHO opens" $?

# A remembered id that is not a package id is ignored.
reset; touch "${F}/initialised" "${F}/session"; printf 'Aevora ECHO|org.aevora.echo\n' >> "${F}/apps"
mkdir -p "$(dirname "${CONF}")"; echo "package=\$(touch pwned) x" > "${CONF}"
bash "${SCRIPT}" >/dev/null 2>&1
{ logged "waydroid app launch org.aevora.echo" && [[ ! -e pwned && ! -e "${WORK}/home/pwned" ]]; }
result "a damaged echo.conf is ignored" $?

echo "aevora-echo: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
