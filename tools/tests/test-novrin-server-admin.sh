#!/usr/bin/env bash
# Tests for the Novrin Server admin commands a Cockpit page calls: "novrin-server bans" (fail2ban
# bans per jail, unban), "novrin-server samba-user" (Samba passwords, the password only ever on
# stdin), "novrin-server vpn add-device <name> --json" (the config path and its QR code as SVG) and
# "novrin-server vpn list --json" (each device's name and addresses, never a key).
# Runs in a temporary root with stubs that log their argv (and smbpasswd's stdin). Needs jq.
# Usage: bash tools/tests/test-novrin-server-admin.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRV="$(cd "${HERE}/../../desktop/shell/runtime/server" && pwd)"
BIN="${SRV}/bin/novrin-server"
JQ="$(command -v jq)" || { echo "FAIL jq is needed"; exit 1; }
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

STUBS="${WORK}/bin"; CALLS="${WORK}/calls.log"; STDIN="${WORK}/stdin.log"; OUT="${WORK}/out"; ERR="${WORK}/err"
UNITS="${WORK}/enabled"; SVG="${WORK}/qr.svg"
mkdir -p "${STUBS}"; : > "${UNITS}"
printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg">' '<path d="M0 0h1v1H0z" data-qr="secret-qr"/></svg>' > "${SVG}"
cat > "${STUBS}/stub" <<'STUB'
#!/usr/bin/env bash
# Records every call (and smbpasswd's stdin); answers the ones novrin-server reads.
me="$(basename "$0")"
echo "${me} $*" >> "${CALLS}"
case "${me} $1" in
    "fail2ban-client status")
        case "$2" in
            sshd) ips="203.0.113.5 198.51.100.7" ;;
            novrin-caddy-auth) ips="2001:db8::1" ;;
            *) ips="" ;;
        esac
        printf 'Status for the jail: %s\n|- Filter\n`- Actions\n   |- Currently banned:\t0\n   `- Banned IP list:\t%s\n' "$2" "${ips}" ;;
    "fail2ban-client unban") echo 1 ;;
    "pdbedit -L") printf 'alice:1001:Alice\nbob:1002:\n' ;;
    "smbpasswd -s") cat >> "${STDIN}" ;;
    "getent passwd")
        case "$2" in
            1000|tester) echo "tester:x:1000:1000::${HOME_T}:/bin/bash" ;;
            alice) echo "alice:x:1001:1001::/home/alice:/bin/bash" ;;
            sysd) echo "sysd:x:999:999::/:/sbin/nologin" ;;
            nobody) echo "nobody:x:65534:65534::/:/sbin/nologin" ;;
            *) exit 2 ;;
        esac ;;
    "qrencode -t") if [[ "$2" == SVG ]]; then cat > /dev/null; cat "${SVG}"; fi ;;
    "systemctl is-enabled"|"systemctl is-active") grep -qxF "${*: -1}" "${UNITS}" ;;
    "systemctl enable") echo "${*: -1}" >> "${UNITS}" ;;
    "wg genkey") echo "priv-${RANDOM}${RANDOM}" ;;
    "wg pubkey") read -r k; echo "pub-${k}" ;;
    "wg genpsk") echo "psk-${RANDOM}${RANDOM}" ;;
    "wg-quick strip") echo stripped ;;
    "wg syncconf") cat "$3" > /dev/null ;;  # read it all, as wg does: an unread <(wg-quick strip) dies of SIGPIPE on fast runners
    "runuser -u") shift 3; exec "$@" ;;
    "ip -4") echo "2: wlp1s0    inet 192.168.50.20/24 brd 192.168.50.255 scope global dynamic wlp1s0" ;;
esac
STUB
chmod +x "${STUBS}/stub"
for s in fail2ban-client pdbedit smbpasswd getent qrencode systemctl wg wg-quick firewall-cmd sysctl runuser id ip \
    tailscale podman curl pkexec; do
    ln -s stub "${STUBS}/${s}"
done
cat > "${STUBS}/jq" <<'STUB'
#!/usr/bin/env bash
echo "jq $*" >> "${CALLS}"
exec "${JQ}" "$@"
STUB
chmod +x "${STUBS}/jq"
HOME_T="${WORK}/home"; mkdir -p "${HOME_T}"
export PATH="${STUBS}:${PATH}" CALLS STDIN UNITS HOME_T SVG JQ PKEXEC_UID=1000

mkroot() {  # the files build_files/server.sh installs that these commands use
    mkdir -p "$1/usr/share/novrin-server" "$1/usr/share/containers/systemd"
    cp "${SRV}/apps.tsv" "$1/usr/share/novrin-server/apps.tsv"
    cp -r "${SRV}/commands.d" "${SRV}/config" "$1/usr/share/novrin-server/"
    cp -r "${SRV}/quadlets"/. "$1/usr/share/containers/systemd/"
    printf '[Container]\nImage=docker.io/adguard/adguardhome:latest\n' > "$1/usr/share/containers/systemd/novrin-adguard.container"
}
ns() { : > "${CALLS}"; : > "${STDIN}"; "${BIN}" "$@" < /dev/null > "${OUT}" 2> "${ERR}"; }
nsin() { local in="$1"; shift; : > "${CALLS}"; : > "${STDIN}"; printf '%s' "${in}" | "${BIN}" "$@" > "${OUT}" 2> "${ERR}"; }
called() { grep -qE "$1" "${CALLS}"; }
T="${WORK}/root"; mkroot "${T}"; export NOVRIN_SERVER_ROOT="${T}"

# --- bans --------------------------------------------------------------------------------------
ns bans list --json && "${JQ}" -e '
    (keys == ["jails"]) and ([.jails[].name] | sort == ["novrin-caddy-auth", "novrin-forgejo", "novrin-vaultwarden", "sshd"])
    and (.jails | all(keys == ["banned", "name"]))
    and (.jails[] | select(.name == "sshd").banned == ["203.0.113.5", "198.51.100.7"])
    and (.jails[] | select(.name == "novrin-caddy-auth").banned == ["2001:db8::1"])
    and (.jails[] | select(.name == "novrin-forgejo").banned == [])' < "${OUT}" > /dev/null \
    && ! called '^fail2ban-client status DEFAULT'
result "bans list --json: {\"jails\":[{\"name\",\"banned\":[ips]}]} for every jail.d jail, not DEFAULT" $?
ns bans list && grep -qx 'sshd: 203.0.113.5 198.51.100.7' "${OUT}" && grep -qx 'novrin-caddy-auth: 2001:db8::1' "${OUT}" \
    && grep -qx 'novrin-vaultwarden:' "${OUT}" && [[ "$(wc -l < "${OUT}")" -eq 4 ]]
result "bans list: one \"jail: ip ip\" line per jail" $?
for bad in 1.2.3 'x;rm' ::g 256.1.1.1 1.2.3.4.5 1:2:3:4:5:6:7:8:9 1::2::3 ':1::' '' '1.2.3.4 ' '-h'; do
    ns bans unban "${bad}"; rc=$?
    [[ ${rc} -ne 0 ]] && ! called '^fail2ban-client'
    result "bans unban refuses \"${bad}\"" $?
done
for good in 203.0.113.5 2001:db8::1 :: ::1 fe80::1:2 2001:DB8:0:0:0:0:0:1 0.0.0.0; do
    ns bans unban "${good}" && [[ "$(cat "${CALLS}")" == "fail2ban-client unban ${good}" ]]
    result "bans unban ${good}: fail2ban-client unban ${good}" $?
done
! ns bans unban 1.2.3.4 5.6.7.8 && ! called '^fail2ban-client'
result "bans unban with two addresses: usage, nothing unbanned" $?

# --- samba-user --------------------------------------------------------------------------------
PW="s3cret pass;\$(x) \"q\""
for bad in Alice 9bob 'a b' '../x' 'x;rm' '' "$(printf 'a%.0s' {1..33})"; do
    ! nsin "${PW}" samba-user add "${bad}" && ! called '^smbpasswd' && [[ ! -s "${STDIN}" ]]
    result "samba-user add refuses the name \"${bad}\"" $?
done
for who in sysd nobody ghost; do
    ! nsin "${PW}" samba-user add "${who}" && ! called '^smbpasswd'
    result "samba-user add refuses ${who} (not a login account)" $?
done
! nsin '' samba-user add alice && ! called '^smbpasswd' && [[ "$(cat "${ERR}")" == "novrin-server: empty password" ]]
result "samba-user add refuses an empty password" $?
! nsin $'\n' samba-user add alice && ! called '^smbpasswd'
result "samba-user add refuses an empty first line" $?
nsin "${PW}"$'\nsecond line' samba-user add alice && called '^smbpasswd -s -a alice$' \
    && [[ "$(cat "${STDIN}")" == "${PW}"$'\n'"${PW}" ]] && ! grep -qF 's3cret' "${CALLS}"
result "samba-user add alice: smbpasswd -s -a alice gets the first stdin line twice, never in any argv" $?
ns samba-user list --json && "${JQ}" -e '. == {users: ["alice", "bob"]}' < "${OUT}" > /dev/null && called '^pdbedit -L$'
result "samba-user list --json: {\"users\":[names]} from pdbedit -L" $?
ns samba-user list && [[ "$(cat "${OUT}")" == $'alice\nbob' ]]
result "samba-user list: one name per line" $?
ns samba-user remove alice && called '^smbpasswd -x alice$'
result "samba-user remove alice: smbpasswd -x alice" $?
! ns samba-user remove 'x;rm' && ! called '^smbpasswd'
result "samba-user remove refuses a bad name" $?

# --- vpn add-device --json ---------------------------------------------------------------------
W="${T}/var/lib/novrin-server/wireguard"; COPIES="${HOME_T}/.local/share/novrin-server/wireguard"
mkdir -p "${T}/var/lib/novrin-server"; printf 'NOVRIN_PUBLIC_NAME=home.example.net\n' > "${T}/var/lib/novrin-server/caddy.env"
ns enable vpn
result "enable vpn (for add-device)" $?
ns vpn add-device phone --json; rc=$?; cp "${CALLS}" "${WORK}/calls.json"  # before this test's own jq
[[ ${rc} -eq 0 ]] && jq -e --arg conf "${COPIES}/phone.conf" --arg svg "$(cat "${SVG}")" \
    --rawfile ct "${W}/clients/phone.conf" \
    '(keys == ["conf", "conf_text", "name", "qr_svg"]) and .name == "phone" and .conf == $conf and .qr_svg == $svg and .conf_text == $ct and ($ct | startswith("[Interface]"))' \
    < "${OUT}" > /dev/null && [[ "$(wc -l < "${OUT}")" -eq 1 ]] \
    && called '^qrencode -t SVG -o -$' && grep -qx 'Endpoint = home.example.net:51820' "${W}/clients/phone.conf" \
    && grep -qxF phone "${W}/devices.list"
result "vpn add-device phone --json: one line {\"name\",\"conf\",\"conf_text\",\"qr_svg\"}, conf_text is the client conf, the SVG of it" $?
PRIV="$(sed -n 's/^PrivateKey = //p' "${W}/clients/phone.conf")"
[[ -n "${PRIV}" ]] && ! grep -qF "${PRIV}" "${WORK}/calls.json" "${ERR}"
result "vpn add-device --json: conf_text (the private key) is in no stub's argv log and not on stderr" $?
grep -q '^jq ' "${WORK}/calls.json" && ! grep -qF 'secret-qr' "${WORK}/calls.json" "${ERR}" && ! grep -rqF 'secret-qr' "${T}" "${HOME_T}"
result "vpn add-device --json: the SVG is in no argv, not on stderr and in no file" $?
ns vpn add-device laptop && [[ "$(cat "${OUT}")" == "conf=${COPIES}/laptop.conf" && ! -s "${ERR}" ]] && ! called '^qrencode' \
    && ! called '^jq'
r=$?
[[ ${r} -eq 0 ]] || { echo "     stdout: $(head -c 400 "${OUT}")"; echo "     stderr: $(head -c 400 "${ERR}")"; grep -E '^(qrencode|jq)' "${CALLS}" | sed 's/^/     called: /'; }
result "vpn add-device laptop (no --json): stdout is only conf=<user copy>, no QR off a terminal, no jq" ${r}
! ns vpn add-device tablet --yaml && ! grep -qxF tablet "${W}/devices.list"
result "vpn add-device tablet --yaml: usage, nothing added" $?

# --- vpn list --json ---------------------------------------------------------------------------
ULA="$(sed -n 's/^ULA_PREFIX=//p' "${W}/server.env")"
ns vpn list --json && jq -e --arg u "${ULA}" '
    (keys == ["devices"]) and (.devices | all(keys == ["ipv4", "ipv6", "name"]))
    and .devices == [{name: "phone", ipv4: "10.66.0.2", ipv6: ($u + "2")}, {name: "laptop", ipv4: "10.66.0.3", ipv6: ($u + "3")}]' \
    < "${OUT}" > /dev/null && [[ -n "${ULA}" && "$(wc -l < "${OUT}")" -eq 1 ]]
result "vpn list --json: one line {\"devices\":[{\"name\",\"ipv4\",\"ipv6\"}]} in devices.list order" $?
! grep -qE 'priv-|pub-|psk-|PrivateKey|PresharedKey' "${OUT}" "${ERR}" && ! grep -qF "$(cat "${W}/keys/server.key")" "${OUT}"
result "vpn list --json: no private, public, preshared or server key" $?
ns vpn list && [[ "$(cat "${OUT}")" == "$(printf '%-32s 10.66.0.%-4s %s%s\n' phone 2 "${ULA}" 2 laptop 3 "${ULA}" 3)" ]] && ! called '^jq'
result "vpn list (no --json): the same \"name 10.66.0.N ULA N\" columns as before, no jq" $?
ns vpn add-device spare && ns vpn remove-device spare && ns vpn list --json \
    && jq -e '[.devices[].name] == ["phone", "laptop"]' < "${OUT}" > /dev/null
result "vpn list --json: a removed device is gone" $?
! ns vpn list --yaml && ! ns vpn list --json extra
result "vpn list --yaml / --json extra: usage" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
