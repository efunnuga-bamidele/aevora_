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
# Records every call; a start runs the quadlet's ExecStartPre, as systemd would.
me="$(basename "$0")"
echo "${me} $*" >> "${CALLS}"
case "${me} $1" in
    "systemctl is-enabled") echo enabled ;;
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
for s in systemctl podman firewall-cmd caddy; do ln -s stub "${STUBS}/${s}"; done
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

echo "novrin-server remote: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
