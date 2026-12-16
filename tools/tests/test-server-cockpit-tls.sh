#!/usr/bin/env bash
# Novrin Server (R44-40): https://<host>:9090 (Cockpit, and the Novrin Server Control page) carries a
# certificate from the server's own CA. Caddy serves 9090 and proxies to Cockpit on 127.0.0.1:9091;
# Cockpit listens on loopback only and trusts X-Forwarded-Proto so its origin check still passes.
# Static checks of the Caddyfile, the cockpit.socket drop-in, cockpit.conf and the server.sh/build.sh
# wiring; when caddy is on PATH the Caddyfile is also adapted.
# Usage: bash tools/tests/test-server-cockpit-tls.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
SRV="${REPO}/desktop/shell/runtime/server"
CF="${SRV}/caddy/Caddyfile"
SOCK="${SRV}/systemd/cockpit-novrin-server.conf"
CONF="${SRV}/cockpit/config/cockpit.conf"
SERVER_SH="${REPO}/desktop/image/build_files/server.sh"
BUILD_SH="${REPO}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1" 2>/dev/null; }

# The 9090 site block: its lines from the address line to the closing brace.
site="$(awk '$0 == "{$NOVRIN_SERVER_NAME}:9090, {$NOVRIN_SERVER_TS_NAME:localhost}:9090 {" { on = 1 } on { print } on && $0 == "}" { exit }' "${CF}")"
r=0; [[ -n "${site}" ]] || r=1
result "Caddy serves port 9090 on the LAN and Tailscale names" "${r}"

r=0; [[ "$(sed -n 2p <<< "${site}")" == $'\timport novrin_private' ]] || r=1
result "the 9090 site starts with import novrin_private (LAN, Tailscale and VPN only)" "${r}"

r=0; grep -qxF $'\treverse_proxy 127.0.0.1:9091' <<< "${site}" || r=1
[[ "$(grep -c reverse_proxy <<< "${site}")" -eq 1 ]] || r=1
result "the 9090 site proxies only to Cockpit on 127.0.0.1:9091" "${r}"

r=0; grep -qE 'tls_insecure_skip_verify|transport' <<< "${site}" && r=1
result "the 9090 site skips no certificate check (plain HTTP over loopback, no transport block)" "${r}"

r=0
has "${SOCK}" '[Socket]' || r=1
has "${SOCK}" 'ListenStream=' || r=1
has "${SOCK}" 'ListenStream=127.0.0.1:9091' || r=1
[[ "$(grep -c '^ListenStream=' "${SOCK}" 2>/dev/null)" -eq 2 ]] || r=1
result "cockpit.socket drop-in: clears 9090 and listens on 127.0.0.1:9091 only" "${r}"

r=0
has "${CONF}" '[WebService]' || r=1
has "${CONF}" 'AllowUnencrypted = true' || r=1
has "${CONF}" 'ProtocolHeader = X-Forwarded-Proto' || r=1
has "${CONF}" 'ForwardedForHeader = X-Forwarded-For' || r=1
grep -q '^Origins' "${CONF}" 2>/dev/null && r=1
result "cockpit.conf: plain HTTP from Caddy, https from X-Forwarded-Proto, default origin check kept" "${r}"

r=0
# shellcheck disable=SC2016 # the literal ${SERVER} as server.sh spells it
has "${SERVER_SH}" 'put "${SERVER}/systemd/cockpit-novrin-server.conf" /usr/lib/systemd/system/cockpit.socket.d/50-novrin-server.conf' || r=1
# shellcheck disable=SC2016 # the literal ${SERVER} as server.sh spells it
has "${SERVER_SH}" 'put "${SERVER}/cockpit/config/cockpit.conf" /etc/cockpit/cockpit.conf' || r=1
has "${SERVER_SH}" "assert_line /usr/lib/systemd/system/cockpit.socket.d/50-novrin-server.conf 'ListenStream=127.0.0.1:9091'" || r=1
result "server.sh installs the drop-in and cockpit.conf and asserts them" "${r}"

r=0; grep -qF '/usr/lib/systemd/system/cockpit.socket.d/50-novrin-server.conf ]]' "${BUILD_SH}" || r=1
result "build.sh asserts Normal has no Cockpit socket drop-in" "${r}"

# No other site, app snippet or quadlet takes 9090 or 9091.
r=0
while IFS= read -r hit; do echo "    ${hit#"${SRV}/"}"; r=1; done < <(
    grep -rnE '(:|=)909[01]\b' "${SRV}/caddy" "${SRV}/quadlets" | grep -vF "${CF}:"
    awk -F'\t' '$1 != "cockpit" && ($6 ~ /(^|:)909[01]$/ || $7 ~ /^909[01]$/) { print "apps.tsv:" NR ": " $1 }' "${SRV}/apps.tsv")
result "nothing else uses port 9090 or 9091" "${r}"

if command -v caddy > /dev/null; then
    r=0
    NOVRIN_SERVER_NAME=novrin.local NOVRIN_SERVER_TS_NAME=novrin.tail.ts.net caddy adapt --config "${CF}" > /dev/null 2>&1 || r=1
    result "caddy adapt accepts the Caddyfile" "${r}"
fi

echo "cockpit-tls: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
