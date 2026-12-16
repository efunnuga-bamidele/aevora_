# shellcheck shell=bash
# novrin-server expose: reach a database from your other devices over Tailscale and the VPN. The
# app's port is published on this machine's Tailscale address and, with the VPN on, on 10.66.0.1;
# never on a LAN address: a published port bypasses firewalld, so on another network that hands out
# the same address (public Wi-Fi) strangers could reach it. Off by default (127.0.0.1 only).
#:   novrin-server expose <app> on|off | list
#:                                           a database on Tailscale and the VPN (postgres, mariadb, valkey, mongodb, supabase)
EXPOSE_APPS="postgres mariadb valkey mongodb supabase"
EXPOSE_CONF=60-expose.conf
expose_ports() {  # expose_ports APP: "host:container" pairs (Supabase's pooler keeps its 15432/16543)
    case "$1" in
        postgres) echo 5432:5432 ;;
        mariadb) echo 3306:3306 ;;
        valkey) echo 6379:6379 ;;
        mongodb) echo 27017:27017 ;;
        supabase) echo 15432:5432 16543:6543 ;;
        *) die "expose: '$1' is not one of: ${EXPOSE_APPS}" ;;
    esac
}
expose_file() {  # expose_file APP: the quadlet drop-in, or Supabase's compose override
    if [[ "$1" == supabase ]]; then echo "${STATE}/supabase/docker-compose.override.yml"
    else echo "${ETC_QUADLETS}/novrin-$1.container.d/${EXPOSE_CONF}"; fi
}
expose_ips() {  # the Tailscale IPv4 (only if inside 100.64.0.0/10) and, with the VPN on, 10.66.0.1
    local ip
    while read -r ip; do
        if [[ "${ip}" =~ ^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]+\.[0-9]+$ ]]; then echo "${ip}"; fi
    done < <(tailscale ip -4 2>/dev/null || true)
    if systemctl is-enabled --quiet wg-quick@wg0.service > /dev/null 2>&1; then echo 10.66.0.1; fi
}
expose_on() {  # expose_on APP
    local f ips=() ip p
    f="$(expose_file "$1")"
    mapfile -t ips < <(expose_ips)
    [[ ${#ips[@]} -gt 0 ]] || die "no Tailscale or VPN address found (is Tailscale up? tailscale status); nothing changed"
    mkdir -p "$(dirname "${f}")"
    if [[ "$1" == supabase ]]; then
        {
            echo "# Written by \"novrin-server expose supabase on\" for the addresses below; run it again if they change."
            echo "# Compose adds these to supavisor's own 127.0.0.1 ports."
            echo "services:"
            echo "  supavisor:"
            echo "    ports:"
            for ip in "${ips[@]}"; do for p in $(expose_ports "$1"); do printf '      - "%s:%s"\n' "${ip}" "${p}"; done; done
        } > "${f}"
    else
        {
            echo "# Written by \"novrin-server expose $1 on\" for the addresses below; run it again if they change."
            echo "[Unit]"
            echo "After=tailscaled.service wg-quick@wg0.service"
            echo "[Container]"
            for ip in "${ips[@]}"; do for p in $(expose_ports "$1"); do printf 'PublishPort=%s:%s\n' "${ip}" "${p}"; done; done
        } > "${f}"
    fi
    echo "${ips[*]}"
}
expose_restart() {  # expose_restart APP: pick up the new ports if it is running
    if [[ "$1" == supabase ]]; then systemctl try-restart novrin-supabase.service || true
    else daemon_reload; systemctl try-restart "novrin-$1.service" || true; fi
}
expose_list() {
    local a f addrs
    for a in ${EXPOSE_APPS}; do
        f="$(expose_file "${a}")"
        if [[ -f "${f}" ]]; then
            addrs="$(grep -oE '(PublishPort=|- ")[0-9.]+:[0-9]+' "${f}" | sed -E 's/^(PublishPort=|- ")//' | tr '\n' ' ')"
            printf '%-9s tailnet+vpn  %s\n' "${a}" "${addrs% }"
        else
            printf '%-9s local-only\n' "${a}"
        fi
    done
}
cmd_main() {
    case "${1:-}" in
        list) [[ $# -eq 1 ]] || usage; expose_list; return ;;
        "") usage ;;
    esac
    [[ $# -eq 2 ]] || usage
    local a="$1" ips
    expose_ports "${a}" > /dev/null
    case "$2" in
        on)
            need_root
            ips="$(expose_on "${a}")"
            expose_restart "${a}"
            cat <<DONE
${a} answers on ${ips} (Tailscale and the VPN; never the LAN). Connection strings:
  novrin-server connect ${a}
WARNING: on your tailnet and VPN, ${a}'s password is all that protects it. Share the tailnet only
with people you trust, and keep the password secret.
Tailscale keeps this machine's address for as long as it stays in the tailnet. If the address
changes, or you turn the VPN on or off, run "novrin-server expose ${a} on" again.
DONE
            ;;
        off)
            need_root
            rm -f "$(expose_file "${a}")"
            expose_restart "${a}"
            echo "${a} answers on this machine only (127.0.0.1) again." ;;
        *) usage ;;
    esac
}
