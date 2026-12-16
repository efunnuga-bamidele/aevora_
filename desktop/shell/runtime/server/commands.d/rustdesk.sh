# shellcheck shell=bash
#: novrin-server rustdesk key        RustDesk: the ID server and key to type into the RustDesk clients
cmd_main() {
    [[ "${1:-}" == key && $# -eq 1 ]] || usage
    app rustdesk
    need_root
    local pub="${STATE}/rustdesk/id_ed25519.pub" n ts
    [[ -s "${pub}" ]] || die "no RustDesk key yet: it is made the first time it starts (novrin-server enable rustdesk)"
    n="$(server_name)"
    ts="$(env_get caddy NOVRIN_SERVER_TS_NAME)"
    echo "In each RustDesk client: Settings > Network > ID/Relay server."
    echo "ID server:    ${n}${ts:+  (or over Tailscale: ${ts})}"
    echo "Relay server: leave empty (the ID server's host is used)"
    echo "Key:          $(cat "${pub}")"
}
