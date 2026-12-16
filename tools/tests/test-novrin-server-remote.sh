#!/usr/bin/env bash
# Tests for Novrin Server's Headscale hook: "enable headscale" refuses without a public name, and with
# one writes the public Caddy site and opens 3478/udp. Runs novrin-server in a temporary root with
# stubs for systemctl, podman, firewall-cmd and caddy (the approach of test-novrin-server.sh).
# Usage: bash tools/tests/test-novrin-server-remote.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRV="$(cd "${HERE}/../../desktop/shell/runtime/server" && pwd)"
BIN="${SRV}/bin/novrin-server"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

STUBS="${WORK}/bin"; CALLS="${WORK}/calls.log"; OUT="${WORK}/out"; ERR="${WORK}/err"
mkdir -p "${STUBS}"
cat > "${STUBS}/stub" <<'STUB'
#!/usr/bin/env bash
# Records every call; a start runs the quadlet's ExecStartPre, as systemd would. The network tools
# answer from STUB_* variables (unset: as if UPnP were off and Tailscale had no answer).
me="$(basename "$0")"
echo "${me} $*" >> "${CALLS}"
case "${me} $1" in
    "curl "*) echo "${STUB_CURL:-OK}" ;;
    "upnpc -s") [[ -z "${STUB_WAN:-}" ]] || echo "ExternalIPAddress = ${STUB_WAN}" ;;
    "upnpc -l") echo "${STUB_UPNP_LIST:-}" ;;
    "tailscale netcheck") [[ -z "${STUB_GLOBALV4:-}" ]] || printf '{\n\t"GlobalV4": "%s:41641"\n}\n' "${STUB_GLOBALV4}" ;;
    "getent ahostsv4") [[ -n "${STUB_DNS:-}" ]] && echo "${STUB_DNS}      STREAM $2" || exit 2 ;;
    "systemctl is-enabled")  # STUB_OFF: units that are off
        if [[ " ${STUB_OFF:-} " == *" ${*: -1} "* ]]; then echo disabled; exit 1; fi
        echo enabled ;;
    "systemctl is-active") echo inactive; exit 3 ;;
    "systemctl start")
        q="${NOVRIN_SERVER_ROOT}/usr/share/containers/systemd/${2%.service}.container"
        pre="$(sed -n 's|^ExecStartPre=/usr/bin/novrin-server ||p' "${q}" 2>/dev/null)"
        # shellcheck disable=SC2086 # "prepare <id>"
        [[ -z "${pre}" ]] || "${NS_BIN}" ${pre} ;;
esac
exit 0
STUB
chmod +x "${STUBS}/stub"
for s in systemctl podman firewall-cmd caddy curl upnpc tailscale getent sysctl; do ln -s stub "${STUBS}/${s}"; done
export PATH="${STUBS}:${PATH}" CALLS NS_BIN="${BIN}"

mkroot() {  # mkroot DIR: the files build_files/server.sh installs, at the same paths under DIR
    mkdir -p "$1/usr/share/novrin-server/caddy" "$1/usr/share/containers/systemd" "$1/usr/lib/systemd/system"
    cp "${SRV}/apps.tsv" "$1/usr/share/novrin-server/apps.tsv"
    cp -r "${SRV}/prepare.d" "${SRV}/config" "${SRV}/commands.d" "${SRV}/hooks.d" "$1/usr/share/novrin-server/"
    cp -r "${SRV}/caddy/Caddyfile" "${SRV}/caddy/apps" "${SRV}/caddy/public" "$1/usr/share/novrin-server/caddy/"
    cp "${SRV}/quadlets"/* "$1/usr/share/containers/systemd/"
}
ns() { : > "${CALLS}"; "${BIN}" "$@" > "${OUT}" 2> "${ERR}"; }
called() { grep -qE "$1" "${CALLS}"; }
T="${WORK}/root"; mkroot "${T}"; export NOVRIN_SERVER_ROOT="${T}"
SITE="${T}/etc/novrin-server/caddy/headscale-public.caddyfile"
DROPIN="${T}/etc/containers/systemd/novrin-headscale.container.d/50-novrin-enable.conf"

ns enable headscale; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'public-name' "${ERR}" && grep -q 'duckdns' "${ERR}" \
    && [[ ! -e "${SITE}" && ! -e "${DROPIN}" ]] && ! called '^(firewall-cmd|systemctl start)'
result "enable headscale without a public name refuses, names public-name and duckdns, changes nothing" $?

ns prepare headscale; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'public-name' "${ERR}" && [[ ! -e "${T}/var/lib/novrin-server/headscale/config/config.yaml" ]]
result "prepare headscale without a public name fails and writes no config" $?

mkdir -p "${T}/var/lib/novrin-server"; printf 'NOVRIN_PUBLIC_NAME=hs.example.org\n' > "${T}/var/lib/novrin-server/caddy.env"
ns enable headscale; rc=$?
[[ ${rc} -eq 0 && -f "${DROPIN}" ]] && cmp -s "${SRV}/caddy/public/headscale.caddyfile" "${SITE}" \
    && grep -qx 'server_url: https://hs.example.org' "${T}/var/lib/novrin-server/headscale/config/config.yaml"
result "enable headscale with a public name: on, public Caddy site written, config has server_url" $?
called '^firewall-cmd -q --permanent --policy=novrin-server-lan --add-port=3478/udp$' \
    && called '^firewall-cmd -q --policy=novrin-server-lan --add-port=3478/udp$' && called '^systemctl try-reload-or-restart caddy.service$'
result "enable headscale opens 3478/udp (permanent and runtime) and reloads Caddy" $?

ns enable headplane; rc=$?
HP="${T}/var/lib/novrin-server/headplane/config/config.yaml"
[[ ${rc} -eq 0 && "$(stat -c %a "${HP}" 2>/dev/null)" == 600 ]] \
    && grep -qE '^  cookie_secret: "[A-Za-z0-9]{32}"$' "${HP}" && grep -qx '  public_url: "https://hs.example.org"' "${HP}" \
    && ! grep -q '@[A-Z_]*@' "${HP}"
result "enable headplane: config 0600 with a 32-character cookie secret and the public URL" $?

ns disable headscale; rc=$?
[[ ${rc} -eq 0 && ! -e "${SITE}" ]] && called '^firewall-cmd -q --permanent --policy=novrin-server-lan --remove-port=3478/udp$'
result "disable headscale removes the public site and closes 3478/udp" $?

# --- public-name, duckdns, reach-check, exit-node ----------------------------------------------------
R="${WORK}/reach"; mkroot "${R}"; export NOVRIN_SERVER_ROOT="${R}"
RENV="${R}/var/lib/novrin-server/caddy.env"; WG="${R}/var/lib/novrin-server/wireguard"
RSITE="${R}/etc/novrin-server/caddy/headscale-public.caddyfile"

ns public-name 'Home.Example.org'; rc1=$?
ns public-name 'localhost'; rc2=$?
ns public-name 'bad_name.example.org'; rc3=$?
[[ ${rc1} -ne 0 && ${rc2} -ne 0 && ${rc3} -ne 0 && ! -e "${RENV}" ]] && ! called '^systemctl'
result "public-name refuses an uppercase, dotless or underscored name and changes nothing" $?

mkdir -p "${WG}"
ns public-name home.example.org; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'NOVRIN_PUBLIC_NAME=home.example.org' "${RENV}" \
    && [[ "$(cat "${WG}/endpoint")" == home.example.org && "$(stat -c %a "${WG}/endpoint")" == 644 ]] \
    && called '^systemctl try-reload-or-restart caddy.service$' && called '^systemctl enable --now novrin-reach-check.timer$'
result "public-name <name>: caddy.env, Caddy reloaded, VPN endpoint 0644, weekly reach check on" $?
! called '^systemctl enable --now fail2ban' && ! grep -q fail2ban "${OUT}"
result "public-name <name> with fail2ban already on leaves it alone" $?
STUB_OFF=fail2ban.service ns public-name home.example.org; rc=$?
[[ ${rc} -eq 0 ]] && called '^systemctl enable --now fail2ban.service$' && grep -q '^fail2ban is turning on' "${OUT}" \
    && [[ "$(grep -c fail2ban "${OUT}")" -eq 1 && -f "${R}/etc/fail2ban/jail.d/novrin.local" ]]
result "public-name <name> with fail2ban off turns it on (its jails in /etc/fail2ban) and says so in one line" $?

mkdir -p "$(dirname "${RSITE}")"; : > "${RSITE}"
ns public-name clear; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'turn off headscale first' "${ERR}" && grep -qx 'NOVRIN_PUBLIC_NAME=home.example.org' "${RENV}"
result "public-name clear refuses while Headscale's public site exists" $?
rm -f "${RSITE}"
ns public-name clear; rc=$?
[[ ${rc} -eq 0 ]] && ! grep -q NOVRIN_PUBLIC_NAME "${RENV}" && called '^systemctl disable --now novrin-reach-check.timer$'
result "public-name clear removes the name and the weekly reach check" $?

TOKEN=0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0
CURLF="${R}/var/lib/novrin-server/secrets/duckdns.curl"
: > "${CALLS}"; "${BIN}" duckdns myhome <<< "${TOKEN}" > "${OUT}" 2> "${ERR}"; rc=$?
[[ ${rc} -eq 0 && "$(stat -c %a "${CURLF}")" == 600 ]] \
    && grep -qxF "url = \"https://www.duckdns.org/update?domains=myhome&token=${TOKEN}&ip=\"" "${CURLF}" \
    && grep -qx 'NOVRIN_PUBLIC_NAME=myhome.duckdns.org' "${RENV}" && called '^systemctl enable --now novrin-duckdns.timer$' \
    && called '^curl .*-K '"${CURLF}"'$' && ! grep -qF "${TOKEN}" "${CALLS}" "${OUT}" "${ERR}"
result "duckdns <sub> (token on stdin): curl config 0600, token in no argv or output, public name set" $?

ns duckdns status; rc=$?
[[ ${rc} -eq 0 ]] && grep -q '^last_ok=20' "${OUT}" && ! grep -qF "${TOKEN}" "${OUT}"
result "duckdns status shows the last success and not the token" $?

STUB_CURL=KO ns duckdns update; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'refused' "${ERR}" && ! grep -qF "${TOKEN}" "${ERR}"
result "duckdns update fails when DuckDNS answers KO" $?

ns duckdns off; rc=$?
[[ ${rc} -eq 0 && ! -e "${CURLF}" ]] && grep -qx 'NOVRIN_PUBLIC_NAME=myhome.duckdns.org' "${RENV}" \
    && called '^systemctl disable --now novrin-duckdns.timer$'
result "duckdns off stops the timer, deletes the token file, keeps the public name" $?

STUB_WAN=100.71.2.3 STUB_GLOBALV4=203.0.113.7 STUB_DNS=203.0.113.7 ns reach-check --notify; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'cgnat=yes' "${OUT}" && grep -qx 'router_wan=100.71.2.3' "${OUT}" \
    && grep -qx 'public_ip=203.0.113.7' "${OUT}" && grep -qx 'dns=ok' "${OUT}" && grep -q 'Tailscale' "${OUT}"
result "reach-check: router WAN 100.71.2.3 is CGNAT" $?

STUB_WAN=203.0.113.7 STUB_GLOBALV4=203.0.113.7 STUB_DNS=203.0.113.7 \
    STUB_UPNP_LIST=' 0 TCP   443->192.168.1.10:443  '"'novrin'"' '"''"' 0' ns reach-check; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'cgnat=no' "${OUT}" && grep -qx 'dns=ok' "${OUT}" \
    && grep -qx 'forward.443/tcp=upnp-mapped' "${OUT}" && grep -qx 'forward.51820/udp=unknown' "${OUT}"
result "reach-check: matching public addresses are not CGNAT; a UPnP mapping is reported" $?

ns exit-node on; rc=$?
XS="${R}/etc/sysctl.d/60-novrin-exit-node.conf"
[[ ${rc} -eq 0 ]] && grep -qx 'net.ipv4.ip_forward = 1' "${XS}" && grep -qx 'net.ipv6.conf.all.forwarding = 1' "${XS}" \
    && called "^sysctl -q -p ${XS}\$" && called '^tailscale set --advertise-exit-node=true$' && grep -q 'approve-exit' "${OUT}"
result "exit-node on: forwarding sysctl file, tailscale advertises, approval steps printed" $?
ns exit-node off; rc=$?
[[ ${rc} -eq 0 && ! -e "${XS}" ]] && called '^tailscale set --advertise-exit-node=false$'
result "exit-node off: stops advertising and removes the sysctl file" $?

echo "novrin-server remote: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
