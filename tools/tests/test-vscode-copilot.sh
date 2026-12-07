#!/usr/bin/env bash
# VS Code with GitHub Copilot. Runs aevora-vscode with stand-ins for flatpak, kdialog, Konsole,
# aevora-bundle, setsid and notify-send; checks its desktop entry, its tile, the first-start
# Flathub install and that build.sh installs and asserts each piece. Nothing is downloaded.
# Usage: bash tools/tests/test-vscode-copilot.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
VSC="${RT}/bin/aevora-vscode"
ENTRY="${RT}/applications/org.aevora.vscode.desktop"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
has() {  # has FILE EXACT-LINE
    grep -qxF -- "$2" "$1" 2>/dev/null
}
builds() {  # builds DESCRIPTION EXACT-LINE: build.sh contains this line
    has "${BUILD}" "$2"; result "$1" $?
}
BASH_BIN="$(command -v bash)"
CALLS="${WORK}/calls"
F="${WORK}/fake"
mkdir -p "${WORK}/bin" "${F}"
fake() {  # fake NAME < body: a stand-in that logs its arguments on one line, then runs the body
    { echo '#!/usr/bin/bash'; printf '%s\n' "line=\"$1 \$*\"; echo \"\${line//\$'\\n'/ }\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}

# --- Image pieces ---------------------------------------------------------------------
has "${ENTRY}" 'Name=VS Code' && has "${ENTRY}" 'Exec=aevora-vscode' && has "${ENTRY}" 'Icon=org.aevora.ai.vscode' \
    && grep -qE '^Categories=Development;' "${ENTRY}"
result "VS Code entry: its own helper, the Aevora tile, under Development" $?
tiles=0
for theme in Aevora AevoraDark; do
    [[ -s "${RT}/icons/${theme}/scalable/apps/org.aevora.ai.vscode.svg" ]] || tiles=1
done
grep -qF '"apps/org.aevora.ai.vscode.svg": lambda: letter_tile(' "${RT}/tools/make-icons.py" || tiles=1
result "VS Code tile is an Aevora letter tile in both icon themes (no Microsoft logo)" "${tiles}"
PRE="${RT}/flatpak/aevora-vscode.preinstall"
has "${PRE}" '[Flatpak Preinstall com.visualstudio.code]' && has "${PRE}" 'Branch=stable' && has "${PRE}" 'IsRuntime=false'
result "VS Code comes from Flathub on first start (flatpak preinstall, like the browser)" $?
has "${RT}/bundles/vscode.list" "com.visualstudio.code|VS Code: Microsoft's code editor, with GitHub Copilot"
result "the vscode bundle lists Flathub's VS Code, for installing it before the first-start install" $?
builds "build.sh installs the preinstall file" \
    "put \"\${RUNTIME}/flatpak/aevora-vscode.preinstall\" /usr/share/flatpak/preinstall.d/aevora-vscode.preinstall"
builds "build.sh installs aevora-vscode" "put_exec \"\${RUNTIME}/bin/aevora-vscode\" /usr/bin/aevora-vscode"
builds "build.sh installs the VS Code entry" \
    "put \"\${RUNTIME}/applications/org.aevora.vscode.desktop\" /usr/share/applications/org.aevora.vscode.desktop"
builds "build.sh installs the vscode bundle" "for bundle in ai engineering developer browser vscode; do"
builds "build.sh installs the tile in hicolor" "for icon in chatgpt claude gemini deepseek copilot perplexity github-copilot vscode; do"
builds "build.sh asserts the VS Code entry" "assert_line /usr/share/applications/org.aevora.vscode.desktop 'Exec=aevora-vscode'"
builds "build.sh asserts the preinstall" \
    "assert_line /usr/share/flatpak/preinstall.d/aevora-vscode.preinstall '[Flatpak Preinstall com.visualstudio.code]'"
! grep -qE 'flatpak (install|--system install).*com\.visualstudio\.code' "${BUILD}" "${ROOT}/desktop/image/Containerfile"
result "VS Code itself is never installed while the image is built" $?

# --- aevora-vscode --------------------------------------------------------------------
# flatpak: VS Code counts as installed while ${F}/installed exists; adding extension X fails
# when ${F}/ext-fails-X exists.
fake flatpak <<'BODY'
case "$1" in
    info) [[ "$2" == com.visualstudio.code && -e "${F}/installed" ]] ;;
    run)
        [[ "$2" == com.visualstudio.code && -e "${F}/installed" ]] || exit 1
        if [[ "${3:-}" == --install-extension ]]; then [[ ! -e "${F}/ext-fails-$4" ]]; fi ;;
    *) exit 1 ;;
esac
BODY
fake kdialog <<'BODY'
case " $* " in *" --yesno "*) [[ "${ANSWER:-no}" == yes ]] ;; esac
BODY
fake konsole <<'BODY'
[[ "$1" == -e ]] || exit 9
shift
exec "$@"
BODY
fake aevora-bundle <<'BODY'
[[ -z "${BUNDLE_FAILS:-}" ]] || exit 1
touch "${F}/installed"
BODY
fake setsid <<'BODY'
[[ "$1" == -f ]] && shift
"$@"
BODY
fake notify-send <<'BODY'
exit 0
BODY
vsc() {  # vsc [ENV...]: run the launcher as the menu does
    : > "${CALLS}"
    env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" CALLS="${CALLS}" F="${F}" "$@" \
        "${BASH_BIN}" "${VSC}" < /dev/null > "${WORK}/out" 2>&1
}
fresh() {  # fresh [installed]: a new home; VS Code installed or not
    rm -rf "${WORK:?}/home" "${F:?}"; mkdir -p "${WORK}/home" "${F}"
    [[ "${1:-}" == installed ]] && touch "${F}/installed"
    return 0
}
line_of() {  # line_of PATTERN: number of the first call matching PATTERN (0 when none)
    local n
    n="$(grep -nE -- "$1" "${CALLS}" | head -n 1 | cut -d: -f1)"
    echo "${n:-0}"
}
MARK="${WORK}/home/.config/aevora/vscode-copilot"
OPEN='flatpak run com.visualstudio.code'
EXT='flatpak run com.visualstudio.code --install-extension'

fresh installed
vsc
st=$?
c="$(line_of "^${EXT} GitHub.copilot-chat$")"; g="$(line_of "^${EXT} GitHub.copilot$")"; o="$(line_of "^${OPEN}$")"
[[ "${st}" -eq 0 && "${c}" -gt 0 && "${g}" -gt 0 && "${o}" -gt "${c}" && "${o}" -gt "${g}" && -s "${MARK}" ]] \
    && ! grep -qE '^(kdialog|konsole|aevora-bundle)' "${CALLS}"
result "first start: adds GitHub.copilot-chat and GitHub.copilot, remembers it, then opens VS Code" $?

vsc
st=$?
[[ "${st}" -eq 0 ]] && has "${CALLS}" "${OPEN}" && ! grep -q -- '--install-extension' "${CALLS}"
result "later starts: opens VS Code without adding the extensions again" $?

fresh installed
touch "${F}/ext-fails-GitHub.copilot-chat"
vsc
st=$?
[[ "${st}" -eq 0 ]] && has "${CALLS}" "${OPEN}" && [[ ! -e "${MARK}" ]] && grep -q "^notify-send .*wasn't added" "${CALLS}"
first=$?
rm -f "${F}/ext-fails-GitHub.copilot-chat"
vsc
[[ "${first}" -eq 0 ]] && has "${CALLS}" "${EXT} GitHub.copilot-chat" && [[ -s "${MARK}" ]]
result "Copilot Chat not added: VS Code opens anyway, says so, and the next start tries again" $?

fresh installed
touch "${F}/ext-fails-GitHub.copilot"
vsc
st=$?
[[ "${st}" -eq 0 ]] && has "${CALLS}" "${OPEN}" && [[ -s "${MARK}" ]] \
    && grep -q 'GitHub.copilot not added' "${WORK}/home/.local/state/aevora/vscode.log"
result "GitHub.copilot no longer offered (folded into Copilot Chat): remembered as done, logged" $?

fresh
vsc ANSWER=no
st=$?
[[ "${st}" -eq 0 ]] && grep -q '^kdialog .*--yesno' "${CALLS}" && ! grep -qE '^(konsole|aevora-bundle|flatpak run)' "${CALLS}"
result "not installed, answer no: nothing is downloaded or opened" $?

fresh
vsc ANSWER=yes
st=$?
k="$(line_of '^kdialog .*--yesno')"; b="$(line_of '^aevora-bundle --install vscode com.visualstudio.code$')"
c="$(line_of "^${EXT} GitHub.copilot-chat$")"; o="$(line_of "^${OPEN}$")"
[[ "${st}" -eq 0 && "${k}" -gt 0 && "${b}" -gt "${k}" && "${c}" -gt "${b}" && "${o}" -gt "${c}" ]] \
    && has "${CALLS}" "konsole -e ${VSC} --install" && grep -q "^setsid -f ${VSC}$" "${CALLS}"
result "not installed, answer yes: installs from Flathub in Konsole, adds Copilot, opens VS Code" $?

fresh
vsc ANSWER=yes BUNDLE_FAILS=1
[[ $? -eq 1 ]] && has "${CALLS}" 'aevora-bundle --install vscode com.visualstudio.code' \
    && ! grep -qE '^(flatpak run|setsid)' "${CALLS}" && grep -qxF 'Press Enter to close this window.' "${WORK}/out"
result "Flathub install fails: the window stays to be read; nothing opens" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
