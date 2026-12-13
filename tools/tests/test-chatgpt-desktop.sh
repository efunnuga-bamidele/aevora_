#!/usr/bin/env bash
# Acceptance cases for novrin-chatgpt-desktop (OpenAI's ChatGPT app in an Ubuntu Distrobox),
# with stand-ins for distrobox, kdialog, notify-send and the host's curl. The .deb's signature
# check is the helper's own script, run for real (ar and gpg) on small signed test packages: the
# helper is copied with a test key in place of OpenAI's, since only OpenAI holds theirs.
# Usage: bash tools/tests/test-chatgpt-desktop.sh [path-to-novrin-chatgpt-desktop]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/novrin-chatgpt-desktop}"
LIBRARY="${SCRIPT%/*}/../lib/novrin/distrobox-app.sh"
SHIPPED_KEY="${HERE}/../../desktop/shell/runtime/keys/openai-codex-linux.asc"
WORK="$(mktemp -d)"
GH="${WORK}/gnupg"
trap 'gpgconf --homedir "${GH}" --kill all >/dev/null 2>&1; rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
for tool in ar gpg gpgconf; do
    command -v "${tool}" >/dev/null || { echo "test-chatgpt-desktop: ${tool} is needed" >&2; exit 2; }
done
mkdir -p "${WORK}/bin" "${WORK}/fake" "${WORK}/debs" "${GH}"; chmod 700 "${GH}"
LOG="${WORK}/calls.log"
F="${WORK}/fake"

# OpenAI's key, as shipped: one primary key, the one the helper pins.
PINNED="$(sed -n 's/^KEY_FINGERPRINT=\([0-9A-F]\{40\}\)$/\1/p' "${SCRIPT}")"
SHIPPED="$(gpg --homedir "${GH}" --batch --with-colons --show-keys "${SHIPPED_KEY}" 2>/dev/null \
    | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')"
if [[ -n "${PINNED}" && "${SHIPPED}" == "${PINNED}" ]]; then ok=0; else ok=1; fi
result "the shipped OpenAI key is one primary key with the helper's pinned fingerprint" "${ok}"

# Test keys: "ours" stands in for OpenAI's; "other" is anyone else's.
gen_key() {  # gen_key NAME: prints the fingerprint
    gpg --homedir "${GH}" --batch --pinentry-mode loopback --passphrase '' \
        --quick-gen-key "$1 <$1@example.invalid>" ed25519 sign never >/dev/null 2>&1
    gpg --homedir "${GH}" --batch --with-colons --list-keys "$1@example.invalid" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }'
}
OURS="$(gen_key ours)"; OTHER="$(gen_key other)"
[[ -n "${OURS}" && -n "${OTHER}" ]] || { echo "test-chatgpt-desktop: couldn't make test keys" >&2; exit 2; }
# The helper as installed (bin, lib, share), with the test key for OpenAI's.
T="${WORK}/usr"
mkdir -p "${T}/bin" "${T}/lib/novrin" "${T}/share/novrin/keys"
sed "s/^KEY_FINGERPRINT=.*/KEY_FINGERPRINT=${OURS}/" "${SCRIPT}" > "${T}/bin/novrin-chatgpt-desktop"
cp "${LIBRARY}" "${T}/lib/novrin/distrobox-app.sh"
gpg --homedir "${GH}" --batch --armor --export "${OURS}" > "${T}/share/novrin/keys/openai-codex-linux.asc"
HELPER="${T}/bin/novrin-chatgpt-desktop"

# Test packages: the members a .deb has, signed debsig-style (_gpgorigin) over the first three.
make_deb() {  # make_deb NAME SIGNER|none [tamper]
    local d="${WORK}/debs/$1.parts"
    mkdir -p "${d}"
    printf '2.0\n' > "${d}/debian-binary"
    printf 'control %s\n' "$1" > "${d}/control.tar.xz"
    printf 'data %s\n' "$1" > "${d}/data.tar.xz"
    if [[ "$2" != none ]]; then
        cat "${d}/debian-binary" "${d}/control.tar.xz" "${d}/data.tar.xz" \
            | gpg --homedir "${GH}" --batch --local-user "$2" --detach-sign -o "${d}/_gpgorigin" 2>/dev/null
    fi
    [[ "${3:-}" == tamper ]] && printf 'changed after signing\n' >> "${d}/data.tar.xz"
    local members=(debian-binary control.tar.xz data.tar.xz)
    [[ "$2" != none ]] && members+=(_gpgorigin)
    (cd "${d}" && ar rc "${WORK}/debs/$1.deb" "${members[@]}")
}
make_deb good "${OURS}"; make_deb other-signer "${OTHER}"; make_deb tampered "${OURS}" tamper; make_deb unsigned none

fake() {  # fake NAME < body: a stand-in that logs its arguments on one line, then runs the body
    { echo '#!/usr/bin/bash'; printf '%s\n' "line=\"$1 \$*\"; echo \"\${line//\$'\\n'/ }\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
DEB=/var/cache/novrin/chatgpt_amd64.deb
DEB_URL=https://persistent.oaistatic.com/codex-app-prod/linux/deb/latest/chatgpt_amd64.deb
KEY=/usr/share/keyrings/chatgpt-archive-keyring.gpg
REPO_LINE="/etc/apt/sources.list.d/chatgpt.sources /var/lib/chatgpt/repository.sources /etc/default/chatgpt"
# distrobox: the container's state lives in files under ${F}. ${F}/deb-source is the package
# OpenAI's server hands out; ${F}/deb is the download in the container; ${F}/files/ holds what
# the package's postinst writes; ${F}/fingerprint is the key it writes. ${F}/fail-<what> fails a step.
fake distrobox <<'BODY'
case "$1" in
    list)
        echo 'ID           | NAME                 | STATUS             | IMAGE'
        [[ -e "${F}/old-box" ]] && echo "0a1b2c3d4e5f | $(cat "${F}/old-box") | Up 1 minute | docker.io/library/ubuntu:24.04"
        [[ -e "${F}/box" ]] && echo "c6cd044b4c69 | $(cat "${F}/box") | Up 1 minute | docker.io/library/ubuntu:24.04"
        exit 0 ;;
    create) echo "$5" > "${F}/box"; exit 0 ;;
    enter) ;;
    *) exit 1 ;;
esac
[[ "$2 $4" == "--name --" && -e "${F}/box" ]] || exit 1
shift 4
# The signature check: the helper's script, run for real on the download.
if [[ "$1 $2 $4 $5" == "sh -c sh ${DEB}" ]]; then
    [[ -e "${F}/deb" ]] || exit 1
    exec sh -c "$3" sh "${F}/deb" "$6" "$7"
fi
case "$*" in
    "sudo env DEBIAN_FRONTEND=noninteractive dpkg --configure -a "*) exit 0 ;;
    "sudo apt-get update") exit 0 ;;
    "sudo env DEBIAN_FRONTEND=noninteractive apt-get -y "*" install curl gnupg ca-certificates") exit 0 ;;
    "sudo env DEBIAN_FRONTEND=noninteractive apt-get -y "*" install --no-install-recommends binutils") exit 0 ;;
    "sudo curl --proto =https --proto-redir =https --create-dirs -fsSLo ${DEB} ${DEB_URL}")
        [[ -e "${F}/fail-curl" ]] && { echo partial > "${F}/deb"; exit 22; }
        cp "$(cat "${F}/deb-source")" "${F}/deb"; exit 0 ;;
    "sudo rm -f ${DEB}") rm -f "${F}/deb"; exit 0 ;;
    "sudo env DEBIAN_FRONTEND=noninteractive apt-get -y "*" install --no-install-recommends --reinstall ${DEB}")
        [[ -e "${F}/deb" ]] || exit 100
        echo 26.1 > "${F}/version"
        mkdir -p "${F}/files"; touch "${F}/files/key" "${F}/files/sources" "${F}/files/repository" "${F}/files/default"
        [[ -e "${F}/fail-install" ]] && exit 100   # after the package's setup wrote its key
        exit 0 ;;
    "sh -c "*" sh ${KEY} ${REPO_LINE}")   # the key check: is anything there?
        [[ -n "$(ls -A "${F}/files" 2>/dev/null)" ]] && exit 0; exit 3 ;;
    "sh -c "*" sh ${KEY}")
        [[ -e "${F}/fail-listing" ]] && exit 1   # the container can't run the key listing
        [[ -e "${F}/files/key" ]] || exit 2
        printf 'pub:-:4096:1:4A3B4A566C4660E4:1785898069:::-:::scSC::::::23::0:\nfpr:::::::::%s:\n' "$(cat "${F}/fingerprint")"
        printf 'uid:-::::1785898069::5942EC02DAD1EF8D8118529BB2EBAE73A812B8E3::Codex Linux Repository::::::::::0:\n'
        exit 0 ;;
    "sudo rm -f ${KEY} ${REPO_LINE}")
        rm -f "${F}/files/key" "${F}/files/sources" "${F}/files/repository" "${F}/files/default"; exit 0 ;;
    "sudo env DEBIAN_FRONTEND=noninteractive apt-get -y "*" upgrade --with-new-pkgs")
        # an update: a new version, and the package writes its key again (maybe another one)
        [[ -e "${F}/new-version" ]] && mv "${F}/new-version" "${F}/version"
        [[ -e "${F}/new-fingerprint" ]] && mv "${F}/new-fingerprint" "${F}/fingerprint"
        touch "${F}/upgraded"; [[ -e "${F}/fail-upgrade" ]] && exit 100; exit 0 ;;
    "dpkg-query -W -f=\${Version} chatgpt") cat "${F}/version" 2>/dev/null ;;
    "distrobox-export --app /usr/share/applications/chatgpt.desktop --export-label none")
        mkdir -p "${HOME}/.local/share/applications"
        printf '[Desktop Entry]\nName=ChatGPT\nStartupWMClass=chatgpt\nExec=/usr/bin/distrobox-enter -n %s -- chatgpt %%U\nMimeType=%s\n' "$(cat "${F}/box")" \
            'x-scheme-handler/codex;x-scheme-handler/http;x-scheme-handler/https;text/csv;application/vnd.ms-excel;' \
            > "${HOME}/.local/share/applications/$(cat "${F}/box")-chatgpt.desktop"
        exit 0 ;;
    "chatgpt"*)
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
fake update-desktop-database <<< 'exit 0'
fake curl <<< 'exit 0'   # on the host: OpenAI's server is reachable
NOVRIN_COMPAT_DIR="${HERE}/../../desktop/shell/runtime/compat"
OLD_BOX="$(grep -v '^#' "${NOVRIN_COMPAT_DIR}/distrobox-old-prefix" | head -1)chatgpt"
export NOVRIN_COMPAT_DIR
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" F DEB DEB_URL KEY REPO_LINE
STATE="${WORK}/home/.local/state/novrin"
EXPORTED="${WORK}/home/.local/share/applications/novrin-chatgpt-chatgpt.desktop"

reset() {  # a fresh person, no container, on a Novrin image with the ChatGPT launcher
    rm -rf "${WORK:?}/home" "${F:?}" "${WORK:?}/data"; mkdir -p "${WORK}/home" "${F}" "${WORK}/data/applications"
    echo "${OURS}" > "${F}/fingerprint"
    echo "${WORK}/debs/good.deb" > "${F}/deb-source"
    printf '[Desktop Entry]\nName=ChatGPT\n' > "${WORK}/data/applications/org.novrin.chatgpt-desktop.desktop"
    export HOME="${WORK}/home" XDG_DATA_DIRS="${WORK}/data"
    unset XDG_STATE_HOME DISTROBOX_HOST_HOME NOVRIN_CHATGPT_BOX
    : > "${LOG}"
}
line_of() { grep -nF -- "$1" "${LOG}" | head -1 | cut -d: -f1; }
in_order() {  # in_order TEXT...: each TEXT first appears after the one before it
    local prev=0 n
    for t in "$@"; do
        n="$(line_of "${t}")"
        [[ -n "${n}" && "${n}" -gt "${prev}" ]] || return 1
        prev="${n}"
    done
}
repository_gone() { [[ -z "$(ls -A "${F}/files" 2>/dev/null)" ]]; }
E="distrobox enter --name novrin-chatgpt --"
APT="sudo env DEBIAN_FRONTEND=noninteractive apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"
INSTALL="${E} ${APT} install --no-install-recommends --reinstall ${DEB}"
set_up_already() {  # a person who set ChatGPT up earlier today
    echo novrin-chatgpt > "${F}/box"; echo 26.1 > "${F}/version"
    mkdir -p "${F}/files"; touch "${F}/files/key" "${F}/files/sources" "${F}/files/repository" "${F}/files/default"
    mkdir -p "${STATE}"; echo novrin-chatgpt > "${STATE}/chatgpt-desktop.ready"; date +%s > "${STATE}/chatgpt-desktop.checked"
    mkdir -p "$(dirname "${EXPORTED}")"; printf '[Desktop Entry]\nNoDisplay=true\nName=ChatGPT\nMimeType=x-scheme-handler/codex;\n' > "${EXPORTED}"
}

# 1. First run: asks, saying the size, the container and where updates come from.
reset; echo no > "${F}/answer-Set_up"
bash "${HELPER}" >/dev/null 2>&1; rc=$?
q="$(grep '^kdialog .*--yesno' "${LOG}")"
{ grep -q 'about 700 MB' <<< "${q}" && grep -q 'Ubuntu container' <<< "${q}" && grep -q 'Updates come from OpenAI' <<< "${q}" \
    && [[ ${rc} -eq 0 ]] && ! grep -q -e '^distrobox create' -e '^distrobox enter' "${LOG}"; }
result "first run: asks (size, Ubuntu container, updates from OpenAI); declined: nothing happens" $?

# 2. Accepted: the setup order, with the signature checked before apt sees the file.
reset; echo yes > "${F}/answer-Set_up"
bash "${HELPER}" >/dev/null 2>&1; rc=$?
in_order "kdialog " "distrobox create" \
    "${E} sudo apt-get update" \
    "${E} ${APT} install curl gnupg ca-certificates" \
    "${E} ${APT} install --no-install-recommends binutils" \
    "${E} sudo curl --proto =https --proto-redir =https --create-dirs -fsSLo ${DEB} ${DEB_URL}" \
    "${E} sh -c set -f" \
    "${INSTALL}" \
    "${E} sudo rm -f ${DEB}" \
    "${E} sh -c d=" \
    "${E} distrobox-export --app /usr/share/applications/chatgpt.desktop --export-label none" \
    "${E} chatgpt"
result "setup order: ask, create, apt, binutils, download, signature, install, delete .deb, key, export, open" $?
{ [[ ${rc} -eq 0 && "$(cat "${F}/launched" 2>/dev/null)" == chatgpt && ! -e "${F}/deb" ]] \
    && grep -q '^notify-send .*is ready' "${LOG}" && [[ -e "${STATE}/chatgpt-desktop.ready" ]]; }
result "good signature, right key: installed, the .deb deleted, ChatGPT opens" $?
grep -q -- "--homedir" <<< "$(grep -F "${E} sh -c set -f" "${LOG}")"
result "the signature is checked in a throwaway gpg home, not the person's ~/.gnupg" $?
{ grep -qx 'MimeType=x-scheme-handler/codex;' "${EXPORTED}" && [[ "$(grep -c '^MimeType=' "${EXPORTED}")" -eq 1 ]] \
    && grep -qx 'NoDisplay=true' "${EXPORTED}"; }
result "the exported entry handles codex:// links only, and is hidden behind Novrin's launcher" $?

! grep -q '^StartupWMClass=' "${EXPORTED}"
result "the hidden export drops StartupWMClass, so windows group under Novrin's ChatGPT tile" $?
grep -qx 'StartupWMClass=ChatGPT' "${HERE}/../../desktop/shell/runtime/applications/org.novrin.chatgpt-desktop.desktop"
result "Novrin's ChatGPT launcher names the window class" $?

# 3. Second run: opens straight away, passing the link on.
: > "${LOG}"; rm -f "${F}/launched"
bash "${HELPER}" "codex://login/callback" >/dev/null 2>&1
{ grep -qxF "${E} chatgpt codex://login/callback" "${LOG}" && ! grep -q -e '^kdialog' -e 'apt-get' "${LOG}"; }
result "second run: opens directly with its arguments, no questions" $?

# 4. A bad or missing signature: the download is deleted and nothing is installed.
refused() {  # refused DESCRIPTION PACKAGE
    reset; echo yes > "${F}/answer-Set_up"; echo "${WORK}/debs/$2.deb" > "${F}/deb-source"
    bash "${HELPER}" >/dev/null 2>&1; rc=$?
    { [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*isn't signed with OpenAI's known key.*chatgpt-desktop\.log" "${LOG}" \
        && ! grep -qF "${INSTALL}" "${LOG}" && [[ ! -e "${F}/deb" && ! -e "${F}/version" ]] && repository_gone \
        && [[ ! -e "${F}/launched" && ! -e "${STATE}/chatgpt-desktop.ready" ]]; }
    result "$1" $?
}
refused "signed by another key: refused, .deb deleted, nothing installed" other-signer
refused "changed after signing: refused, .deb deleted, nothing installed" tampered
refused "no signature: refused, .deb deleted, nothing installed" unsigned
# The key file in the image holding a second key: a .deb that key signed is still refused,
# since the signature must be by the pinned fingerprint, not by any key in the file.
SHIPPED_TEST_KEY="${T}/share/novrin/keys/openai-codex-linux.asc"
cp "${SHIPPED_TEST_KEY}" "${WORK}/one-key.asc"
gpg --homedir "${GH}" --batch --armor --export "${OURS}" "${OTHER}" > "${SHIPPED_TEST_KEY}"
refused "key file with a second key, .deb signed by that one: refused, .deb deleted, nothing installed" other-signer
mv "${WORK}/one-key.asc" "${SHIPPED_TEST_KEY}"

# 5. The key missing from the image: stops before downloading anything.
reset; echo yes > "${F}/answer-Set_up"; mv "${T}/share/novrin/keys/openai-codex-linux.asc" "${WORK}/key.away"
bash "${HELPER}" >/dev/null 2>&1; rc=$?
mv "${WORK}/key.away" "${T}/share/novrin/keys/openai-codex-linux.asc"
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*signing key isn't on this computer" "${LOG}" \
    && ! grep -q 'sudo curl' "${LOG}" && [[ ! -e "${F}/version" ]]; }
result "OpenAI's key missing from the image: says so, downloads and installs nothing" $?

# 6. The package installs a key that isn't the pinned one: all four files removed, setup stops.
reset; echo yes > "${F}/answer-Set_up"; echo 0000000000000000000000000000000000000000 > "${F}/fingerprint"
bash "${HELPER}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*isn't OpenAI's known key, so Novrin removed OpenAI's software source" "${LOG}" \
    && grep -qxF "${E} sudo rm -f ${KEY} ${REPO_LINE}" "${LOG}" && repository_gone \
    && [[ ! -e "${F}/launched" && ! -e "${STATE}/chatgpt-desktop.ready" ]]; }
result "unexpected key after install: key, sources, repository.sources and defaults removed; stops" $?

# 7. Updates: the key is checked again afterwards.
wait_for() { local i; for ((i = 0; i < 100; i++)); do [[ -e "$1" ]] && return 0; sleep 0.1; done; return 1; }
reset; set_up_already; echo 0 > "${STATE}/chatgpt-desktop.checked"; echo 26.2 > "${F}/new-version"
bash "${HELPER}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ [[ -e "${F}/launched" ]] && grep -q '^notify-send .*ChatGPT updated.*26\.2' "${LOG}" \
    && [[ "$(find "${F}/files" -type f | wc -l)" -eq 4 ]] && ! grep -qF "${E} sudo rm -f ${KEY}" "${LOG}"; }
result "update with the same key: says it updated, OpenAI's repository stays" $?
reset; set_up_already; echo 0 > "${STATE}/chatgpt-desktop.checked"; echo 26.2 > "${F}/new-version"
echo 1111111111111111111111111111111111111111 > "${F}/new-fingerprint"
bash "${HELPER}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ grep -qxF "${E} sudo rm -f ${KEY} ${REPO_LINE}" "${LOG}" && repository_gone \
    && grep -q '^notify-send .*ChatGPT updates stopped' "${LOG}" && ! grep -q '^notify-send .*ChatGPT updated' "${LOG}"; }
result "update brings another key: OpenAI's repository and key removed, and the person told" $?

# The key listing itself failing (the container, not the key) is not a wrong key: nothing is removed.
reset; set_up_already; echo 0 > "${STATE}/chatgpt-desktop.checked"; echo 26.2 > "${F}/new-version"
touch "${F}/fail-listing"
bash "${HELPER}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ ! grep -qF "${E} sudo rm -f ${KEY}" "${LOG}" && [[ "$(find "${F}/files" -type f | wc -l)" -eq 4 ]] \
    && grep -q "couldn't read the key" "${STATE}/chatgpt-desktop.log" && ! grep -q '^notify-send .*ChatGPT updates stopped' "${LOG}"; }
result "key listing fails: the failure is logged and OpenAI's repository stays" $?

# A download that stops part-way: the partial .deb is deleted before the problem is reported.
reset; echo yes > "${F}/answer-Set_up"; echo "${WORK}/debs/other-signer.deb" > "${F}/deb-source"; touch "${F}/fail-curl"
bash "${HELPER}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -q "^kdialog .*--error .*couldn't be downloaded" "${LOG}" && [[ ! -e "${F}/deb" ]]; }
result "download fails part-way: the partial .deb is deleted" $?

# The key is checked before every apt-get update and after every install or upgrade, whatever
# their outcome.
RM_REPO="${E} sudo rm -f ${KEY} ${REPO_LINE}"
before_update() {  # before_update: the repository was removed before the first apt-get update
    local rm_line upd_line
    rm_line="$(line_of "${RM_REPO}")"; upd_line="$(line_of "${E} sudo apt-get update")"
    [[ -n "${rm_line}" && ( -z "${upd_line}" || "${rm_line}" -lt "${upd_line}" ) ]]
}
BAD=2222222222222222222222222222222222222222
reset; echo yes > "${F}/answer-Set_up"; echo "${BAD}" > "${F}/fingerprint"; touch "${F}/fail-install"
bash "${HELPER}" >/dev/null 2>&1; rc=$?
{ [[ ${rc} -ne 0 ]] && grep -qxF "${RM_REPO}" "${LOG}" && repository_gone && in_order "${INSTALL}" "${RM_REPO}" \
    && grep -q "^kdialog .*--error .*isn't OpenAI's known key" "${LOG}"; }
result "install fails after the package wrote another key: OpenAI's repository removed all the same" $?
# A run that ended before the check (an older helper, a crash) left the bad key: the next run
# removes it before any apt-get update.
reset; echo yes > "${F}/answer-Set_up"; echo novrin-chatgpt > "${F}/box"; echo "${BAD}" > "${F}/fingerprint"
mkdir -p "${F}/files"; touch "${F}/files/key" "${F}/files/sources" "${F}/files/repository" "${F}/files/default"
touch "${F}/fail-install"
bash "${HELPER}" >/dev/null 2>&1
before_update
result "unfinished setup with another key in place: the repository is removed before apt-get update" $?
reset; set_up_already; echo 0 > "${STATE}/chatgpt-desktop.checked"; echo "${BAD}" > "${F}/fingerprint"
bash "${HELPER}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ before_update && grep -q '^notify-send .*ChatGPT updates stopped' "${LOG}"; }
result "set up, another key in place: the repository is removed before the background apt-get update" $?
reset; set_up_already; echo 0 > "${STATE}/chatgpt-desktop.checked"; echo "${BAD}" > "${F}/new-fingerprint"
touch "${F}/fail-upgrade"
bash "${HELPER}" >/dev/null 2>&1
wait_for "${F}/upgraded"; sleep 0.5
{ repository_gone && in_order "${E} ${APT} upgrade --with-new-pkgs" "${RM_REPO}" \
    && grep -q '^notify-send .*ChatGPT updates stopped' "${LOG}"; }
result "upgrade fails after the key changed: OpenAI's repository removed all the same" $?

# Containers made before the rename: the old one alone is kept (nothing set up again); with
# neither or both, the Novrin name is used; NOVRIN_CHATGPT_BOX still wins.
reset; set_up_already; mv "${F}/box" "${F}/old-box"; echo "${OLD_BOX}" > "${F}/box"; rm "${F}/old-box"
echo "${OLD_BOX}" > "${STATE}/chatgpt-desktop.ready"; mv "${EXPORTED}" "${EXPORTED%/*}/${OLD_BOX}-chatgpt.desktop"
bash "${HELPER}" >/dev/null 2>&1
{ grep -qxF "distrobox enter --name ${OLD_BOX} -- chatgpt" "${LOG}" && ! grep -q -e '^kdialog' -e '^distrobox create' "${LOG}" \
    && [[ ! -e "${EXPORTED}" ]]; }
result "old_box_kept: only the container from before the rename exists: it opens there, nothing set up again" $?
reset; echo yes > "${F}/answer-Set_up"
bash "${HELPER}" >/dev/null 2>&1
grep -q "^distrobox create --yes --no-entry --name novrin-chatgpt " "${LOG}" && grep -qxF "distrobox enter --name novrin-chatgpt -- chatgpt" "${LOG}"
result "new_box_when_neither: no container yet: novrin-chatgpt is created and opened" $?
reset; set_up_already; echo "${OLD_BOX}" > "${F}/old-box"
bash "${HELPER}" >/dev/null 2>&1
grep -qxF "distrobox enter --name novrin-chatgpt -- chatgpt" "${LOG}" && ! grep -qF "${OLD_BOX}" "${LOG}"
result "new_box_when_both: both containers exist: novrin-chatgpt is used" $?
reset; set_up_already; echo "${OLD_BOX}" > "${F}/old-box"; echo mine > "${F}/box"; echo mine > "${STATE}/chatgpt-desktop.ready"
NOVRIN_CHATGPT_BOX=mine bash "${HELPER}" >/dev/null 2>&1
grep -qxF "distrobox enter --name mine -- chatgpt" "${LOG}"
result "box_override_wins: NOVRIN_CHATGPT_BOX names the container, whatever else exists" $?

echo "novrin-chatgpt-desktop: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
