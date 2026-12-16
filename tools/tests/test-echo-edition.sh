#!/usr/bin/env bash
# ECHO (the AI app) ships in the Normal edition (NOVRIN_EDITION=personal) only; the Server edition
# does not install it. Static checks on build.sh: the novrin_has_echo helper exists, every ECHO
# install line sits inside an `if novrin_has_echo; then` ... `fi  # novrin_has_echo` block, the
# per-edition assertions are there, and the guarded lines are the ones the base commit installed
# unguarded (so Normal is unchanged). The last check needs the base commit and is skipped in a
# shallow clone. The browser part: in Server, pack-echo.py --no-echo writes the one forcelist with
# uBlock Origin Lite alone, and no novrin-echo: handler is installed or named.
# Usage: bash tools/tests/test-echo-edition.sh
set -uo pipefail
# No GIT_* from a hook or the caller may point git at another repository.
while IFS= read -r v; do unset "${v}"; done < <(compgen -e | grep '^GIT_')
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
BASE=e479d50  # the last commit before ECHO was gated by edition
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

# --- the helper, defined before its first use ------------------------------------------------
DEF="$(grep -n -m1 -E '^novrin_has_echo\(\) \{ \[\[ "\$\{NOVRIN_EDITION:-personal\}" != server \]\]; \}' "${BUILD}" | cut -d: -f1)"
USE="$(grep -n -E 'novrin_has_echo' "${BUILD}" | grep -v -E '^[0-9]+:novrin_has_echo\(\)' | head -1 | cut -d: -f1)"
[[ -n "${DEF}" && -n "${USE}" && "${DEF}" -lt "${USE}" ]]
result "build.sh defines novrin_has_echo (NOVRIN_EDITION != server) before using it" $?

# --- every ECHO install line is inside a guard -------------------------------------------------
# Fixed markers: each must be present, and every line holding one must be guarded.
cat > "${WORK}/markers" <<'EOF'
cmake --build /tmp/llama.cpp/build
cmake --build /tmp/whisper.cpp/build
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${PYSIDE_EXCLUDE}"
put "${RUNTIME}/echo/catalogue.json"
put_exec "${RUNTIME}/bin/novrin-echo-native" /usr/bin/novrin-echo-native
put_exec "${RUNTIME}/bin/novrin-echo-pet"
put_exec "${RUNTIME}/libexec/novrin-echo-daemon"
put "${RUNTIME}/applications/org.novrin.echo.desktop"
install_plasmoid org.novrin.askecho
aevora-echo-native-launcher.upd
aevora-echo-android-cleanup.upd
test -s /usr/share/applications/org.novrin.echo.desktop
ECHO_ID="$(python3 /ctx/pack-echo.py "${RUNTIME}/browser/echo-extension" /usr/share/novrin/chromium)"
${ECHO_ID}
put "${RUNTIME}/applications/org.novrin.echo-link.desktop"
Exec=novrin-home ask-url %u
x-scheme-handler/novrin-echo=org.novrin.echo-link.desktop
/usr/share/novrin/chromium/echo/update.xml
/usr/share/novrin/chromium/echo/update-chrome.xml
/usr/share/novrin/brave/echo/update.xml
EOF
awk -v markers="${WORK}/markers" -v out="${WORK}" '
    BEGIN { while ((getline m < markers) > 0) { want[++n] = m; seen[n] = 0 } }
    /^[[:space:]]*if novrin_has_echo; then[[:space:]]*$/ { depth++; next }
    /^[[:space:]]*fi  # novrin_has_echo[[:space:]]*$/ {
        if (--depth < 0) { print "line " NR ": fi without its if" > (out "/bad"); depth = 0 }
        next
    }
    {
        hit = 0
        for (i = 1; i <= n; i++) if (index($0, want[i])) { seen[i]++; hit = 1 }
        if ($0 ~ /^(put|put_exec) .*(\/echo\/|novrin-echo|kconf_update\/[^ ]*-echo-)/) hit = 1
        if (hit && depth == 0) print "line " NR " unguarded: " $0 > (out "/bad")
    }
    END {
        if (depth != 0) print "a guard is never closed" > (out "/bad")
        for (i = 1; i <= n; i++) if (!seen[i]) print "marker missing: " want[i] > (out "/bad")
    }' "${BUILD}"
[[ ! -s "${WORK}/bad" ]]
result "every ECHO install line is inside an if novrin_has_echo block" $?
[[ -s "${WORK}/bad" ]] && sed 's/^/    /' "${WORK}/bad"

# Loops that name ECHO's pieces skip them in Server; the compat shims and aliases are removed there.
[[ "$(grep -c -xF "    novrin_has_echo || [[ \"\${plasmoid}\" != org.novrin.askecho ]] || continue" "${BUILD}")" -eq 2 ]]
result "both plasmoid checks skip org.novrin.askecho in Server" $?
! grep -qF "[[ \"\${app}\" != org.novrin.echo.desktop ]]" "${BUILD}"
result "the pinned-apps check has no hard-coded ECHO skip (the layout's NOVRIN_SERVER_DROPS instead)" $?
ECHO_COMPAT='^(exec novrin-echo-|Icon=org\.novrin\.echo$)'  # how build.sh finds ECHO's old names in compat/
grep -qxF "novrin_has_echo || while IFS= read -r f; do rm -f -- \"/usr/bin/\${f##*/}\" \"/usr/share/applications/\${f##*/}\"; done \\" "${BUILD}" \
    && grep -qF "< <(grep -l -E '${ECHO_COMPAT}' \"\${RUNTIME}\"/compat/bin/* \"\${RUNTIME}\"/compat/applications/*.desktop)" "${BUILD}" \
    && [[ "$(grep -l -E "${ECHO_COMPAT}" "${ROOT}"/desktop/shell/runtime/compat/bin/* "${ROOT}"/desktop/shell/runtime/compat/applications/*.desktop | wc -l)" -ge 2 ]]
result "Server drops the compat shims and aliases that open ECHO (at least two found)" $?

# --- the Server desktop: no ECHO, CPU and memory only (tools/tests/test-server-desktop.js runs them) ---
RT="${ROOT}/desktop/shell/runtime"
[[ -s "${RT}/plasma-updates/novrin-2027-01-server-desktop.js" ]]
result "the Server desktop's one-time update exists" $?
grep -qxF "    novrin_has_echo && [[ \"\${script##*/}\" == novrin-2027-01-server-desktop.js ]] && continue  # Server only: moves a Normal desktop over" "${BUILD}"
result "build.sh installs the Server desktop update in Server only" $?
[[ "$(grep -c -F "novrin_has_echo || sed -i '1i var NOVRIN_EDITION = \"server\";'" "${BUILD}")" -eq 2 ]]
result "build.sh marks Server's layouts (switcher and Global Themes) with NOVRIN_EDITION" $?
HOME_QML="${RT}/plasmoids/org.novrin.home/contents/ui/main.qml"
[[ "$(grep -c -x '    readonly property bool novrinServer: false' "${HOME_QML}")" -eq 1 ]] \
    && grep -A1 -F '// ECHO: where it runs, and a few questions to start with.' "${HOME_QML}" | grep -qF 'Card {' \
    && grep -A2 -F '// ECHO: where it runs, and a few questions to start with.' "${HOME_QML}" | grep -qxF '                    visible: !root.novrinServer' \
    && grep -qF "s/^    readonly property bool novrinServer: false\$/    readonly property bool novrinServer: true/" "${BUILD}"
result "Home's ECHO card is hidden in Server (novrinServer, set by build.sh)" $?

# Home has no ECHO text in Server: the search box, the Ask ECHO button and result, the Enter fallback.
grep -qxF '                    placeholderText: root.novrinServer ? i18n("Search apps") : i18n("Search apps, or ask ECHO")' "${HOME_QML}" \
    && grep -A2 -F 'id: askButton' "${HOME_QML}" | grep -qxF '                    visible: !root.novrinServer' \
    && grep -B4 -F 'text: i18n("Ask ECHO: “%1”", root.query.trim())' "${HOME_QML}" | grep -qxF '                    visible: !root.novrinServer && root.query.trim() !== ""' \
    && grep -qxF '                        else if (!root.novrinServer) root.ask(root.query.trim());' "${HOME_QML}" \
    && grep -qxF '                visible: !root.novrinServer && root.echoKind === "missing" && home.browsing' "${HOME_QML}"
result "Home's search says only \"Search apps\" and offers no Ask ECHO in Server" $?

# The Server lines of build.sh, run on copies (novrin_has_echo false): the line after COMMENT,
# joined with its continuation, with the image path FROM replaced by TO. Prints what the line printed.
server_line() {  # server_line COMMENT FROM TO
    local line
    line="$(grep -A2 -xF -- "$1" "${BUILD}" | sed -n '2,3p' | sed -z 's/ \\\n */ /')"
    [[ -n "${line}" ]] || { echo "    build.sh has no line after: $1"; return 1; }
    line="${line//"$2"/"$3"}"
    ( eval "${line//novrin_has_echo/false}" )
}
cp "${RT}/bin/novrin-home" "${WORK}/novrin-home"
server_line '# Server: ECHO leaves Home'"'"'s default favourites (its one line in DEFAULT_FAVOURITES).' /usr/bin/novrin-home "${WORK}/novrin-home" \
    && grep -q '^    "org\.novrin\.echo\.desktop",$' "${RT}/bin/novrin-home" \
    && ! grep -qF 'org.novrin.echo.desktop' "${WORK}/novrin-home" \
    && [[ "$(diff "${RT}/bin/novrin-home" "${WORK}/novrin-home" | grep -c '^<')" -eq 1 ]]
result "build.sh takes ECHO out of novrin-home's DEFAULT_FAVOURITES in Server (one line)" $?
START_XML="${RT}/plasmoids/org.novrin.start/contents/config/main.xml"
cp "${START_XML}" "${WORK}/start.xml"
server_line '# Server: ECHO leaves Novrin Start'"'"'s default favorites (a comma-separated list, ECHO in the middle).' \
        /usr/share/plasma/plasmoids/org.novrin.start/contents/config/main.xml "${WORK}/start.xml" \
    && grep -qF ',org.novrin.echo.desktop,' "${START_XML}" \
    && ! grep -qF 'org.novrin.echo.desktop' "${WORK}/start.xml" \
    && [[ "$(diff "${START_XML}" "${WORK}/start.xml" | grep -c '^<')" -eq 1 ]]
result "build.sh takes ECHO out of Novrin Start's default favorites in Server (one entry)" $?

# The pinned-apps check: Server skips only the layout's NOVRIN_SERVER_DROPS, and only in the layouts'
# pins; novrin-home is the installed, already Server copy. Run on the repository's files.
[[ "$(grep -c -x 'var NOVRIN_SERVER_DROPS = \["org\.novrin\.echo\.desktop"\];' "${RT}/layouts/signature.js")" -eq 1 ]] \
    && grep -qF 'if (novrinServer) novrinPins = novrinPins.filter(function (p) { return NOVRIN_SERVER_DROPS.indexOf(' "${RT}/layouts/signature.js"
result "Signature owns the Server drops (NOVRIN_SERVER_DROPS) and its Server filter uses them" $?
{ echo 'var NOVRIN_EDITION = "server";'; cat "${RT}/layouts/signature.js"; } > "${WORK}/signature.js"
sed -n '/^SERVER_DROPS=""$/,/^\[\[ -n "..PINNED_APPS." \]\]/p' "${BUILD}" \
    | sed -e "s#/usr/share/novrin/layouts/signature.js#${WORK}/signature.js#" -e "s#/usr/bin/novrin-home#${WORK}/novrin-home#" > "${WORK}/pinned"
pinned() {  # pinned true|false: PINNED_APPS as build.sh makes it, Normal (true) or Server (false)
    local frag
    frag="$(cat "${WORK}/pinned")"
    ( export RUNTIME="${RT}"; eval "${frag//novrin_has_echo/$1}"; echo "${PINNED_APPS}" )
}
[[ -s "${WORK}/pinned" ]] && PIN_SERVER="$(pinned false)" && PIN_NORMAL="$(cp "${RT}/bin/novrin-home" "${WORK}/novrin-home" && pinned true)" \
    && ! grep -qxF org.novrin.echo.desktop <<< "${PIN_SERVER}" && grep -qxF org.novrin.echo.desktop <<< "${PIN_NORMAL}" \
    && [[ "$(grep -vxF org.novrin.echo.desktop <<< "${PIN_NORMAL}")" == "${PIN_SERVER}" ]]
result "the pinned-apps check: Server has no ECHO to check, Normal checks it, and nothing else differs" $?

# --- per-edition assertions -------------------------------------------------------------------
sed -n '/^# >>> novrin_has_echo/,/^# <<< novrin_has_echo/p' "${BUILD}" > "${WORK}/assert"
NORMAL="$(sed -n '/^if novrin_has_echo; then$/,/^else$/p' "${WORK}/assert")"
SERVER="$(sed -n '/^else$/,/^fi  # novrin_has_echo$/p' "${WORK}/assert")"
ok=0
for p in /usr/bin/novrin-echo-native /usr/share/applications/org.novrin.echo.desktop /usr/share/plasma/plasmoids/org.novrin.askecho; do
    grep -qF -- "${p}" <<<"${NORMAL}" || { echo "    Normal assertion lacks ${p}"; ok=1; }
done
grep -qF "[[ -e \"\${p}\" ]]" <<<"${NORMAL}" || ok=1
for p in /usr/bin/novrin-echo-native /usr/bin/novrin-echo-pet /usr/libexec/novrin/novrin-echo-daemon \
         /usr/share/applications/org.novrin.echo.desktop /usr/share/plasma/plasmoids/org.novrin.askecho \
         /usr/share/novrin/echo /usr/lib/novrin/echo /usr/libexec/novrin/echo-llama-server /usr/libexec/novrin/echo-whisper-cli \
         "grep -q -E '${ECHO_COMPAT}'" "-name 'org.novrin.echo.png'"; do
    grep -qF -- "${p}" <<<"${SERVER}" || { echo "    Server assertion lacks ${p}"; ok=1; }
done
grep -qF "[[ ! -e \"\${p}\" && ! -L \"\${p}\" ]]" <<<"${SERVER}" || ok=1
# They run after server.sh is sourced, with the final checks.
SRC="$(grep -n -m1 -F 'source /ctx/server.sh' "${BUILD}" | cut -d: -f1)"
AT="$(grep -n -m1 '^# >>> novrin_has_echo' "${BUILD}" | cut -d: -f1)"
[[ -n "${SRC}" && -n "${AT}" && "${AT}" -gt "${SRC}" ]] || ok=1
[[ "${ok}" -eq 0 ]]
result "build.sh asserts ECHO is in Normal and absent from Server, after server.sh" $?

# --- the browser in Server: no ECHO side panel, no novrin-echo: handler, uBlock Origin Lite kept ----
PACK="${ROOT}/desktop/image/build_files/pack-echo.py"
UBLOCK="ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"
id="$(python3 -I "${PACK}" "${RT}/browser/echo-extension" "${WORK}/normal" 2>/dev/null)" \
    && out="$(python3 -I "${PACK}" --no-echo "${WORK}/server")" && [[ -z "${out}" ]] \
    && python3 -I - "${WORK}" "${id}" "${UBLOCK}" <<'PY'
import json, pathlib, sys
work, ext, ublock = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
normal = json.loads((work / "normal/policies/managed/novrin-echo.json").read_text(encoding="utf-8"))
server = json.loads((work / "server/policies/managed/novrin-echo.json").read_text(encoding="utf-8"))
files = sorted(f.relative_to(work / "server").as_posix() for f in (work / "server").rglob("*") if f.is_file())
sys.exit(0 if normal["ExtensionInstallForcelist"] == [f"{ext};file:///app/chromium/policies/novrin/echo/update.xml", ublock]
         and (work / "normal/echo/echo.crx").is_file() and (work / "normal/echo/update.xml").is_file()
         and server == {"ExtensionInstallForcelist": [ublock]}
         and files == ["policies/managed/novrin-echo.json"] else 1)
PY
result "pack-echo.py --no-echo writes the one forcelist with uBlock Origin Lite alone (no CRX, no manifest)" $?
grep -qxF 'novrin_has_echo || python3 /ctx/pack-echo.py --no-echo /usr/share/novrin/chromium' "${BUILD}"
result "build.sh writes Server's browser policies with pack-echo.py --no-echo" $?
grep -qF "novrin_has_echo || python3 -I -c 'import json, sys; p = json.load(open(sys.argv[1], encoding=\"utf-8\")); [p.pop(k) for k in (\"ExtensionInstallForcelist\", \"AutoLaunchProtocolsFromOrigins\")]" "${BUILD}"
result "build.sh writes Server's Brave policies without ECHO's forcelist and link handler" $?
# kde-mimeapps.list names the handler once per section; Server's copy loses both lines, counted.
[[ "$(grep -c -E '^x-scheme-handler/novrin-echo=' "${RT}/kde-mimeapps.list")" -eq 2 ]] \
    && grep -qxF "novrin_has_echo || [[ \"\$(sed -i -e '/^x-scheme-handler\\/novrin-echo=/{w /dev/stdout' -e 'd}' /etc/xdg/kde-mimeapps.list | wc -l)\" -eq 2 ]] \\" "${BUILD}" \
    && [[ "$(grep -n -F "put \"\${RUNTIME}/kde-mimeapps.list\" /etc/xdg/kde-mimeapps.list" "${BUILD}" | cut -d: -f1)" -lt \
          "$(grep -n -F "x-scheme-handler\\/novrin-echo=/{w /dev/stdout" "${BUILD}" | cut -d: -f1)" ]]
result "Server's kde-mimeapps.list drops both novrin-echo handler lines, after it is installed" $?
# Nothing Server installs runs "novrin-home ask-url": its callers are the echo-link entry (Normal
# only), the extension (not packed in Server) and compat aliases that Server removes.
ok=0
while IFS= read -r f; do
    case "${f}" in
        "${RT}/bin/novrin-home"|"${RT}/browser/echo-extension/"*|"${RT}/applications/org.novrin.echo-link.desktop") ;;
        "${RT}/compat/applications/"*) grep -q -E "${ECHO_COMPAT}" "${f}" || { echo "    ${f#"${ROOT}/"} runs ask-url and stays in Server"; ok=1; } ;;
        *) echo "    ${f#"${ROOT}/"} runs ask-url"; ok=1 ;;
    esac
done < <(grep -rl -F 'ask-url' "${RT}")
[[ "${ok}" -eq 0 ]]
result "novrin-home ask-url has no caller left in Server" $?
ok=0
for p in /usr/share/novrin/chromium/echo /usr/share/novrin/brave/echo /usr/share/applications/org.novrin.echo-link.desktop \
         "find /usr/share/novrin -name '*.crx'" "! grep -q 'novrin-echo' /etc/xdg/kde-mimeapps.list" \
         "! grep -rqsF 'novrin-home ask-url' /usr/share/applications /etc/xdg" "UBLOCK = \"${UBLOCK}\"" \
         '/usr/share/novrin/chromium/policies/managed/novrin-echo.json' '/etc/opt/chrome/policies/managed/novrin-echo.json' \
         '!= {"ExtensionInstallForcelist": [UBLOCK]}' '"novrin-echo", "chrome-extension://", "/echo/"'; do
    grep -qF -- "${p}" <<<"${SERVER}" || { echo "    Server assertion lacks ${p}"; ok=1; }
done
[[ "${ok}" -eq 0 ]]
result "build.sh asserts Server's browser has no ECHO side panel or handler and keeps uBlock Origin Lite" $?

# --- Normal is unchanged: each guarded block is the base commit's lines, verbatim -------------
if git -C "${ROOT}" cat-file -e "${BASE}^{commit}" 2>/dev/null; then
    git -C "${ROOT}" show "${BASE}:desktop/image/build_files/build.sh" > "${WORK}/base"
    # Each top-level guarded block outside the new per-edition assertions, without guard lines.
    awk -v out="${WORK}" '
        /^# >>> novrin_has_echo/ { skip = 1 } /^# <<< novrin_has_echo/ { skip = 0; next }
        skip { next }
        /^[[:space:]]*if novrin_has_echo; then[[:space:]]*$/ { if (depth++ == 0) n++; next }
        /^[[:space:]]*fi  # novrin_has_echo[[:space:]]*$/ { depth--; next }
        depth > 0 { print > (out "/block." n) }
        END { print n > (out "/blocks") }' "${BUILD}"
    ok=0
    blocks="$(cat "${WORK}/blocks")"
    [[ "${blocks}" -ge 4 ]] || { echo "    only ${blocks} guarded blocks found"; ok=1; }
    for ((i = 1; i <= blocks; i++)); do
        len="$(wc -l < "${WORK}/block.${i}")"
        found=1
        while IFS=: read -r start _; do
            sed -n "${start},$((start + len - 1))p" "${WORK}/base" | cmp -s - "${WORK}/block.${i}" && { found=0; break; }
        done < <(grep -n -x -F -- "$(head -1 "${WORK}/block.${i}")" "${WORK}/base")
        [[ "${found}" -eq 0 ]] || { echo "    guarded block ${i} ($(head -1 "${WORK}/block.${i}")) differs from ${BASE}"; ok=1; }
    done
    [[ "${ok}" -eq 0 ]]
    result "every guarded block is ${BASE}'s lines unchanged" $?
else
    echo "skip: ${BASE} is not in this clone (shallow?); guarded blocks not compared"
fi

echo "echo edition: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
