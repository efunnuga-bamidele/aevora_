#!/usr/bin/env bash
# AI web apps, Netflix and GitHub Copilot. Runs novrin-web-app with stand-ins for flatpak and
# novrin-open-web, and novrin-github-copilot with stand-ins for Homebrew, Konsole and kdialog;
# checks the desktop entries, the icons and that build.sh installs and asserts each piece.
# Nothing is downloaded or installed.
# Usage: bash tools/tests/test-ai-web-apps.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
WEBAPP="${RT}/bin/novrin-web-app"
GHC="${RT}/bin/novrin-github-copilot"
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
mkdir -p "${WORK}/bin"
fake() {  # fake NAME < body: a stand-in that logs its arguments on one line, then runs the body
    { echo '#!/usr/bin/bash'; printf '%s\n' "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}

# --- novrin-web-app -------------------------------------------------------------------
# R20: Google Chrome (in the image) opens the web apps. A second folder holds only the fallback,
# for the run without Chrome.
fake google-chrome-stable <<'BODY'
exit 0
BODY
fake novrin-open-web <<'BODY'
exit 0
BODY
mkdir -p "${WORK}/nochrome"; cp "${WORK}/bin/novrin-open-web" "${WORK}/nochrome/"
web_app() {  # web_app [ENV...] -- ARGS...
    local envs=()
    while [[ "$1" != -- ]]; do envs+=("$1"); shift; done; shift
    : > "${CALLS}"
    env -i HOME="${WORK}" PATH="${BIN:-${WORK}/bin}${SYSPATH-:/usr/bin:/bin}" CALLS="${CALLS}" "${envs[@]}" \
        "${BASH_BIN}" "${WEBAPP}" "$@" > "${WORK}/out" 2>&1
}

odd=0
for arg in chatgpt claude Gemini "" ../gemini "gemini;ls" https://gemini.google.com/ --class=x " gemini"; do
    web_app -- "${arg}"; st=$?
    if [[ "${st}" -ne 2 || -s "${CALLS}" ]]; then echo "     accepted: '${arg}' (exit ${st})"; odd=1; fi
done
web_app -- gemini --class=x; st=$?
[[ "${st}" -eq 2 && ! -s "${CALLS}" ]] || { echo "     accepted: gemini --class=x"; odd=1; }
web_app --; st=$?
[[ "${st}" -eq 2 && ! -s "${CALLS}" ]] || { echo "     accepted: no name"; odd=1; }
result "novrin-web-app refuses unknown names and odd input (exit 2, runs nothing)" "${odd}"

declare -A URL=([gemini]=https://gemini.google.com/ [deepseek]=https://chat.deepseek.com/ [copilot]=https://copilot.microsoft.com/ [perplexity]=https://www.perplexity.ai/ [netflix]=https://www.netflix.com/)
chrome=0; fallback=0; class=0
for name in gemini deepseek copilot perplexity netflix; do
    web_app -- "${name}" || chrome=1
    has "${CALLS}" "google-chrome-stable --app=${URL[${name}]}" || chrome=1
    grep -q '^novrin-open-web' "${CALLS}" && chrome=1
    grep -q -- '--class' "${CALLS}" && class=1
    # No system dirs on PATH: a machine (a CI runner) may have google-chrome-stable in /usr/bin.
    BIN="${WORK}/nochrome" SYSPATH="" web_app -- "${name}" || fallback=1
    has "${CALLS}" "novrin-open-web ${URL[${name}]}" || fallback=1
    grep -q '^google-chrome-stable' "${CALLS}" && fallback=1
    grep -q -- '--class' "${CALLS}" && class=1
done
result "novrin-web-app opens Chrome's --app window for gemini, deepseek, copilot, perplexity and netflix" "${chrome}"
command -v google-chrome-stable >/dev/null 2>&1 && echo "     note: this machine has google-chrome-stable in /usr/bin"
result "novrin-web-app falls back to novrin-open-web when Chrome is missing" "${fallback}"
! grep -q -- '--class' "${WEBAPP}" && [[ "${class}" -eq 0 ]]
result "novrin-web-app never passes --class" $?

# R44-31: server-control opens Cockpit's Novrin Server page at <short hostname>.local, novrin-server's
# LAN name when caddy.env (0600, unreadable here) sets none.
fake uname <<'BODY'
[[ "$*" == -n ]] && echo "${FAKE_NODE}"
BODY
web_app FAKE_NODE=atlas.home.arpa -- server-control && has "${CALLS}" "google-chrome-stable --app=https://atlas.local:9090/novrin-server"
result "R44-31: novrin-web-app server-control opens https://<short hostname>.local:9090/novrin-server in Chrome" $?
cp "${WORK}/bin/uname" "${WORK}/nochrome/"
BIN="${WORK}/nochrome" SYSPATH="" web_app FAKE_NODE=atlas -- server-control \
    && has "${CALLS}" "novrin-open-web https://atlas.local:9090/novrin-server"
result "R44-31: novrin-web-app server-control falls back to novrin-open-web" $?
odd=0
for node in "" "-x" "a;b" "a b"; do
    web_app FAKE_NODE="${node}" -- server-control && odd=1
    grep -qE '^(google-chrome-stable|novrin-open-web)' "${CALLS}" && odd=1
done
result "R44-31: novrin-web-app server-control opens nothing for an empty or odd host name" "${odd}"

entries=0
for pair in "gemini gemini.google.com_" "deepseek chat.deepseek.com_" "copilot copilot.microsoft.com_" "perplexity www.perplexity.ai_"; do
    read -r name app_id <<< "${pair}"
    e="${RT}/ai/applications/org.novrin.ai.${name}.desktop"
    has "${e}" "Exec=novrin-web-app ${name}" && has "${e}" "StartupWMClass=chrome-${app_id}_-Default" \
        && has "${e}" "Icon=org.novrin.ai.${name}" && has "${e}" 'GenericName=AI assistant' || entries=1
done
result "web app entries: novrin-web-app, Chrome's window class, Novrin icon, generic name" "${entries}"
builds "build.sh installs novrin-web-app" "put_exec \"\${RUNTIME}/bin/novrin-web-app\" /usr/bin/novrin-web-app"
builds "build.sh asserts the Gemini entry" "assert_line /usr/share/applications/org.novrin.ai.gemini.desktop 'Exec=novrin-web-app gemini'"
builds "build.sh asserts the Perplexity entry" "assert_line /usr/share/applications/org.novrin.ai.perplexity.desktop 'Exec=novrin-web-app perplexity'"

# R21: Netflix, as a Chrome web app (Chrome's Widevine plays it). In Start under Media, not in the
# AI menu; its own Novrin tile (a play triangle, not Netflix's logo).
NFX="${RT}/applications/org.novrin.netflix.desktop"
has "${NFX}" 'Name=Netflix' && has "${NFX}" 'Comment=Watch Netflix' && has "${NFX}" 'Exec=novrin-web-app netflix' \
    && has "${NFX}" 'StartupWMClass=chrome-www.netflix.com__-Default' && has "${NFX}" 'Icon=org.novrin.netflix' \
    && has "${NFX}" 'Categories=AudioVideo;Video;' && ! grep -q 'X-Novrin-AI' "${NFX}"
result "R21: Netflix entry: novrin-web-app netflix, Chrome's window class, Novrin tile, Media not AI" $?
has "${WEBAPP}" 'usage() { echo "usage: novrin-web-app gemini|deepseek|copilot|perplexity|netflix|server-control" >&2; exit 2; }'
result "R21, R44-31: novrin-web-app's usage line names netflix and server-control" $?
[[ -s "${RT}/icons/Novrin/scalable/apps/org.novrin.netflix.svg" && -s "${RT}/icons/NovrinDark/scalable/apps/org.novrin.netflix.svg" ]] \
    && grep -qF '"apps/org.novrin.netflix.svg": lambda: tile("red", APP_GLYPHS["play"]),' "${RT}/tools/make-icons.py" \
    && ! grep -qE '<text|font-family' "${RT}/icons/Novrin/scalable/apps/org.novrin.netflix.svg"
result "R21: Netflix has its own play tile (no lettering) in both Novrin icon themes" $?
builds "build.sh installs the Netflix entry" \
    "put \"\${RUNTIME}/applications/org.novrin.netflix.desktop\" /usr/share/applications/org.novrin.netflix.desktop"
builds "build.sh installs the Netflix tile in hicolor" \
    "put \"\${RUNTIME}/icons/Novrin/scalable/apps/org.novrin.netflix.svg\" /usr/share/icons/hicolor/scalable/apps/org.novrin.netflix.svg"
builds "build.sh asserts the Netflix entry" "assert_line /usr/share/applications/org.novrin.netflix.desktop 'Exec=novrin-web-app netflix'"
builds "build.sh asserts the Netflix window class" \
    "assert_line /usr/share/applications/org.novrin.netflix.desktop 'StartupWMClass=chrome-www.netflix.com__-Default'"
grep -qF "grep -qxF '    netflix) url=https://www.netflix.com/ ;;' /usr/bin/novrin-web-app" "${BUILD}" \
    && grep -qF "echo \"icon org.novrin.netflix missing in \${theme}\"" "${BUILD}"
result "build.sh checks the helper opens Netflix and the tile is in hicolor, Novrin and NovrinDark" $?

# --- Icons ----------------------------------------------------------------------------
icons=0
for icon in chatgpt claude gemini deepseek copilot perplexity github-copilot; do
    for theme in Novrin NovrinDark; do
        [[ -s "${RT}/icons/${theme}/scalable/apps/org.novrin.ai.${icon}.svg" ]] || icons=1
    done
done
result "AI tiles are in both Novrin icon themes" "${icons}"
builds "build.sh installs the tiles in hicolor" \
    "    put \"\${RUNTIME}/icons/Novrin/scalable/apps/org.novrin.ai.\${icon}.svg\" \"/usr/share/icons/hicolor/scalable/apps/org.novrin.ai.\${icon}.svg\""
grep -qF "echo \"icon org.novrin.ai.\${icon} missing in \${theme}\"" "${BUILD}"
result "build.sh checks the tiles in hicolor, Novrin and NovrinDark" $?

# --- GitHub Copilot -------------------------------------------------------------------
ENTRY="${RT}/applications/org.novrin.github-copilot.desktop"
has "${ENTRY}" 'Name=GitHub Copilot' && has "${ENTRY}" 'Icon=org.novrin.ai.github-copilot' \
    && has "${ENTRY}" 'Exec=novrin-github-copilot' \
    && grep -qE '^Categories=.*X-Novrin-AI;' "${ENTRY}"
result "GitHub Copilot entry: its own helper (which opens Konsole), Novrin tile, in the AI menu" $?
builds "build.sh installs the GitHub Copilot launcher" \
    "put_exec \"\${RUNTIME}/bin/novrin-github-copilot\" /usr/bin/novrin-github-copilot"
builds "build.sh installs the GitHub Copilot entry" \
    "put \"\${RUNTIME}/applications/org.novrin.github-copilot.desktop\" /usr/share/applications/org.novrin.github-copilot.desktop"
builds "build.sh asserts the GitHub Copilot entry" \
    "assert_line /usr/share/applications/org.novrin.github-copilot.desktop 'Exec=novrin-github-copilot'"
! grep -qE 'curl|wget|SHA256SUMS|releases/download|api\.github\.com|sudo|pkexec' "${GHC}"
result "novrin-github-copilot downloads nothing itself and never asks for root (Homebrew only)" $?

# Homebrew lives in ${LB} (standing in for /home/linuxbrew/.linuxbrew). The fake brew installs
# a fake copilot next to itself; Konsole runs its command in place; kdialog answers ${ANSWER}.
LB="${WORK}/linuxbrew"
fake konsole <<'BODY'
[[ "$1" == -e ]] || exit 9
shift
exec "$@"
BODY
fake kdialog <<'BODY'
case " $* " in *" --yesno "*) [[ "${ANSWER:-no}" == yes ]] ;; esac
BODY
fake notify-send <<'BODY'
exit 0
BODY
fake brew <<'BODY'
[[ "$*" == "install copilot-cli" && -z "${BREW_FAILS:-}" ]] || exit 1
printf '#!/usr/bin/bash\necho "copilot ran $*" >> "${CALLS}"\n' > "$(dirname "$0")/copilot"
chmod +x "$(dirname "$0")/copilot"
BODY
mv "${WORK}/bin/brew" "${WORK}/brew"
homebrew() {  # homebrew [none|path]: Homebrew in /home/linuxbrew (default), nowhere, or on PATH only
    rm -rf "${LB}" "${WORK}/pathbrew"; mkdir -p "${LB}/bin" "${WORK}/pathbrew"
    case "${1:-}" in
        none) ;;
        path) cp "${WORK}/brew" "${WORK}/pathbrew/brew" ;;
        *) cp "${WORK}/brew" "${LB}/bin/brew" ;;
    esac
}
ghc() {  # ghc [ENV...]: run the launcher as the menu does
    : > "${CALLS}"
    env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" NOVRIN_LINUXBREW="${LB}" CALLS="${CALLS}" "$@" \
        "${BASH_BIN}" "${GHC}" < /dev/null > "${WORK}/out" 2>&1
}
line_of() {  # line_of PATTERN: number of the first call matching PATTERN (0 when none)
    local n
    n="$(grep -nE -- "$1" "${CALLS}" | head -n 1 | cut -d: -f1)"
    echo "${n:-0}"
}

homebrew
cat > "${LB}/bin/copilot" <<'EOF'
#!/usr/bin/bash
echo "copilot ran $*" >> "${CALLS}"
EOF
chmod +x "${LB}/bin/copilot"
ghc ANSWER=no
st=$?
[[ "${st}" -eq 0 ]] && has "${CALLS}" "konsole -e ${LB}/bin/copilot" && has "${CALLS}" 'copilot ran ' \
    && ! grep -qE '^(kdialog|brew)' "${CALLS}"
result "Copilot installed: opens it in Konsole at once (no question, no install)" $?

homebrew
ghc ANSWER=yes
st=$?
k="$(line_of '^kdialog .*--yesno')"; b="$(line_of '^brew install copilot-cli$')"; c="$(line_of '^copilot ran ')"
[[ "${st}" -eq 0 && "${k}" -gt 0 && "${b}" -gt "${k}" && "${c}" -gt "${b}" ]] \
    && has "${CALLS}" "konsole -e ${GHC} --install" && grep -qF '/login' "${WORK}/out" \
    && grep -qi 'subscription' "${CALLS}"
result "not installed, answer yes: asks, runs 'brew install copilot-cli' in Konsole, then starts Copilot" $?

homebrew
ghc ANSWER=no
st=$?
[[ "${st}" -eq 0 ]] && grep -q '^kdialog .*--yesno' "${CALLS}" && ! grep -qE '^(konsole|brew|copilot)' "${CALLS}"
result "not installed, answer no: nothing is installed or run" $?

homebrew none
ghc ANSWER=yes
[[ $? -eq 1 ]] && grep -q '^kdialog .*--error .*Homebrew' "${CALLS}" && ! grep -qE '^(konsole|brew|copilot)' "${CALLS}"
result "no Homebrew: says so plainly, installs and runs nothing" $?

homebrew path
ghc ANSWER=yes PATH="${WORK}/pathbrew:${WORK}/bin:/usr/bin:/bin"
st=$?
[[ "${st}" -eq 0 ]] && has "${CALLS}" 'brew install copilot-cli' && grep -q '^copilot ran ' "${CALLS}"
result "uses a brew found on PATH when /home/linuxbrew has none" $?

homebrew
ghc ANSWER=yes BREW_FAILS=1
[[ $? -eq 1 ]] && has "${CALLS}" 'brew install copilot-cli' && ! grep -q '^copilot ran' "${CALLS}" \
    && grep -q "couldn't be installed" "${WORK}/out" && grep -qxF 'Press Enter to close this window.' "${WORK}/out"
result "brew install fails: says so in the window and waits; Copilot doesn't start" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
