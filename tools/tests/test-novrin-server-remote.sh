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
# A message that curl reads from stdin (--data-binary @-) is recorded as well.
if [[ "${me}" == curl && " $* " == *" @- "* ]]; then { printf 'stdin of curl: '; cat; echo; } >> "${CALLS}"; fi
case "${me} $1" in
    "curl "*)
        if [[ " $* " == *" --resolve "* ]]; then  # remote on's certificate check: the first STUB_CERT_FAILS fail
            n=$(( $(cat "${CALLS}.cert" 2>/dev/null || echo 0) + 1 )); echo "${n}" > "${CALLS}.cert"
            [[ ${n} -gt ${STUB_CERT_FAILS:-0} ]] || { echo "curl: (35) TLS connect error: tlsv1 alert internal error" >&2; exit 35; }
        fi
        echo "${STUB_CURL:-OK}" ;;
    "upnpc -s") [[ -z "${STUB_WAN:-}" ]] || echo "ExternalIPAddress = ${STUB_WAN}" ;;
    "upnpc -l") echo "${STUB_UPNP_LIST:-}" ;;
    "tailscale netcheck") [[ -z "${STUB_GLOBALV4:-}" ]] || printf '{\n\t"GlobalV4": "%s:41641"\n}\n' "${STUB_GLOBALV4}" ;;
    "getent ahostsv4") [[ -n "${STUB_DNS:-}" ]] && echo "${STUB_DNS}      STREAM $2" || exit 2 ;;
    "ip -4")
        echo "1: lo    inet 127.0.0.1/8 scope host lo"
        echo "2: wlp1s0    inet 192.168.50.20/24 brd 192.168.50.255 scope global dynamic wlp1s0" ;;
    # shellcheck disable=SC2086 # STUB_TSIP: one or more addresses, space-separated
    "tailscale ip") printf '%s\n' ${STUB_TSIP-100.101.102.103} ;;
    "tailscale status") [[ -z "${STUB_TSNAME:-}" ]] || printf '{"Self": {"DNSName": "%s."}}\n' "${STUB_TSNAME}" ;;
    "getent passwd") [[ -n "${STUB_PASSWD:-}" ]] && echo "${STUB_PASSWD}" || exit 2 ;;
    "podman exec") [[ "$*" != *" users list "* ]] || echo '{"id":"1","name":"alice","created_at":{"seconds":1}}' ;;
    "podman auto-update") echo "${STUB_AUTOUPDATE:-[]}"; exit "${STUB_AUTOUPDATE_RC:-0}" ;;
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
for s in systemctl podman firewall-cmd caddy curl upnpc tailscale getent sysctl ip; do ln -s stub "${STUBS}/${s}"; done
export PATH="${STUBS}:${PATH}" CALLS NS_BIN="${BIN}"

mkroot() {  # mkroot DIR: the files build_files/server.sh installs, at the same paths under DIR
    mkdir -p "$1/usr/share/novrin-server/caddy" "$1/usr/share/containers/systemd" "$1/usr/lib/systemd/system"
    cp "${SRV}/apps.tsv" "$1/usr/share/novrin-server/apps.tsv"
    cp -r "${SRV}/prepare.d" "${SRV}/config" "${SRV}/commands.d" "${SRV}/hooks.d" "$1/usr/share/novrin-server/"
    cp -r "${SRV}/caddy/Caddyfile" "${SRV}/caddy/apps" "${SRV}/caddy/public" "$1/usr/share/novrin-server/caddy/"
    cp -r "${SRV}/quadlets"/. "$1/usr/share/containers/systemd/"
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
# A failed step in the middle of fail2ban's hook (its last one succeeding) is a failed enable, and says so.
H="${R}/usr/share/novrin-server/hooks.d/fail2ban.sh"; cp "${H}" "${WORK}/f2b-hook"
printf 'hook_pre_enable() { false; true; }\n' > "${H}"
STUB_OFF=fail2ban.service ns public-name home.example.org; rc=$?
cp "${WORK}/f2b-hook" "${H}"
[[ ${rc} -eq 0 ]] && grep -q 'fail2ban was not turned on' "${ERR}" && ! called '^systemctl enable --now fail2ban'
result "public-name: a fail2ban hook that fails half-way leaves it off and warns" $?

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

# --- nightly container updates (R38): the report, the shipped drop-ins and the pin mask ------------
U="${WORK}/upd"; mkroot "${U}"; export NOVRIN_SERVER_ROOT="${U}"
mkdir -p "${U}/var/lib/novrin-server/secrets"; echo 'NTFY_TOKEN=tk_testtoken' > "${U}/var/lib/novrin-server/secrets/ntfy.env"
SAMPLE='[{"Unit":"novrin-ntfy.service","Container":"abc (novrin-ntfy)","Image":"docker.io/binwiederhier/ntfy:v2.38.4","Policy":"registry","Updated":"true"},
{"Unit":"novrin-homepage.service","Container":"def (novrin-homepage)","Image":"ghcr.io/gethomepage/homepage:latest","Policy":"registry","Updated":"rolled back"},
{"Unit":"novrin-dozzle.service","Container":"ghi (novrin-dozzle)","Image":"x","Policy":"registry","Updated":"false"}]'
STUB_AUTOUPDATE="${SAMPLE}" ns autoupdate run; rc=$?
[[ ${rc} -ne 0 ]] && called '^podman auto-update --format json$' && [[ "$(grep -c '^curl ' "${CALLS}")" -eq 1 ]] \
    && grep -q '^curl .*Priority: high' "${CALLS}" && grep -q 'novrin-ntfy.service' "${CALLS}" && grep -q 'novrin-homepage.service' "${CALLS}" \
    && ! grep -q 'novrin-dozzle' "${CALLS}" && ! grep -q tk_testtoken "${CALLS}"
result "autoupdate run: one updated and one rolled back unit: one high-priority notify naming both, exit non-zero" $?
STUB_AUTOUPDATE='[{"Unit":"novrin-ntfy.service","Policy":"registry","Updated":"true"}]' ns autoupdate run; rc=$?
[[ ${rc} -eq 0 && "$(grep -c '^curl ' "${CALLS}")" -eq 1 ]] && ! grep -q 'Priority: high' "${CALLS}"
result "autoupdate run: only an update: one notify at default priority, exit 0" $?
STUB_AUTOUPDATE='[{"Unit":"novrin-ntfy.service","Policy":"registry","Updated":"false"}]' ns autoupdate run; rc=$?
[[ ${rc} -eq 0 ]] && ! called '^curl '
result "autoupdate run: nothing updated: no notify, exit 0" $?
STUB_AUTOUPDATE='' ns autoupdate run; rc=$?
[[ ${rc} -eq 0 ]] && ! called '^curl '
result "autoupdate run: podman prints nothing: no notify, exit 0" $?

HD="${U}/etc/containers/systemd/novrin-homepage.container.d/40-novrin-autoupdate.conf"
SHIPPED="${U}/usr/share/containers/systemd/novrin-homepage.container.d/40-novrin-autoupdate.conf"
repo_tag() { sed -n 's/^Image=//p' "$1" | head -n 1 | sed 's/@.*//'; }
r=0
for a in homepage ntfy; do
    d="${SRV}/quadlets/novrin-${a}.container.d/40-novrin-autoupdate.conf"
    [[ -f "${d}" && "$(sed -n 's/^Image=//p' "${d}")" == "$(repo_tag "${SRV}/quadlets/novrin-${a}.container")" ]] \
        && grep -qx 'AutoUpdate=registry' "${d}" && ! grep -q '@sha256' "${d}" || r=1
done
result "core apps ship a drop-in whose Image is the quadlet's own repo:tag, digest dropped" "${r}"
ns list; grep -qE '^homepage .* auto ' "${OUT}"
result "list: homepage follows its tag from the shipped drop-in" $?
ns pin homepage; rc=$?
[[ ${rc} -eq 0 && -f "${HD}" && ! -s "${HD}" && -f "${U}/etc/novrin-server/pinned/homepage" ]] && ns list && grep -qE '^homepage .* pinned ' "${OUT}"
result "pin homepage writes an empty /etc drop-in that masks the shipped one" $?
ns unpin homepage; rc=$?
[[ ${rc} -eq 0 && ! -e "${HD}" && -f "${SHIPPED}" && ! -e "${U}/etc/novrin-server/pinned/homepage" ]] && ns list && grep -qE '^homepage .* auto ' "${OUT}"
result "unpin homepage removes the /etc drop-in" $?
ns autoupdate status; rc=$?
[[ ${rc} -eq 0 ]] && grep -q '^auto_update=.*homepage' "${OUT}" && grep -q '^pinned=$' "${OUT}"
result "autoupdate status lists apps that follow their tag and the pinned ones" $?
ns autoupdate now; rc=$?
[[ ${rc} -eq 0 ]] && called '^systemctl start podman-auto-update.service$'
result "autoupdate now starts the update service" $?
SH="${HERE}/../../desktop/image/build_files/server.sh"
grep -qE '^systemctl enable .*podman-auto-update\.timer' "${SH}" \
    && grep -q 'podman-auto-update.timer.d/50-novrin.conf' "${SH}" && grep -q 'podman-auto-update.service.d/50-novrin.conf' "${SH}" \
    && grep -qE 'for unit in .*podman-auto-update\.timer' "${SH}"
result "server.sh enables podman-auto-update.timer, checks it, and installs both drop-ins" $?


# --- forgejo runner-register: the token goes to the runner on stdin, never on a command line ------------
F="${WORK}/forgejo"; mkroot "${F}"; export NOVRIN_SERVER_ROOT="${F}"
cp "${SRV}/systemd/novrin-forgejo-runner.service" "${F}/usr/lib/systemd/system/"
cat > "${STUBS}/runuser" <<'RU'
#!/usr/bin/env bash
echo "runuser $*" >> "${CALLS}"; cat > "${CALLS%/*}/runuser.stdin"
RU
cat > "${STUBS}/id" <<'ID'
#!/usr/bin/env bash
echo 990
ID
chmod +x "${STUBS}/runuser" "${STUBS}/id"; ln -sf stub "${STUBS}/chown"
tok="Rt0kenSecret$RANDOM$RANDOM"
: > "${CALLS}"; printf '%s\n' "${tok}" | "${BIN}" forgejo runner-register > "${OUT}" 2> "${ERR}"; rc=$?
[[ ${rc} -eq 0 ]] && grep -qxF "${tok}" "${WORK}/runuser.stdin" && ! grep -qF "${tok}" "${CALLS}" \
    && grep -qE '^runuser -u novrin-runner -- env XDG_RUNTIME_DIR=/run/user/990 podman run .* code.forgejo.org/forgejo/runner:13@sha256:[0-9a-f]{64} forgejo-runner register --config /data/config.yml$' "${CALLS}" \
    && grep -q '^systemctl restart novrin-forgejo-runner.service' "${CALLS}"
result "forgejo runner-register: token on the runner's stdin, never in any argv; then the runner restarts" $?
rm -f "${STUBS}/runuser" "${STUBS}/id" "${STUBS}/chown"

# --- ssh, krdp, expose, connect --------------------------------------------------------------------
X="${WORK}/access"; mkroot "${X}"; export NOVRIN_SERVER_ROOT="${X}"
export STUB_PASSWD='alice:x:1000:1000:Alice:/var/home/alice:/bin/bash'
AK="${X}/var/home/alice/.ssh/authorized_keys"
PKEXEC_UID=1000 ns ssh on; rc=$?
[[ ${rc} -ne 0 ]] && grep -q '/var/home/alice/.ssh/authorized_keys' "${ERR}" && grep -q 'public key' "${ERR}" \
    && ! called '^systemctl (enable|start)'
result "ssh on without authorized_keys refuses, says how to add a key, leaves sshd off" $?
mkdir -p "$(dirname "${AK}")"; printf '# my phone\n\nssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeKeyForTests phone\n' > "${AK}"
PKEXEC_UID=1000 ns ssh on; rc=$?
[[ ${rc} -eq 0 ]] && called '^systemctl enable --now sshd.service$'
result "ssh on with a key in authorized_keys enables and starts sshd" $?
PKEXEC_UID=1000 ns ssh status; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'ssh=on' "${OUT}" && grep -qx 'keys=1' "${OUT}"
result "ssh status: on, one key (comments and blank lines not counted)" $?

SSHD="${SRV}/config/ssh/40-novrin-server.conf"
for kv in 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' 'PermitRootLogin no' \
    'AuthenticationMethods publickey' 'MaxAuthTries 3' 'LoginGraceTime 30'; do
    grep -qx "${kv}" "${SSHD}" || echo "missing: ${kv}"
done > "${WORK}/sshd-missing"
first_match="$(grep -n '^Match' "${SSHD}" | head -n 1 | cut -d: -f1)"
[[ ! -s "${WORK}/sshd-missing" ]] \
    && [[ "$(grep -nE '^(PasswordAuthentication|AuthenticationMethods)' "${SSHD}" | tail -n 1 | cut -d: -f1)" -lt "${first_match}" ]] \
    && grep -qxE 'Match Address \*,!100\.64\.0\.0/10,!fd7a:115c:a1e0::/48,!10\.66\.0\.0/24,!127\.0\.0\.1,!::1' "${SSHD}" \
    && grep -qxE '[[:space:]]+DenyUsers \*' "${SSHD}" && [[ "$(grep -v '^[[:space:]]*\(#\|$\)' "${SSHD}" | tail -n 1)" == 'Match all' ]] \
    && grep -qF "put \"\${SERVER}/config/ssh/40-novrin-server.conf\" /etc/ssh/sshd_config.d/40-novrin-server.conf" \
        "${HERE}/../../desktop/image/build_files/server.sh"
result "sshd drop-in: keys only before any Match, everyone but Tailscale/VPN/localhost denied, ends with Match all; installed to /etc" $?

python3 -I - "${SRV}/firewalld/novrin-server-lan.xml" <<'PY'
import sys, xml.etree.ElementTree as ET
rules = ET.parse(sys.argv[1]).getroot().findall("rule")
got = {r.find("port").get("protocol") for r in rules
       if r.find("port") is not None and r.find("port").get("port") == "3389" and r.find("reject") is not None}
sys.exit(0 if got == {"tcp", "udp"} else 1)
PY
result "LAN policy rejects 3389/tcp and 3389/udp (krdp: Tailscale and the VPN only)" $?

PG="${X}/etc/containers/systemd/novrin-postgres.container.d/60-expose.conf"
publish_other() { grep '^PublishPort=' "$1" | grep -vxE "$2"; }  # PublishPort lines not matching $2
STUB_OFF=wg-quick@wg0.service ns expose postgres on; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'PublishPort=100.101.102.103:5432:5432' "${PG}" \
    && ! publish_other "${PG}" 'PublishPort=100\.101\.102\.103:5432:5432' \
    && called '^systemctl try-restart novrin-postgres.service$' && grep -q 'novrin-server connect postgres' "${OUT}" \
    && grep -q 'password is all that protects' "${OUT}"
result "expose postgres on (VPN off): published on the Tailscale address only; restart; warning names connect" $?
ns expose postgres on; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'PublishPort=100.101.102.103:5432:5432' "${PG}" && grep -qx 'PublishPort=10.66.0.1:5432:5432' "${PG}" \
    && ! publish_other "${PG}" 'PublishPort=(100\.101\.102\.103|10\.66\.0\.1):5432:5432'
result "expose postgres on (VPN on): the Tailscale address and 10.66.0.1, nothing else" $?
STUB_TSIP='100.101.102.103 192.168.50.20 0.0.0.0' ns expose postgres on; rc=$?
[[ ${rc} -eq 0 ]] && ! grep -qE '192\.168\.50\.20|0\.0\.0\.0' "${PG}" && grep -qx 'PublishPort=100.101.102.103:5432:5432' "${PG}"
result "expose postgres on never publishes the LAN address (192.168.50.20) or a wildcard, whatever Tailscale answers" $?
STUB_TSIP='' STUB_OFF=wg-quick@wg0.service ns expose mariadb on; rc=$?
[[ ${rc} -ne 0 && ! -e "${X}/etc/containers/systemd/novrin-mariadb.container.d/60-expose.conf" ]] && grep -q 'nothing changed' "${ERR}"
result "expose mariadb on with no Tailscale or VPN address refuses and writes nothing" $?

SBO="${X}/var/lib/novrin-server/supabase/docker-compose.override.yml"
STUB_OFF=wg-quick@wg0.service ns expose supabase on; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx '  supavisor:' "${SBO}" && grep -qxF '      - "100.101.102.103:15432:5432"' "${SBO}" \
    && grep -qxF '      - "100.101.102.103:16543:6543"' "${SBO}" && [[ "$(grep -c '^      - ' "${SBO}")" -eq 2 ]] \
    && called '^systemctl try-restart novrin-supabase.service$'
result "expose supabase on: compose override adds supavisor's pooler ports on the Tailscale address only" $?
ns expose list; rc=$?
[[ ${rc} -eq 0 ]] && grep -qE '^postgres +tailnet\+vpn +100\.101\.102\.103:5432 10\.66\.0\.1:5432$' "${OUT}" \
    && grep -qE '^mariadb +local-only$' "${OUT}" && grep -qE '^supabase +tailnet\+vpn +100\.101\.102\.103:15432 100\.101\.102\.103:16543$' "${OUT}"
result "expose list shows each app's addresses or local-only" $?

mkdir -p "${X}/var/lib/novrin-server/secrets"; printf 'POSTGRES_PASSWORD=pgS3cretForTests\n' > "${X}/var/lib/novrin-server/secrets/postgres.env"
STUB_TSNAME=server.tail1234.ts.net ns connect postgres; rc=$?
[[ ${rc} -eq 0 ]] && grep -qxF '  postgresql://postgres:<password>@server.tail1234.ts.net:5432/postgres' "${OUT}" \
    && ! grep -q 'pgS3cretForTests' "${OUT}" "${ERR}"
result "connect postgres to a pipe: tailnet name, <password> placeholder, no secret" $?
STUB_TSNAME=server.tail1234.ts.net NOVRIN_SERVER_FORCE_TTY=1 ns connect postgres; rc=$?
[[ ${rc} -eq 0 ]] && grep -qxF '  postgresql://postgres:pgS3cretForTests@server.tail1234.ts.net:5432/postgres' "${OUT}"
result "connect postgres on a terminal prints the real password" $?
ns connect postgres --secrets; rc=$?
[[ ${rc} -eq 0 ]] && grep -qxF '  postgresql://postgres:pgS3cretForTests@100.101.102.103:5432/postgres' "${OUT}"
result "connect postgres --secrets: real password; Tailscale address when there is no MagicDNS name" $?
NOVRIN_SERVER_FORCE_TTY=1 ns connect postgres --no-secrets; rc=$?
[[ ${rc} -eq 0 ]] && grep -q '<password>' "${OUT}" && ! grep -q 'pgS3cretForTests' "${OUT}"
result "connect --no-secrets wins over a terminal" $?

ns expose postgres off; rc=$?
[[ ${rc} -eq 0 && ! -e "${PG}" ]] && called '^systemctl try-restart novrin-postgres.service$'
result "expose postgres off removes the drop-in and restarts" $?
ns connect postgres; rc=$?
[[ ${rc} -eq 0 ]] && grep -qxF '  postgresql://postgres:<password>@127.0.0.1:5432/postgres' "${OUT}" \
    && grep -qF '(run "novrin-server expose postgres on" to reach it over the tailnet)' "${OUT}"
result "connect postgres when not exposed: localhost form and the expose hint" $?

ns headscale key alice; rc=$?
[[ ${rc} -eq 0 ]] && called '^podman exec novrin-headscale headscale preauthkeys create --user 1 --reusable --expiration 90d$'
result "headscale key alice: a reusable pre-auth key for user ID 1" $?
ns headscale key bob; rc=$?
[[ ${rc} -ne 0 ]] && grep -qF "no Headscale user 'bob'" "${ERR}" && ! called 'preauthkeys'
result "headscale key for an unknown user says there is no such user" $?

# --- remote on: the success line only once https://<name>/ answers with a trusted certificate (R44-51) ---
V="${WORK}/remote"; mkroot "${V}"; export NOVRIN_SERVER_ROOT="${V}"
ln -s stub "${STUBS}/sleep"
rm -f "${CALLS}.cert"
STUB_TSNAME=srv.tail1234.ts.net STUB_CERT_FAILS=1000 NOVRIN_SERVER_CERT_WAIT=0 ns remote on; rc=$?
[[ ${rc} -ne 0 ]] && ! grep -q 'Remote access is on' "${OUT}" "${ERR}" \
    && called '^curl -sS -o /dev/null --connect-timeout 5 --max-time 10 --resolve srv\.tail1234\.ts\.net:443:127\.0\.0\.1 https://srv\.tail1234\.ts\.net/$' \
    && grep -qF 'Last error: curl: (35) TLS connect error: tlsv1 alert internal error' "${ERR}" \
    && ! called '^curl .* (-k|--insecure)( |$)' && grep -q 'no certificate' "${ERR}" && grep -q 'HTTPS certificates' "${ERR}" \
    && grep -q 'admin console' "${ERR}" && grep -q 'journalctl -u caddy' "${ERR}" && grep -q 'ausearch -m avc -ts recent' "${ERR}" \
    && grep -q 'keep trying' "${ERR}" && grep -qx 'NOVRIN_SERVER_TS_NAME=srv.tail1234.ts.net' "${V}/var/lib/novrin-server/caddy.env"
result "remote on: no certificate (curl fails): exits non-zero, no success line, says where to look and curl's last error; each try is time-limited; Caddy keeps the name" $?
rm -f "${CALLS}.cert"
STUB_TSNAME=srv.tail1234.ts.net STUB_CERT_FAILS=2 ns remote on; rc=$?
[[ ${rc} -eq 0 && "$(grep -c -- '--resolve srv.tail1234.ts.net:443:127.0.0.1' "${CALLS}")" -eq 3 ]] \
    && grep -qx 'Remote access is on: https://srv.tail1234.ts.net/ (and :<port> for each app) from your Tailscale devices.' "${OUT}"
result "remote on: the certificate arrives on the third try: success line printed" $?
rm -f "${STUBS}/sleep" "${CALLS}.cert"

echo "novrin-server remote: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
