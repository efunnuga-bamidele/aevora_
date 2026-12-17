#!/usr/bin/env bash
# Novrin Server (R44-41): "Novrin Server Control" on the server opens the Novrin Server page in an app
# window with no login page, in Cockpit's shell (R45-12: the same menu as in the browser): cockpit-desktop (a private cockpit-ws and bridge as the person) with
# Chrome --app as its browser; without them it falls back to novrin-web-app (https://<host>.local:9090).
# The launcher and window scripts run against stubs; the entry and the server.sh wiring are static.
# Usage: bash tools/tests/test-server-control-launcher.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
SRV="${REPO}/desktop/shell/runtime/server"
LAUNCH="${SRV}/libexec/novrin-server-control"
WINDOW="${SRV}/libexec/novrin-server-control-window"
ENTRY="${SRV}/applications/org.novrin.server-control.desktop"
SERVER_SH="${REPO}/desktop/image/build_files/server.sh"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1" 2>/dev/null; }
# R45-12: Cockpit's shell on the page (its own menu beside it), not the bare page.
URL=http://127.0.0.90/novrin-server
APPID=chrome-127.0.0.90__novrin-server-Default

# Stubs: each records its argv (one per line) and, for cockpit-desktop, its BROWSER.
stub() {  # stub PATH NAME
    mkdir -p "$(dirname "$1")"
    # shellcheck disable=SC2016 # the stub's own $@ and ${BROWSER}, expanded when it runs
    printf '#!/bin/sh\n{ echo "== %s"; echo "BROWSER=${BROWSER:-}"; for a in "$@"; do echo "$a"; done; } >> "%s/calls"\necho "XDG_SESSION_ID=${XDG_SESSION_ID-unset}" > "%s/env-%s"\n' "$2" "${WORK}" "${WORK}" "$2" > "$1"
    chmod +x "$1"
}
ROOT="${WORK}/root"; BIN="${WORK}/bin"
stub "${ROOT}/usr/libexec/cockpit-desktop" cockpit-desktop
stub "${ROOT}/usr/libexec/novrin-server/novrin-server-control-window" window
stub "${BIN}/google-chrome-stable" chrome
stub "${BIN}/novrin-web-app" novrin-web-app
# PATH is the stubs only: a real Chrome on the machine (CI runners have one) must not count.
launch() { rm -f "${WORK}/calls"; NOVRIN_SERVER_ROOT="${ROOT}" PATH="${BIN}" "${BASH}" "${LAUNCH}" > /dev/null 2>&1; }

r=0; launch || r=1
[[ "$(cat "${WORK}/calls" 2>/dev/null)" == "$(printf '== cockpit-desktop\nBROWSER=%s\n/novrin-server' "${ROOT}/usr/libexec/novrin-server/novrin-server-control-window")" ]] || r=1
result "the launcher opens Cockpit's shell at /novrin-server through cockpit-desktop, with the app window as its browser" "${r}"

# R45-11: Plasma's polkit agent holds the session; Cockpit's bridge must not try to register its own.
r=0; rm -f "${WORK}/env-cockpit-desktop"
XDG_SESSION_ID=3 launch || r=1
[[ "$(cat "${WORK}/env-cockpit-desktop" 2>/dev/null)" == "XDG_SESSION_ID=unset" ]] || r=1
result "cockpit-desktop starts without XDG_SESSION_ID, so the bridge leaves the session's polkit agent to Plasma" "${r}"

r=0; rm "${ROOT}/usr/libexec/cockpit-desktop"; launch || r=1
[[ "$(head -1 "${WORK}/calls" 2>/dev/null)" == "== novrin-web-app" ]] && has "${WORK}/calls" server-control || r=1
stub "${ROOT}/usr/libexec/cockpit-desktop" cockpit-desktop
result "without cockpit-desktop it falls back to novrin-web-app server-control" "${r}"

r=0; rm "${BIN}/google-chrome-stable"; launch || r=1
[[ "$(head -1 "${WORK}/calls" 2>/dev/null)" == "== novrin-web-app" ]] || r=1
stub "${BIN}/google-chrome-stable" chrome
result "without Google Chrome it falls back to novrin-web-app server-control" "${r}"

r=0; rm -f "${WORK}/calls"
HOME="${WORK}/home" PATH="${BIN}:/usr/bin:/bin" bash "${WINDOW}" "${URL}" > /dev/null 2>&1 || r=1
for want in "--app=${URL}" "--user-data-dir=${WORK}/home/chrome" --no-sandbox --test-type --no-first-run; do has "${WORK}/calls" "${want}" || r=1; done
result "the window is Chrome --app on the page, with a throwaway profile under cockpit-desktop's HOME" "${r}"

r=0
for bad in https://example.com/ http://127.0.0.9/x "http://127.0.0.90.evil/x" ""; do
    rm -f "${WORK}/calls"
    HOME="${WORK}/home" PATH="${BIN}:/usr/bin:/bin" bash "${WINDOW}" "${bad}" > /dev/null 2>&1 && r=1
    [[ -e "${WORK}/calls" ]] && r=1
done
result "the window opens nothing but the local page's address" "${r}"

r=0
has "${ENTRY}" 'Exec=/usr/libexec/novrin-server/novrin-server-control' || r=1
has "${ENTRY}" "StartupWMClass=${APPID}" || r=1
result "the launcher entry runs novrin-server-control and groups as Chrome's app id for the page" "${r}"

r=0
# shellcheck disable=SC2016 # the literal ${SERVER} as server.sh spells it
has "${SERVER_SH}" 'put_exec "${SERVER}/libexec/novrin-server-control" /usr/libexec/novrin-server/novrin-server-control' || r=1
# shellcheck disable=SC2016 # the literal ${SERVER} as server.sh spells it
has "${SERVER_SH}" 'put_exec "${SERVER}/libexec/novrin-server-control-window" /usr/libexec/novrin-server/novrin-server-control-window' || r=1
has "${SERVER_SH}" "assert_line /usr/share/applications/org.novrin.server-control.desktop 'Exec=/usr/libexec/novrin-server/novrin-server-control'" || r=1
grep -qF 'test -x /usr/libexec/cockpit-desktop' "${SERVER_SH}" || r=1
result "server.sh installs both scripts, asserts the Exec line and that cockpit-desktop exists" "${r}"

echo "server-control-launcher: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
