#!/usr/bin/env bash
# First-run setup screen (plasma-setup, FIXES.md H5): the Aevora wallpaper is linked into the
# setup user's data folder, build.sh installs that rule and checks it in the built image.
# Cheap and CI-safe: reads the repository only, no image build.
# Usage: bash tools/tests/test-setup-screen.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
CONF="${ROOT}/desktop/shell/runtime/setup/aevora-plasma-setup.conf"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
IMAGES="/run/plasma-setup/.local/share/wallpapers/Aurora/contents/images"
TARGET="/usr/share/wallpapers/Aevora/contents/images_dark/3840x2160.png"
LINK="L ${IMAGES}/1440x2960.png - - - - ${TARGET}"
LANDSCAPE="L ${IMAGES}/3840x2160.jxl - - - - ${TARGET}"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
check() {  # check DESCRIPTION COMMAND...: the command's exit status is the result
    local description="$1"; shift
    "$@"
    result "${description}" $?
}
has() {  # has FILE EXACT-LINE
    grep -qxF -- "$2" "$1" 2>/dev/null
}

check "setup screen rule exists (desktop/shell/runtime/setup/aevora-plasma-setup.conf)" test -s "${CONF}"

has "${CONF}" "${LINK}"
result "links the portrait name plasma-setup looks for to the dark Aevora wallpaper" $?

# On a landscape screen plasma-setup asks for the .jxl first and does not fall back to the
# .png when it is missing (the grey setup screen seen in a VM), so the .jxl name is linked too.
has "${CONF}" "${LANDSCAPE}"
result "links the landscape name (3840x2160.jxl) plasma-setup looks for first" $?

missing=0
dir="${IMAGES}"
while [[ "${dir}" != /run/plasma-setup ]]; do
    grep -qE "^d ${dir} 07[0-5]{2} plasma-setup plasma-setup -\$" "${CONF}" 2>/dev/null || { echo "     no owned folder: ${dir}"; missing=1; }
    dir="$(dirname "${dir}")"
done
result "every folder on the way is created and owned by the setup user" "${missing}"

# Only d rules (six fields) and L rules (seven), all under the setup user's home.
bad="$(grep -vE '^(#|$)' "${CONF}" 2>/dev/null \
    | awk '!(($1 == "d" && NF == 6) || ($1 == "L" && NF == 7)) || $2 !~ /^\/run\/plasma-setup\//' | head -1)"
[[ -s "${CONF}" && -z "${bad}" ]]
result "rules stay inside /run/plasma-setup (no system-wide Aurora wallpaper)" $?

test -s "${ROOT}/desktop/shell/artwork/wallpapers/Aevora/contents/images_dark/3840x2160.png" \
    && grep -qx 'for wp in Aevora AevoraCoast AevoraSage AevoraEmber AevoraGraphite; do' "${BUILD}" \
    && grep -qF "W=\"/usr/share/wallpapers/\${wp}\"" "${BUILD}" \
    && grep -qF "put \"\${ART}/wallpapers/\${wp}/contents/images_dark/\${size}.png\" \"\${W}/contents/images_dark/\${size}.png\"" "${BUILD}" \
    && grep -qE '^ +for size in .*3840x2160' "${BUILD}"
result "the link target is installed by build.sh" $?

grep -qxF "put \"\${RUNTIME}/setup/aevora-plasma-setup.conf\" /usr/lib/tmpfiles.d/aevora-plasma-setup.conf" "${BUILD}"
result "build.sh installs the rule to /usr/lib/tmpfiles.d" $?

grep -qxF "assert_line /usr/lib/tmpfiles.d/aevora-plasma-setup.conf '${LINK}'" "${BUILD}" \
    && grep -qxF "assert_line /usr/lib/tmpfiles.d/aevora-plasma-setup.conf '${LANDSCAPE}'" "${BUILD}"
result "build.sh asserts both installed link lines" $?

grep -qF "test -s ${TARGET}" "${BUILD}"
result "build.sh asserts the link target exists in the image" $?

grep -qF '/usr/lib/sysusers.d/plasma-setup-sysuser.conf' "${BUILD}" \
    && grep -qF 'python3 - /usr/libexec/plasma-setup' "${BUILD}" \
    && grep -qF 'landscapeFile\s*=\s*"3840x2160\.jxl"' "${BUILD}" \
    && grep -qF 'portraitFile\s*=\s*"1440x2960\.png"' "${BUILD}" \
    && grep -qF 'lightFolder\s*=\s*"wallpapers/Aurora/contents/images/"' "${BUILD}"
result "build.sh checks plasma-setup still uses this home and these names" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
