#!/usr/bin/env bash
# Claude Code preinstalled (FIXES P3). Runs fetch-claude-code.sh against a stand-in release
# server (file:// URLs): a build whose SHA-256 matches the manifest is installed; a tampered
# build, a missing checksum or a page that is not a version stops it with nothing installed.
# Checks the /usr/bin/claude wrapper (own copy first, else the image's copy without
# self-updates) and that build.sh fetches, installs and asserts it. Nothing is downloaded.
# Usage: bash tools/tests/test-claude-code.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
BUILD="${ROOT}/desktop/image/build_files/build.sh"
FETCH="${ROOT}/desktop/image/build_files/fetch-claude-code.sh"
WRAP="${ROOT}/desktop/shell/runtime/bin/claude"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
builds() { grep -qxF -- "$2" "${BUILD}"; result "$1" $?; }

server() {  # server VERSION-TEXT BINARY-TEXT CHECKSUM: a release tree in WORK/srv
    rm -rf "${WORK}/srv"; mkdir -p "${WORK}/srv/1.2.3/linux-x64"
    printf '%s\n' "$1" > "${WORK}/srv/stable"
    printf '%s' "$2" > "${WORK}/srv/1.2.3/linux-x64/claude"
    printf '{"version":"1.2.3","platforms":{"linux-x64":{"binary":"claude","checksum":"%s","size":1}}}' "$3" \
        > "${WORK}/srv/1.2.3/manifest.json"
}
fetch() { rm -rf "${WORK}/dest"; CLAUDE_CODE_BASE="file://${WORK}/srv" bash "${FETCH}" "${WORK}/dest" >/dev/null 2>&1; }
good="$(printf 'echo 1.2.3 (Claude Code)' | sha256sum | cut -d' ' -f1)"

server 1.2.3 'echo 1.2.3 (Claude Code)' "${good}"; fetch
[[ $? -eq 0 && -x "${WORK}/dest/claude" && "$(cat "${WORK}/dest/VERSION")" == 1.2.3 ]]
result "a build matching its manifest checksum is installed, with its version" $?
server 1.2.3 'echo tampered' "${good}"; fetch
[[ $? -ne 0 && ! -e "${WORK}/dest/claude" ]]
result "a build that does not match the checksum stops the build, nothing installed" $?
server 1.2.3 'echo 1.2.3' "not-a-checksum"; fetch
[[ $? -ne 0 && ! -e "${WORK}/dest/claude" ]]
result "a manifest without a proper checksum stops the build" $?
server '<html>error</html>' 'x' "${good}"; fetch
[[ $? -ne 0 && ! -e "${WORK}/dest/claude" ]]
result "a stable channel page that is not a version stops the build" $?

# --- The wrapper ------------------------------------------------------------------------------
mkdir -p "${WORK}/img" "${WORK}/home/.local/bin"
cat > "${WORK}/img/claude" <<'FAKE'
#!/usr/bin/bash
echo "image $* auto=${DISABLE_AUTOUPDATER:-}"
FAKE
printf '#!/usr/bin/bash\necho "own $*"\n' > "${WORK}/home/.local/bin/claude"
chmod +x "${WORK}/img/claude" "${WORK}/home/.local/bin/claude"
[[ "$(HOME="${WORK}/home" AEVORA_CLAUDE_CODE_DIR="${WORK}/img" bash "${WRAP}" --continue)" == "own --continue" ]]
result "the person's own self-updating copy is used when there is one" $?
rm "${WORK}/home/.local/bin/claude"
[[ "$(HOME="${WORK}/home" AEVORA_CLAUDE_CODE_DIR="${WORK}/img" bash "${WRAP}" -p hi)" == "image -p hi auto=1" ]]
result "otherwise the image's copy runs, without trying to update itself" $?
ln -s "${WRAP}" "${WORK}/home/.local/bin/claude"
[[ "$(HOME="${WORK}/home" AEVORA_CLAUDE_CODE_DIR="${WORK}/img" timeout 5 bash "${WRAP}" x)" == "image x auto=1" ]]
result "a home link back to the wrapper does not loop" $?

# --- Image wiring ------------------------------------------------------------------------------
builds "build.sh fetches Claude Code into the image" "/ctx/fetch-claude-code.sh /usr/lib/aevora/claude-code"
builds "build.sh installs the claude command" "put_exec \"\${RUNTIME}/bin/claude\" /usr/bin/claude"
grep -qF '"Claude Code is not preinstalled"' "${BUILD}" && grep -qF '"the preinstalled Claude Code does not run"' "${BUILD}"
result "build.sh asserts Claude Code is in the image and runs" $?
grep -qF 'https://downloads.claude.ai/claude-code-releases' "${FETCH}"
result "the build comes from Anthropic's release server" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
