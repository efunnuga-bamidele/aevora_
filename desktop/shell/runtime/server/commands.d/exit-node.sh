# shellcheck shell=bash
# novrin-server exit-node: offer this machine as a Tailscale exit node (devices send their internet
# traffic through it). Off by default. Needs IP forwarding (a sysctl.d file) and an approval on the
# coordination server.
#:   novrin-server exit-node on|off|status   offer this machine as a Tailscale/Headscale exit node
EXIT_SYSCTL="${ROOT}/etc/sysctl.d/60-novrin-exit-node.conf"
exit_advertised() {  # the prefs advertise the default routes (that is what --advertise-exit-node sets)
    tailscale debug prefs 2>/dev/null | tr -d ' \t\n' | grep -qE '"AdvertiseRoutes":\[[^]]*"0\.0\.0\.0/0"'
}
cmd_main() {
    [[ $# -eq 1 ]] || usage
    case "$1" in
        on)
            need_root
            mkdir -p "$(dirname "${EXIT_SYSCTL}")"
            printf '# Novrin Server: novrin-server exit-node on\nnet.ipv4.ip_forward = 1\nnet.ipv6.conf.all.forwarding = 1\n' > "${EXIT_SYSCTL}"
            chmod 0644 "${EXIT_SYSCTL}"
            sysctl -q -p "${EXIT_SYSCTL}" || die "IP forwarding could not be switched on"
            tailscale set --advertise-exit-node=true || die "tailscale did not take the setting (is Tailscale up? tailscale status)"
            cat <<HELP
This machine now offers itself as an exit node. It still has to be approved:
  Tailscale's own servers: in the admin console (login.tailscale.com/admin/machines), this
    machine's menu > Edit route settings > Use as exit node.
  Headscale: novrin-server headscale nodes (for its ID), then
    novrin-server headscale approve-exit <node-id>
HELP
            ;;
        off)
            need_root
            tailscale set --advertise-exit-node=false || die "tailscale did not take the setting (is Tailscale up? tailscale status)"
            # Forwarding stays on until the next boot: the containers' networks need it too.
            rm -f "${EXIT_SYSCTL}"
            echo "This machine no longer offers itself as an exit node." ;;
        status)
            if exit_advertised; then echo "exit_node=advertised"; else echo "exit_node=off"; fi
            if [[ -f "${EXIT_SYSCTL}" ]]; then echo "forwarding_conf=present"; else echo "forwarding_conf=absent"; fi ;;
        *) usage ;;
    esac
}
