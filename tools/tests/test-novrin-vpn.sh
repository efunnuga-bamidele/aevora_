#!/usr/bin/env bash
# Acceptance cases for Novrin VPN: the novrin-vpn command, its kill switch root helper, the open
# Wi-Fi dispatcher, the polkit rule and the build wiring, with stand-ins for nordvpn, nmcli,
# pkexec, getent, nft and shred.
# Usage: bash tools/tests/test-novrin-vpn.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
CLI="${RUNTIME}/bin/novrin-vpn"
HELPER="${RUNTIME}/libexec/novrin-vpn-killswitch"
DISPATCHER="${RUNTIME}/networkmanager/61-novrin-vpn-untrusted"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/root" "${WORK}/state" "${WORK}/home" "${WORK}/run" "${WORK}/files"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
# Stand-in state lives in ${STATE}/<name>.
fake nordvpn <<'BODY'
case "$1" in
    status) cat "${STATE}/nord-status" 2>/dev/null || echo "Status: Disconnected" ;;
    connect) printf 'Status: Connected\nCountry: %s\n' "${2:-Germany}" > "${STATE}/nord-status"; echo "You are connected" ;;
    disconnect) echo "Status: Disconnected" > "${STATE}/nord-status" ;;
    set) [[ "$2" == killswitch ]] && echo "$3" > "${STATE}/nord-ks" ;;
    settings) [[ -e "${STATE}/nord-settings-timeout" ]] && exit 124  # what timeout 10 gives a slow nordvpnd
        if [[ "$(cat "${STATE}/nord-ks" 2>/dev/null)" == on ]]; then echo "Kill Switch: enabled"; else echo "Kill Switch: disabled"; fi ;;
    account) echo "Email Address: someone@example.com" ;;
    countries) echo "Germany, United_Kingdom" ;;
esac
BODY
fake nmcli <<'BODY'
case "$*" in
    "-t -f NAME,TYPE connection show") cat "${STATE}/nm-profiles" 2>/dev/null ;;
    "-t -f NAME,TYPE,STATE connection show --active") cat "${STATE}/nm-active" 2>/dev/null ;;
    "-t -f NAME,TYPE connection show --active") cut -d: -f1,2 "${STATE}/nm-active" 2>/dev/null ;;
    "-t -f UUID,TYPE connection show") : ;;
    "networking connectivity check") cat "${STATE}/nm-connectivity" 2>/dev/null || echo full ;;
    "-g "*" connection show "*) [[ -f "${STATE}/nm-conn-$5" ]] || exit 10
        sed -n "s/^$2://p" "${STATE}/nm-conn-$5" ;;
    "connection up id "*) { grep -vF "$4:" "${STATE}/nm-active"; printf '%s:wireguard:activated\n' "$4"; } > "${STATE}/nm-active.new" 2>/dev/null
        mv "${STATE}/nm-active.new" "${STATE}/nm-active" ;;
    "connection down id "*) grep -vF "$4:" "${STATE}/nm-active" > "${STATE}/nm-active.new"; mv "${STATE}/nm-active.new" "${STATE}/nm-active" ;;
    "connection import type wireguard file "*)
        if [[ -e "${STATE}/nm-import-fail" ]]; then echo "Error: invalid key $(grep -i privatekey "$6")"; exit 1; fi
        cp "$6" "${STATE}/imported.conf"
        echo "Connection 'wgss0' (12345678-1234-1234-1234-123456789abc) successfully added." ;;
esac
exit 0
BODY
fake pkexec <<'BODY'
[[ "$1" == /usr/libexec/novrin-vpn-killswitch ]] || exit 127
shift; exec bash "${HELPER_SRC}" "$@"
BODY
fake getent <<'BODY'
[[ -e "${STATE}/getent-fail" ]] && exit 2
echo "$(cat "${STATE}/getent-addr" 2>/dev/null || echo 203.0.113.9)     STREAM $2"
BODY
fake nft <<'BODY'
case "$1" in
    -f) [[ -e "${STATE}/nft-refuse" ]] && exit 1
        [[ -e "${STATE}/nft-refuse-endpoints" ]] && grep -q 'Surfshark endpoint' "$2" && exit 1
        cp "$2" "${STATE}/nft-table" ;;
    list) [[ -e "${STATE}/nft-table" ]] ;;
    delete) rm -f "${STATE}/nft-table" ;;
esac
BODY
fake shred <<'BODY'
for f; do :; done
rm -f -- "${f}"
BODY
fake curl <<'BODY'
for out; do :; done
for a; do [[ "${prev:-}" == -o ]] && out="${a}"; prev="${a}"; done
[[ -e "${STATE}/curl-fail" ]] && exit 28
cp "${STATE}/curl-body" "${out}"
BODY
R="${WORK}/root"
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" STATE="${WORK}/state" HELPER_SRC="${HELPER}" \
    NOVRIN_VPN_TEST_ROOT="${R}" HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" XDG_RUNTIME_DIR="${WORK}/run"
unset XDG_DATA_HOME XDG_CACHE_HOME
run() { bash "${CLI}" "$@"; }
helper() { bash "${HELPER}" "$@"; }
before() {  # before A B: the first log line equal to A comes before the first equal to B
    local a b
    a="$(grep -nxF -- "$1" "${LOG}" | head -n 1 | cut -d: -f1)"; b="$(grep -nxF -- "$2" "${LOG}" | head -n 1 | cut -d: -f1)"
    [[ -n "${a}" && -n "${b}" && "${a}" -lt "${b}" ]]
}

# --- status -----------------------------------------------------------------------------------
printf '\r-\r  \rStatus: Connected\nHostname: de1.nordvpn.com\nServer: Germany #1\nCountry: Germany\nIP: 198.51.100.7\nUptime: 1 hour 2 minutes 3 seconds\n' > "${STATE}/nord-status"
now="$(date +%s)"; out="$(run status)"
since="$(sed -n 's/^since=//p' <<< "${out}")"
grep -qx 'state=connected' <<< "${out}" && grep -qx 'provider=nordvpn' <<< "${out}" && grep -qx 'server=Germany #1' <<< "${out}" \
    && grep -qx 'country=Germany' <<< "${out}" && grep -qx 'ip=198.51.100.7' <<< "${out}" \
    && grep -qx 'nordvpn=installed-loggedin' <<< "${out}" && [[ "${since}" =~ ^[0-9]+$ ]] \
    && (( now - since >= 3723 && now - since <= 3733 ))
result "status reads NordVPN connected: server, country, IP, and since from its uptime (spinner ignored)" $?
echo "Status: Disconnected" > "${STATE}/nord-status"
out="$(run status)"
grep -qx 'state=disconnected' <<< "${out}" && grep -qx 'provider=none' <<< "${out}" && grep -qx 'server=' <<< "${out}" \
    && grep -qx 'killswitch=off' <<< "${out}"
result "status reads NordVPN disconnected as no VPN" $?

# --- one VPN at a time ------------------------------------------------------------------------
echo 'Surfshark uk-lon:wireguard' > "${STATE}/nm-profiles"; : > "${STATE}/nm-active"
printf 'Status: Connected\nCountry: Germany\n' > "${STATE}/nord-status"
: > "${LOG}"; run connect surfshark uk-lon >/dev/null; rc=$?
[[ ${rc} -eq 0 ]] && before 'nordvpn disconnect' 'nmcli connection up id Surfshark uk-lon' \
    && grep -qx 'provider=surfshark' <<< "$(run status)"
result "connecting Surfshark disconnects NordVPN first" $?
: > "${LOG}"; run connect nordvpn Germany >/dev/null; rc=$?
[[ ${rc} -eq 0 && ! -s "${STATE}/nm-active" ]] && before 'nmcli connection down id Surfshark uk-lon' 'nordvpn connect Germany' \
    && grep -qx 'provider=nordvpn' <<< "$(run status)"
result "connecting NordVPN disconnects Surfshark first" $?
printf 'Surfshark uk-lon:wireguard\nSurfshark de-fra:wireguard\n' > "${STATE}/nm-profiles"
echo 'Surfshark uk-lon:wireguard:activated' > "${STATE}/nm-active"
: > "${LOG}"; run connect surfshark de-fra >/dev/null; rc=$?
[[ ${rc} -eq 0 && "$(cat "${STATE}/nm-active")" == 'Surfshark de-fra:wireguard:activated' ]] \
    && before 'nmcli connection down id Surfshark uk-lon' 'nmcli connection up id Surfshark de-fra'
result "switching Surfshark locations brings the other profile down first: one tunnel at a time" $?
printf 'Surfshark uk-lon:wireguard:activated\nSurfshark de-fra:wireguard:activated\n' > "${STATE}/nm-active"
: > "${LOG}"; run disconnect >/dev/null; rc=$?
[[ ${rc} -eq 0 && ! -s "${STATE}/nm-active" ]] && grep -qx 'nmcli connection down id Surfshark uk-lon' "${LOG}" \
    && grep -qx 'nmcli connection down id Surfshark de-fra' "${LOG}"
result "disconnect brings down every Surfshark profile that is up" $?
echo 'Surfshark uk-lon:wireguard' > "${STATE}/nm-profiles"

# --- Surfshark files --------------------------------------------------------------------------
KEY='aGVsbG8gd29ybGQgdGhpcyBpcyBub3QgYSByZWFsIGs='
printf '[Interface]\nAddress = 10.14.0.2/16\nDNS = 162.252.172.57\n' > "${WORK}/files/notwg.conf"
printf '[Interface]\nPrivateKey = %s\nAddress = 10.14.0.2/16\nDNS = 162.252.172.57\n\n[Peer]\nPublicKey = cHVibGlj\nAllowedIPs = 0.0.0.0/0\nEndpoint = us-nyc.prod.surfshark.com:51820\n' \
    "${KEY}" > "${WORK}/files/us-nyc.conf"
: > "${LOG}"; out="$(run surfshark import "${WORK}/files/notwg.conf" 2>&1)"; rc=$?
[[ ${rc} -eq 1 ]] && grep -q 'not a WireGuard file' <<< "${out}" && ! grep -q 'connection import' "${LOG}"
result "surfshark import rejects a file that is not WireGuard, before NetworkManager sees it" $?
: > "${LOG}"; out="$(run surfshark import "${WORK}/files/us-nyc.conf" 2>&1)"; rc=$?
[[ ${rc} -eq 0 ]] && grep -q 'Imported as "Surfshark us-nyc"' <<< "${out}" && ! grep -qF "${KEY}" <<< "${out}" \
    && grep -qx 'Endpoint = 203.0.113.9:51820' "${STATE}/imported.conf" \
    && grep -qx 'nmcli connection modify 12345678-1234-1234-1234-123456789abc connection.id Surfshark us-nyc connection.autoconnect no' "${LOG}" \
    && grep -q '^shred -u ' "${LOG}" && [[ -z "$(find "${WORK}/run" -name 'novrin-vpn-import.*')" ]]
result "surfshark import resolves the endpoint, names the profile, shreds its copy, never prints the key" $?
SSKEY="${WORK}/home/.local/share/novrin/vpn/surfshark-key.conf"
[[ "$(stat -c %a "${SSKEY}")" == 600 && "$(stat -c %a "${SSKEY%/*}")" == 700 ]] \
    && [[ "$(cat "${SSKEY}")" == "$(printf '[Interface]\nPrivateKey = %s\nAddress = 10.14.0.2/16\nDNS = 162.252.172.57' "${KEY}")" ]] \
    && grep -q 'saved for all Surfshark locations' <<< "${out}" && [[ -z "$(find "${SSKEY%/*}" -name '.surfshark-key.*')" ]]
result "surfshark import saves the key, address and DNS for all locations at 0600 in a 0700 folder" $?
touch "${STATE}/nm-import-fail"; cp "${WORK}/files/us-nyc.conf" "${WORK}/files/us-bos.conf"
out="$(run surfshark import "${WORK}/files/us-bos.conf" 2>&1)"; rc=$?
rm -f "${STATE}/nm-import-fail"
[[ ${rc} -eq 1 ]] && grep -q '\[hidden\]' <<< "${out}" && ! grep -qF "${KEY}" <<< "${out}"
result "a NetworkManager error that quotes the private key is shown with the key hidden" $?
: > "${LOG}"; run surfshark forget-file "${WORK}/files/notwg.conf" >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 1 && -e "${WORK}/files/notwg.conf" ]] && ! grep -q '^shred' "${LOG}"
result "surfshark forget-file refuses a file that is not WireGuard" $?
run surfshark forget-file "${WORK}/files/us-nyc.conf" >/dev/null; rc=$?
[[ ${rc} -eq 0 && ! -e "${WORK}/files/us-nyc.conf" ]] && grep -q "^shred -u -- ${WORK}/files/us-nyc.conf$" "${LOG}"
result "surfshark forget-file shreds a WireGuard file" $?

# --- Surfshark: every location from the saved key ----------------------------------------------
# The real list's field names (api.surfshark.com/v4/server/clusters/generic), in a random order;
# Canada has no pubKey (an obfuscated server) and Germany - Berlin appears twice.
PUB_DE='ZGVCZXJsaW5zZXJ2ZXJwdWJsaWNrZXlub3RyZWFsMDE='; PUB_AL='YWxUaXJhbmFzZXJ2ZXJwdWJsaWNrZXlub3RyZWFsMDE='
cat > "${STATE}/curl-body" <<JSON
[{"country":"United States","countryCode":"US","region":"The Americas","regionCode":"AM","load":40,"id":"a","type":"generic","location":"New York","connectionName":"us-nyc.prod.surfshark.com","pubKey":"dXNOZXdZb3Jrc2VydmVycHVibGlja2V5bm90cmVhbDE=","tags":["p2p"],"transitCluster":null,"flagUrl":"https://cdn.ss-cdn.com/assets/flags/US.png"},
 {"country":"Germany","countryCode":"DE","load":90,"type":"generic","location":"Berlin","connectionName":"de-ber-busy.prod.surfshark.com","pubKey":"YnVzeWJlcmxpbnNlcnZlcnB1YmxpY2tleW5vdHJlYWw=","tags":[]},
 {"country":"Canada","countryCode":"CA","load":10,"type":"obfuscated","location":"Toronto","connectionName":"ca-tor-mp001.prod.surfshark.com","tags":[]},
 {"country":"Albania","countryCode":"AL","load":24,"type":"generic","location":"Tirana","connectionName":"al-tia.prod.surfshark.com","pubKey":"${PUB_AL}","tags":["virtual"]},
 {"country":"Evil","countryCode":"EV","load":1,"type":"generic","location":"Town","connectionName":"ev-tow.example.com","pubKey":"${PUB_AL}","tags":[]},
 {"country":"Evil","countryCode":"EV","load":1,"type":"generic","location":"Suffix","connectionName":"x.surfshark.com.example.net","pubKey":"${PUB_AL}","tags":[]},
 {"country":"Germany","countryCode":"DE","load":12,"type":"generic","location":"Berlin","connectionName":"de-ber.prod.surfshark.com","pubKey":"${PUB_DE}","tags":["p2p"]}]
JSON
SSCACHE="${WORK}/home/.cache/novrin/vpn/surfshark-servers.json"
echo 198.51.100.44 > "${STATE}/getent-addr"
printf 'Surfshark uk-lon:wireguard\nSurfshark Auto:wireguard\n' > "${STATE}/nm-profiles"; : > "${STATE}/nm-active"
: > "${LOG}"; out="$(run countries surfshark)"; rc=$?
[[ ${rc} -eq 0 && "${out}" == "$(printf 'Albania – Tirana\nGermany – Berlin\nUnited States – New York\nuk-lon')" && -s "${SSCACHE}" ]] \
    && grep -qx 'curl -fsS --max-time 10 --max-filesize 8388608 --proto =https --proto-redir =https -o .* https://api.surfshark.com/v4/server/clusters/generic' "${LOG}"
result "countries surfshark fetches the list once, then prints Country – City sorted and the imported profiles" $?
! grep -qE 'example\.(com|net)' "${SSCACHE}" && ! grep -q '^Evil' <<< "${out}"
result "a server name that is not under surfshark.com is dropped from the list" $?
python3 -I - "${SSCACHE}" <<'CHECK' && grep -qx 'getent ahostsv4 de-ber.prod.surfshark.com' "${LOG}"
import json, sys
addrs = {s["connectionName"]: s["addr"] for s in json.load(open(sys.argv[1]))}
sys.exit(0 if addrs and set(addrs.values()) == {"198.51.100.44"} else 1)
CHECK
result "surfshark sync looks up every server and caches its address" $?
: > "${LOG}"; run countries surfshark >/dev/null; ! grep -q '^curl ' "${LOG}"
result "countries surfshark uses a cached list younger than a day" $?
cp "${SSCACHE}" "${WORK}/cache.before"; touch -d '2 days ago' "${SSCACHE}"; touch "${STATE}/curl-fail"
: > "${LOG}"; out="$(run countries surfshark)"; rc1=$?; run surfshark sync >/dev/null 2>&1; rc2=$?
rm -f "${STATE}/curl-fail"; cp "${STATE}/curl-body" "${WORK}/body.good"; echo '{"broken": ' > "${STATE}/curl-body"
run surfshark sync >/dev/null 2>&1; rc3=$?; cp "${WORK}/body.good" "${STATE}/curl-body"
[[ ${rc1} -eq 0 && ${rc2} -eq 1 && ${rc3} -eq 1 ]] && grep -q '^curl ' "${LOG}" && cmp -s "${SSCACHE}" "${WORK}/cache.before" \
    && grep -qx 'Albania – Tirana' <<< "${out}" && [[ -z "$(find "${SSCACHE%/*}" -name '.servers-*')" ]]
result "a failed or unreadable fetch keeps the old list, which countries still prints" $?
echo "Status: Disconnected" > "${STATE}/nord-status"; rm -f "${STATE}/nord-ks"; touch "${STATE}/getent-fail"
: > "${LOG}"; out="$(run connect surfshark 'Germany – Berlin' 2>&1)"; rc=$?; rm -f "${STATE}/getent-fail"
[[ ${rc} -eq 0 ]] && grep -q 'Connected to Surfshark (Germany – Berlin)' <<< "${out}" && ! grep -qF "${KEY}" <<< "${out}" \
    && grep -qx "PrivateKey = ${KEY}" "${STATE}/imported.conf" && grep -qx "PublicKey = ${PUB_DE}" "${STATE}/imported.conf" \
    && grep -qx 'Endpoint = 198.51.100.44:51820' "${STATE}/imported.conf" && ! grep -q '^getent ' "${LOG}" \
    && grep -qE "^nmcli connection import type wireguard file ${WORK}/run/novrin-vpn-auto\.[^/]+/wgssauto\.conf$" "${LOG}" \
    && grep -qE "^shred -u ${WORK}/run/novrin-vpn-auto\.[^/]+/wgssauto\.conf$" "${LOG}" \
    && [[ -z "$(find "${WORK}/run" -name 'novrin-vpn-auto.*')" ]] \
    && before 'nmcli connection delete id Surfshark Auto' 'nmcli connection modify 12345678-1234-1234-1234-123456789abc connection.id Surfshark Auto connection.autoconnect no' \
    && before 'nmcli connection modify 12345678-1234-1234-1234-123456789abc connection.id Surfshark Auto connection.autoconnect no' 'nmcli connection up id Surfshark Auto' \
    && ! grep -q 'pkexec' "${LOG}"
result "connect to a list location rebuilds Surfshark Auto from the cached address (no lookup), never printing the key" $?
cp "${SSCACHE}" "${WORK}/cache.addr"; sed -i 's/"addr": "[^"]*"/"addr": ""/' "${SSCACHE}"; touch "${STATE}/getent-fail"
out="$(run connect surfshark 'Germany – Berlin' 2>&1)"; rc=$?; rm -f "${STATE}/getent-fail"; cp "${WORK}/cache.addr" "${SSCACHE}"
[[ ${rc} -eq 1 ]] && grep -q 'turn the kill switch off once, or connect a saved location' <<< "${out}"
result "with no cached address and no lookup, connect says to turn the kill switch off once or use a saved location" $?
out="$(run status)"
grep -qx 'server=Germany – Berlin' <<< "${out}" && grep -qx 'country=Germany' <<< "${out}" && grep -qx 'provider=surfshark' <<< "${out}"
result "status names the list location Surfshark Auto is connected to" $?
mkdir -p "${R}/etc/novrin/vpn"; : > "${R}/etc/novrin/vpn/killswitch-on"
: > "${LOG}"; run connect surfshark 'Albania – Tirana' >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx "PublicKey = ${PUB_AL}" "${STATE}/imported.conf" \
    && before 'nmcli connection modify 12345678-1234-1234-1234-123456789abc connection.id Surfshark Auto connection.autoconnect no' 'pkexec /usr/libexec/novrin-vpn-killswitch on' \
    && before 'pkexec /usr/libexec/novrin-vpn-killswitch on' 'nmcli connection up id Surfshark Auto'
result "with the kill switch on, connect has the helper re-render it (on) before bringing Surfshark Auto up" $?
helper off; : > "${STATE}/nm-active"
out="$(run connect surfshark 'Nowhere – Atlantis' 2>&1)"; rc=$?
[[ ${rc} -eq 1 ]] && grep -q 'no Surfshark location or profile named Nowhere – Atlantis' <<< "${out}"
result "connect refuses a name that is neither a list location nor a profile" $?
: > "${STATE}/nm-profiles"; [[ "$(run providers | grep '^surfshark')" == "$(printf 'surfshark\tReady')" ]]
result "providers: Surfshark is Ready with a saved key and no profiles" $?
printf 'Surfshark uk-lon:wireguard\nSurfshark Auto:wireguard\n' > "${STATE}/nm-profiles"
: > "${LOG}"; run surfshark forget-key >/dev/null; rc=$?
[[ ${rc} -eq 0 && ! -e "${SSKEY}" ]] && grep -qx "shred -u -- ${SSKEY}" "${LOG}" && grep -qx 'nmcli connection delete id Surfshark Auto' "${LOG}" \
    && [[ "$(run countries surfshark)" == uk-lon ]]
result "surfshark forget-key shreds the key and removes Surfshark Auto; countries then lists only profiles" $?

# --- kill switch ruleset ----------------------------------------------------------------------
NMDIR="${R}/etc/NetworkManager/system-connections"; mkdir -p "${NMDIR}"
printf '[connection]\nid=Surfshark uk-lon\ntype=wireguard\ninterface-name=wgss0\n\n[wireguard]\nprivate-key=%s\n\n[wireguard-peer.cHVi]\nendpoint=203.0.113.5:51820\n' \
    "${KEY}" > "${NMDIR}/uk-lon.nmconnection"
printf '[connection]\nid=Surfshark de-fra\ntype=wireguard\ninterface-name=wgss1\n\n[wireguard-peer.cHVj]\nendpoint=[2001:db8::1]:51820\n' > "${NMDIR}/de-fra.nmconnection"
printf '[connection]\nid=Surfshark Auto\ntype=wireguard\ninterface-name=wgssauto\n\n[wireguard-peer.cHVl]\nendpoint=203.0.113.9:51820\n' > "${NMDIR}/auto.nmconnection"
printf '[connection]\nid=Office\ntype=wireguard\ninterface-name=wg7\n\n[wireguard-peer.cHVk]\nendpoint=192.0.2.77:51820\n' > "${NMDIR}/office.nmconnection"
printf '[connection]\nid=Surfshark x\ntype=wireguard\ninterface-name=wlp2s0\n\n[wireguard-peer.cHVm]\nendpoint=192.0.2.88:51820\n' > "${NMDIR}/x.nmconnection"
printf '[connection]\nid=Surfshark port\ntype=wireguard\ninterface-name=wgss2\n\n[wireguard-peer.cHVn]\nendpoint=192.0.2.99:443\n' > "${NMDIR}/port.nmconnection"
printf '[connection]\nid=Surfshark cafe\ntype=wireguard\ninterface-name=wgss3\n\n[wireguard-peer.cHVo]\nendpoint=[cafe]:51820\n' > "${NMDIR}/cafe.nmconnection"
echo 'Surfshark uk-lon:wireguard:activated' > "${STATE}/nm-active"; echo "Status: Disconnected" > "${STATE}/nord-status"
: > "${LOG}"; run killswitch on >/dev/null 2>"${WORK}/ks.err"; rc=$?
RULESET="${R}/run/novrin-vpn/killswitch.nft"
chain() {  # chain NAME: the rules of that chain in the rendered ruleset, without indentation
    awk -v c="$1" '$1 == "chain" && $2 == c { on = 1; next } on && $1 == "}" { exit } on { sub(/^[ \t]+/, ""); print }' "${RULESET}"
}
[[ ${rc} -eq 0 && -e "${R}/etc/novrin/vpn/killswitch-on" ]] && grep -qx 'pkexec /usr/libexec/novrin-vpn-killswitch on' "${LOG}" \
    && cmp -s "${RULESET}" "${STATE}/nft-table" && [[ "$(cat "${R}/run/novrin-vpn/state")" == loaded ]] \
    && grep -qx 'killswitch=on' <<< "$(run status)"
result "killswitch on (Surfshark up) goes through pkexec, loads the table, records it and sets the boot flag" $?
OUT="$(chain output)"; ok=0
for line in 'type filter hook output priority filter; policy drop;' \
    'oifname "lo" accept comment "loopback"' \
    'ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255 } accept comment "LAN"' \
    'ip6 daddr { fe80::/10, fc00::/7, ff02::/16 } accept comment "LAN"' \
    'oifname "tailscale0" accept comment "Tailscale"' \
    'oifname "waydroid0" accept comment "Waydroid"' \
    'oifname "wg*" accept comment "VPN tunnel"' 'oifname "tun*" accept comment "VPN tunnel"' \
    'oifname "nordlynx" accept comment "VPN tunnel"' \
    'ip daddr 203.0.113.5 udp dport 51820 accept comment "Surfshark endpoint"' \
    'ip6 daddr 2001:db8::1 udp dport 51820 accept comment "Surfshark endpoint"'; do
    grep -qxF -- "${line}" <<< "${OUT}" || { echo "    output chain lacks: ${line}"; ok=1; }
done
result "output chain drops by default and allows loopback, LAN, Tailscale, Waydroid, tunnels and endpoints" ${ok}
grep -qxF 'ip daddr 203.0.113.9 udp dport 51820 accept comment "Surfshark endpoint"' <<< "${OUT}" \
    && ! grep -q 'oifname "wgss' "${RULESET}"
result "the kill switch allows the Surfshark Auto profile's endpoint; devices only through wg*" $?
! grep -qF 'wlp2s0' "${RULESET}" && ! grep -qF '192.0.2.88' "${RULESET}" && ! grep -qF '192.0.2.99' "${RULESET}" \
    && [[ "$(grep -c 'Surfshark endpoint' "${RULESET}")" -eq 3 ]] \
    && ! grep 'Surfshark endpoint' "${RULESET}" | grep -vqE '^\s+ip6? daddr [0-9a-f.:]+ udp dport 51820 accept comment "Surfshark endpoint"$'
result "a Surfshark profile on another device (wlp2s0) opens nothing; endpoints are UDP 51820 only" $?
! grep -qi 'cafe' "${RULESET}" && grep -qF '([cafe]:51820) is not an IP address' "${WORK}/ks.err"
result "an endpoint that is not a strict IPv6 address ([cafe]) is refused, not loaded" $?
dns="$(grep -n 'th dport { 53, 853 } drop comment "DNS outside the VPN"' <<< "${OUT}" | head -n 1 | cut -d: -f1)"
lan="$(grep -n 'accept comment "LAN"' <<< "${OUT}" | head -n 1 | cut -d: -f1)"
[[ -n "${dns}" && -n "${lan}" && "${dns}" -lt "${lan}" ]] \
    && grep -qxF 'ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255 } meta l4proto { tcp, udp } th dport { 53, 853 } drop comment "DNS outside the VPN"' <<< "${OUT}" \
    && grep -qxF 'ip6 daddr { fe80::/10, fc00::/7, ff02::/16 } meta l4proto { tcp, udp } th dport { 53, 853 } drop comment "DNS outside the VPN"' <<< "${OUT}" \
    && [[ "$(grep -n 'oifname "wg\*" accept' <<< "${OUT}" | cut -d: -f1)" -lt "${dns}" ]] \
    && grep -qxF 'ip daddr 127.0.0.53 udp dport 53 accept comment "local DNS resolver"' <<< "${OUT}"
result "DNS to the LAN is dropped before the LAN is allowed, after the tunnels; 127.0.0.53 still works" $?
! grep -qF '192.0.2.77' "${RULESET}" && ! grep -qF 'wg7' "${RULESET}" && ! grep -qF "${KEY}" "${RULESET}"
result "the ruleset holds only Surfshark profiles' endpoints, and never a key" $?
FWD="$(chain forward)"; ok=0
[[ "$(sed -n 1p <<< "${FWD}")" == 'type filter hook forward priority filter; policy drop;' ]] || { echo "    forward chain does not drop by default"; ok=1; }
[[ "$(sed -n 2p <<< "${FWD}")" == 'ct state established,related accept comment "replies"' ]] || { echo "    forward chain does not let replies back first"; ok=1; }
for line in 'oifname "wg*" accept comment "routed through a VPN tunnel"' \
    'oifname "tun*" accept comment "routed through a VPN tunnel"' 'oifname "nordlynx" accept comment "routed through a VPN tunnel"' \
    'oifname "tailscale0" accept comment "routed to Tailscale"' \
    'ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16, 224.0.0.0/4, 255.255.255.255 } accept comment "routed to the LAN"' \
    'ip6 daddr { fe80::/10, fc00::/7, ff02::/16 } accept comment "routed to the LAN"'; do
    grep -qxF -- "${line}" <<< "${FWD}" || { echo "    forward chain lacks: ${line}"; ok=1; }
done
[[ "$(sed 1,2d <<< "${FWD}" | grep -cv '^\(oifname "\(wg\*\|tun\*\|nordlynx\|tailscale0\)"\|ip6\? daddr { [^}]* }\) accept comment "routed ')" -eq 0 ]] \
    || { echo "    forward chain lets something out another way"; ok=1; }
result "forward chain: routed traffic (VMs, containers, Waydroid) leaves only through a tunnel, Tailscale or to the LAN" ${ok}
: > "${LOG}"; run killswitch off; rc=$?
[[ ${rc} -eq 0 && ! -e "${STATE}/nft-table" && ! -e "${R}/etc/novrin/vpn/killswitch-on" ]] \
    && grep -qx 'nft delete table inet novrin_killswitch' "${LOG}"
result "killswitch off removes the table and the boot flag" $?
helper restore; [[ ! -e "${STATE}/nft-table" ]]; result "restore does nothing without the boot flag" $?
mkdir -p "${R}/etc/novrin/vpn"; : > "${R}/etc/novrin/vpn/killswitch-on"
helper restore 2>/dev/null && [[ -e "${STATE}/nft-table" ]]; result "restore loads the table when the boot flag is set" $?
helper off
touch "${STATE}/nft-refuse-endpoints"; helper on 2>"${WORK}/ks.err"; rc=$?
[[ ${rc} -eq 1 && -e "${STATE}/nft-table" && -e "${R}/etc/novrin/vpn/killswitch-on" ]] \
    && ! grep -q 'Surfshark endpoint' "${STATE}/nft-table" && grep -q 'policy drop;' "${STATE}/nft-table" \
    && [[ "$(cat "${R}/run/novrin-vpn/state")" == fallback ]] && grep -q 'closed' "${WORK}/ks.err" \
    && grep -qx 'killswitch=on' <<< "$(run status)"
result "when nftables refuses the full rules, on loads the closed rules and records fallback" $?
rm -f "${STATE}/nft-table"; helper restore 2>/dev/null; rc=$?
[[ ${rc} -eq 1 && -e "${STATE}/nft-table" && "$(cat "${R}/run/novrin-vpn/state")" == fallback ]] && ! grep -q 'Surfshark endpoint' "${STATE}/nft-table"
result "restore fails closed the same way" $?
touch "${STATE}/nft-refuse"; rm -f "${STATE}/nft-table"; helper restore 2>/dev/null; rc=$?
[[ ${rc} -eq 1 && "$(cat "${R}/run/novrin-vpn/state")" == off && -e "${R}/etc/novrin/vpn/killswitch-on" ]] \
    && grep -qx 'killswitch=off' <<< "$(run status)"
result "status says the kill switch is off when no table loaded, even with the boot flag set" $?
rm -f "${STATE}/nft-refuse" "${STATE}/nft-refuse-endpoints"; helper off

# --- polkit rule ------------------------------------------------------------------------------
node - "${RUNTIME}/polkit/49-novrin-vpn.rules" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
let rule;
const polkit = { addRule: f => { rule = f; }, Result: { YES: "yes", AUTH_ADMIN_KEEP: "auth_admin_keep" } };
new Function("polkit", src)(polkit);
const admin = { local: true, active: true, isInGroup: g => g === "wheel" };
const ask = (cmd, subject = admin, id = "org.novrin.vpn.manage") =>
    rule({ id, lookup: k => (k === "command_line" ? cmd : undefined) }, subject);
const X = "/usr/libexec/novrin-vpn-killswitch ";
const want = [
    ["on", "yes"], ["autoconnect set nordvpn", "yes"], ["autoconnect set nordvpn United_Kingdom", "yes"],
    ["autoconnect set surfshark uk-lon", "yes"],
    ["off", "auth_admin_keep"], ["autoconnect clear", "auth_admin_keep"],
    ["restore", undefined], ["autoconnect set surfshark", undefined], ["autoconnect set other x", undefined],
    ["autoconnect set nordvpn a b", undefined], ["autoconnect set surfshark uk;off", undefined],
    ["autoconnect set nordvpn " + "a".repeat(65), undefined], ["on now", undefined], ["off; on", undefined],
    ["autoconnect set nordvpn --help", undefined], ["autoconnect set surfshark -x", undefined],
    ["autoconnect set surfshark .x", undefined], ["autoconnect set nordvpn " + "a".repeat(64), "yes"],
];
const bad = want.filter(([c, r]) => ask(X + c) !== r);
if (ask("/usr/bin/evil on") !== undefined) bad.push(["another program", "-"]);
if (ask(X + "on", { ...admin, active: false }) !== undefined) bad.push(["inactive session", "-"]);
if (ask(X + "on", { ...admin, isInGroup: () => false }) !== undefined) bad.push(["not an administrator", "-"]);
if (ask(X + "on", admin, "org.other") !== undefined) bad.push(["another action", "-"]);
bad.forEach(([c, r]) => console.log(`    ${c}: ${ask(X + c)}, want ${r}`));
process.exit(bad.length ? 1 : 0);
JS
result "polkit: no password for on and autoconnect set; off and autoconnect clear ask; nothing else" $?
grep -q '<action id="org.novrin.vpn.manage">' "${RUNTIME}/polkit/org.novrin.vpn.policy" \
    && grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/novrin-vpn-killswitch</annotate>' "${RUNTIME}/polkit/org.novrin.vpn.policy"
result "polkit action org.novrin.vpn.manage runs only the kill switch helper" $?

# --- open Wi-Fi dispatcher --------------------------------------------------------------------
dispatch() { CONNECTION_UUID="$1" bash "${DISPATCHER}" wlp2s0 "$2"; }
printf 'connection.type:802-11-wireless\n802-11-wireless-security.key-mgmt:\n' > "${STATE}/nm-conn-u-open"
printf 'connection.type:802-11-wireless\n802-11-wireless-security.key-mgmt:owe\n' > "${STATE}/nm-conn-u-owe"
printf 'connection.type:802-11-wireless\n802-11-wireless-security.key-mgmt:wpa-psk\n' > "${STATE}/nm-conn-u-wpa"
printf 'connection.type:802-3-ethernet\n' > "${STATE}/nm-conn-u-eth"
reset_vpns() { echo "Status: Disconnected" > "${STATE}/nord-status"; : > "${STATE}/nm-active"; : > "${LOG}"; }
connects() { grep -qE '^(nordvpn connect|nmcli connection up)' "${LOG}"; }
helper autoconnect set nordvpn United_Kingdom
reset_vpns; dispatch u-open up; grep -qx 'nordvpn connect United_Kingdom' "${LOG}"
result "dispatcher connects the chosen NordVPN country on open Wi-Fi" $?
reset_vpns; dispatch u-owe up; grep -qx 'nordvpn connect United_Kingdom' "${LOG}"
result "dispatcher connects on Enhanced Open (OWE) Wi-Fi" $?
reset_vpns; dispatch u-wpa up; ! connects; result "dispatcher does nothing on WPA Wi-Fi" $?
reset_vpns; dispatch u-eth up; ! connects; result "dispatcher does nothing on a wired network" $?
reset_vpns; dispatch u-open down; ! connects; result "dispatcher ignores events other than up" $?
reset_vpns; printf 'Status: Connected\n' > "${STATE}/nord-status"; dispatch u-open up; ! connects
result "dispatcher does nothing when NordVPN is already connected" $?
reset_vpns; echo 'Surfshark uk-lon:wireguard:activated' > "${STATE}/nm-active"; dispatch u-open up; ! connects
result "dispatcher does nothing when a Surfshark profile is already up" $?
helper autoconnect set surfshark uk-lon
reset_vpns; dispatch u-open up; grep -qx 'nmcli connection up id Surfshark uk-lon' "${LOG}" && ! grep -q '^nordvpn connect' "${LOG}"
result "dispatcher brings up the chosen Surfshark profile" $?
printf 'provider=surfshark\ntarget=uk-lon;reboot\n' > "${R}/etc/novrin/vpn/autoconnect"
reset_vpns; dispatch u-open up; ! connects; result "dispatcher refuses a target it cannot trust" $?
printf 'provider=nordvpn\ntarget=--help\n' > "${R}/etc/novrin/vpn/autoconnect"
reset_vpns; dispatch u-open up; ! connects; result "dispatcher refuses a target that starts with -" $?
printf 'provider=other\ntarget=x\n' > "${R}/etc/novrin/vpn/autoconnect"
reset_vpns; dispatch u-open up; ! connects; result "dispatcher refuses an unknown provider" $?
helper autoconnect clear
reset_vpns; dispatch u-open up; ! connects && [[ ! -e "${R}/etc/novrin/vpn/autoconnect" ]]
result "dispatcher does nothing when no choice is saved" $?
helper autoconnect set nordvpn; reset_vpns; dispatch u-wpa up
[[ "$(grep -c '^nmcli -g ' "${LOG}")" -eq 2 ]] && ! grep -E '^nmcli ' "${LOG}" | grep -vqE '^nmcli -g [^ ,]+ connection show u-wpa$'
result "dispatcher reads one property per nmcli -g call, never the full terse output" $?
helper autoconnect clear

# --- dispatcher and captive portals -----------------------------------------------------------
# The hotel case: Surfshark Auto chosen, an open Wi-Fi network with a captive portal at boot.
change() { CONNECTIVITY_STATE="$1" bash "${DISPATCHER}" "" connectivity-change; }
PENDING="${R}/run/novrin-vpn/autoconnect-pending"
ups() { grep -c '^nmcli connection up id Surfshark Auto$' "${LOG}"; }
ks_off() { echo off > "${STATE}/nord-ks"; rm -f "${STATE}/nft-table" "${R}/etc/novrin/vpn/killswitch-on"; }
helper autoconnect set surfshark Auto; ks_off
echo portal > "${STATE}/nm-connectivity"; rm -f "${PENDING}"
reset_vpns; dispatch u-open up; ! connects && grep -qx 'nmcli networking connectivity check' "${LOG}"
result "captive portal: no VPN connect while NetworkManager reports portal" $?
echo limited > "${STATE}/nm-connectivity"; rm -f "${PENDING}"
reset_vpns; dispatch u-open up; ! connects; result "limited connectivity: no VPN connect" $?
echo full > "${STATE}/nm-connectivity"; rm -f "${PENDING}"
reset_vpns; dispatch u-open up; [[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]]
result "full connectivity: the VPN connects on up" $?
echo portal > "${STATE}/nm-connectivity"; rm -f "${PENDING}"
reset_vpns; dispatch u-open up; change PORTAL; change LIMITED; n0="$(ups)"
change FULL; n1="$(ups)"
: > "${STATE}/nm-active"; change FULL; change FULL; n2="$(ups)"
[[ "${n0}" -eq 0 && "${n1}" -eq 1 && "${n2}" -eq 1 && ! -e "${PENDING}" ]]
result "portal, then a change to FULL: the VPN connects once (later FULL changes connect nothing)" $?
reset_vpns; change FULL; ! connects; result "a change to FULL without a waiting network connects nothing" $?
reset_vpns; dispatch u-open up; CONNECTION_UUID=u-open bash "${DISPATCHER}" wlp2s0 down; change FULL
! connects && [[ ! -e "${PENDING}" ]]
result "the waiting network went down before FULL: nothing connects" $?
reset_vpns; dispatch u-wpa up; change FULL; ! connects && [[ ! -e "${PENDING}" ]]
result "WPA Wi-Fi behind a portal: nothing waits, nothing connects" $?
echo unknown > "${STATE}/nm-connectivity"; rm -f "${PENDING}"
reset_vpns; dispatch u-open up; [[ "$(ups)" -eq 1 ]]
result "connectivity checking off (unknown): the VPN connects on up, as before" $?
# Kill switch on: exactly as before, the VPN connects on up whatever the connectivity, and the
# check is not even asked (the kill switch blocks it).
echo portal > "${STATE}/nm-connectivity"; rm -f "${PENDING}"
mkdir -p "${R}/etc/novrin/vpn"; : > "${R}/etc/novrin/vpn/killswitch-on"
reset_vpns; dispatch u-open up
[[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]] && ! grep -q '^nmcli networking' "${LOG}"
result "kill switch on (boot flag): connects on up behind a portal, as before" $?
ks_off; touch "${STATE}/nft-table"; reset_vpns; dispatch u-open up; [[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]]
result "kill switch on (nftables table loaded): connects on up behind a portal, as before" $?
ks_off; echo on > "${STATE}/nord-ks"; reset_vpns; dispatch u-open up; [[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]]
result "kill switch on (NordVPN's own): connects on up behind a portal, as before" $?
ks_off; touch "${STATE}/nord-settings-timeout"; reset_vpns; dispatch u-open up
[[ "$(ups)" -eq 1 && ! -e "${PENDING}" ]] && grep -qx 'nordvpn settings' "${LOG}" && ! grep -q '^nmcli networking' "${LOG}"
result "nordvpn settings times out (kill switch unknown): connects on up behind a portal, as before" $?
rm -f "${STATE}/nord-settings-timeout"
ks_off; rm -f "${STATE}/nm-connectivity" "${PENDING}"
helper autoconnect clear

# --- helper arguments -------------------------------------------------------------------------
all2=0
for args in "" "bogus" "on now" "autoconnect" "autoconnect set" "autoconnect set surfshark" \
            "autoconnect set other x" "autoconnect set nordvpn a;b" "autoconnect clear now" \
            "autoconnect set nordvpn --help" "autoconnect set surfshark -x" "autoconnect set surfshark .x"; do
    # shellcheck disable=SC2086  # word splitting of the case is intended
    helper ${args} >/dev/null 2>&1; [[ $? -eq 2 ]] || { echo "  helper '${args}' did not exit 2"; all2=1; }
done
result "the helper refuses unknown commands and targets with exit 2" ${all2}

# --- boot unit and build wiring ---------------------------------------------------------------
U="${RUNTIME}/vpn/novrin-vpn-killswitch.service"
for line in Type=oneshot RemainAfterExit=yes 'ExecStart=/usr/libexec/novrin-vpn-killswitch restore' \
    ConditionPathExists=/etc/novrin/vpn/killswitch-on DefaultDependencies=no After=local-fs.target \
    Before=network-pre.target Wants=network-pre.target WantedBy=multi-user.target; do
    grep -qxF "${line}" "${U}" || { echo "    unit lacks ${line}"; false; } || break
done
result "the boot unit puts the table back before the network starts, only when the flag is set" $?
grep -qF "put_exec \"\${RUNTIME}/bin/novrin-vpn\" /usr/bin/novrin-vpn" "${BUILD}" \
    && grep -qF "put_exec \"\${RUNTIME}/libexec/novrin-vpn-killswitch\" /usr/libexec/novrin-vpn-killswitch" "${BUILD}" \
    && grep -qF "put_exec \"\${RUNTIME}/networkmanager/61-novrin-vpn-untrusted\" /usr/lib/NetworkManager/dispatcher.d/61-novrin-vpn-untrusted" "${BUILD}" \
    && grep -qF '/usr/share/polkit-1/actions/org.novrin.vpn.policy' "${BUILD}" \
    && grep -qF '/usr/share/polkit-1/rules.d/49-novrin-vpn.rules' "${BUILD}" \
    && grep -qx 'systemctl enable novrin-vpn-killswitch.service' "${BUILD}" && grep -qF '/usr/sbin/nft' "${BUILD}"
result "build.sh installs the command, helper, dispatcher, polkit files and unit, and checks nft" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
