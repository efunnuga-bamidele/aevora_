# shellcheck shell=bash
# Forgejo: sign-ups are off, so the first account (the admin) is made on the command line. SSH on
# 2222 needs no firewall change: the home zone allows 1025-65535 and tailscale0 is trusted.
hook_post_enable() {
    echo "Forgejo: make your admin account once it is up (it prints a random password; change it after login):"
    echo "  sudo podman exec -u 1000 novrin-forgejo forgejo admin user create --admin --username <you> --email <you@example.com> --random-password"
    echo "Clone over SSH: ssh://git@$(server_name):2222/<user>/<repo>.git"
}
