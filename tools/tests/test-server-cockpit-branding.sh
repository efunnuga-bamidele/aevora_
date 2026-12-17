#!/usr/bin/env bash
# Novrin Server (R45-13): Cockpit's login page says "Novrin Server" with the Novrin mark. os-release has
# ID=aurora, ID_LIKE=fedora and VARIANT="Development build"; with no branding/aurora folder cockpit-ws
# took fedora's, which prints "${NAME} <b>${VARIANT}</b>". The folder, its files and the build wiring
# are checked statically.
# Usage: bash tools/tests/test-server-cockpit-branding.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
DIR="${REPO}/desktop/shell/runtime/server/cockpit/branding/aurora"
CSS="${DIR}/branding.css"
SERVER_SH="${REPO}/desktop/image/build_files/server.sh"
BUILD_SH="${REPO}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
magic() { head -c "$2" "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n'; }

r=0
[[ -f "${CSS}" ]] || r=1
grep -qF 'content: "Novrin <b>Server</b>";' "${CSS}" 2>/dev/null || r=1
# shellcheck disable=SC2016 # a literal ${ in the css would be one of cockpit-ws's os-release fields
grep -qF '${' "${CSS}" 2>/dev/null && r=1
result "branding.css says Novrin Server as static text, with no os-release field such as VARIANT" "${r}"

r=0
grep -q '@import' "${CSS}" 2>/dev/null && [[ ! -e "${DIR}/anaconda-branding.css" ]] && r=1
grep -qF 'url("logo.png")' "${CSS}" 2>/dev/null || r=1
result "branding.css imports nothing that is not in its folder, and shows logo.png" "${r}"

r=0
for f in logo.png brand-large.png apple-touch-icon.png; do
    [[ "$(magic "${DIR}/${f}" 8)" == 89504e470d0a1a0a ]] || { r=1; echo "  ${f} is not a PNG"; }
done
[[ "$(magic "${DIR}/favicon.ico" 4)" == 00000100 ]] || { r=1; echo "  favicon.ico is not an ICO"; }
result "logo.png, brand-large.png, apple-touch-icon.png and favicon.ico are there, PNG and ICO" "${r}"

r=0
# shellcheck disable=SC2016 # the literal ${SERVER} as server.sh spells it
grep -qxF 'server_install_tree put "${SERVER}/cockpit/branding/aurora" /usr/share/cockpit/branding/aurora -maxdepth 1' "${SERVER_SH}" || r=1
grep -qxF 'for f in branding.css logo.png brand-large.png apple-touch-icon.png favicon.ico; do' "${SERVER_SH}" || r=1
grep -qF "grep -qF 'Novrin <b>Server</b>' /usr/share/cockpit/branding/aurora/branding.css" "${SERVER_SH}" || r=1
result "server.sh installs branding/aurora and asserts its files and its text" "${r}"

r=0
grep -qF '[[ ! -e /usr/share/cockpit/branding/aurora ]]' "${BUILD_SH}" || r=1
grep -qF "Normal edition: Server's Cockpit branding is installed" "${BUILD_SH}" || r=1
result "build.sh asserts the Normal edition has no branding/aurora" "${r}"

echo "server-cockpit-branding: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
