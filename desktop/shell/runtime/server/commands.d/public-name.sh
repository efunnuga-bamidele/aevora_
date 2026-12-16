# shellcheck shell=bash
# novrin-server public-name: the public DNS name that reaches this machine (its router's public
# address). Caddy's public sites (Headscale) use it as their site address; the VPN uses it as its
# endpoint. duckdns.sh sources this file for public_name_set.
#:   novrin-server public-name <name> | clear | show
#:                                           the public name of this machine (your own domain, e.g.
#:                                           home.example.org); set, remove (root) or print it
PUBLIC_NAME_RE='^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$'
public_name_readable() {  # caddy.env is 0600: read it as root (pkexec) when this user cannot
    [[ ! -e "${STATE}/caddy.env" || -r "${STATE}/caddy.env" ]] || need_root
}
public_name_set() {  # public_name_set NAME: caddy.env, Caddy, the VPN endpoint, the weekly reach check
    [[ "$1" =~ ${PUBLIC_NAME_RE} && ${#1} -le 253 ]] \
        || die "'$1' is not a DNS name: lowercase letters, digits and - in dot-separated parts, e.g. home.example.org"
    env_put caddy NOVRIN_PUBLIC_NAME "$1"
    reload_caddy
    if [[ -d "${STATE}/wireguard" ]]; then  # read by "novrin-server vpn status" as a normal user
        printf '%s\n' "$1" > "${STATE}/wireguard/endpoint"
        chmod 0644 "${STATE}/wireguard/endpoint"
    fi
    systemctl enable --now novrin-reach-check.timer \
        || echo "novrin-server: the weekly reach check (novrin-reach-check.timer) was not switched on" >&2
    if ! ( app fail2ban; is_on ); then  # a public name is where exposure starts
        echo "fail2ban is turning on: with a public name this machine can be reached from the internet."
        # Not after ||: that would switch errexit off inside, hooks included, and hide a failed step.
        set +e; ( set -e; enable_app fail2ban ); local f2b=$?; set -e
        [[ ${f2b} -eq 0 ]] || echo "novrin-server: fail2ban was not turned on: sudo novrin-server enable fail2ban" >&2
    fi
    echo "Public name: $1. Check that it reaches this machine: novrin-server reach-check"
}
cmd_main() {
    case "${1:-}" in
        show)
            [[ $# -eq 1 ]] || usage
            public_name_readable
            env_get caddy NOVRIN_PUBLIC_NAME ;;
        clear)
            [[ $# -eq 1 ]] || usage
            need_root
            # Caddy's public sites use the name as their address: an empty one breaks every site.
            [[ ! -e "${ETC}/caddy/headscale-public.caddyfile" ]] \
                || die "turn off headscale first (novrin-server disable headscale): its public site needs the name"
            env_del caddy NOVRIN_PUBLIC_NAME
            reload_caddy
            rm -f "${STATE}/wireguard/endpoint"
            systemctl disable --now novrin-reach-check.timer || true
            echo "Public name removed." ;;
        ""|-*) usage ;;
        *)
            [[ $# -eq 1 ]] || usage
            need_root
            public_name_set "$1" ;;
    esac
}
