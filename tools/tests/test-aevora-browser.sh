#!/usr/bin/env bash
# The Aevora browser (docs/AEVORA-BROWSER.md): Chromium from Flathub with Aevora's policies, an
# offline start page, the default browser, and build.sh installing and asserting each piece.
# Also the ECHO side panel: the extension, its build-time packing and policies, and the
# aevora-echo: link handler (aevora-home ask-url), run with a stand-in for aevora-echo.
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
result "the person's settings are suggestions: no managed policies in the repository (only ECHO's, made at build time)" "${managed}"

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
    grep -qxF "${t}=org.chromium.Chromium.desktop;org.mozilla.firefox.desktop;" <<<"${defaults}" || ok=1
    grep -qxF "${t}=org.chromium.Chromium.desktop;org.mozilla.firefox.desktop;" <<<"${added}" || ok=1
done
result "Chromium is the default for web pages and links, Firefox next while it is missing" "${ok}"
[[ ! -e "${RT}/applications/first-boot/org.chromium.Chromium.desktop" ]]; st=$?
result "no first-start stand-in for the browser (Firefox serves until Chromium has downloaded)" "${st}"
grep -qF '"org.chromium.Chromium.desktop",' "${RT}/bin/aevora-home" && ! grep -q 'org.mozilla.firefox' "${RT}/bin/aevora-home"
result "Home favourites show the Aevora browser" $?
has "${RT}/bundles/browser.list" 'org.chromium.Chromium|Aevora browser (Chromium): web browser' \
    && grep -qF -- '--install browser org.chromium.Chromium' "${RT}/bin/aevora-open-web"
result "the AI launchers offer the Aevora browser when none is installed" $?

# aevora-open-web with Firefox only: the default list names Chromium (missing) first, Firefox is
# found and used; with neither installed it still offers to install the browser. A copy with the
# system folders pointed away, so the machine running the test does not matter.
mkdir -p "${WORK}/web/bin" "${WORK}/web/data/applications"
sed -e 's# /var/lib/flatpak/exports/share# /nonexistent#' -e 's# /usr/local/share /usr/share; do# /nonexistent; do#' \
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
chmod +x "${WORK}/web/bin/"*
open_web() {  # open_web: run the copy with the stand-ins; prints what they were asked
    : > "${WORK}/web/log"
    env PATH="${WORK}/web/bin:${PATH}" HOME="${WORK}/home" XDG_DATA_HOME="${WORK}/web/data" WEB_LOG="${WORK}/web/log" \
        bash "${WORK}/web/aevora-open-web" https://example.org/ >/dev/null 2>&1
    cat "${WORK}/web/log"
}
[[ "$(grep -c '/nonexistent' "${WORK}/web/aevora-open-web")" -eq 2 ]]; st=$?
[[ "${st}" -eq 0 && "$(open_web)" == asked ]]; st=$?
touch "${WORK}/web/data/applications/org.mozilla.firefox.desktop"
[[ "${st}" -eq 0 && "$(open_web)" == "https://example.org/" ]]; st=$?
result "aevora-open-web offers the browser when none is installed and uses Firefox while Chromium is missing" "${st}"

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
    "assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/https=org.chromium.Chromium.desktop;org.mozilla.firefox.desktop;'"
grep -qF '"browser policies do not point at the Aevora start page and colour"' "${BUILD}"
result "build.sh checks the installed policies" $?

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
    "side panel permission only": m.get("permissions") == ["sidePanel"],
    "side panel page exists": (ext / m.get("side_panel", {}).get("default_path", "-")).is_file(),
    "service worker exists": (ext / m.get("background", {}).get("service_worker", "-")).is_file(),
    "no site access": not {"host_permissions", "content_scripts", "optional_permissions",
                           "optional_host_permissions", "externally_connectable", "key"} & set(m),
}
failed = [name for name, ok in checks.items() if not ok]
sys.exit(f"manifest: {failed}" if failed else 0)
PY
result "ECHO extension manifest: valid MV3, a side panel and nothing else" $?
grep -qF 'window.location.href = "aevora-echo:ask?q=" + encodeURIComponent(question);' "${EXT}/panel.js"
result "the panel sends the question as an encoded aevora-echo:ask link" $?
! grep -Eiq '(https?|wss?|ftp)://|<(iframe|object|embed|link)[[:space:]>]' "${EXT}"/*.html "${EXT}"/*.js \
    && [[ "$(grep -o '<script[^>]*>' "${EXT}/panel.html")" == '<script src="panel.js">' ]]; st=$?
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
if policy != {"ExtensionInstallForcelist": [f"{ext_id};file:///app/chromium/policies/aevora/echo/update.xml"],
              "AutoLaunchProtocolsFromOrigins": [{"protocol": "aevora-echo",
                                                  "allowed_origins": [f"chrome-extension://{ext_id}"]}]}:
    sys.exit(f"unexpected ECHO policies: {policy}")
xml = (out / "echo" / "update.xml").read_text(encoding="utf-8")
if f"<app appid='{ext_id}'>" not in xml or "codebase='file:///app/chromium/policies/aevora/echo/echo.crx' version='1.0'" not in xml:
    sys.exit("update manifest does not point at the CRX")
PY
result "pack-echo.py: signed CRX3 of exactly the extension, id from its key, update manifest, policies naming that id" $?
! grep -rqa 'PRIVATE KEY' "${WORK}/chromium" && [[ -z "$(ls -A "${WORK}/tmp")" ]] && [[ -z "$(find "${ROOT}/desktop" -name '*.pem' -o -name '*.crx')" ]] \
    && ! grep -rqa -- '-----BEGIN [A-Z ]*PRIVATE KEY' "${ROOT}/desktop"
result "no signing key is written out or kept in the repository" $?
other="$(python3 -I "${PACK}" "${EXT}" "${WORK}/again")"
[[ "${other}" =~ ^[a-p]{32}$ && "${other}" != "${id}" ]]; st=$?
result "each build makes its own key (a new id each time)" "${st}"

# --- ECHO side panel: the aevora-echo: link handler --------------------------------------
mkdir -p "${WORK}/bin" "${WORK}/home"
# Stand-in for aevora-echo: records each argument it was given, NUL-terminated.
cat > "${WORK}/bin/aevora-echo" <<'SH'
#!/usr/bin/bash
printf '%s\0' "$@" > "${ECHO_ARGS}.tmp" && mv "${ECHO_ARGS}.tmp" "${ECHO_ARGS}"
SH
for t in notify-send waydroid wl-copy; do printf '#!/usr/bin/bash\nexit 0\n' > "${WORK}/bin/${t}"; done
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
want="$(printf '1\n'; python3 -I -c 'import sys; print(repr(sys.argv[1]))' "${nasty}")"
got="$(echo_got)"
[[ "${rc}" -eq 0 && "${got}" == "${want}" && ! -e "${WORK}/pwned" && ! -e "${WORK}/out" ]]; st=$?
result "shell metacharacters reach ECHO as one argument, decoded, never run" "${st}"
[[ "${got}" == "${want}" ]] || printf '     got: %s\n' "${got}"
ask_url 'aevora-echo:ask?q=-n'
[[ "${rc}" -eq 0 && "$(echo_got)" == "$(printf "1\n'-n'")" ]]; st=$?
result "a question that looks like an option is still just the question" "${st}"
ask_url 'aevora-echo:ask?q=a%00b%1Bc'
[[ "${rc}" -eq 0 && "$(echo_got)" == "$(printf "1\n'a b c'")" ]]; st=$?
result "control characters in the question become spaces" "${st}"
ask_url "aevora-echo:ask?q=$(printf 'x%.0s' $(seq 2500))"
[[ "${rc}" -eq 0 && "$(echo_got)" == "$(printf "1\n'%s'" "$(printf 'x%.0s' $(seq 2000))")" ]]; st=$?
result "a very long question is cut to 2000 characters" "${st}"
ask_url $'aevora-echo:ask?q=a%E2%80%AEb%E2%80%A8c%E2%80%A9d%C2%A0e%E2%80%8Bf'
[[ "${rc}" -eq 0 && "$(echo_got)" == $'1\n\'a b c d\\xa0e f\'' ]]; st=$?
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
builds "build.sh packs ECHO and writes its policies" \
    "ECHO_ID=\"\$(python3 /ctx/pack-echo.py \"\${RUNTIME}/browser/echo-extension\" /usr/share/aevora/chromium)\""
builds "build.sh installs the link handler" \
    "put \"\${RUNTIME}/applications/org.aevora.echo-link.desktop\" /usr/share/applications/org.aevora.echo-link.desktop"
builds "build.sh asserts the link handler is the default" \
    "assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/aevora-echo=org.aevora.echo-link.desktop'"
grep -qF '"ECHO id differs between the CRX, the policies and the update manifest"' "${BUILD}"
result "build.sh checks the installed ECHO policies" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
