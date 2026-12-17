#!/usr/bin/env bash
# Tests for "novrin-server vpn" (commands.d/vpn.sh): the contract with the desktop VPN app (status
# lines, add-device output and errors), the files it writes and their modes, and dns53's hand-over of
# 10.66.0.1. Runs in a temporary root with stubs for wg, wg-quick, systemctl, firewall-cmd and the rest.
# Usage: bash tools/tests/test-novrin-server-vpn.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRV="$(cd "${HERE}/../../desktop/shell/runtime/server" && pwd)"
BIN="${SRV}/bin/novrin-server"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

STUBS="${WORK}/bin"; CALLS="${WORK}/calls.log"; OUT="${WORK}/out"; ERR="${WORK}/err"; UNITS="${WORK}/enabled"
mkdir -p "${STUBS}"; : > "${UNITS}"
cat > "${STUBS}/stub" <<'STUB'
#!/usr/bin/env bash
# Records every call; answers the ones novrin-server reads. systemctl keeps enabled units in ${UNITS}.
me="$(basename "$0")"
echo "${me} $*" >> "${CALLS}"
case "${me} $1" in
    "systemctl is-enabled"|"systemctl is-active") grep -qxF "${*: -1}" "${UNITS}" ;;
    "systemctl enable") echo "${*: -1}" >> "${UNITS}" ;;
    "systemctl disable") grep -vxF "${*: -1}" "${UNITS}" > "${UNITS}.new"; mv "${UNITS}.new" "${UNITS}" ;;
    "wg genkey") echo "priv-${RANDOM}${RANDOM}" ;;
    "wg pubkey") read -r k; echo "pub-${k}" ;;
    "wg genpsk") echo "psk-${RANDOM}${RANDOM}" ;;
    "wg-quick strip") echo stripped ;;
    "wg syncconf") cat "$3" > /dev/null ;;  # read it all, as wg does: an unread <(wg-quick strip) dies of SIGPIPE on fast runners
    "getent passwd") echo "tester:x:1000:1000::${HOME_T}:/bin/bash" ;;
    "runuser -u") shift 3; exec "$@" ;;
    "ip -4") echo "2: wlp1s0    inet 192.168.50.20/24 brd 192.168.50.255 scope global dynamic wlp1s0" ;;
    "tailscale ip") echo 100.101.102.103 ;;
esac
STUB
chmod +x "${STUBS}/stub"
for s in systemctl wg wg-quick firewall-cmd sysctl qrencode getent runuser id ip tailscale podman curl pkexec; do
    ln -s stub "${STUBS}/${s}"
done
HOME_T="${WORK}/home"; mkdir -p "${HOME_T}"
export PATH="${STUBS}:${PATH}" CALLS UNITS HOME_T PKEXEC_UID=1000

mkroot() {  # the files build_files/server.sh installs that novrin-server vpn and dns53 use
    mkdir -p "$1/usr/share/novrin-server" "$1/usr/share/containers/systemd"
    cp "${SRV}/apps.tsv" "$1/usr/share/novrin-server/apps.tsv"
    cp -r "${SRV}/commands.d" "${SRV}/config" "$1/usr/share/novrin-server/"
    cp -r "${SRV}/quadlets"/. "$1/usr/share/containers/systemd/"
    printf '[Container]\nImage=docker.io/adguard/adguardhome:latest\n' > "$1/usr/share/containers/systemd/novrin-adguard.container"
}
ns() { : > "${CALLS}"; "${BIN}" "$@" > "${OUT}" 2> "${ERR}"; }
called() { grep -qE "$1" "${CALLS}"; }
T="${WORK}/root"; mkroot "${T}"; export NOVRIN_SERVER_ROOT="${T}"
W="${T}/var/lib/novrin-server/wireguard"
RESOLVED="${T}/etc/systemd/resolved.conf.d/60-novrin-vpn.conf"
COPY="${HOME_T}/.local/share/novrin-server/wireguard/phone.conf"

ns vpn status && printf '%s\n' enabled=no port=51820 endpoint= devices=0 | cmp -s - "${OUT}"
result "status (not root, VPN off): enabled=no, port, empty endpoint, devices=0" $?

ns vpn add-device phone; rc=$?
[[ ${rc} -ne 0 && "$(cat "${ERR}")" == "vpn is not enabled" && ! -s "${OUT}" ]]
result "add-device before enable: one stderr line \"vpn is not enabled\"" $?

mkdir -p "${T}/var/lib/novrin-server"; printf 'NOVRIN_PUBLIC_NAME=home.example.net\n' > "${T}/var/lib/novrin-server/caddy.env"
ns enable vpn && called '^systemctl enable --now wg-quick@wg0.service$' \
    && called '^firewall-cmd -q --permanent --policy=novrin-server-lan --add-service=wireguard$' \
    && called '^sysctl ' && grep -qx 'net.ipv4.ip_forward = 1' "${T}/etc/sysctl.d/60-novrin-vpn.conf" \
    && grep -qx 'DNSStubListenerExtra=10.66.0.1' "${RESOLVED}" && called '^systemctl restart systemd-resolved.service$'
result "enable vpn: wg-quick enabled, wireguard service opened, forwarding on, resolved listens on 10.66.0.1" $?
ula="$(sed -n 's/^ULA_PREFIX=//p' "${W}/server.env")"
[[ "${ula}" =~ ^fd[0-9a-f]{2}:[0-9a-f]{1,4}:[0-9a-f]{1,4}:66::$ && "$(stat -c %a "${W}/server.env")" == 600 \
    && "$(stat -c %a "${W}")" == 755 && "$(stat -c %a "${W}/keys")" == 700 && "$(stat -c %a "${T}/etc/wireguard/wg0.conf")" == 600 ]] \
    && grep -qx "Address = 10.66.0.1/24, ${ula}1/64" "${T}/etc/wireguard/wg0.conf" && grep -qx 'ListenPort = 51820' "${T}/etc/wireguard/wg0.conf"
result "enable vpn: a random fdXX:XXXX:XXXX:66:: prefix (0600), 0700 keys, wg0.conf 0600 with the addresses" $?

ns vpn add-device phone; rc=$?
C="${W}/clients/phone.conf"
[[ ${rc} -eq 0 && "$(cat "${OUT}")" == "conf=${COPY}" && "$(stat -c %a "${COPY}")" == 600 \
    && "$(stat -c %a "$(dirname "${COPY}")")" == 700 ]] && cmp -s "${C}" "${COPY}" && ! called '^qrencode'
result "add-device phone: stdout is only conf=<user copy>, the copy is 0600 in a 0700 folder, no QR off a terminal" $?
grep -qx 'Endpoint = home.example.net:51820' "${C}" && grep -qx 'AllowedIPs = 0.0.0.0/0, ::/0' "${C}" \
    && grep -qx "DNS = 10.66.0.1, ${ula}1" "${C}" && grep -qx "Address = 10.66.0.2/32, ${ula}2/128" "${C}" \
    && grep -qx 'PersistentKeepalive = 25' "${C}" && grep -q '^PresharedKey = psk-' "${C}" && [[ "$(stat -c %a "${W}/clients")" == 700 ]]
result "add-device phone: the client conf has Endpoint, AllowedIPs, DNS and the first free address" $?
[[ "$(cat "${W}/devices.list")" == phone && "$(stat -c %a "${W}/devices.list")" == 644 ]] \
    && grep -qx '\[Peer\]' "${T}/etc/wireguard/wg0.conf" && grep -qx "AllowedIPs = 10.66.0.2/32, ${ula}2/128" "${T}/etc/wireguard/wg0.conf" \
    && called '^wg syncconf wg0 '
result "add-device phone: devices.list (0644) holds it, wg0.conf has its peer, applied live with syncconf" $?
ns vpn status && printf '%s\n' enabled=yes port=51820 endpoint=home.example.net:51820 devices=1 | cmp -s - "${OUT}"
result "status (not root, VPN on): enabled=yes, port, endpoint, devices=1" $?

ns vpn add-device phone; rc=$?
[[ ${rc} -ne 0 && "$(cat "${ERR}")" == "device phone exists" && "$(grep -c . "${W}/devices.list")" -eq 1 ]]
result "add-device phone again: one stderr line \"device phone exists\"" $?
ns vpn add-device ../x; rc=$?
[[ ${rc} -ne 0 && "$(cat "${ERR}")" == "invalid name" && ! -e "${W}/clients/../x.conf" ]]
result "add-device ../x: one stderr line \"invalid name\"" $?

H2="${WORK}/home2"; mkdir -p "${H2}/.local/share"; : > "${H2}/.local/share/novrin-server"  # a file where a folder goes
cp "${W}/devices.list" "${WORK}/devices.before"; cp "${T}/etc/wireguard/wg0.conf" "${WORK}/wg0.before"
HOME_T="${H2}" ns vpn add-device tablet; rc=$?
[[ ${rc} -ne 0 && "$(cat "${ERR}")" == "could not write the device file" && ! -s "${OUT}" ]] \
    && cmp -s "${WORK}/devices.before" "${W}/devices.list" && cmp -s "${WORK}/wg0.before" "${T}/etc/wireguard/wg0.conf" \
    && [[ ! -e "${W}/peers/tablet.env" && ! -e "${W}/clients/tablet.conf" ]] && ! called '^wg syncconf'
result "add-device when the user copy can't be written: one stderr line, devices.list, wg0.conf and peers untouched" $?
ns vpn add-device tablet && ns vpn remove-device tablet && cmp -s "${WORK}/devices.before" "${W}/devices.list"
result "add-device tablet again once the home is fixed: it is not \"exists\"" $?

ns vpn add-device laptop && ns vpn remove-device phone && [[ "$(cat "${W}/devices.list")" == laptop ]] \
    && ! grep -q '^# phone$' "${T}/etc/wireguard/wg0.conf" && grep -q '^# laptop$' "${T}/etc/wireguard/wg0.conf" \
    && [[ ! -e "${W}/peers/phone.env" && ! -e "${W}/clients/phone.conf" ]] && called '^wg syncconf wg0 '
result "remove-device phone: gone from devices.list, wg0.conf and the server's files; laptop stays" $?

ns dns53 on && grep -q 'PublishPort=10.66.0.1:53:53/udp' "${T}/etc/containers/systemd/novrin-adguard.container.d/60-dns53.conf" \
    && [[ ! -e "${RESOLVED}" ]] && called '^systemctl restart systemd-resolved.service$'
result "dns53 on with the VPN on: AdGuard takes 10.66.0.1 and the resolved drop-in goes" $?
ns dns53 off && grep -qx 'DNSStubListenerExtra=10.66.0.1' "${RESOLVED}"
result "dns53 off with the VPN on: the resolved drop-in is back" $?

ns disable vpn && called '^systemctl disable --now wg-quick@wg0.service$' \
    && called '^firewall-cmd -q --permanent --policy=novrin-server-lan --remove-service=wireguard$' \
    && [[ ! -e "${RESOLVED}" && ! -e "${T}/etc/sysctl.d/60-novrin-vpn.conf" && -s "${W}/keys/server.key" && -f "${W}/peers/laptop.env" ]] \
    && ! called '^sysctl' && grep -qx enabled=no <(PKEXEC_UID='' "${BIN}" vpn status)
result "disable vpn: stopped, firewall, resolved and sysctl files removed, keys and devices kept" $?

ns list && grep -qE '^vpn +VPN server \(WireGuard\) +off .* -$' "${OUT}"
result "list: vpn has no address" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
