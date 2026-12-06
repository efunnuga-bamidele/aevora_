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
# ${F}/<status|list|install>-hangs makes that command hang, as Waydroid does when Android is stuck.
# Helpers that outlive aevora-echo (the session, the app it opens, wl-copy) note when they
# were handed its lock, which would keep every later click waiting.
fake waydroid <<'BODY'
holds_lock() { grep -q 'echo\.lock' <<< "$(ls -l "/proc/$$/fd")"; }
case "$1 ${2:-}" in
    "status "*)
        [[ -e "${F}/status-hangs" ]] && sleep 20
        if [[ ! -e "${F}/initialised" ]]; then echo 'Waydroid is not initialized, run "waydroid init"'
        elif [[ -e "${F}/session" ]]; then printf 'Session:\tRUNNING\nContainer:\tRUNNING\n'
        else printf 'Session:\tSTOPPED\nVendor type:\tMAINLINE\n'; fi ;;
    "init "*)  # Fedora's Waydroid knows no download address unless it is given both (Chuwi, 6 Dec)
        if [[ " $* " == *" -c https://ota.waydro.id/system "* && " $* " == *" -v https://ota.waydro.id/vendor "* ]]; then
            touch "${F}/initialised"
        else
            echo "ERROR: You must provide 'System OTA' and 'Vendor OTA' URLs."; exit 1
        fi ;;
    "session start")  # the session outlives aevora-echo, so it must not keep its lock open
        holds_lock && touch "${F}/session-holds-lock"
        touch "${F}/session" ;;
    "app list")
        [[ -e "${F}/list-hangs" ]] && sleep 20
        [[ -e "${F}/session" ]] || exit 0
        while IFS='|' read -r name pkg; do
            printf 'Name: %s\npackageName: %s\ncategories:\n\tandroid.intent.category.LAUNCHER\n' "${name}" "${pkg}"
        done < "${F}/apps" ;;
    "app install")
        [[ -e "${F}/install-hangs" ]] && sleep 20
        printf '%s' "$3" > "${F}/install-arg"
        [[ -f "$3" && -s "${F}/apk-installs" ]] && cat "${F}/apk-installs" >> "${F}/apps"
        exit 0 ;;
    "app launch")
        holds_lock && touch "${F}/launch-holds-lock"
        exit 0 ;;
    "prop get") cat "${F}/prop-$3" 2>/dev/null; exit 0 ;;
    "prop set") printf '%s' "$4" > "${F}/prop-$3" ;;
    "session stop") rm -f "${F}/session" ;;
esac
exit 0
BODY
# pkexec: runs the command unless ${F}/pkexec-refuse exists (as when the password prompt is
# dismissed) or ${F}/pkexec-unauthorised exists (no administrator account, or no polkit agent).
fake pkexec <<'BODY'
[[ -e "${F}/pkexec-refuse" ]] && exit 126
[[ -e "${F}/pkexec-unauthorised" ]] && exit 127
"$@"
BODY
# kdialog: a yes/no answer comes from ${F}/answer-<yes label> (yes or no; no when missing);
# a file chooser prints ${F}/pick; a menu prints ${F}/menu-pick (cancelled when missing).
fake kdialog <<'BODY'
args=("$@"); label=""
for ((i = 0; i < ${#args[@]}; i++)); do [[ "${args[i]}" == --yes-label ]] && label="${args[i+1]}"; done
for a in "$@"; do
    case "${a}" in
        --yesno) [[ "$(cat "${F}/answer-${label// /_}" 2>/dev/null)" == yes ]]; exit ;;
        --getopenfilename) [[ -e "${F}/pick" ]] || exit 1; cat "${F}/pick"; exit 0 ;;
        --menu) [[ -e "${F}/menu-pick" ]] || exit 1; cat "${F}/menu-pick"; exit 0 ;;
    esac
done
exit 0
BODY
fake notify-send <<< 'exit 0'
fake wl-copy <<'BODY'
grep -q 'echo\.lock' <<< "$(ls -l "/proc/$$/fd")" && touch "${F}/wl-copy-holds-lock"
exit 0
BODY
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" F AEVORA_ECHO_WAIT=2 \
       AEVORA_ECHO_QUERY_TIMEOUT=1 AEVORA_ECHO_INSTALL_TIMEOUT=1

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
{ grep -q '^kdialog .*about 1 GB' "${LOG}" \
  && logged "pkexec ${WORK}/bin/waydroid init -c https://ota.waydro.id/system -v https://ota.waydro.id/vendor" \
  && [[ -e "${F}/initialised" ]]; }
result "not set up: explains the download, asks, then runs waydroid init with the download addresses through pkexec" $?
grep -q '^kdialog .*keeps running in the background.*Restarting the computer stops it' "${LOG}"
result "the first-run question says Android keeps running after ECHO closes" $?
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

# Not authorised (pkexec 127): an administrator is needed; this is not a cancel.
reset; echo yes > "${F}/answer-Set_up"; touch "${F}/pkexec-unauthorised"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q '^kdialog .*--error .*needs an administrator account' "${LOG}" \
    && ! grep -q 'cancelled' "${LOG}" && ! grep -q '^waydroid session' "${LOG}"; }
result "not authorised: says an administrator account is needed, not cancelled" $?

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
printf true > "${F}/prop-persist.waydroid.multi_windows"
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
# wl-copy stays in the background holding the clipboard: with the lock, every later click
# would only say "getting ready".
if [[ ! -e "${F}/wl-copy-holds-lock" && ! -e "${F}/launch-holds-lock" ]]; then ok=0; else ok=1; fi
result "neither wl-copy nor the opened app holds aevora-echo's lock" "${ok}"
: > "${LOG}"; bash "${SCRIPT}" "again" >/dev/null 2>&1
{ logged "waydroid app launch org.aevora.echo" && ! grep -q 'getting ready' "${LOG}"; }
result "the next click opens ECHO again" $?

# Waydroid stuck: every call has a time limit, the person is told, and the lock is let go.
lock_free() { flock -n "${WORK}/home/.local/state/aevora/echo.lock" true; }
hangs() {  # hangs DESCRIPTION MESSAGE: run with a stuck command; expect MESSAGE, quickly
    timeout 10 bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
    { [[ ${rc} -ne 0 && ${rc} -ne 124 ]] && grep -q "^kdialog .*--error .*$2.*echo\.log" "${LOG}" \
        && lock_free && ! grep -q '^waydroid app launch' "${LOG}"; }
    result "$1" $?
}
reset; touch "${F}/initialised" "${F}/status-hangs"
hangs "status stuck: says Android isn't answering, with the log" "isn't answering"
reset; touch "${F}/initialised" "${F}/list-hangs"
hangs "app list stuck: gives up in time and says Android didn't start" "didn't start"
reset; touch "${F}/initialised" "${F}/session" "${F}/install-hangs"; echo yes > "${F}/answer-Install"
touch "${WORK}/home/Downloads/Aevora ECHO.apk"
hangs "install stuck: gives up in time and says so" "didn't finish in time"

# Only an app called exactly ECHO or Aevora ECHO is taken for ECHO.
reset; touch "${F}/initialised" "${F}/session"; printf 'Echo Chamber|com.other.chamber\n' >> "${F}/apps"
echo no > "${F}/answer-Choose_file"
bash "${SCRIPT}" >/dev/null 2>&1
{ ! grep -q '^waydroid app launch' "${LOG}" && grep -q "^kdialog .*wasn't found" "${LOG}" && [[ ! -e "${CONF}" ]]; }
result "an app merely containing 'echo' in its name is not taken for ECHO" $?
reset; touch "${F}/initialised" "${F}/session"; printf 'aevora echo|org.aevora.echo\n' >> "${F}/apps"
bash "${SCRIPT}" >/dev/null 2>&1
logged "waydroid app launch org.aevora.echo"; result "an app called Aevora ECHO (any case) is ECHO" $?

# An install that adds several apps: the person picks ECHO, or nothing is opened.
reset; touch "${F}/initialised" "${F}/session"; echo yes > "${F}/answer-Install"
printf 'Aevora ECHO|org.aevora.echo\nHelper|org.aevora.helper\n' > "${F}/apk-installs"
touch "${WORK}/home/Downloads/Aevora ECHO.apk"; echo org.aevora.helper > "${F}/menu-pick"
bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q '^kdialog .*--menu .*org.aevora.echo org.aevora.echo org.aevora.helper org.aevora.helper' "${LOG}" \
    && logged "waydroid app launch org.aevora.helper" && grep -qx 'package=org.aevora.helper' "${CONF}"; }
result "several new apps: the person is asked which is ECHO" $?
rm -f "${F}/menu-pick" "${CONF}"; : > "${LOG}"; printf 'Settings|com.android.settings\n' > "${F}/apps"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && ! grep -q '^waydroid app launch' "${LOG}" && [[ ! -e "${CONF}" ]]; }
result "several new apps and no choice: opens and remembers nothing" $?

# A new app whose id is not an Android package id is never remembered or opened.
reset; touch "${F}/initialised" "${F}/session"; echo yes > "${F}/answer-Install"
printf 'Aevora ECHO|bad id;x\n' > "${F}/apk-installs"; touch "${WORK}/home/Downloads/Aevora ECHO.apk"
bash "${SCRIPT}" >/dev/null 2>&1
{ ! grep -q '^waydroid app launch' "${LOG}" && [[ ! -e "${CONF}" ]]; }
result "a package id that is not valid is refused" $?

# A remembered id that is not a package id is ignored.
reset; touch "${F}/initialised" "${F}/session"; printf 'Aevora ECHO|org.aevora.echo\n' >> "${F}/apps"
mkdir -p "$(dirname "${CONF}")"; echo "package=\$(touch pwned) x" > "${CONF}"
bash "${SCRIPT}" >/dev/null 2>&1
{ logged "waydroid app launch org.aevora.echo" && [[ ! -e pwned && ! -e "${WORK}/home/pwned" ]]; }
result "a damaged echo.conf is ignored" $?

# Machines that update into the image get no /var from it: Waydroid's folders come from tmpfiles.
ROOT="${HERE}/../.."
TMPF="${ROOT}/desktop/shell/runtime/systemd/aevora-waydroid.tmpfiles.conf"
ok=0
for d in /var/lib/lxc /var/lib/lxcfs /var/lib/waydroid; do
    grep -qE "^d ${d} 0755 root root - -$" "${TMPF}" || ok=1
done
grep -qF "put \"\${RUNTIME}/systemd/aevora-waydroid.tmpfiles.conf\" /usr/lib/tmpfiles.d/aevora-waydroid.conf" \
    "${ROOT}/desktop/image/build_files/build.sh" || ok=1
result "Waydroid's /var folders are created at boot on updated machines" "${ok}"

# Release two (Chuwi, 6 Dec): ECHO's own package, normal windows, its icon, ARM-only files.
# 11. Android apps open in their own windows: set once, and Android restarts once to apply it.
reset; touch "${F}/initialised" "${F}/session"
printf 'Aevora ECHO|org.aevora.echo\n' >> "${F}/apps"
mkdir -p "$(dirname "${CONF}")"; echo 'package=org.aevora.echo' > "${CONF}"
bash "${SCRIPT}" >/dev/null 2>&1
{ logged "waydroid prop set persist.waydroid.multi_windows true" && logged "waydroid session stop" \
  && logged "waydroid app launch org.aevora.echo" && [[ "$(cat "${F}/prop-persist.waydroid.multi_windows")" == true ]]; }
result "apps get their own windows: set once, Android restarted once" $?

# 12. A file that adds several apps, ECHO's own among them: no question, ECHO is picked.
reset; touch "${F}/initialised" "${F}/session"; echo yes > "${F}/answer-Install"
printf true > "${F}/prop-persist.waydroid.multi_windows"
printf 'Calculator|com.android.calculator2\nAevora ECHO|org.aevora.pocket\n' > "${F}/apk-installs"
touch "${WORK}/home/Downloads/Aevora ECHO.apk"
bash "${SCRIPT}" >/dev/null 2>&1
{ logged "waydroid app launch org.aevora.pocket" && ! grep -q -- '--menu' "${LOG}"; }
result "several new apps with org.aevora.pocket among them: picks ECHO without asking" $?

# 13. An ARM-only file and no translation layer: explains, asks, runs the helper as root, installs.
reset; touch "${F}/initialised" "${F}/session"; echo yes > "${F}/answer-Set_up"; echo yes > "${F}/answer-Install"
printf true > "${F}/prop-persist.waydroid.multi_windows"
mkdir -p "${WORK}/apk/lib/arm64-v8a"; : > "${WORK}/apk/lib/arm64-v8a/libecho.so"
(cd "${WORK}/apk" && rm -f "${WORK}/home/Downloads/Aevora ECHO.apk" && zip -qr "${WORK}/home/Downloads/Aevora ECHO.apk" lib)
# shellcheck disable=SC2016  # expands later, inside the fake helper
printf '#!/usr/bin/bash\necho "arm-helper" >> "${CALLS}"\nprintf libhoudini.so > "${F}/prop-ro.dalvik.vm.native.bridge"\n' > "${WORK}/bin/arm-helper"
chmod +x "${WORK}/bin/arm-helper"
AEVORA_ECHO_ARM_HELPER="${WORK}/bin/arm-helper" bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q '^kdialog .*phone processors (ARM)' "${LOG}" && logged "pkexec ${WORK}/bin/arm-helper" \
  && grep -q '^waydroid app install' "${LOG}" && logged "waydroid app launch org.aevora.echo"; }
result "ARM-only file without the translation layer: asks, sets it up as root, then installs" $?

# 14. The same file when the translation layer is already there: no question, no helper.
reset; touch "${F}/initialised" "${F}/session"; echo yes > "${F}/answer-Install"
printf true > "${F}/prop-persist.waydroid.multi_windows"; printf libhoudini.so > "${F}/prop-ro.dalvik.vm.native.bridge"
(cd "${WORK}/apk" && rm -f "${WORK}/home/Downloads/Aevora ECHO.apk" && zip -qr "${WORK}/home/Downloads/Aevora ECHO.apk" lib)
AEVORA_ECHO_ARM_HELPER="${WORK}/bin/arm-helper" bash "${SCRIPT}" >/dev/null 2>&1
{ ! grep -q 'phone processors (ARM)' "${LOG}" && ! grep -q '^arm-helper' "${LOG}" && logged "waydroid app launch org.aevora.echo"; }
result "ARM-only file with the translation layer present: installs without asking" $?

# 15. ECHO's own icon from Android replaces the Aevora A on the ECHO (Android) launcher.
# Release seven: that launcher is org.aevora.echo-android.desktop; org.aevora.echo.desktop is the
# native ECHO's (the dock's pin) and a copy of it here would hide the native one.
reset; touch "${F}/initialised" "${F}/session"
printf true > "${F}/prop-persist.waydroid.multi_windows"
printf 'Aevora ECHO|org.aevora.pocket\n' >> "${F}/apps"
mkdir -p "${WORK}/home/.local/share/waydroid/data/icons"; : > "${WORK}/home/.local/share/waydroid/data/icons/org.aevora.pocket.png"
printf '[Desktop Entry]\nName=ECHO (Android)\nIcon=aevora\nExec=aevora-echo\n' > "${WORK}/system-echo.desktop"
AEVORA_ECHO_DESKTOP="${WORK}/system-echo.desktop" bash "${SCRIPT}" >/dev/null 2>&1
{ grep -qxF "Icon=${WORK}/home/.local/share/waydroid/data/icons/org.aevora.pocket.png" \
      "${WORK}/home/.local/share/applications/org.aevora.echo-android.desktop" \
  && [[ ! -e "${WORK}/home/.local/share/applications/org.aevora.echo.desktop" ]]; }
result "ECHO's own icon goes on the ECHO (Android) launcher, never over the native ECHO's" $?

# 16. Already installed before Android had its icon: the next start, with nothing to install
# or set up, still puts the icon on.
mv "${WORK}/home/.local/share/applications/org.aevora.echo-android.desktop" "${WORK}/old-copy.desktop"
: > "${LOG}"
AEVORA_ECHO_DESKTOP="${WORK}/system-echo.desktop" bash "${SCRIPT}" >/dev/null 2>&1
{ ! grep -q -e '^waydroid app install' -e '^kdialog' "${LOG}" && logged "waydroid app launch org.aevora.pocket" \
  && grep -qxF "Icon=${WORK}/home/.local/share/waydroid/data/icons/org.aevora.pocket.png" \
      "${WORK}/home/.local/share/applications/org.aevora.echo-android.desktop"; }
result "an ECHO installed earlier gets its icon on a plain start" $?

echo "aevora-echo: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
