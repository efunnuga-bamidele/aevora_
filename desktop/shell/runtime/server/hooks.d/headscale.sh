# shellcheck shell=bash
# Headscale: it needs a public name; on, it gets the public Caddy site (443, Let's Encrypt) and
# 3478/udp (STUN for its DERP relay) on the LAN policy, where the router's port forwards arrive.
PUBLIC_SITE="${ETC}/caddy/headscale-public.caddyfile"
firewall_port() {  # firewall_port add|remove PORT/PROTO: permanent and runtime, on the LAN policy
    firewall-cmd -q --permanent --policy="${POLICY}" "--$1-port=$2" || true
    firewall-cmd -q --policy="${POLICY}" "--$1-port=$2" || true
}
hook_pre_enable() {
    [[ -n "$(env_get caddy NOVRIN_PUBLIC_NAME)" ]] && return 0
    echo "novrin-server: Headscale needs a public name that reaches this machine (port 443): set it with" >&2
    echo "  novrin-server public-name <name>    (your own domain), or" >&2
    echo "  novrin-server duckdns <sub>         (a free <sub>.duckdns.org name)" >&2
    return 1
}
hook_post_enable() {
    mkdir -p "${ETC}/caddy"
    cp -f "${SHARE}/caddy/public/headscale.caddyfile" "${PUBLIC_SITE}"
    reload_caddy
    firewall_port add 3478/udp
}
hook_post_disable() {
    rm -f "${PUBLIC_SITE}"
    reload_caddy
    firewall_port remove 3478/udp
}
