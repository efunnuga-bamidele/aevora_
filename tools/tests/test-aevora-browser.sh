#!/usr/bin/env bash
# The Aevora browser (docs/AEVORA-BROWSER.md): Chromium from Flathub with Aevora's policies, an
# offline start page, the default browser, and build.sh installing and asserting each piece.
# Cheap and CI-safe: reads the repository only, no image build and no Flatpak.
# Usage: bash tools/tests/test-aevora-browser.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
POLICY="${RT}/browser/chromium/policies/recommended/aevora.json"
START="${RT}/browser/chromium/start/index.html"
TMPFILES="${RT}/browser/aevora-chromium-policy.conf"
PREINSTALL="${RT}/flatpak/aevora-browser.preinstall"
MIME="${RT}/kde-mimeapps.list"
STANDIN="${RT}/applications/first-boot/org.chromium.Chromium.desktop"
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

# --- Policies ---------------------------------------------------------------------------
python3 -I - "${POLICY}" <<'PY'
import json, sys
try:
    p = json.load(open(sys.argv[1], encoding="utf-8"))
except (OSError, ValueError) as e:
    sys.exit(f"policy file unreadable: {e}")
start = "file:///app/chromium/policies/aevora/start/index.html"
want = {
    "BrowserThemeColor": "#2F6FEB",       # Aevora blue (AevoraDawn Selection, os-release colour)
    "HomepageLocation": start,
    "HomepageIsNewTabPage": False,
    "ShowHomeButton": True,
    "RestoreOnStartup": 4,                # open the listed pages
    "RestoreOnStartupURLs": [start],
    "NewTabPageLocation": start,
}
for key, value in want.items():
    if p.get(key) != value:
        sys.exit(f"{key} is {p.get(key)!r}, expected {value!r}")
unexpected = sorted(set(p) - set(want))
if unexpected:
    sys.exit(f"unexpected policies: {unexpected}")
PY
result "recommended policies: valid JSON, Aevora colour, start page on home, new tab and startup" $?
python3 -I - "${POLICY}" <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(1 if any(k.startswith("DefaultSearchProvider") for k in p) else 0)
PY
result "no search provider is chosen for the person" $?
managed=0; [[ -e "${RT}/browser/chromium/policies/managed" ]] && managed=1
result "nothing is enforced: no managed (mandatory) policies are shipped" "${managed}"

# The start page address must be where the sandbox sees the shipped file: the extension named
# org.chromium.Chromium.Policy.aevora is mounted at /app/chromium/policies/aevora.
has "${TMPFILES}" 'L+ /var/lib/flatpak/extension/org.chromium.Chromium.Policy.aevora/x86_64/1 - - - - /usr/share/aevora/chromium'
result "boot rule links the Aevora policy extension (version 1) to /usr/share/aevora/chromium" $?
ok=0
for d in /var/lib/flatpak/extension /var/lib/flatpak/extension/org.chromium.Chromium.Policy.aevora \
         /var/lib/flatpak/extension/org.chromium.Chromium.Policy.aevora/x86_64; do
    has "${TMPFILES}" "d ${d} 0755 root root -" || ok=1
done
result "boot rule creates the parent folders" "${ok}"
rules=1; [[ "$(grep -cvE '^(#|$)' "${TMPFILES}")" -eq 4 ]] && rules=0
result "boot rule has nothing else in it" "${rules}"

# --- Start page -------------------------------------------------------------------------
[[ -s "${START}" ]] && grep -q '<title>Aevora</title>' "${START}"
result "start page exists" $?
! grep -Eiq '(https?|wss?|ftp)://' "${START}"
result "start page names no network address" $?
! grep -Eiq '(src|href|action|poster|data)[[:space:]]*=[[:space:]]*["'"'"']?//|@import|<(iframe|object|embed|link)[[:space:]>]' "${START}" \
    && ! grep -Eq '(^|[^A-Za-z])url\(' "${START}"
result "start page loads nothing: no external sources, imports, frames or linked files" $?
! grep -Eiq '<form[^>]*action|type="search"|google|bing|duckduckgo' "${START}"
result "start page has no search box and names no search engine" $?
grep -qF "content=\"default-src 'none';" "${START}"
result "start page content policy blocks every load by default" $?
grep -qF 'url.protocol === "https:" || url.protocol === "http:"' "${START}"
result "shortcuts accept web addresses only" $?

# --- Install, default browser, dock -------------------------------------------------------
has "${PREINSTALL}" '[Flatpak Preinstall org.chromium.Chromium]' && has "${PREINSTALL}" '[Flatpak Preinstall org.mozilla.firefox]'
result "Chromium preinstalls from Flathub; Firefox stays (preinstall removes what is dropped)" $?
defaults="$(sed -n '/^\[Default Applications\]$/,/^\[/p' "${MIME}")"
added="$(sed -n '/^\[Added Associations\]$/,$p' "${MIME}")"
ok=0
for t in text/html application/xhtml+xml x-scheme-handler/http x-scheme-handler/https; do
    grep -qxF "${t}=org.chromium.Chromium.desktop" <<<"${defaults}" || ok=1
    grep -qxF "${t}=org.chromium.Chromium.desktop;" <<<"${added}" || ok=1
done
result "Chromium is the default for web pages and links (the dock's preferred://browser)" "${ok}"
has "${STANDIN}" 'Name=Chromium' && has "${STANDIN}" 'MimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;'
result "first-start stand-in for the browser" $?
grep -qF '"org.chromium.Chromium.desktop",' "${RT}/bin/aevora-home" && ! grep -q 'org.mozilla.firefox' "${RT}/bin/aevora-home"
result "Home favourites show the Aevora browser" $?
has "${RT}/bundles/browser.list" 'org.chromium.Chromium|Aevora browser (Chromium): web browser' \
    && grep -qF -- '--install browser org.chromium.Chromium' "${RT}/bin/aevora-open-web"
result "the AI launchers offer the Aevora browser when none is installed" $?

builds "build.sh installs the policies" \
    "put \"\${RUNTIME}/browser/chromium/policies/recommended/aevora.json\" /usr/share/aevora/chromium/policies/recommended/aevora.json"
builds "build.sh installs the start page" \
    "put \"\${RUNTIME}/browser/chromium/start/index.html\" /usr/share/aevora/chromium/start/index.html"
builds "build.sh installs the boot rule" \
    "put \"\${RUNTIME}/browser/aevora-chromium-policy.conf\" /usr/lib/tmpfiles.d/aevora-chromium-policy.conf"
[[ "$(grep -cxF 'for app in org.chromium.Chromium io.github.kolunmi.Bazaar; do' "${BUILD}")" -eq 2 ]]
result "build.sh installs and checks the browser stand-in" $?
builds "build.sh asserts the preinstall" \
    "assert_line /usr/share/flatpak/preinstall.d/aevora-browser.preinstall '[Flatpak Preinstall org.chromium.Chromium]'"
builds "build.sh asserts the default browser" \
    "assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/https=org.chromium.Chromium.desktop'"
grep -qF '"browser policies do not point at the Aevora start page and colour"' "${BUILD}"
result "build.sh checks the installed policies" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
