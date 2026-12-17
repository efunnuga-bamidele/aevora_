#!/usr/bin/env bash
# Tests for the Garage Web UI (garagewebui) and MQTTX Web (mqttweb) apps (R45-3, R45-4): their catalog
# rows, quadlets and Caddy snippets; Mosquitto's WebSocket listener on the host's loopback only (and
# 1883 as before); garagewebui's prepare writing secrets/garagewebui.env (0600) from Garage's admin
# token, in a temporary root; and that enable garagewebui turns garage on first.
# Usage: bash tools/tests/test-server-garage-mqtt-guis.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRV="$(cd "${HERE}/../../desktop/shell/runtime/server" && pwd)"
BIN="${SRV}/bin/novrin-server"
CATALOG="${SRV}/apps.tsv"
Q="${SRV}/quadlets"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
bad() { echo "     $*"; }  # one offending item, printed above its FAIL line
field() { awk -F'\t' -v id="$1" -v n="$2" 'NR > 1 && $1 == id { print $n }' "${CATALOG}"; }

# --- catalog -------------------------------------------------------------------------------------
r=0
check_row() {  # check_row ID CATEGORY PORT INTERNAL DEP
    [[ "$(field "$1" 3)" == "$2" ]] || { bad "$1: category '$(field "$1" 3)', not $2"; r=1; }
    [[ "$(field "$1" 4)" == off ]] || { bad "$1: not off by default"; r=1; }
    [[ "$(field "$1" 6)" == "$3" && "$(field "$1" 7)" == "$4" ]] || { bad "$1: ports '$(field "$1" 6)' '$(field "$1" 7)', not $3 $4"; r=1; }
    [[ "$(field "$1" 8)" == "novrin-$1.service" ]] || { bad "$1: units '$(field "$1" 8)'"; r=1; }
    [[ "$(field "$1" 9)" == "$5" ]] || { bad "$1: deps '$(field "$1" 9)', not $5"; r=1; }
}
check_row garagewebui backend 8423 13033 garage
check_row mqttweb smarthome 8424 13034 mosquitto
for p in 8423 8424 13033 13034; do
    n="$(awk -F'\t' -v p="${p}" 'NR > 1 { sub(/^direct:/, "", $6); if ($6 == p) c++; if ($7 == p) c++ } END { print c + 0 }' "${CATALOG}")"
    [[ "${n}" -eq 1 ]] || { bad "port ${p} appears ${n} times in apps.tsv"; r=1; }
done
# Each row sits right after its dependency's row.
awk -F'\t' 'prev == "garage" && $1 == "garagewebui" { a = 1 } prev == "mosquitto" && $1 == "mqttweb" { b = 1 } { prev = $1 } END { exit !(a && b) }' "${CATALOG}" \
    || { bad "garagewebui and mqttweb do not follow garage and mosquitto"; r=1; }
result "apps.tsv: garagewebui and mqttweb are off by default, need garage and mosquitto, and their ports are unique" "${r}"

# --- quadlets ------------------------------------------------------------------------------------
r=0
for id in garagewebui mqttweb; do
    f="${Q}/novrin-${id}.container"; b="$(basename "${f}")"
    [[ -f "${f}" ]] || { bad "${b} is missing"; r=1; continue; }
    grep -qE '^Image=docker\.io/[a-z0-9._/-]+:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$' "${f}" || { bad "${b}: Image= is not <repo>:<tag>@sha256:<digest>"; r=1; }
    grep -qxF "ExecStartPre=/usr/bin/novrin-server prepare ${id}" "${f}" || { bad "${b}: no ExecStartPre prepare ${id}"; r=1; }
    grep -qxF 'OnFailure=novrin-server-alert@%n.service' "${f}" || { bad "${b}: no OnFailure alert"; r=1; }
    grep -q '^\[Install\]' "${f}" && { bad "${b}: has [Install] but is off by default"; r=1; }
    while IFS= read -r l; do bad "${b}: ${l} is not 127.0.0.1-only"; r=1; done < <(grep -E '^PublishPort=' "${f}" | grep -vE '^PublishPort=127\.0\.0\.1:[0-9]+:[0-9]+$')
    while IFS= read -r l; do bad "${b}: secret text: ${l}"; r=1; done \
        < <(grep -niE '^[^#]*(password|passwd|secret|token|key|pass)[a-z0-9_]*=' "${f}" | grep -v 'EnvironmentFile=/var/lib/novrin-server/secrets/')
done
G="${Q}/novrin-garagewebui.container"
grep -qx 'EnvironmentFile=/var/lib/novrin-server/secrets/garagewebui.env' "${G}" || { bad "garagewebui: no EnvironmentFile for secrets/garagewebui.env"; r=1; }
# Host network (Garage's APIs are on the host's 127.0.0.1), so it must bind 127.0.0.1:13033 itself.
{ grep -qx 'Network=host' "${G}" && grep -qx 'Environment=HOST=127.0.0.1' "${G}" && grep -qx 'Environment=PORT=13033' "${G}"; } \
    || { bad "garagewebui: not host network listening on 127.0.0.1:13033 only"; r=1; }
grep -qE '^Environment=.*(API_ADMIN_KEY|AUTH_USER_PASS)' "${G}" && { bad "garagewebui: a credential in Environment="; r=1; }
M="${Q}/novrin-mqttweb.container"
grep -qx 'PublishPort=127.0.0.1:13034:80' "${M}" || { bad "mqttweb: does not publish 127.0.0.1:13034:80"; r=1; }
# R45-5: each UI starts after its backend; Garage Web UI stops with Garage.
if ! { grep -qxF 'Requires=novrin-garage.service' "${SRV}/quadlets/novrin-garagewebui.container" \
    && grep -qE '^After=.*novrin-garage\.service' "${SRV}/quadlets/novrin-garagewebui.container" \
    && grep -qE '^After=.*novrin-mosquitto\.service' "${SRV}/quadlets/novrin-mqttweb.container" \
    && grep -qE '^Wants=.*novrin-mosquitto\.service' "${SRV}/quadlets/novrin-mqttweb.container"; }; then
    bad "quadlets: garagewebui must require and follow Garage, mqttweb follow Mosquitto"; r=1
fi
result "quadlets: digest-pinned, 127.0.0.1 only, secrets by EnvironmentFile, prepare and alert, no secret text" "${r}"

# --- Caddy ---------------------------------------------------------------------------------------
r=0
for id in garagewebui mqttweb; do
    f="${SRV}/caddy/apps/${id}.caddyfile"
    # shellcheck disable=SC2016 # literal {$NOVRIN_WEB_HASH}
    awk '/^\timport novrin_private$/ { p = 1 } /^\tbasic_auth \{$/ { b = 1; next } b && /^\t\tadmin \{\$NOVRIN_WEB_HASH\}$/ { a = 1 } b && /^\t\}$/ { b = 0 }
         END { exit !(p && a) }' "${f}" 2>/dev/null \
        || { bad "caddy/apps/${id}.caddyfile: no import novrin_private, or no basic_auth with admin {\$NOVRIN_WEB_HASH}"; r=1; }
done
grep -qx $'\treverse_proxy 127.0.0.1:13033' "${SRV}/caddy/apps/garagewebui.caddyfile" || { bad "garagewebui: not proxied to 127.0.0.1:13033"; r=1; }
awk '/^\thandle \/mqtt \{$/ { h = 1; next } h && /^\t\treverse_proxy 127\.0\.0\.1:9001$/ { w = 1 } h && /^\t\}$/ { h = 0 }
     /^\thandle \{$/ { d = 1; next } d && /^\t\treverse_proxy 127\.0\.0\.1:13034$/ { s = 1 } d && /^\t\}$/ { d = 0 }
     END { exit !(w && s) }' "${SRV}/caddy/apps/mqttweb.caddyfile" 2>/dev/null \
    || { bad "mqttweb: exactly /mqtt does not go to 127.0.0.1:9001, or the rest not to 127.0.0.1:13034"; r=1; }
result "Caddy: both behind novrin_private and the web password; mqttweb's /mqtt goes to Mosquitto's 127.0.0.1:9001" "${r}"

# --- Mosquitto -----------------------------------------------------------------------------------
r=0
C="${SRV}/config/mosquitto/mosquitto.conf"; MQ="${Q}/novrin-mosquitto.container"
grep -v '^#' "${C}" | awk '/^listener 9001 127\.0\.0\.1$/ { l = 1; next } l && /^protocol websockets$/ { ok = 1 } /^listener / { l = 0 } END { exit !ok }' \
    || { bad "mosquitto.conf: no 'listener 9001 127.0.0.1' with 'protocol websockets'"; r=1; }
grep -qE '^listener 9001$|^listener 9001 0\.0\.0\.0' "${C}" && { bad "mosquitto.conf: 9001 on every address"; r=1; }
# 1883 is unchanged: first listener, MQTT, the global login applies to every listener.
[[ "$(grep -m1 '^listener' "${C}")" == 'listener 1883' ]] || { bad "mosquitto.conf: the first listener is not 1883"; r=1; }
{ grep -qx 'allow_anonymous false' "${C}" && grep -qx 'password_file /mosquitto/config/passwd' "${C}" \
    && ! grep -q '^per_listener_settings true' "${C}"; } || { bad "mosquitto.conf: the 1883 login does not cover every listener"; r=1; }
# Host network: no PublishPort can widen it; were it ever bridged, 9001 may be published on 127.0.0.1 only.
while IFS= read -r l; do bad "novrin-mosquitto.container: ${l}"; r=1; done < <(grep -E '^PublishPort=.*9001' "${MQ}" | grep -vx 'PublishPort=127.0.0.1:9001:9001')
grep -qx 'Network=host' "${MQ}" || grep -qx 'PublishPort=127.0.0.1:9001:9001' "${MQ}" || { bad "novrin-mosquitto.container: 9001 not on 127.0.0.1"; r=1; }
result "Mosquitto: a WebSocket listener on 127.0.0.1:9001 only, with the same login, and 1883 as before" "${r}"

# --- novrin-server in a temporary root -------------------------------------------------------------
STUBS="${WORK}/bin"; CALLS="${WORK}/calls.log"; OUT="${WORK}/out"; ERR="${WORK}/err"
mkdir -p "${STUBS}"
cat > "${STUBS}/stub" <<'STUB'
#!/usr/bin/env bash
echo "$(basename "$0") $*" >> "${CALLS}"
case "$(basename "$0") $1" in
    "systemctl is-enabled") exit 1 ;;
    "systemctl is-active") echo inactive; exit 3 ;;
esac
exit 0
STUB
chmod +x "${STUBS}/stub"
for s in systemctl podman firewall-cmd caddy tailscale chcon ip curl pkexec chown; do ln -s stub "${STUBS}/${s}"; done
export PATH="${STUBS}:${PATH}" CALLS
mkroot() {  # the files build_files/server.sh installs, at the same paths under DIR
    mkdir -p "$1/usr/share/novrin-server/caddy" "$1/usr/share/containers/systemd" "$1/etc" "$1/var/lib/novrin-server/secrets"
    cp "${CATALOG}" "$1/usr/share/novrin-server/apps.tsv"
    cp -r "${SRV}/prepare.d" "${SRV}/config" "${SRV}/commands.d" "$1/usr/share/novrin-server/"
    cp -r "${SRV}/caddy/Caddyfile" "${SRV}/caddy/apps" "$1/usr/share/novrin-server/caddy/"
    cp -r "${Q}"/. "$1/usr/share/containers/systemd/"
}
ns() { : > "${CALLS}"; "${BIN}" "$@" > "${OUT}" 2> "${ERR}"; }
T="${WORK}/root"; mkroot "${T}"; export NOVRIN_SERVER_ROOT="${T}"
SEC="${T}/var/lib/novrin-server/secrets"

ns prepare garagewebui; rc=$?
[[ ${rc} -ne 0 && ! -e "${SEC}/garagewebui.env" ]]
result "prepare garagewebui before Garage has its token: fails and writes nothing" $?

ns prepare garage && ns prepare garagewebui; rc=$?
tok="$(sed -n 's/^ADMIN_TOKEN=//p' "${SEC}/garage.env" 2>/dev/null)"
E="${SEC}/garagewebui.env"
[[ ${rc} -eq 0 && -n "${tok}" && "$(stat -c %a "${E}" 2>/dev/null)" == 600 ]] \
    && [[ "$(sort "${E}")" == "$(printf '%s\n' "API_ADMIN_KEY=${tok}" 'API_BASE_URL=http://127.0.0.1:13017' \
            'S3_ENDPOINT_URL=http://127.0.0.1:13018' 'S3_REGION=garage' | sort)" ]]
result "prepare garagewebui: secrets/garagewebui.env (0600) has Garage's admin token, its admin and S3 APIs and region" $?
! grep -q 'AUTH_USER_PASS' "${E}" 2>/dev/null
result "prepare garagewebui: no AUTH_USER_PASS (Caddy's web password guards it)" $?

ns enable garagewebui --dry-run --json && jq -e '.id == "garagewebui" and .pulls == ["garage"]' "${OUT}" >/dev/null
result "enable garagewebui --dry-run --json: it pulls garage" $?
ns enable mqttweb --dry-run --json && jq -e '.id == "mqttweb" and .pulls == ["mosquitto"]' "${OUT}" >/dev/null
result "enable mqttweb --dry-run --json: it pulls mosquitto" $?

echo "garage-mqtt-guis: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
