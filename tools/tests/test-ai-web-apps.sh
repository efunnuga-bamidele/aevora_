#!/usr/bin/env bash
# AI web apps and GitHub Copilot. Runs aevora-web-app with stand-ins for flatpak and
# aevora-open-web, and aevora-github-copilot with stand-ins for curl and uname that serve a fake
# GitHub release (its tarball and SHA256SUMS.txt built here); checks the desktop entries, the
# icons and that build.sh installs and asserts each piece. Nothing is downloaded or installed.
# Usage: bash tools/tests/test-ai-web-apps.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
WEBAPP="${RT}/bin/aevora-web-app"
GHC="${RT}/bin/aevora-github-copilot"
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

# --- aevora-web-app -------------------------------------------------------------------
fake flatpak <<'BODY'
[[ "$1" == info ]] && exit "${CHROMIUM_MISSING:-0}"
exit 0
BODY
fake aevora-open-web <<'BODY'
exit 0
BODY
web_app() {  # web_app [ENV...] -- ARGS...
    local envs=()
    while [[ "$1" != -- ]]; do envs+=("$1"); shift; done; shift
    : > "${CALLS}"
    env -i HOME="${WORK}" PATH="${WORK}/bin:/usr/bin:/bin" CALLS="${CALLS}" "${envs[@]}" \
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
result "aevora-web-app refuses unknown names and odd input (exit 2, runs nothing)" "${odd}"

declare -A URL=([gemini]=https://gemini.google.com/ [deepseek]=https://chat.deepseek.com/ [copilot]=https://copilot.microsoft.com/)
chromium=0; fallback=0; class=0
for name in gemini deepseek copilot; do
    web_app -- "${name}" || chromium=1
    has "${CALLS}" "flatpak run org.chromium.Chromium --app=${URL[${name}]}" || chromium=1
    grep -q '^aevora-open-web' "${CALLS}" && chromium=1
    grep -q -- '--class' "${CALLS}" && class=1
    web_app CHROMIUM_MISSING=1 -- "${name}" || fallback=1
    has "${CALLS}" "aevora-open-web ${URL[${name}]}" || fallback=1
    grep -q '^flatpak run' "${CALLS}" && fallback=1
    grep -q -- '--class' "${CALLS}" && class=1
done
result "aevora-web-app opens Chromium's --app window for gemini, deepseek and copilot" "${chromium}"
result "aevora-web-app falls back to aevora-open-web when Chromium is missing" "${fallback}"
! grep -q -- '--class' "${WEBAPP}" && [[ "${class}" -eq 0 ]]
result "aevora-web-app never passes --class" $?

entries=0
for pair in "gemini gemini.google.com_" "deepseek chat.deepseek.com_" "copilot copilot.microsoft.com_"; do
    read -r name app_id <<< "${pair}"
    e="${RT}/ai/applications/org.aevora.ai.${name}.desktop"
    has "${e}" "Exec=aevora-web-app ${name}" && has "${e}" "StartupWMClass=chrome-${app_id}_-Default" \
        && has "${e}" "Icon=org.aevora.ai.${name}" && has "${e}" 'GenericName=AI assistant' || entries=1
done
result "web app entries: aevora-web-app, Chromium's window class, Aevora icon, generic name" "${entries}"
builds "build.sh installs aevora-web-app" "put_exec \"\${RUNTIME}/bin/aevora-web-app\" /usr/bin/aevora-web-app"
builds "build.sh asserts the Gemini entry" "assert_line /usr/share/applications/org.aevora.ai.gemini.desktop 'Exec=aevora-web-app gemini'"

# --- Icons ----------------------------------------------------------------------------
icons=0
for icon in chatgpt claude gemini deepseek copilot github-copilot; do
    for theme in Aevora AevoraDark; do
        [[ -s "${RT}/icons/${theme}/scalable/apps/org.aevora.ai.${icon}.svg" ]] || icons=1
    done
done
result "AI tiles are in both Aevora icon themes" "${icons}"
builds "build.sh installs the tiles in hicolor" \
    "    put \"\${RUNTIME}/icons/Aevora/scalable/apps/org.aevora.ai.\${icon}.svg\" \"/usr/share/icons/hicolor/scalable/apps/org.aevora.ai.\${icon}.svg\""
grep -qF "echo \"icon org.aevora.ai.\${icon} missing in \${theme}\"" "${BUILD}"
result "build.sh checks the tiles in hicolor, Aevora and AevoraDark" $?

# --- GitHub Copilot -------------------------------------------------------------------
ENTRY="${RT}/applications/org.aevora.github-copilot.desktop"
has "${ENTRY}" 'Name=GitHub Copilot' && has "${ENTRY}" 'Icon=org.aevora.ai.github-copilot' \
    && has "${ENTRY}" 'Exec=konsole -e bash -l /usr/bin/aevora-github-copilot' \
    && grep -qE '^Categories=.*X-Aevora-AI;' "${ENTRY}"
result "GitHub Copilot entry: Konsole with a login shell, Aevora tile, in the AI menu" $?
builds "build.sh installs the GitHub Copilot launcher" \
    "put_exec \"\${RUNTIME}/bin/aevora-github-copilot\" /usr/bin/aevora-github-copilot"
builds "build.sh installs the GitHub Copilot entry" \
    "put \"\${RUNTIME}/applications/org.aevora.github-copilot.desktop\" /usr/share/applications/org.aevora.github-copilot.desktop"
builds "build.sh asserts the GitHub Copilot entry" \
    "assert_line /usr/share/applications/org.aevora.github-copilot.desktop 'Exec=konsole -e bash -l /usr/bin/aevora-github-copilot'"

TAG=v1.2.3
LATEST=https://github.com/github/copilot-cli/releases/latest
SERVE="${WORK}/serve"
# curl: "latest" answers with ${REDIRECT}; a download is served from ${SERVE}/<tag>/<file>.
fake curl <<'BODY'
out=""; url=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        -w|--proto|--proto-redir) shift 2 ;;
        https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
case "${url}" in
    https://github.com/github/copilot-cli/releases/latest) printf '%s' "${REDIRECT}" ;;
    https://github.com/github/copilot-cli/releases/download/*)
        src="${SERVE}/${url#https://github.com/github/copilot-cli/releases/download/}"
        [[ -f "${src}" ]] || exit 22
        cp "${src}" "${out}" ;;
    *) exit 6 ;;
esac
BODY
fake uname <<'BODY'
echo x86_64
BODY
# release KIND: build ${SERVE}/${TAG}/ with a tarball and SHA256SUMS.txt.
# KIND: good, no-sum, wrong-sum, lookalike-dir, lookalike-bak, duplicate, extra, dotdot, absolute, dotslash, symlink, dir
release() {
    rm -rf "${SERVE}"; mkdir -p "${SERVE}/${TAG}"
    python3 -I - "$1" "${SERVE}/${TAG}/copilot-linux-x64.tar.gz" <<'PY'
import io, sys, tarfile
kind, path = sys.argv[1], sys.argv[2]
prog = b'#!/usr/bin/bash\necho "copilot ran $*" >> "${CALLS}"\n'
def add(tar, name, data=prog, type_=tarfile.REGTYPE, link=""):
    info = tarfile.TarInfo(name); info.mode = 0o755; info.type = type_; info.linkname = link
    info.size = len(data) if type_ == tarfile.REGTYPE else 0
    tar.addfile(info, io.BytesIO(data) if type_ == tarfile.REGTYPE else None)
with tarfile.open(path, "w:gz") as tar:
    if kind == "extra":
        add(tar, "copilot"); add(tar, "evil")
    elif kind == "dotdot":
        add(tar, "../copilot")
    elif kind == "absolute":
        add(tar, "/copilot")
    elif kind == "dotslash":
        add(tar, "./copilot"); add(tar, "../copilot")
    elif kind == "symlink":
        add(tar, "copilot", type_=tarfile.SYMTYPE, link="/usr/bin/bash")
    elif kind == "dir":
        add(tar, "copilot", type_=tarfile.DIRTYPE)
    else:
        add(tar, "copilot")
PY
    local sum other
    sum="$(sha256sum "${SERVE}/${TAG}/copilot-linux-x64.tar.gz")"; sum="${sum%% *}"
    other="$(printf '%064d' 7)"
    case "$1" in
        no-sum) printf '%s  %s\n' "${other}" copilot-linux-arm64.tar.gz "${other}" copilot-linux-x64.tar.gz.sig \
                    > "${SERVE}/${TAG}/SHA256SUMS.txt" ;;
        wrong-sum) printf '%s  %s\n' "${other}" copilot-linux-x64.tar.gz > "${SERVE}/${TAG}/SHA256SUMS.txt" ;;
        # the right checksum, but only under a name that contains the archive's name
        lookalike-dir) printf '%s  %s\n' "${sum}" old/copilot-linux-x64.tar.gz > "${SERVE}/${TAG}/SHA256SUMS.txt" ;;
        lookalike-bak) printf '%s  %s\n' "${sum}" copilot-linux-x64.tar.gz.bak > "${SERVE}/${TAG}/SHA256SUMS.txt" ;;
        duplicate) printf '%s  %s\n' "${sum}" copilot-linux-x64.tar.gz "${sum}" copilot-linux-x64.tar.gz \
                       > "${SERVE}/${TAG}/SHA256SUMS.txt" ;;
        *) printf '%s  %s\n' "${other}" copilot-linux-arm64.tar.gz "${sum}" copilot-linux-x64.tar.gz \
               > "${SERVE}/${TAG}/SHA256SUMS.txt" ;;
    esac
}
copilot() {  # copilot ANSWER [ENV...]: run the launcher in a fresh home; answer its question
    local answer="$1"; shift
    rm -rf "${WORK:?}/home" "${WORK:?}/tmp"; mkdir -p "${WORK}/home" "${WORK}/tmp"; : > "${CALLS}"
    printf '%s\n\n' "${answer}" | env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" TMPDIR="${WORK}/tmp" \
        CALLS="${CALLS}" SERVE="${SERVE}" REDIRECT="https://github.com/github/copilot-cli/releases/tag/${TAG}" "$@" \
        "${BASH_BIN}" "${GHC}" --banner > "${WORK}/out" 2>&1
}
INSTALLED="${WORK}/home/.local/bin/copilot"
refused() {  # refused: exit 1, said so and waited, nothing installed, nothing run, nothing left over
    local st=$?
    [[ "${st}" -eq 1 ]] && grep -qxF 'Press Enter to close this window.' "${WORK}/out" \
        && [[ ! -e "${INSTALLED}" ]] && ! grep -q '^copilot ran' "${CALLS}" \
        && [[ -z "$(ls -A "${WORK}/tmp")" ]] \
        && [[ -z "$(ls -A "${WORK}/home/.local/bin" 2>/dev/null)" ]]
}

release good
copilot y
st=$?
DL="https://github.com/github/copilot-cli/releases/download/${TAG}"
[[ "${st}" -eq 0 && -x "${INSTALLED}" && "$(stat -c %a "${INSTALLED}")" == 755 ]] \
    && has "${CALLS}" 'copilot ran --banner' \
    && has "${CALLS}" "curl --proto =https --proto-redir =https -fsS -o /dev/null -w %{redirect_url} ${LATEST}" \
    && grep -qE -- "^curl --proto =https --proto-redir =https -fL -o [^ ]+ ${DL}/copilot-linux-x64\.tar\.gz$" "${CALLS}" \
    && grep -qE -- "^curl --proto =https --proto-redir =https -fL -o [^ ]+ ${DL}/SHA256SUMS\.txt$" "${CALLS}" \
    && [[ "$(grep -c '^curl' "${CALLS}")" -eq 3 ]] \
    && [[ -z "$(ls -A "${WORK}/tmp")" ]] && [[ "$(ls -A "${WORK}/home/.local/bin")" == copilot ]]
result "installs the checked release into ~/.local/bin (0755, HTTPS only, nothing left over) and runs it" $?

release good
copilot n
[[ $? -eq 0 && ! -e "${INSTALLED}" ]] && ! grep -q '^curl' "${CALLS}" && grep -qi 'subscription' "${WORK}/out" \
    && grep -qF '/login' "${WORK}/out"
result "explains Copilot (subscription, /login) and installs nothing when the answer is no" $?

mkdir -p "${WORK}/home/.local/bin"
release good
rm -rf "${WORK:?}/home"; mkdir -p "${WORK}/home/.local/bin" "${WORK}/tmp"; : > "${CALLS}"
cat > "${INSTALLED}" <<'EOF'
#!/usr/bin/bash
echo "copilot ran $*" >> "${CALLS}"
EOF
chmod 0755 "${INSTALLED}"
env -i HOME="${WORK}/home" PATH="${WORK}/bin:/usr/bin:/bin" TMPDIR="${WORK}/tmp" CALLS="${CALLS}" \
    "${BASH_BIN}" "${GHC}" --banner < /dev/null > "${WORK}/out" 2>&1
st=$?
[[ "${st}" -eq 0 ]] && has "${CALLS}" 'copilot ran --banner' && ! grep -q '^curl' "${CALLS}"
result "runs Copilot at once when it is installed (no question, no download)" $?

release no-sum; copilot y; refused; result "refuses a release whose checksum list lacks the archive" $?
release wrong-sum; copilot y; refused; result "refuses and deletes a download whose checksum does not match" $?
lookalike=0
for kind in lookalike-dir lookalike-bak; do
    release "${kind}"; copilot y; refused || { echo "     accepted: ${kind}"; lookalike=1; }
done
result "refuses the right checksum listed only under a look-alike name (old/..., ....bak)" "${lookalike}"
release duplicate; copilot y; refused; result "refuses a checksum list that names the archive twice" $?

bad_tag=0
for redirect in "" "https://github.com/github/copilot-cli/releases/tag/latest" \
    "https://github.com/github/copilot-cli/releases/tag/v1.2.3;id" "https://github.com/github/copilot-cli/releases/tag/v1.2.3/../x" \
    "https://example.org/github/copilot-cli/releases/tag/${TAG}" "https://github.com/github/copilot-cli/releases/tag/1.2.3"; do
    release good
    copilot y REDIRECT="${redirect}"; refused || { echo "     accepted redirect: '${redirect}'"; bad_tag=1; }
    grep -q 'releases/download' "${CALLS}" && { echo "     downloaded after redirect: '${redirect}'"; bad_tag=1; }
done
result "refuses a release tag that is not v<digits and dots> from GitHub's own redirect" "${bad_tag}"

odd_tar=0
for kind in extra dotdot absolute dotslash symlink dir; do
    release "${kind}"; copilot y; refused || { echo "     accepted a tarball: ${kind}"; odd_tar=1; }
done
result "refuses a tarball with extra or odd members (.., absolute, symlink, folder)" "${odd_tar}"

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
