#!/usr/bin/env bash
# The Aevora browser (docs/AEVORA-BROWSER.md): Chromium from Flathub with Aevora's policies, an
# offline start page, the default browser, and build.sh installing and asserting each piece.
# Also the ECHO side panel: the extension, its build-time packing and policies, and the
# aevora-echo: link handler (aevora-home ask-url), run with a stand-in for aevora-echo-native.
# Cheap and CI-safe: no image build and no Flatpak; needs python3 and openssl.
# Usage: bash tools/tests/test-aevora-browser.sh [path-to-aevora-home]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
PACK="${ROOT}/desktop/image/build_files/pack-echo.py"
AEVORA_HOME="${1:-${RT}/bin/aevora-home}"
EXT="${RT}/browser/echo-extension"
LINK_ENTRY="${RT}/applications/org.aevora.echo-link.desktop"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
POLICY="${RT}/browser/chromium/policies/recommended/aevora.json"
START="${RT}/browser/chromium/start/index.html"
TMPFILES="${RT}/browser/aevora-chromium-policy.conf"
PREINSTALL="${RT}/flatpak/aevora-browser.preinstall"
MIME="${RT}/kde-mimeapps.list"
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
    # Privacy defaults (round two), names and values checked against Chromium's policy_definitions
    # (each has can_be_recommended: true and supports chrome.* well before Flathub's 158).
    "BlockThirdPartyCookies": True,
    "HttpsOnlyMode": "force_balanced_enabled",   # HTTPS-First, balanced; recommendable from 129
    "MetricsReportingEnabled": False,             # usage and crash reports
    "SearchSuggestEnabled": False,
    "SafeBrowsingProtectionLevel": 1,             # standard protection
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
python3 -I - "${POLICY}" <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
want = {"BlockThirdPartyCookies": True, "HttpsOnlyMode": "force_balanced_enabled", "MetricsReportingEnabled": False,
        "SearchSuggestEnabled": False, "SafeBrowsingProtectionLevel": 1}
sys.exit(0 if all(p.get(k) == v for k, v in want.items()) else 1)
PY
result "privacy defaults (recommended): third-party cookies blocked, HTTPS-First, no reports, no suggestions, standard Safe Browsing" $?
# The person's settings are suggestions. Managed (enforced) in the repository: only the two quiet
# policies Chromium cannot take as recommended and that have no setting of their own.
managed="$(cd "${RT}/browser/chromium/policies/managed" 2>/dev/null && ls -A)"
python3 -I - "${RT}/browser/chromium/policies/managed/aevora-quiet.json" <<'PY'
import json, sys
try:
    p = json.load(open(sys.argv[1], encoding="utf-8"))
except (OSError, ValueError) as e:
    sys.exit(f"quiet policies unreadable: {e}")
sys.exit(0 if p == {"PromotionsEnabled": False, "SigninInterceptionEnabled": False} else f"unexpected: {p}")
PY
st=$?; [[ "${st}" -eq 0 && "${managed}" == $'aevora-privacy.json\naevora-quiet.json' ]]; st=$?  # R19 adds aevora-privacy.json
result "managed in the repository: the quiet pair (no promotions, no sign-in interception) and the R19 privacy file only" "${st}"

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
grep -qF '<meta name="color-scheme" content="light dark">' "${START}" && grep -qF '@media (prefers-color-scheme: dark)' "${START}"
result "start page follows the system: Dawn when light, Dusk when dark" $?
grep -qF '<div id="wordmark" aria-hidden="true">AEVORA</div>' "${START}" && grep -qF 'badge.style.setProperty("--hue", hueFor(' "${START}"
result "start page: a quiet Aevora wordmark, shortcuts in a grid with a colour of their own" $?

# --- Install, default browser, dock -------------------------------------------------------
has "${PREINSTALL}" '[Flatpak Preinstall org.chromium.Chromium]' && ! grep -rq 'org.mozilla.firefox' "${RT}"/flatpak/*.preinstall
result "Chromium preinstalls from Flathub; Firefox is no longer preinstalled (R19)" $?
defaults="$(sed -n '/^\[Default Applications\]$/,/^\[/p' "${MIME}")"
added="$(sed -n '/^\[Added Associations\]$/,$p' "${MIME}")"
ok=0
for t in text/html application/xhtml+xml x-scheme-handler/http x-scheme-handler/https; do
    grep -qxF "${t}=google-chrome.desktop;" <<<"${defaults}" || ok=1
    grep -qxF "${t}=google-chrome.desktop;" <<<"${added}" || ok=1
done
! grep -qE 'org\.mozilla\.firefox|org\.chromium\.Chromium' "${MIME}" || ok=1
result "R20: Chrome is the default for web pages and links (both sections), with no Chromium or Firefox fallback" "${ok}"
[[ ! -e "${RT}/applications/first-boot/org.chromium.Chromium.desktop" ]]; st=$?
result "no first-start stand-in for the browser (aevora-open-web offers it until it has downloaded)" "${st}"
grep -qF '    "google-chrome.desktop",' "${RT}/bin/aevora-home" && ! grep -qE '"org\.mozilla\.firefox|"org\.chromium\.Chromium' "${RT}/bin/aevora-home"
result "R20: Home favourites show the Aevora browser (Chrome)" $?
has "${RT}/bundles/browser.list" 'org.chromium.Chromium|Aevora browser (Chromium): web browser' \
    && grep -qF -- '--install browser org.chromium.Chromium' "${RT}/bin/aevora-open-web"
result "the AI launchers offer Chromium (the fallback bundle) when no browser is installed" $?

# aevora-open-web with no browser, or with Firefox only (R19: Firefox no longer counts): it offers
# to install the Aevora browser and does not run xdg-open. A copy with the
# system folders pointed away, so the machine running the test does not matter.
mkdir -p "${WORK}/web/bin" "${WORK}/web/data/applications"
sed -e 's#google-chrome-stable#web-test-chrome#g' -e 's# /var/lib/flatpak/exports/share# /nonexistent#' -e 's# /usr/local/share /usr/share; do# /nonexistent; do#' \
    "${RT}/bin/aevora-open-web" > "${WORK}/web/aevora-open-web"
printf '#!/usr/bin/bash\necho org.chromium.Chromium.desktop\n' > "${WORK}/web/bin/xdg-mime"
cat > "${WORK}/web/bin/xdg-open" <<'SH'
#!/usr/bin/bash
echo "$@" >> "${WEB_LOG}"
SH
cat > "${WORK}/web/bin/kdialog" <<'SH'
#!/usr/bin/bash
echo asked >> "${WEB_LOG}"
exit 1
SH
cat > "${WORK}/web/chrome-stub" <<'SH'
#!/usr/bin/bash
echo "chrome $*" >> "${WEB_LOG}"
SH
chmod +x "${WORK}/web/bin/"* "${WORK}/web/chrome-stub"
grep -qF 'exec google-chrome-stable' "${RT}/bin/aevora-open-web"
result "R20: aevora-open-web runs Google Chrome first, before any Chromium handling" $?
open_web() {  # open_web: run the copy with the stand-ins; prints what they were asked
    : > "${WORK}/web/log"
    env PATH="${WORK}/web/bin:${PATH}" HOME="${WORK}/home" XDG_DATA_HOME="${WORK}/web/data" WEB_LOG="${WORK}/web/log" \
        bash "${WORK}/web/aevora-open-web" https://example.org/ >/dev/null 2>&1
    cat "${WORK}/web/log"
}
[[ "$(grep -c '/nonexistent' "${WORK}/web/aevora-open-web")" -eq 2 ]]; st=$?
[[ "${st}" -eq 0 && "$(open_web)" == asked ]]; st=$?
touch "${WORK}/web/data/applications/org.mozilla.firefox.desktop"
[[ "${st}" -eq 0 && "$(open_web)" == asked ]]; st=$?
result "aevora-open-web offers the browser when none is installed, Firefox not counting" "${st}"
# An entry whose TryExec is absent (an old Aevora copy of Chromium's, with Chromium removed) does
# not count as a browser, so the offer shows and xdg-open stays unused.
rm -f "${WORK}/web/data/applications/org.mozilla.firefox.desktop"
printf '[Desktop Entry]\nType=Application\nName=Aevora Browser\nExec=chromium %%U\nTryExec=%s\n' "${WORK}/web/absent/org.chromium.Chromium" \
    > "${WORK}/web/data/applications/org.chromium.Chromium.desktop"
[[ "$(open_web)" == asked ]]; st=$?
mkdir -p "${WORK}/web/absent"; printf '#!/bin/sh\n' > "${WORK}/web/absent/org.chromium.Chromium"; chmod +x "${WORK}/web/absent/org.chromium.Chromium"
[[ "${st}" -eq 0 && "$(open_web)" == "https://example.org/" ]]; st=$?
rm -f "${WORK}/web/data/applications/org.chromium.Chromium.desktop"
result "aevora-open-web: Aevora's browser entry without Chromium installed offers the install and does not run xdg-open" "${st}"

# R20: with Chrome present, aevora-open-web runs it directly, never asks, and does not use the
# default handler (even when that is Chromium); with Chromium only it still opens through xdg-open.
cp "${WORK}/web/chrome-stub" "${WORK}/web/bin/web-test-chrome"
[[ "$(open_web)" == "chrome https://example.org/" ]]; st=$?
rm -f "${WORK}/web/bin/web-test-chrome"
result "R20: aevora-open-web prefers Chrome when it is installed (no xdg-open, no install offer)" "${st}"

builds "build.sh installs the policies" \
    "put \"\${RUNTIME}/browser/chromium/policies/recommended/aevora.json\" /usr/share/aevora/chromium/policies/recommended/aevora.json"
builds "build.sh installs the start page" \
    "put \"\${RUNTIME}/browser/chromium/start/index.html\" /usr/share/aevora/chromium/start/index.html"
builds "build.sh installs the boot rule" \
    "put \"\${RUNTIME}/browser/aevora-chromium-policy.conf\" /usr/lib/tmpfiles.d/aevora-chromium-policy.conf"
[[ "$(grep -c 'applications/first-boot/' "${BUILD}")" -eq 1 && "$(grep -c 'first-boot/org.chromium' "${BUILD}")" -eq 0 ]]; st=$?
result "build.sh installs only the app store stand-in" "${st}"
builds "build.sh asserts the preinstall" \
    "assert_line /usr/share/flatpak/preinstall.d/aevora-browser.preinstall '[Flatpak Preinstall org.chromium.Chromium]'"
builds "build.sh asserts the default browser" \
    "assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/https=google-chrome.desktop;'"
grep -qF 'kicker-extra-favoritesrc names Chromium or Firefox' "${BUILD}"
result "R20: build.sh checks the menu favourites name no Chromium or Firefox entry" $?
grep -qF '"browser policies do not point at the Aevora start page and colour"' "${BUILD}"
result "build.sh checks the installed policies" $?

# --- Aevora Browser: the name and icon in the menu, dock and Home -----------------------------
# R20: Chrome's own entry is Aevora Browser (renamed in the image); the login step no longer writes
# a Chromium copy under that name and takes back its own unedited one, so Chromium shows as itself.
LAUNCHER="${RT}/libexec/aevora-browser-launcher"
[[ ! -e "${RT}/browser/org.chromium.Chromium.desktop" ]] && ! grep -qF 'org.chromium.Chromium.desktop" /usr/share/aevora/browser' "${BUILD}" \
    && ! grep -qF '/usr/share/aevora/browser/org.chromium.Chromium.desktop' "${BUILD}"
result "R20: the image ships no Chromium entry named Aevora Browser" $?
[[ -s "${RT}/icons/Aevora/scalable/apps/org.aevora.browser.svg" && -s "${RT}/icons/AevoraDark/scalable/apps/org.aevora.browser.svg" ]] \
    && grep -qF '"apps/org.aevora.browser.svg": lambda: letter_tile(' "${RT}/tools/make-icons.py"
result "Aevora Browser has its own letter-tile icon in both icon themes" $?
# The login step, run against a scratch home.
launch() {  # launch: run the login step with a scratch home
    env HOME="${WORK}/lh" XDG_DATA_HOME="${WORK}/lh/data" XDG_STATE_HOME="${WORK}/lh/state" bash "${LAUNCHER}"
}
dest="${WORK}/lh/data/applications/org.chromium.Chromium.desktop"
stamp="${WORK}/lh/state/aevora/browser-launcher-written"
written() {  # written: Aevora's copy and its stamp, as the pre-R20 login step left them
    rm -rf "${WORK}/lh"; mkdir -p "${WORK}/lh/data/applications" "${WORK}/lh/state/aevora"
    printf '[Desktop Entry]\nName=Aevora Browser\nExec=/usr/bin/flatpak run org.chromium.Chromium\nX-Aevora-Managed=browser\n' > "${dest}"
    sha256sum < "${dest}" | cut -d' ' -f1 > "${stamp}"
}
written; launch && [[ ! -e "${dest}" ]]; result "login step removes its own unedited Chromium copy" $?
written; launch; launch && [[ ! -e "${dest}" ]]; result "login step does not write the copy again" $?
rm -rf "${WORK}/lh"; launch && [[ ! -e "${dest}" && ! -e "${WORK}/lh/data/applications" ]]
result "login step writes nothing for a new person" $?
written; echo 'Name=My browser' >> "${dest}"; cp "${dest}" "${WORK}/edited"; launch && cmp -s "${WORK}/edited" "${dest}"
result "a copy the person edited is kept" $?
written; rm -f "${stamp}"; cp "${dest}" "${WORK}/nostamp"; launch && cmp -s "${WORK}/nostamp" "${dest}"
result "a marked copy with no record of what was written is kept" $?
written; printf '[Desktop Entry]\nName=Mine\n' > "${dest}"; sha256sum < "${dest}" | cut -d' ' -f1 > "${stamp}"
launch && [[ "$(cat "${dest}")" == $'[Desktop Entry]\nName=Mine' ]]; result "the person's own file (no mark) is kept" $?
written; mv "${dest}" "${WORK}/target"; ln -s "${WORK}/target" "${dest}"
launch && [[ -L "${dest}" && -s "${WORK}/target" ]]; result "a link is kept" $?
builds "build.sh installs the login step" \
    "put_exec \"\${RUNTIME}/libexec/aevora-browser-launcher\" /usr/libexec/aevora/aevora-browser-launcher"
builds "build.sh enables the login step" "systemctl --global enable aevora-browser-launcher.service"
has "${RT}/systemd/aevora-browser-launcher.service" 'ExecStart=/usr/libexec/aevora/aevora-browser-launcher' \
    && has "${RT}/systemd/aevora-browser-launcher.service" 'WantedBy=plasma-workspace.target' \
    && has "${RT}/systemd/aevora-browser-launcher.service" 'Before=plasma-plasmashell.service'
result "login step runs before the desktop starts" $?
builds "build.sh installs the managed quiet policies" \
    "put \"\${RUNTIME}/browser/chromium/policies/managed/aevora-quiet.json\" /usr/share/aevora/chromium/policies/managed/aevora-quiet.json"

# --- ECHO side panel: the extension -----------------------------------------------------
python3 -I - "${EXT}" <<'PY'
import json, pathlib, re, sys
ext = pathlib.Path(sys.argv[1])
try:
    m = json.loads((ext / "manifest.json").read_text(encoding="utf-8"))
except (OSError, ValueError) as e:
    sys.exit(f"manifest unreadable: {e}")
checks = {
    "Manifest V3": m.get("manifest_version") == 3,
    "named ECHO": m.get("name") == "ECHO",
    "plain version": re.fullmatch(r"\d+(\.\d+){0,3}", str(m.get("version", ""))) is not None,
    # activeTab + scripting: read the page in front only when the person asks (no host access)
    "side panel, activeTab and scripting only": m.get("permissions") == ["sidePanel", "activeTab", "scripting"],
    "side panel page exists": (ext / m.get("side_panel", {}).get("default_path", "-")).is_file(),
    "service worker exists": (ext / m.get("background", {}).get("service_worker", "-")).is_file(),
    "no site access": not {"host_permissions", "content_scripts", "optional_permissions",
                           "optional_host_permissions", "externally_connectable", "key"} & set(m),
}
failed = [name for name, ok in checks.items() if not ok]
sys.exit(f"manifest: {failed}" if failed else 0)
PY
result "ECHO extension manifest: valid MV3, a side panel and the page in front on request, nothing else" $?
grep -qF 'return "aevora-echo:ask?q=" + encodeURIComponent(question);' "${EXT}/echo-link.js" \
    && grep -qF 'window.location.href = askLink(question);' "${EXT}/panel.js"
result "the panel sends the question as an encoded aevora-echo:ask link" $?
ok=0
for a in summarise explain translate; do
    [[ "$(grep -c "data-action=\"${a}\"" "${EXT}/panel.html")" -eq 1 ]] || ok=1
done
grep -qF '>Summarise this page</button>' "${EXT}/panel.html" && grep -qF '>Explain selection</button>' "${EXT}/panel.html" \
    && grep -qF '>Translate selection</button>' "${EXT}/panel.html" || ok=1
result "the panel has Summarise this page, Explain selection and Translate selection" "${ok}"
! grep -Eiq '(https?|wss?|ftp)://|<(iframe|object|embed|link)[[:space:]>]' "${EXT}"/*.html "${EXT}"/*.js \
    && [[ "$(grep -o '<script[^>]*>' "${EXT}/panel.html")" == $'<script src="echo-link.js">\n<script src="panel.js">' ]]; st=$?
result "the panel loads nothing from the network and runs only its own script" "${st}"

# --- ECHO side panel: packed and named in policy at build time ----------------------------
mkdir -p "${WORK}/tmp"
id="$(TMPDIR="${WORK}/tmp" python3 -I "${PACK}" "${EXT}" "${WORK}/chromium")"
[[ "${id}" =~ ^[a-p]{32}$ ]]; st=$?; result "pack-echo.py prints an extension id" "${st}"
python3 -I - "${WORK}/chromium" "${id}" "${EXT}" "${WORK}" <<'PY'
import hashlib, json, pathlib, struct, subprocess, sys, zipfile, io
out, ext_id, src, work = pathlib.Path(sys.argv[1]), sys.argv[2], pathlib.Path(sys.argv[3]), pathlib.Path(sys.argv[4])

def fields(buf):  # length-delimited protobuf fields: [(number, bytes)]
    i, res = 0, []
    while i < len(buf):
        key = shift = 0
        while True:
            b = buf[i]; i += 1; key |= (b & 0x7F) << shift; shift += 7
            if not b & 0x80: break
        n = shift = 0
        while True:
            b = buf[i]; i += 1; n |= (b & 0x7F) << shift; shift += 7
            if not b & 0x80: break
        if key & 7 != 2: sys.exit("unexpected protobuf wire type")
        res.append((key >> 3, buf[i:i + n])); i += n
    return res

crx = (out / "echo" / "echo.crx").read_bytes()
magic, version, hlen = crx[:4], *struct.unpack("<II", crx[4:12])
if magic != b"Cr24" or version != 3: sys.exit("not a CRX3 file")
header, archive = crx[12:12 + hlen], crx[12 + hlen:]
top = fields(header)
proof = dict(fields(next(v for k, v in top if k == 2)))
signed = next(v for k, v in top if k == 10000)
crx_id = dict(fields(signed))[1]
pub, sig = proof[1], proof[2]
if hashlib.sha256(pub).digest()[:16] != crx_id: sys.exit("crx id is not the public key's")
if crx_id.hex().translate(str.maketrans("0123456789abcdef", "abcdefghijklmnop")) != ext_id: sys.exit("printed id is not the crx id")
(work / "pub.der").write_bytes(pub); (work / "sig").write_bytes(sig)
msg = b"CRX3 SignedData\x00" + struct.pack("<I", len(signed)) + signed + archive
ok = subprocess.run(["openssl", "dgst", "-sha256", "-verify", str(work / "pub.der"), "-keyform", "DER",
                     "-signature", str(work / "sig")], input=msg, capture_output=True)
if ok.returncode != 0: sys.exit("CRX signature does not verify")
z = zipfile.ZipFile(io.BytesIO(archive))
want = {p.relative_to(src).as_posix(): p.read_bytes() for p in src.rglob("*") if p.is_file()}
if {n: z.read(n) for n in z.namelist()} != want: sys.exit("CRX does not hold exactly the extension's files")
policy = json.loads((out / "policies" / "managed" / "aevora-echo.json").read_text(encoding="utf-8"))
if policy != {"ExtensionInstallForcelist": [f"{ext_id};file:///app/chromium/policies/aevora/echo/update.xml",
                                            "ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"],
              "AutoLaunchProtocolsFromOrigins": [{"protocol": "aevora-echo",
                                                  "allowed_origins": [f"chrome-extension://{ext_id}"]}]}:
    sys.exit(f"unexpected ECHO policies: {policy}")
xml = (out / "echo" / "update.xml").read_text(encoding="utf-8")
version = json.loads((src / "manifest.json").read_text(encoding="utf-8"))["version"]
if f"<app appid='{ext_id}'>" not in xml or f"codebase='file:///app/chromium/policies/aevora/echo/echo.crx' version='{version}'" not in xml:
    sys.exit("update manifest does not point at the CRX")
PY
result "pack-echo.py: signed CRX3 of exactly the extension, id from its key, update manifest, policies naming that id" $?
# uBlock Origin Lite: id from its project page (github.com/uBlockOrigin/uBOL-home, Chrome Web Store
# link), installed from the Web Store's update service. In ECHO's list because Chromium takes one
# file's value per policy (config_dir_policy_loader.cc), so a second forcelist file would drop one.
python3 -I -c 'import json, sys; l = json.load(open(sys.argv[1]))["ExtensionInstallForcelist"]; sys.exit(0 if "ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx" in l and len(l) == 2 else 1)' \
    "${WORK}/chromium/policies/managed/aevora-echo.json"
result "uBlock Origin Lite is force-installed from the Chrome Web Store, in the one forcelist" $?
! grep -rqa 'PRIVATE KEY' "${WORK}/chromium" && [[ -z "$(ls -A "${WORK}/tmp")" ]] && [[ -z "$(find "${ROOT}/desktop" -name '*.pem' -o -name '*.crx')" ]] \
    && ! grep -rqa -- '-----BEGIN [A-Z ]*PRIVATE KEY' "${ROOT}/desktop"
result "no signing key is written out or kept in the repository" $?
other="$(python3 -I "${PACK}" "${EXT}" "${WORK}/again")"
[[ "${other}" =~ ^[a-p]{32}$ && "${other}" != "${id}" ]]; st=$?
result "each build makes its own key (a new id each time)" "${st}"

# --- ECHO side panel: the aevora-echo: link handler --------------------------------------
mkdir -p "${WORK}/bin" "${WORK}/home"
# Stand-in for the native ECHO (aevora-echo-native, E15: the only ECHO): records each argument
# it was given, NUL-terminated. The question comes after --ask, as one argument.
cat > "${WORK}/bin/aevora-echo-native" <<'SH'
#!/usr/bin/bash
printf '%s\0' "$@" > "${ECHO_ARGS}.tmp" && mv "${ECHO_ARGS}.tmp" "${ECHO_ARGS}"
SH
printf '#!/usr/bin/bash\nexit 0\n' > "${WORK}/bin/notify-send"
chmod +x "${WORK}/bin/"*
ask_url() {  # ask_url URL...: run the handler as the desktop entry does; sets rc
    rm -f "${WORK}/args"
    (cd "${WORK}" && env PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" \
        ECHO_ARGS="${WORK}/args" python3 "${AEVORA_HOME}" ask-url "$@" >/dev/null 2>&1)
    rc=$?
}
echo_got() {  # echo_got: wait up to 3 s for the stand-in, then print its arguments, one per line
    for _ in $(seq 30); do [[ -e "${WORK}/args" ]] && break; sleep 0.1; done
    [[ -e "${WORK}/args" ]] && python3 -I -c 'import sys; a = open(sys.argv[1], "rb").read().split(b"\0")[:-1]; print(len(a)); [print(repr(x.decode())) for x in a]' "${WORK}/args"
}
nasty=$'$(touch pwned) `touch pwned`; touch pwned && rm -rf ~ | cat "a" \'b\' \\ > out < in * ?\nsecond line\t--help'
url="aevora-echo:ask?q=$(python3 -I -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "${nasty}")"
ask_url "${url}"
want="$(printf "2\n'--ask'\n"; python3 -I -c 'import sys; print(repr(sys.argv[1]))' "${nasty}")"
got="$(echo_got)"
[[ "${rc}" -eq 0 && "${got}" == "${want}" && ! -e "${WORK}/pwned" && ! -e "${WORK}/out" ]]; st=$?
result "shell metacharacters reach ECHO as one argument, decoded, never run" "${st}"
[[ "${got}" == "${want}" ]] || printf '     got: %s\n' "${got}"
ask_url 'aevora-echo:ask?q=-n'
[[ "${rc}" -eq 0 && "$(echo_got)" == "$(printf "2\n'--ask'\n'-n'")" ]]; st=$?
result "a question that looks like an option is still just the question" "${st}"
ask_url 'aevora-echo:ask?q=a%00b%1Bc'
[[ "${rc}" -eq 0 && "$(echo_got)" == "$(printf "2\n'--ask'\n'a b c'")" ]]; st=$?
result "control characters in the question become spaces" "${st}"
ask_url "aevora-echo:ask?q=$(printf 'x%.0s' $(seq 2500))"
[[ "${rc}" -eq 0 && "$(echo_got)" == "$(printf "2\n'--ask'\n'%s'" "$(printf 'x%.0s' $(seq 2000))")" ]]; st=$?
result "a very long question is cut to 2000 characters" "${st}"
ask_url $'aevora-echo:ask?q=a%E2%80%AEb%E2%80%A8c%E2%80%A9d%C2%A0e%E2%80%8Bf'
[[ "${rc}" -eq 0 && "$(echo_got)" == $'2\n\'--ask\'\n\'a b c d\\xa0e f\'' ]]; st=$?
result "format and line/paragraph separator characters (U+202E, U+2028...) become spaces" "${st}"
refused=0
for bad in 'aevora-echo:launch?q=konsole' 'aevora-echo:open?q=x' 'aevora-echo:run?cmd=rm' \
           'aevora-echo://ask?q=x' 'aevora-echo:ask/../launch?q=x' 'aevora-echo:ask?q=x&cmd=y' \
           'aevora-echo:ask?cmd=y' 'aevora-echo:ask?q=a&q=b' 'aevora-echo:ask?q=x#run' \
           'aevora-echo:ask?q=%FF' 'aevora-echo:ask' 'aevora-echo:ask?q=' 'aevora-echo:ask?q=%20%0A%09%20' 'aevora-echo:ask?q=%E2%80%AE' 'https://example.org/ask?q=x' 'file:///usr/bin/konsole' ''; do
    ask_url "${bad}"
    [[ "${rc}" -eq 2 ]] || { refused=1; echo "     not refused: ${bad}"; }
done
ask_url 'aevora-echo:ask?q=a' 'aevora-echo:ask?q=b'
[[ "${rc}" -eq 2 ]] || { refused=1; echo "     not refused: two links"; }
sleep 0.3
[[ ! -e "${WORK}/args" ]] || refused=1
result "anything but aevora-echo:ask?q=... is refused and never reaches ECHO" "${refused}"
has "${LINK_ENTRY}" 'Exec=aevora-home ask-url %u' && has "${LINK_ENTRY}" 'MimeType=x-scheme-handler/aevora-echo;' \
    && has "${LINK_ENTRY}" 'NoDisplay=true'
result "aevora-echo: links open the handler (hidden desktop entry)" $?
grep -qxF 'x-scheme-handler/aevora-echo=org.aevora.echo-link.desktop' <<<"${defaults}" \
    && grep -qxF 'x-scheme-handler/aevora-echo=org.aevora.echo-link.desktop;' <<<"${added}"
result "the handler is the default for aevora-echo: links" $?
# The panel's page actions, built by echo-link.js (node) from oversize, untidy page text: each
# link is within what the handler keeps, ask-url accepts it, and ECHO gets the question whole.
cat > "${WORK}/links.js" <<'JS'
const m = require(process.argv[2]);
const big = ("Héllo \u{1F600} wörld $(touch pwned) & q=1 #frag %41\u202E\u0000\t\n\n\n").repeat(400) + "\uD800 tail";
const out = [];
for (const [action, page] of [["summarise", { title: "A page & its \"title\"", text: big }],
                              ["explain", { text: big }], ["translate", { text: big }]]) {
  const q = m.buildQuestion(action, page, "British English");
  out.push([action, Array.from(q).length, m.askLink(q), q]);
}
out.push(["empty", m.buildQuestion("explain", { text: " \n\t " }, "English") === "" ? 0 : 1, "", ""]);
console.log(JSON.stringify(out));
JS
node "${WORK}/links.js" "${EXT}/echo-link.js" > "${WORK}/links.json" 2>/dev/null; st=$?
python3 -I -c '
import json, sys
links = json.load(open(sys.argv[1]))
leads = {"summarise": "Summarise this web page", "explain": "Explain this", "translate": "Translate this into British English:"}
for action, n, url, q in links[:3]:
    if not (1900 <= n <= 2000 and q.startswith(leads[action]) and q.endswith("…") and url.startswith("aevora-echo:ask?q=")):
        sys.exit(f"{action}: {n} characters")
sys.exit(1 if links[3][1] else 0)' "${WORK}/links.json" || st=1
for i in 0 1 2; do
    [[ "${st}" -eq 0 ]] || break
    url="$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))[int(sys.argv[2])][2])' "${WORK}/links.json" "${i}")"
    want="$(python3 -I -c 'import json, sys; q = json.load(open(sys.argv[1]))[int(sys.argv[2])][3]; print(2); print(repr("--ask")); print(repr(q))' "${WORK}/links.json" "${i}")"
    ask_url "${url}"
    [[ "${rc}" -eq 0 && "$(echo_got)" == "${want}" && ! -e "${WORK}/pwned" ]] || { st=1; echo "     link ${i} not taken whole"; }
done
result "page actions: oversize text trimmed to the handler's 2000 characters, ask-url accepts each link, ECHO gets it whole" "${st}"
builds "build.sh packs ECHO and writes its policies" \
    "ECHO_ID=\"\$(python3 /ctx/pack-echo.py \"\${RUNTIME}/browser/echo-extension\" /usr/share/aevora/chromium)\""
builds "build.sh installs the link handler" \
    "put \"\${RUNTIME}/applications/org.aevora.echo-link.desktop\" /usr/share/applications/org.aevora.echo-link.desktop"
builds "build.sh asserts the link handler is the default" \
    "assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/aevora-echo=org.aevora.echo-link.desktop'"
grep -qF '"ECHO id differs between the CRX, the policies and the update manifest"' "${BUILD}"
result "build.sh checks the installed ECHO policies" $?

# --- R19: Firefox no longer preinstalled, and removed from existing machines (Elisa stays) --------
# flatpak preinstall uninstalls an app it installed once it drops off the lists; the user chose
# that, so nothing may list it again.
[[ ! -e "${RT}/libexec/aevora-keep-flatpaks" ]] \
    && ! grep -qE '^(put|put_exec) .*aevora-keep-flatpaks|systemctl enable .*aevora-keep-flatpaks' "${BUILD}"; st=$?
result "Firefox is not kept on existing machines (no keep step)" "${st}"
builds "build.sh removes the apps Aevora does not ship" \
    "R19_REMOVE=(kwrite kfind kjournald filelight kde-partitionmanager plasma-welcome input-remapper)"
builds "build.sh removes them with dnf, nothing else" "dnf -y remove --noautoremove \"\${R19_REMOVE[@]}\""
grep -qF "for p in \"\${R19_REMOVE[@]}\" firefox; do" "${BUILD}" \
    && grep -qF "\"org.mozilla.firefox is still preinstalled: R19 removed it\"" "${BUILD}" \
    && grep -qF '"input-remapper autostart still shipped"' "${BUILD}"
result "build.sh checks the removed packages, the Firefox preinstall and the autostart are gone" $?

# --- R19: ad and tracker blocking, Privacy Sandbox, DNS ---------------------------------------
# Managed because none can be recommended (no can_be_recommended in Chromium's policy_definitions);
# each name is in Flathub's Chromium 159 binary. DnsOverHttpsMode off: Shield's systemd-resolved
# already sends DNS to Quad9 over TLS, and Chromium's own DoH would go around it.
python3 -I - "${RT}/browser/chromium/policies/managed/aevora-privacy.json" "${POLICY}" <<'PY'
import json, sys
try:
    p = json.load(open(sys.argv[1], encoding="utf-8"))
    rec = json.load(open(sys.argv[2], encoding="utf-8"))
except (OSError, ValueError) as e:
    sys.exit(f"R19 policies unreadable: {e}")
want = {
    "AdsSettingForIntrusiveAdsSites": 2,          # 2 = BlockAds on sites with intrusive ads
    "PrivacySandboxAdTopicsEnabled": False,
    "PrivacySandboxSiteEnabledAdsEnabled": False,
    "PrivacySandboxAdMeasurementEnabled": False,
    "PrivacySandboxPromptEnabled": False,
    "DnsOverHttpsMode": "off",
}
if p != want:
    sys.exit(f"unexpected: {p}")
if set(p) & set(rec):
    sys.exit(f"also recommended: {set(p) & set(rec)}")
PY
result "R19 managed: intrusive ads blocked, Privacy Sandbox ads and prompt off, Chromium DoH off (Shield's DoT)" $?
python3 -I - "${RT}/browser/chromium/policies/managed" "${WORK}/chromium/policies/managed/aevora-echo.json" <<'PY'
import json, pathlib, sys
repo = [f.name for f in pathlib.Path(sys.argv[1]).glob("*.json")
        if "ExtensionInstallForcelist" in json.load(open(f, encoding="utf-8"))]
forcelist = json.load(open(sys.argv[2], encoding="utf-8"))["ExtensionInstallForcelist"]
ublock = "ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"
sys.exit(0 if not repo and forcelist.count(ublock) == 1 else f"forcelist in {repo}, uBlock x{forcelist.count(ublock)}")
PY
result "R19: uBlock Origin Lite (Web Store id checked 11 Dec) stays in the one forcelist; no other managed file names one" $?
builds "build.sh installs the R19 managed privacy policies" \
    "put \"\${RUNTIME}/browser/chromium/policies/managed/aevora-privacy.json\" /usr/share/aevora/chromium/policies/managed/aevora-privacy.json"
grep -qF '"browser R19 privacy policies missing or changed"' "${BUILD}"
result "build.sh checks the installed R19 policies and the single forcelist" $?

# --- R20: Google Chrome, the Aevora browser -------------------------------------------------
# Google's signed RPM from its own repository (gpgcheck on, key over HTTPS), moved out of /opt
# (machine state on an image system) to /usr/lib/google/chrome, the repository and its cron job
# off afterwards, and Aevora's policies copied to where Chrome reads them.
builds "build.sh adds Google's repository with its signing key over HTTPS" "gpgkey=https://dl.google.com/linux/linux_signing_key.pub"
builds "build.sh uses Google's own Chrome repository" "baseurl=https://dl.google.com/linux/chrome/rpm/stable/x86_64"
[[ "$(sed -n '/^\[google-chrome\]$/,/^EOF_REPO$/p' "${BUILD}" | grep -cxE 'gpgcheck=1|enabled=1')" -eq 2 ]] \
    && ! grep -qiE 'sslverify *= *(0|false)|(^|[^_])gpgcheck *= *0|--nogpgcheck|--no-check-certificate|--insecure' "${BUILD}"
result "build.sh: Google's repository has gpgcheck=1 and nothing turns TLS or GPG checks off" $?
builds "build.sh installs google-chrome-stable" \
    "dnf -y install --setopt=install_weak_deps=False --setopt=exclude=\"\${CHROME_EXCLUDE}\" google-chrome-stable"
builds "build.sh stops Google's script adding its repository" \
    "printf '%s\n' 'repo_add_once=\"false\"' 'repo_reenable_on_distupgrade=\"false\"' > /etc/default/google-chrome"
builds "build.sh moves Chrome out of /opt" "mv /opt/google/chrome /usr/lib/google/chrome"
builds "build.sh points the command at the moved Chrome" "ln -sfn /usr/lib/google/chrome/google-chrome /usr/bin/google-chrome-stable"
builds "build.sh removes the cron job and the repository" "rm -f /etc/cron.daily/google-chrome /etc/yum.repos.d/google-chrome.repo"
builds "build.sh links /opt/google/chrome back at boot, without replacing /var/opt/google" \
    "printf '%s\n' 'd /var/opt 0755 root root -' 'd /var/opt/google 0755 root root -' 'L /var/opt/google/chrome - - - - /usr/lib/google/chrome' \\"
! grep -qF 'L+ /var/opt/google' "${BUILD}"
result "build.sh never uses L+ on /var/opt/google" $?
builds "build.sh re-points Chrome's links and files that name /opt/google/chrome" \
    "done < <({ rpm -ql google-chrome-stable; find /usr/bin /etc/alternatives -maxdepth 1 -lname '/opt/google/chrome/*'; } | sort -u)"
builds "build.sh names Chrome's entry Aevora Browser" 'rename_app /usr/share/applications/google-chrome.desktop "Aevora Browser"'
builds "build.sh installs the policies for Chrome" \
    "for f in managed/aevora-quiet.json managed/aevora-privacy.json managed/aevora-echo.json recommended/aevora.json; do"
st=0
for msg in '"Chrome is not installed under /usr/lib/google/chrome"' "Chrome policies block Google sign-in, sync or passwords: {found}" \
           "Chrome policies do not point at the host's Aevora folder" "Google's Chrome repository or its cron job left enabled" \
           "assert_line /usr/share/applications/google-chrome.desktop 'Icon=org.aevora.browser'" \
           "assert_line /etc/xdg/kde-mimeapps.list 'text/html=google-chrome.desktop;'"; do
    grep -qF -- "${msg}" "${BUILD}" || { echo "     build.sh lacks: ${msg}"; st=1; }
done
result "build.sh asserts Chrome under /usr/lib/google/chrome, its policies, no sign-in block, the default" "${st}"
# Chrome is the browser for Google-account sync of bookmarks and passwords (the user's choice):
# no Aevora policy may block sign-in, sync or the password manager.
python3 -I - "${RT}/browser/chromium/policies" <<'PY'
import json, pathlib, sys
BLOCKING = {"BrowserSignin", "SyncDisabled", "SyncTypesListDisabled", "PasswordManagerEnabled", "RestrictSigninToPattern"}
found = []
for f in sorted(pathlib.Path(sys.argv[1]).rglob("*.json")):
    found += [f"{f.name}: {k}" for k in json.load(open(f, encoding="utf-8")) if k in BLOCKING]
sys.exit(f"sign-in or sync blocked: {found}" if found else 0)
PY
result "R20: no policy blocks Google sign-in, sync or the password manager" $?
# The policies Chrome gets, made with build.sh's own sed line, from this test's pack-echo run.
mkdir -p "${WORK}/chrome/policies/managed" "${WORK}/chrome/policies/recommended" "${WORK}/chrome/out"
cp "${POLICY}" "${WORK}/chrome/policies/recommended/"
cp "${WORK}/chromium/policies/managed/aevora-echo.json" "${WORK}/chrome/policies/managed/"
SANDBOX_AEVORA="$(sed -n 's/^SANDBOX_AEVORA=//p' "${BUILD}")"
export SANDBOX_AEVORA  # read by the eval'd sed line below
sed_args="$(grep -F "sed -e \"s#\${SANDBOX_AEVORA}#file:///usr/share/aevora/chromium/#g\"" "${BUILD}" | head -1 | sed 's/ \\$//; s/^ *sed //')"
st=0
for f in managed/aevora-echo.json recommended/aevora.json; do
    eval "sed ${sed_args} \"\${WORK}/chrome/policies/${f}\"" > "${WORK}/chrome/out/${f##*/}" || st=1
done
python3 -I - "${WORK}/chrome/out" "${id}" <<'PY' || st=1
import json, sys
d, ext = sys.argv[1:]
rec = json.load(open(f"{d}/aevora.json")); echo = json.load(open(f"{d}/aevora-echo.json"))
start = "file:///usr/share/aevora/chromium/start/index.html"
ok = rec["HomepageLocation"] == rec["NewTabPageLocation"] == start and rec["RestoreOnStartupURLs"] == [start] \
    and echo["ExtensionInstallForcelist"][0] == f"{ext};file:///usr/share/aevora/chromium/echo/update-chrome.xml"
sys.exit(0 if ok else "Chrome policies do not name the host's folder")
PY
result "Chrome's policies (build.sh's sed) name the start page and ECHO's manifest where the host has them" "${st}"

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
