#!/usr/bin/env bash
# Acceptance cases for novrin-claude-desktop (Claude Desktop in an Ubuntu Distrobox), with
# stand-ins for distrobox, kdialog and notify-send.
# Usage: bash tools/tests/test-claude-desktop.sh [path-to-novrin-claude-desktop]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/novrin-claude-desktop}"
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
KEY=/usr/share/keyrings/claude-desktop-archive-keyring.asc
# distrobox: the container's state lives in files under ${F}. ${F}/fail-<what> makes a step fail;
# ${F}/fingerprint is the key gpg reports. Every call notes when it was handed the helper's lock:
# a started container keeps podman's monitor running, and the app outlives the helper.
fake distrobox <<'BODY'
grep -q 'claude-desktop\.lock' <<< "$(ls -l "/proc/$$/fd")" && echo "$*" >> "${F}/held-lock"
case "$1" in
    list)
        echo 'ID           | NAME                 | STATUS             | IMAGE'
        [[ -e "${F}/old-box" ]] && echo "0a1b2c3d4e5f | $(cat "${F}/old-box") | Up 1 minute | docker.io/library/ubuntu:24.04"
        [[ -e "${F}/box" ]] && echo "c6cd044b4c69 | $(cat "${F}/box") | Up 1 minute | $(cat "${F}/image" 2>/dev/null || echo docker.io/library/ubuntu:24.04)"
        # ${F}/other-rows: that many more containers after it (enough output to fill the pipe)
        for ((n = 0; n < $(cat "${F}/other-rows" 2>/dev/null || echo 0); n++)); do
            echo "000000000$n | other-container-number-$n | Exited (0) 2 days ago | registry.example.org/some/long/image/name:$n"
        done
        exit 0 ;;
    create)
        [[ -e "${F}/fail-create" ]] && exit 1
        echo "$5" > "${F}/box"; exit 0 ;;
    enter) ;;
    *) exit 1 ;;
esac
[[ "$2 $4" == "--name --" && -e "${F}/box" ]] || exit 1
shift 4
case "$*" in
    "sudo env DEBIAN_FRONTEND=noninteractive dpkg --configure -a --force-confdef --force-confold")
        [[ -e "${F}/fail-dpkg" ]] && exit 1
        echo dpkg >> "${F}/dpkg-repairs"
        # dpkg is broken until it has been repaired: apt-get update needs that first
        rm -f "${F}/dpkg-broken"; exit 0 ;;
    "sudo apt-get update")
        [[ -e "${F}/dpkg-broken" ]] && exit 100
        [[ -e "${F}/fail-apt" ]] && exit 100
        echo update >> "${F}/apt-updates"; exit 0 ;;
    "sudo env DEBIAN_FRONTEND=noninteractive apt-get -y "*" install curl gnupg ca-certificates") exit 0 ;;
    "sudo curl -fsSLo ${KEY}.new https://downloads.claude.ai/claude-desktop/key.asc")
        [[ -e "${F}/fail-curl" ]] && exit 22
        touch "${F}/key-new"; exit 0 ;;
    "sudo mv -f ${KEY}.new ${KEY}")
        [[ -e "${F}/key-new" ]] || exit 1
        mv "${F}/key-new" "${F}/key"; exit 0 ;;
    "sh -c "*gpg*" sh ${KEY}.new")
        [[ -e "${F}/key-new" ]] || exit 2
        # ${F}/gpg-output: what gpg reports for the file, when a case sets its own
        if [[ -e "${F}/gpg-output" ]]; then cat "${F}/gpg-output"; exit 0; fi
        printf 'pub:-:4096:1:BAA929FF1A7ECACE:1774907248:::-:::escESC::::::23::0:\nfpr:::::::::%s:\n' \
            "$(cat "${F}/fingerprint")"
        printf 'uid:-::::1774907248::CA::Anthropic Claude Code Release Signing <security@anthropic.com>:\n'
        printf 'sub:-:4096:1:0123456789ABCDEF:1774907248::::::e::::::23:\nfpr:::::::::00000000000000000000000000000000DEADBEEF:\n'
        exit 0 ;;
    # the key check before apt-get update and after install or upgrade: is anything there?
    "sh -c "*" sh ${KEY} /etc/apt/sources.list.d/claude-desktop.list")
        [[ -e "${F}/key" || -e "${F}/repo" ]] && exit 0; exit 3 ;;
    "sh -c "*gpg*" sh ${KEY}")   # the installed key: ${F}/key-fingerprint, else ${F}/fingerprint
        [[ -e "${F}/key" ]] || exit 2
        printf 'pub:-:4096:1:BAA929FF1A7ECACE:1774907248:::-:::escESC::::::23::0:\nfpr:::::::::%s:\n' \
            "$(cat "${F}/key-fingerprint" 2>/dev/null || cat "${F}/fingerprint")"
        exit 0 ;;
    "sudo rm -f ${KEY} /etc/apt/sources.list.d/claude-desktop.list")
        rm -f "${F}/key" "${F}/repo"; exit 0 ;;
    "sudo rm -f ${KEY}.new ${KEY} /etc/apt/sources.list.d/claude-desktop.list")
        [[ -e "${F}/fail-rm" ]] && exit 1
        rm -f "${F}/key-new" "${F}/key" "${F}/repo"; exit 0 ;;
    "sudo sh -c "*" sh deb "*" /etc/apt/sources.list.d/claude-desktop.list")
        printf '%s\n' "$6" > "${F}/repo"; exit 0 ;;
    "sudo env DEBIAN_FRONTEND=noninteractive apt-get -y "*" install --no-install-recommends claude-desktop "*)
        [[ -e "${F}/fail-install" || ! -e "${F}/repo" || ! -e "${F}/key" ]] && exit 100
        echo 1.0 > "${F}/version"; exit 0 ;;
    "sudo env DEBIAN_FRONTEND=noninteractive apt-get -y "*" upgrade --with-new-pkgs")
        [[ -e "${F}/new-version" ]] && mv "${F}/new-version" "${F}/version"
        [[ -e "${F}/new-key-fingerprint" ]] && mv "${F}/new-key-fingerprint" "${F}/key-fingerprint"
        touch "${F}/upgraded"; [[ -e "${F}/fail-upgrade" ]] && exit 100; exit 0 ;;
    "dpkg-query -W -f=\${Version} claude-desktop") cat "${F}/version" 2>/dev/null ;;
    "distrobox-export --app /usr/share/applications/com.anthropic.Claude.desktop --export-label none")
        [[ -e "${F}/fail-export" ]] && exit 127
        mkdir -p "${HOME}/.local/share/applications"
        printf '[Desktop Entry]\nName=Claude\nStartupWMClass=com.anthropic.Claude\nExec=/usr/bin/distrobox-enter -n %s -- claude-desktop %%U\n' "$(cat "${F}/box")" \
            > "${HOME}/.local/share/applications/$(cat "${F}/box")-com.anthropic.Claude.desktop"
        exit 0 ;;
    "claude-desktop"*)
        [[ -e "${F}/version" ]] || exit 127
        echo "$*" > "${F}/launched"; exit 0 ;;
    *) exit 1 ;;
esac
BODY
# kdialog: a yes/no answer comes from ${F}/answer-<yes label> (yes or no; no when missing).
fake kdialog <<'BODY'
args=("$@"); label=""
for ((i = 0; i < ${#args[@]}; i++)); do [[ "${args[i]}" == --yes-label ]] && label="${args[i+1]}"; done
for a in "$@"; do
    [[ "${a}" == --yesno ]] && { [[ "$(cat "${F}/answer-${label// /_}" 2>/dev/null)" == yes ]]; exit; }
done
exit 0
BODY
fake notify-send <<< 'exit 0'
# curl on the host: ${F}/offline means no internet connection.
fake curl <<'BODY'
[[ -e "${F}/offline" ]] && exit 6
exit 0
BODY
NOVRIN_COMPAT_DIR="${HERE}/../../desktop/shell/runtime/compat"
OLD_BOX="$(grep -v '^#' "${NOVRIN_COMPAT_DIR}/distrobox-old-prefix" | head -1)claude"
export NOVRIN_COMPAT_DIR
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" F KEY
STATE="${WORK}/home/.local/state/novrin"
EXPORTED="${WORK}/home/.local/share/applications/novrin-claude-com.anthropic.Claude.desktop"
NOVRIN_LAUNCHER="${WORK}/data/applications/org.novrin.claude-desktop.desktop"

reset() {  # a fresh person, no container, on a Novrin image with the Claude Desktop launcher
    rm -rf "${WORK:?}/home" "${F:?}" "${WORK:?}/data"; mkdir -p "${WORK}/home" "${F}" "${WORK}/data/applications"
    echo 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE > "${F}/fingerprint"
    printf '[Desktop Entry]\nName=Claude Desktop\n' > "${NOVRIN_LAUNCHER}"
    export HOME="${WORK}/home" XDG_DATA_DIRS="${WORK}/data"
    unset XDG_STATE_HOME DISTROBOX_HOST_HOME NOVRIN_CLAUDE_BOX
    : > "${LOG}"
}
logged() { grep -qxF -- "$1" "${LOG}"; }
line_of() { grep -nF -- "$1" "${LOG}" | head -1 | cut -d: -f1; }
in_order() {  # in_order TEXT...: each TEXT first appears after the one before it
    local prev=0 n
    for t in "$@"; do
        n="$(line_of "${t}")"
        [[ -n "${n}" && "${n}" -gt "${prev}" ]] || return 1
        prev="${n}"
    done
}
IMAGE="docker.io/library/ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391"
E="distrobox enter --name novrin-claude --"
DPKG="sudo env DEBIAN_FRONTEND=noninteractive dpkg --configure -a --force-confdef --force-confold"
APT="sudo env DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
set_up_already() {  # a person who set Claude Desktop up earlier today
    echo novrin-claude > "${F}/box"; echo 1.0 > "${F}/version"; touch "${F}/key" "${F}/repo"
    mkdir -p "${STATE}"; echo novrin-claude > "${STATE}/claude-desktop.ready"; date +%s > "${STATE}/claude-desktop.checked"
    mkdir -p "$(dirname "${EXPORTED}")"; printf '[Desktop Entry]\nNoDisplay=true\nName=Claude\n' > "${EXPORTED}"
}

# 1. First run: the question explains the download, the container and where updates come from.
reset; echo no > "${F}/answer-Set_up"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
q="$(grep '^kdialog .*--yesno' "${LOG}")"
{ grep -q 'about 500 MB' <<< "${q}" && grep -q 'Ubuntu container' <<< "${q}" && grep -q 'Updates come from Anthropic' <<< "${q}"; }
result "first run: asks, saying the size, the Ubuntu container and that updates come from Anthropic" $?
{ [[ ${rc} -eq 0 ]] && ! grep -q -e '^distrobox create' -e '^distrobox enter' "${LOG}" && [[ ! -e "${F}/box" ]]; }
result "declined: nothing is created, installed or opened" $?

# 2. Accepted: the container, Anthropic's repository as documented, export, then open.
reset; echo yes > "${F}/answer-Set_up"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -eq 0 ]] && logged "distrobox create --yes --no-entry --name novrin-claude --image ${IMAGE}"; }
result "accepted: creates novrin-claude from the Ubuntu 24.04 image, pinned by digest" $?
grep -q -- '--image docker.io/library/ubuntu:24.04@sha256:[0-9a-f]\{64\}$' <<< "$(grep '^distrobox create' "${LOG}")"
result "the image is pinned by a sha256 digest" $?
in_order "kdialog " "distrobox create" \
    "${E} ${DPKG}" \
    "${E} sudo apt-get update" \
    "${E} ${APT} install curl gnupg ca-certificates" \
    "${E} sudo curl -fsSLo ${KEY}.new https://downloads.claude.ai/claude-desktop/key.asc" \
    "${E} sh -c d=" \
    "${E} sudo mv -f ${KEY}.new ${KEY}" \
    "${E} sudo sh -c " \
    "${E} ${APT} install --no-install-recommends claude-desktop " \
    "${E} distrobox-export --app /usr/share/applications/com.anthropic.Claude.desktop --export-label none" \
    "${E} claude-desktop"
result "asks first, then: create, apt update, curl/gnupg, key, check, repository, install, export, open" $?
if [[ "$(grep -c -xF "${E} sudo apt-get update" "${LOG}")" -eq 2 && \
   "$(line_of "${E} sudo sh -c ")" -lt "$(grep -nxF "${E} sudo apt-get update" "${LOG}" | tail -1 | cut -d: -f1)" ]]; then ok=0; else ok=1; fi
result "apt update runs again after the repository is added, before the install" "${ok}"
if [[ "$(cat "${F}/repo" 2>/dev/null)" == "deb [arch=amd64,arm64 signed-by=${KEY}] https://downloads.claude.ai/claude-desktop/apt/stable stable main" ]]; then ok=0; else ok=1; fi
result "the repository line is exactly Anthropic's, signed-by their key (never trusted=yes)" "${ok}"
grep -q -- '--homedir' <<< "$(grep -F "${E} sh -c " "${LOG}")"
result "the key is checked with a throwaway gpg home, not the person's ~/.gnupg" $?
{ grep -qx 'NoDisplay=true' "${EXPORTED}" && [[ "$(sed -n 1p "${EXPORTED}")" == '[Desktop Entry]' ]]; }
result "the exported entry is hidden from the menu (one Claude Desktop entry)" $?
{ [[ "$(cat "${F}/launched" 2>/dev/null)" == claude-desktop ]] && grep -q '^notify-send .*is ready' "${LOG}"; }
result "after setup Claude Desktop opens, with a ready notification" $?
if [[ ! -s "${F}/held-lock" && ! -e "${F}/upgraded" ]]; then ok=0; else ok=1; fi
result "no container command holds the lock; no update check straight after installing" "${ok}"

# R7-1: the hidden export must not claim the window either (it made the vendor's orange logo a
# second dock icon); Novrin's launcher names the window class instead.
! grep -q '^StartupWMClass=' "${EXPORTED}"
result "the hidden export drops StartupWMClass, so windows group under Novrin's tile" $?
grep -qx 'StartupWMClass=com.anthropic.Claude' "${HERE}/../../desktop/shell/runtime/applications/org.novrin.claude-desktop.desktop"
result "Novrin's Claude Desktop launcher claims the window class com.anthropic.Claude" $?

# 3. Second run: opens straight away.
: > "${LOG}"; rm -f "${F}/launched"
bash "${SCRIPT}" "claude://code/new" >/dev/null 2>&1
{ logged "${E} claude-desktop claude://code/new" && ! grep -q -e '^kdialog' -e '^distrobox create' -e 'apt-get' "${LOG}"; }
result "second run: opens directly, passing its arguments on, no questions" $?

# Lock: the app outlives the helper, so it must not hold the lock; the next click opens it.
reset; set_up_already
bash "${SCRIPT}" >/dev/null 2>&1
{ [[ -e "${F}/launched" ]] && ! grep -q 'claude-desktop' "${F}/held-lock" 2>/dev/null; }
result "the opened app does not hold novrin-claude-desktop's lock" $?
mkdir -p "${STATE}"; : > "${LOG}"
flock "${STATE}/claude-desktop.lock" bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q '^notify-send .*getting ready' "${LOG}" && ! grep -q -e '^kdialog' -e '^distrobox' "${LOG}"; }
result "a click while setup is running says so and starts nothing" $?

# Failures: a clear message, the log named, nothing opened, setup not marked done.
failing() {  # failing DESCRIPTION FLAG MESSAGE
    reset; echo yes > "${F}/answer-Set_up"; touch "${F}/$2"
    bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
    { [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*$3.*claude-desktop\.log" "${LOG}" \
        && [[ ! -e "${F}/launched" && ! -e "${STATE}/claude-desktop.ready" ]]; }
    result "$1" $?
}
failing "container not created: says so" fail-create "container for Claude Desktop couldn't be created"
failing "no Ubuntu sources: says to check the internet" fail-apt "Check the internet connection"
failing "key download fails: says so" fail-curl "signing key couldn't be downloaded"
failing "install fails: says so" fail-install "couldn't be installed from Anthropic's software source"
failing "export fails: says so" fail-export "couldn't be added to the app menu"

reset; echo yes > "${F}/answer-Set_up"; echo 0000000000000000000000000000000000000000 > "${F}/fingerprint"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*not Anthropic's signing key" "${LOG}" && [[ ! -e "${F}/key" ]] \
    && [[ ! -e "${F}/key-new" ]] && [[ ! -e "${F}/repo" ]] && ! grep -q 'install --no-install-recommends' "${LOG}"; }
result "wrong key fingerprint: removed, no repository, nothing installed" $?
grep -qxF "${E} sudo rm -f ${KEY}.new ${KEY} /etc/apt/sources.list.d/claude-desktop.list" "${LOG}"
result "rejected key: the download, any earlier key and the repository list are all removed" $?
! grep -qxF "${E} sudo mv -f ${KEY}.new ${KEY}" "${LOG}"
result "rejected key: never moved into place" $?

# A rejected key whose cleanup fails: the person is still told, and the failure is in the log.
reset; echo yes > "${F}/answer-Set_up"; echo 0000000000000000000000000000000000000000 > "${F}/fingerprint"; touch "${F}/fail-rm"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*not Anthropic's signing key" "${LOG}" \
    && grep -q "couldn't remove the rejected key" "${STATE}/claude-desktop.log"; }
result "rejected key, cleanup fails: still stops with the message, and logs the cleanup failure" $?

# The key check must see the whole file: Anthropic's fingerprint is not enough on its own.
ANTHROPIC=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
OTHER=1111111111111111111111111111111111111111
rejected_key() {  # rejected_key DESCRIPTION: gpg's report is in ${F}/gpg-output
    local d="$1"
    bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
    { [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*not Anthropic's signing key" "${LOG}" \
        && [[ ! -e "${F}/key" && ! -e "${F}/repo" ]] && ! grep -q 'install --no-install-recommends' "${LOG}"; }
    result "${d}" $?
}
reset; echo yes > "${F}/answer-Set_up"
printf 'pub:-:4096:1:BAA929FF1A7ECACE:1774907248:::-:::escESC::::::23::0:\nfpr:::::::::%s:\n' "${ANTHROPIC}" > "${F}/gpg-output"
printf 'pub:-:4096:1:1111111111111111:1774907248:::-:::escESC::::::23::0:\nfpr:::::::::%s:\n' "${OTHER}" >> "${F}/gpg-output"
rejected_key "key file with Anthropic's key and another primary key: rejected"
reset; echo yes > "${F}/answer-Set_up"
printf 'pub:-:4096:1:1111111111111111:1774907248:::-:::escESC::::::23::0:\nfpr:::::::::%s:\n' "${OTHER}" > "${F}/gpg-output"
printf 'sub:-:4096:1:BAA929FF1A7ECACE:1774907248::::::e::::::23:\nfpr:::::::::%s:\n' "${ANTHROPIC}" >> "${F}/gpg-output"
rejected_key "Anthropic's fingerprint only as a subkey of another key: rejected"

reset; echo yes > "${F}/answer-Set_up"
mkdir -p "${WORK}/minbin"
for c in bash env cat date mkdir flock awk grep sed rm mv touch; do ln -sf "$(command -v "${c}")" "${WORK}/minbin/${c}"; done
ln -sf "${WORK}/bin/kdialog" "${WORK}/minbin/kdialog"; ln -sf "${WORK}/bin/notify-send" "${WORK}/minbin/notify-send"
PATH="${WORK}/minbin" "${WORK}/minbin/bash" "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*needs Distrobox" "${LOG}"; }
result "no Distrobox: says so" $?

# Interrupted setup (container there, not finished): asks again and carries on without re-creating.
reset; echo novrin-claude > "${F}/box"; echo yes > "${F}/answer-Set_up"
bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q '^kdialog .*--yesno' "${LOG}" && ! grep -q '^distrobox create' "${LOG}" && [[ -e "${F}/launched" ]]; }
result "unfinished setup: asks, then finishes it in the existing container" $?

# Container removed by hand after setup: asks again instead of failing to open.
reset; set_up_already; rm -f "${F}/box"; echo no > "${F}/answer-Set_up"
bash "${SCRIPT}" >/dev/null 2>&1
{ grep -q '^kdialog .*--yesno' "${LOG}" && [[ ! -e "${F}/launched" ]]; }
result "container removed: asks to set up again" $?

# No internet: says so plainly, before creating or changing anything.
reset; echo yes > "${F}/answer-Set_up"; touch "${F}/offline"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*needs an internet connection" "${LOG}" \
    && ! grep -q -e '^distrobox create' -e '^distrobox enter' "${LOG}" && [[ ! -e "${F}/box" ]] \
    && [[ ! -e "${STATE}/claude-desktop.ready" ]]; }
result "no internet: says so, creates and installs nothing" $?
# ...and once the connection is back, the same click sets it up.
rm -f "${F}/offline"; : > "${LOG}"
bash "${SCRIPT}" >/dev/null 2>&1
if [[ -e "${F}/launched" && -e "${STATE}/claude-desktop.ready" ]]; then ok=0; else ok=1; fi
result "back online: the next click sets it up and opens it" "${ok}"

# A container of the same name that isn't the Ubuntu one: left alone, and the person is told.
reset; echo yes > "${F}/answer-Set_up"; echo novrin-claude > "${F}/box"
echo registry.fedoraproject.org/fedora-toolbox:45 > "${F}/image"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*already a container called novrin-claude.*fedora-toolbox" "${LOG}" \
    && ! grep -q -e '^kdialog .*--yesno' -e '^distrobox enter' -e '^distrobox create' "${LOG}"; }
result "existing container from another image: left alone, says so" $?

# Without Novrin's launcher on the host (an older image), the export is the menu entry: shown.
reset; echo yes > "${F}/answer-Set_up"; rm -f "${NOVRIN_LAUNCHER}"
bash "${SCRIPT}" >/dev/null 2>&1
{ [[ -e "${F}/launched" && -f "${EXPORTED}" ]] && ! grep -q '^NoDisplay=true' "${EXPORTED}"; }
result "no Novrin launcher: the exported entry stays visible" $?
# The image later brings Novrin's launcher: the next open hides the export, so one entry shows.
printf '[Desktop Entry]\nName=Claude Desktop\n' > "${NOVRIN_LAUNCHER}"; rm -f "${F}/launched"
bash "${SCRIPT}" >/dev/null 2>&1
if [[ -e "${F}/launched" && "$(grep -c '^NoDisplay=true' "${EXPORTED}")" -eq 1 ]]; then ok=0; else ok=1; fi
result "Novrin launcher installed later: the next open hides the export" "${ok}"
bash "${SCRIPT}" >/dev/null 2>&1
[[ "$(grep -c '^NoDisplay' "${EXPORTED}")" -eq 1 ]]
result "opening again leaves the hidden export as it is" $?

# An export made before this fix (hidden, but still claiming the window) is repaired at the next open.
reset; set_up_already
printf '[Desktop Entry]\nNoDisplay=true\nName=Claude\nStartupWMClass=com.anthropic.Claude\n' > "${EXPORTED}"
bash "${SCRIPT}" >/dev/null 2>&1
{ [[ -e "${F}/launched" ]] && ! grep -q '^StartupWMClass' "${EXPORTED}" && grep -qx 'NoDisplay=true' "${EXPORTED}"; }
result "an earlier hidden export that still names the window class is repaired on the next open" $?
# Without Novrin's launcher the export is the only entry: it keeps its window class.
reset; set_up_already; rm -f "${NOVRIN_LAUNCHER}"
printf '[Desktop Entry]\nName=Claude\nStartupWMClass=com.anthropic.Claude\n' > "${EXPORTED}"
bash "${SCRIPT}" >/dev/null 2>&1
grep -qx 'StartupWMClass=com.anthropic.Claude' "${EXPORTED}"
result "no Novrin launcher: the visible export keeps its StartupWMClass" $?

# Exported entry removed after setup (it carries the claude:// sign-in handler): exported again.
reset; set_up_already; rm -f "${EXPORTED}"
bash "${SCRIPT}" >/dev/null 2>&1
{ [[ -e "${F}/launched" ]] && grep -qx 'NoDisplay=true' "${EXPORTED}" \
    && ! grep -q -e '^kdialog' -e 'apt-get' "${LOG}"; }
result "export removed: exported again (hidden), then opens, no questions" $?

# Updates: at most once a day, in the background, a notification when Claude Desktop changed.
wait_for() { local i; for ((i = 0; i < 100; i++)); do [[ -e "$1" ]] && return 0; sleep 0.1; done; return 1; }
reset; set_up_already; echo 0 > "${STATE}/claude-desktop.checked"; echo 1.1 > "${F}/new-version"
bash "${SCRIPT}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ [[ -e "${F}/launched" ]] && grep -q '^notify-send .*Claude Desktop updated.*1\.1' "${LOG}" \
    && ! grep -q 'upgrade' "${F}/held-lock" 2>/dev/null; }
result "update due: upgrades in the container in the background and says when it updated" $?
grep -q 'checking for updates' "${STATE}/claude-desktop.log"; ok=$?
: > "${LOG}"; rm -f "${F}/upgraded"
bash "${SCRIPT}" >/dev/null 2>&1; sleep 0.5
{ [[ ${ok} -eq 0 ]] && [[ "$(grep -c 'checking for updates' "${STATE}/claude-desktop.log")" -eq 1 ]] \
    && [[ ! -e "${F}/upgraded" ]] && ! grep -q 'apt-get' "${LOG}"; }
result "checked today: no second update check" $?
reset; set_up_already; echo 0 > "${STATE}/claude-desktop.checked"
bash "${SCRIPT}" >/dev/null 2>&1
wait_for "${F}/upgraded"; ok=$?; sleep 0.5
{ [[ ${ok} -eq 0 ]] && ! grep -q '^notify-send .*updated' "${LOG}"; }
result "nothing new: the update ran, and there is no update notification" $?
# An interrupted dpkg is repaired before the background upgrade (apt-get update fails until then).
reset; set_up_already; echo 0 > "${STATE}/claude-desktop.checked"; touch "${F}/dpkg-broken"
bash "${SCRIPT}" >/dev/null 2>&1
wait_for "${F}/upgraded"; ok=$?; sleep 0.5
{ [[ ${ok} -eq 0 ]] && in_order "${E} ${DPKG}" "${E} sudo apt-get update" "${E} ${APT} upgrade --with-new-pkgs"; }
result "update: dpkg --configure -a runs first, so an interrupted dpkg doesn't block the upgrade" $?

# Interrupted dpkg during setup: repaired before apt-get update, which would fail otherwise.
reset; echo yes > "${F}/answer-Set_up"; echo novrin-claude > "${F}/box"; touch "${F}/dpkg-broken"
bash "${SCRIPT}" >/dev/null 2>&1
{ [[ -e "${F}/launched" ]] && in_order "${E} ${DPKG}" "${E} sudo apt-get update"; }
result "setup: dpkg --configure -a runs before the first apt-get update" $?

# Resume with other containers listed after ours: distrobox must not die of SIGPIPE.
reset; echo novrin-claude > "${F}/box"; echo yes > "${F}/answer-Set_up"; echo 3000 > "${F}/other-rows"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -eq 0 && -e "${F}/launched" ]] && grep -q '^kdialog .*--yesno' "${LOG}" && ! grep -q '^distrobox create' "${LOG}"; }
result "unfinished setup, many containers listed after ours: asks, finishes in the existing one" $?
reset; echo novrin-claude > "${F}/box"; echo yes > "${F}/answer-Set_up"; echo 3000 > "${F}/other-rows"
echo registry.fedoraproject.org/fedora-toolbox:45 > "${F}/image"
bash "${SCRIPT}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*already a container called novrin-claude.*fedora-toolbox" "${LOG}"; }
result "other image, many containers listed after ours: still told, not a silent exit" $?

# A container made earlier from the bare tag (or shown with the digest) is still ours.
for img in docker.io/library/ubuntu:24.04 "${IMAGE}" docker.io/library/ubuntu@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391; do
    reset; echo novrin-claude > "${F}/box"; echo yes > "${F}/answer-Set_up"; echo "${img}" > "${F}/image"
    bash "${SCRIPT}" >/dev/null 2>&1
    { grep -q '^kdialog .*--yesno' "${LOG}" && ! grep -q -e '^kdialog .*--error' -e '^distrobox create' "${LOG}" && [[ -e "${F}/launched" ]]; }
    result "existing container from ${img}: recognised as ours" $?
done

# The installed key is checked before every apt-get update and after every upgrade.
before_update() {  # before_update: the repository was removed before the first apt-get update
    local rm_line upd_line
    rm_line="$(line_of "${E} sudo rm -f ${KEY} /etc/apt/sources.list.d/claude-desktop.list")"
    upd_line="$(line_of "${E} sudo apt-get update")"
    [[ -n "${rm_line}" && ( -z "${upd_line}" || "${rm_line}" -lt "${upd_line}" ) && ! -e "${F}/repo" && ! -e "${F}/key" ]]
}
reset; set_up_already; echo 0 > "${STATE}/claude-desktop.checked"; echo "${OTHER}" > "${F}/key-fingerprint"
bash "${SCRIPT}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ before_update && grep -q '^notify-send .*Claude Desktop updates stopped' "${LOG}"; }
result "installed key changed: Anthropic's repository removed before apt-get update, and the person told" $?
reset; set_up_already; echo 0 > "${STATE}/claude-desktop.checked"; touch "${F}/fail-upgrade"
echo "${OTHER}" > "${F}/new-key-fingerprint"
bash "${SCRIPT}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ [[ ! -e "${F}/repo" && ! -e "${F}/key" ]] && grep -q '^notify-send .*Claude Desktop updates stopped' "${LOG}" \
    && in_order "${E} ${APT} upgrade --with-new-pkgs" "${E} sudo rm -f ${KEY} /etc/apt/sources.list.d/claude-desktop.list"; }
result "upgrade fails after the key changed: Anthropic's repository removed all the same" $?

# Containers made before the rename: the old one alone is kept (nothing set up again); with
# neither or both, the Novrin name is used; NOVRIN_CLAUDE_BOX still wins.
reset; set_up_already; mv "${F}/box" "${F}/old-box"; echo "${OLD_BOX}" > "${F}/box"; rm "${F}/old-box"
echo "${OLD_BOX}" > "${STATE}/claude-desktop.ready"; mv "${EXPORTED}" "${EXPORTED%/*}/${OLD_BOX}-com.anthropic.Claude.desktop"
bash "${SCRIPT}" >/dev/null 2>&1
{ grep -qxF "distrobox enter --name ${OLD_BOX} -- claude-desktop" "${LOG}" && ! grep -q -e '^kdialog' -e '^distrobox create' "${LOG}" \
    && [[ ! -e "${EXPORTED}" ]]; }
result "old_box_kept: only the container from before the rename exists: it opens there, nothing set up again" $?
reset; echo yes > "${F}/answer-Set_up"
bash "${SCRIPT}" >/dev/null 2>&1
grep -q "^distrobox create --yes --no-entry --name novrin-claude " "${LOG}" && grep -qxF "distrobox enter --name novrin-claude -- claude-desktop" "${LOG}"
result "new_box_when_neither: no container yet: novrin-claude is created and opened" $?
reset; set_up_already; echo "${OLD_BOX}" > "${F}/old-box"
bash "${SCRIPT}" >/dev/null 2>&1
grep -qxF "distrobox enter --name novrin-claude -- claude-desktop" "${LOG}" && ! grep -qF "${OLD_BOX}" "${LOG}"
result "new_box_when_both: both containers exist: novrin-claude is used" $?
reset; set_up_already; echo "${OLD_BOX}" > "${F}/old-box"; echo mine > "${F}/box"; echo mine > "${STATE}/claude-desktop.ready"
NOVRIN_CLAUDE_BOX=mine bash "${SCRIPT}" >/dev/null 2>&1
grep -qxF "distrobox enter --name mine -- claude-desktop" "${LOG}"
result "box_override_wins: NOVRIN_CLAUDE_BOX names the container, whatever else exists" $?

echo "novrin-claude-desktop: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
