#!/usr/bin/env bash
# Novrin Server's SELinux module (R44-50): Caddy (httpd_t) may reach tailscaled's socket for the
# *.ts.net certificates, and nothing more. Static: the CIL holds exactly its type, file context and
# three allow rules (nothing on var_run_t, no permissive domain); server.sh installs and checks it,
# and the Normal edition checks it is absent. With podman and the Aurora image (NOVRIN_SELINUX_IMAGE,
# default 164ec3f7eabe) it also loads the module in a container; CI has neither and skips that.
# Usage: bash tools/tests/test-server-selinux.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
CIL="${ROOT}/desktop/shell/runtime/server/selinux/novrin-tailscale.cil"
SH="${ROOT}/desktop/image/build_files/server.sh"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

# The CIL's statements, comments dropped, one per line with single spaces.
rules() { sed 's/;.*//; s/[[:space:]]\+/ /g; s/^ //; s/ $//' "${CIL}" | grep -v '^$'; }
want="$(cat <<'EOF'
(type novrin_tailscale_run_t)
(roletype object_r novrin_tailscale_run_t)
(typeattributeset file_type (novrin_tailscale_run_t))
(typeattributeset non_security_file_type (novrin_tailscale_run_t))
(typeattributeset non_auth_file_type (novrin_tailscale_run_t))
(typeattributeset pidfile (novrin_tailscale_run_t))
(filecon "/run/tailscale(/.*)?" any (system_u object_r novrin_tailscale_run_t ((s0) (s0))))
(allow httpd_t novrin_tailscale_run_t (dir (search)))
(allow httpd_t novrin_tailscale_run_t (sock_file (getattr write)))
(allow httpd_t unconfined_service_t (unix_stream_socket (connectto)))
EOF
)"
[[ -f "${CIL}" ]] && diff <(printf '%s\n' "${want}") <(rules)
result "novrin-tailscale.cil: its own run type, /run/tailscale's file context and the three Caddy rules, nothing else" $?

! rules | grep -qE 'var_run_t|permissive|setenforce'
result "novrin-tailscale.cil: no var_run_t rule, no permissive domain" $?

[[ "$(rules | grep -cE '^\((allow|allowx|auditallow|dontaudit|typetransition|typemember|typechange) ')" -eq 3 ]] \
    && ! rules | grep -E '^\(allow ' | grep -vq '^(allow httpd_t '
result "novrin-tailscale.cil: only three allow rules, all for httpd_t, and no transitions" $?

line_of() { grep -nF -- "$1" "${SH}" | head -n 1 | cut -d: -f1; }
i="$(line_of "semodule -i \"\${SERVER}/selinux/novrin-tailscale.cil\"")"
l="$(line_of 'semodule -l | grep -qx novrin-tailscale ||')"
m="$(line_of 'matchpathcon /run/tailscale/tailscaled.sock | grep -q '"':novrin_tailscale_run_t:'")"
[[ -n "${i}" && -n "${l}" && -n "${m}" && "${i}" -lt "${l}" && "${l}" -lt "${m}" ]]
result "server.sh installs the module with semodule -i, then checks semodule -l and matchpathcon" $?

sed -n '/^SERVER_RPMS=(/,/)/p' "${SH}" | grep -qw policycoreutils
result "server.sh: policycoreutils (semodule, matchpathcon) is in SERVER_RPMS" $?

grep -qF '! semodule -l | grep -qx novrin-tailscale ' "${BUILD}" \
    && grep -qF "Normal edition: Server's novrin-tailscale SELinux module is installed" "${BUILD}"
result "build.sh: the Normal edition checks the module is absent" $?
# shellcheck disable=SC2016 # the literal ${SERVER} as server.sh spells it
grep -qF 'put "${SERVER}/selinux/novrin-tailscale.cil" /usr/share/novrin-server/selinux/novrin-tailscale.cil' "${SH}"
result "server.sh: a copy of the module in /usr/share/novrin-server/selinux, to load again by hand (README)" $?

# --- R45-15: the catalog's Caddy ports are http_port_t -------------------------------------------------
PORTS_CIL="$(dirname "${CIL}")/novrin-ports.cil"
SRV="$(dirname "$(dirname "${CIL}")")"
prules() { sed 's/;.*//; s/[[:space:]]\+/ /g; s/^ //; s/ $//' "${PORTS_CIL}" | grep -v '^$'; }
[[ -f "${PORTS_CIL}" ]] && diff <(printf '%s\n' '(portcon tcp (8400 8439) (system_u object_r http_port_t ((s0) (s0))))' \
    '(portcon udp (8400 8439) (system_u object_r http_port_t ((s0) (s0))))') <(prules)
result "novrin-ports.cil: tcp and udp 8400-8439 are http_port_t, and nothing else (no allow rule, no permissive)" $?

# Every port Caddy binds: apps.tsv's numeric "port" column and every site address in the Caddy files.
bad_ports="$( { awk -F'\t' 'NR > 1 && $6 ~ /^[0-9]+$/ { print $6 }' "${SRV}/apps.tsv"
    grep -hoE '^[^#[:space:]][^{]*:[0-9]+[^{]*\{' "${SRV}"/caddy/Caddyfile "${SRV}"/caddy/apps/*.caddyfile "${SRV}"/caddy/public/*.caddyfile \
        | grep -oE ':[0-9]+' | tr -d : ; } | sort -un | awk '($1 < 8400 || $1 > 8439) && $1 != 80 && $1 != 443')"
[[ -z "${bad_ports}" ]]
result "every port Caddy binds is 80, 443 or inside 8400-8439 (none outside: ${bad_ports:-none})" $?

line_of() { grep -nF -- "$1" "${SH}" | head -n 1 | cut -d: -f1; }
pi="$(line_of "semodule -i \"\${SERVER}/selinux/novrin-ports.cil\"")"; pl="$(line_of 'semodule -l | grep -qx novrin-ports ||')"
[[ -n "${pi}" && -n "${pl}" && "${pi}" -lt "${pl}" ]] && grep -qF '/usr/share/novrin-server/selinux/novrin-ports.cil' "${SH}"
result "server.sh installs novrin-ports with semodule -i, keeps a copy, and checks semodule -l" $?
grep -qF '! semodule -l | grep -qx novrin-ports ' "${BUILD}" \
    && grep -qF "Normal edition: Server's novrin-ports SELinux module is installed" "${BUILD}"
result "build.sh: the Normal edition checks novrin-ports is absent" $?

# --- optional: load it into a Fedora policy in a container ---------------------------------------------
IMAGE="${NOVRIN_SELINUX_IMAGE:-164ec3f7eabe}"
if command -v podman >/dev/null 2>&1 && podman image exists "${IMAGE}" 2>/dev/null; then
    out="$(podman run --rm -v "$(dirname "${CIL}"):/m:ro" --security-opt label=disable "${IMAGE}" sh -c \
        'semodule -i /m/novrin-tailscale.cil 2>/dev/null && semodule -l | grep -x novrin-tailscale && matchpathcon /run/tailscale/tailscaled.sock &&
         sesearch -A -s httpd_t -t novrin_tailscale_run_t -c sock_file && sesearch -A -s httpd_t -t unconfined_service_t -c unix_stream_socket &&
         echo "var_run_t: $(sesearch -A -s httpd_t -t var_run_t -c sock_file -p write | wc -l)"' 2>&1)"
    grep -qx novrin-tailscale <<< "${out}" && grep -q 'system_u:object_r:novrin_tailscale_run_t:s0' <<< "${out}" \
        && grep -qF 'allow httpd_t novrin_tailscale_run_t:sock_file { getattr write };' <<< "${out}" \
        && grep -qF 'allow httpd_t unconfined_service_t:unix_stream_socket connectto;' <<< "${out}" && grep -qx 'var_run_t: 0' <<< "${out}"
    result "in ${IMAGE}: the module loads, labels the socket and allows Caddy's write and connectto, still not var_run_t" $?
    out="$(podman run --rm -v "$(dirname "${CIL}"):/m:ro" --security-opt label=disable "${IMAGE}" sh -c \
        'echo "before: $(seinfo --portcon 8421 | grep -c "8400-8439.*http_port_t")"; semodule -i /m/novrin-ports.cil && seinfo --portcon 8421 &&
         sesearch -A -s httpd_t -t http_port_t -c tcp_socket -p name_bind' 2>&1)"
    grep -qx 'before: 0' <<< "${out}" && grep -qE 'portcon tcp 8400-8439 system_u:object_r:http_port_t:s0' <<< "${out}" \
        && grep -qE 'portcon udp 8400-8439 system_u:object_r:http_port_t:s0' <<< "${out}" \
        && grep -qF 'allow httpd_t http_port_t:tcp_socket name_bind;' <<< "${out}"
    result "in ${IMAGE}: novrin-ports loads and Caddy (httpd_t) may bind 8421 (it may not without it)" $?
else
    echo "skip the container check (no podman or no image ${IMAGE})"
fi

echo "novrin-server SELinux: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
