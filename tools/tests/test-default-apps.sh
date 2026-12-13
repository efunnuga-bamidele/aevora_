#!/usr/bin/env bash
# R22: every default application in kde-mimeapps.list is an entry the image has: one Novrin
# ships, one a package build.sh installs, or a Flatpak preinstalled from Flathub on first start.
# A missing one sends PDFs and pictures to a removed or uninstalled app. Also: PDFs open in
# Okular and pictures in Gwenview, which build.sh installs and asserts.
# Usage: bash tools/tests/test-default-apps.sh [kde-mimeapps.list]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
RT="${REPO}/desktop/shell/runtime"
BUILD="${REPO}/desktop/image/build_files/build.sh"
MIME="${1:-${RT}/kde-mimeapps.list}"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1"; }

# Entries that come from a package build.sh installs (desktop file -> package).
declare -A RPM_ENTRY=(
    [com.google.Chrome.desktop]=google-chrome-stable
    [org.kde.okular.desktop]=okular
    [org.kde.gwenview.desktop]=gwenview
)
defaults() { sed -n '/^\[Default Applications\]$/,/^\[/{/^[^[#][^=]*=/{s/^[^=]*=//;s/;/\n/g;p}}' "$1" | sed '/^$/d' | sort -u; }
provided() {  # provided ENTRY: the image has it
    local app="$1" pkg
    [[ -s "${RT}/applications/${app}" ]] && grep -qF "/usr/share/applications/${app}" "${BUILD}" && return 0
    grep -qxF "[Flatpak Preinstall ${app%.desktop}]" "${RT}"/flatpak/*.preinstall && return 0
    pkg="${RPM_ENTRY[${app}]:-}"
    [[ -n "${pkg}" ]] && grep -qE "^[[:space:]]*dnf -y install .*[[:space:]]${pkg}([[:space:]]|$)" "${BUILD}" && return 0
    return 1
}
check() {  # check LIST: every default is provided; prints the missing ones
    local app bad=0 list
    list="$(defaults "$1")"
    [[ -n "${list}" ]] || { echo "  no default applications in $1"; return 1; }
    while IFS= read -r app; do
        provided "${app}" || { echo "  missing: ${app}"; bad=1; }
    done <<< "${list}"
    return "${bad}"
}

check "${MIME}"; rc=$?
result "every Default Applications entry in ${MIME##*/} is in the image" "${rc}"

# The check itself catches a default that names a missing entry.
{ cat "${MIME}"; } | sed '/^\[Default Applications\]$/a application/x-novrin-test=org.example.missing.desktop' > "${WORK}/bad.list"
! check "${WORK}/bad.list" >/dev/null
result "a default naming an entry the image lacks is caught" $?

{ has "${MIME}" 'application/pdf=org.kde.okular.desktop' && has "${MIME}" 'image/png=org.kde.gwenview.desktop' \
    && has "${MIME}" 'image/jpeg=org.kde.gwenview.desktop' && has "${MIME}" 'application/pdf=org.kde.okular.desktop;'; }
result "PDFs open in Okular and pictures in Gwenview (default and added association)" $?
! grep -qiE 'chromium' "${MIME}"
result "no default names the removed Chromium" $?
grep -qE '^dnf -y install --setopt=install_weak_deps=False --setopt=exclude="\$\{VIEWER_EXCLUDE\}" okular gwenview$' "${BUILD}"
result "build.sh installs okular and gwenview without weak dependencies or changing installed packages" $?
grep -qF "kde-mimeapps.list default \${app} isn't installed" "${BUILD}" \
    && grep -qF "assert_line /etc/xdg/kde-mimeapps.list 'application/pdf=org.kde.okular.desktop'" "${BUILD}"
result "build.sh asserts every default application exists in the image" $?
last_install="$(grep -nE '(dnf -y install|install\.sh -d /usr/share/icons|cp -R .*AURORAE_DIR)' "${BUILD}" | tail -1 | cut -d: -f1)"
viewer_line="$(grep -nF 'okular gwenview' "${BUILD}" | head -1 | cut -d: -f1)"
[[ -n "${viewer_line}" && "${viewer_line}" -le "${last_install}" ]] \
    && [[ "${viewer_line}" -lt "$(grep -nxF 'python3 /ctx/prune-looks.py /' "${BUILD}" | cut -d: -f1)" ]]
result "the viewers are installed before prune-looks runs" $?

echo "default apps: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
