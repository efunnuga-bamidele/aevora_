# shellcheck shell=bash
# fail2ban: Novrin's jails (sshd, Caddy's 401/403 answers, Vaultwarden's failed logins) go into
# /etc/fail2ban before it starts; "disable fail2ban" takes them out again.
F2B_FILES=(jail.d/novrin.local filter.d/novrin-caddy-auth.conf filter.d/novrin-vaultwarden.conf)
hook_pre_enable() {
    local f
    for f in "${F2B_FILES[@]}"; do install -D -m 0644 "${SHARE}/config/fail2ban/${f}" "${ROOT}/etc/fail2ban/${f}"; done
}
hook_post_disable() {
    local f
    for f in "${F2B_FILES[@]}"; do rm -f "${ROOT}/etc/fail2ban/${f}"; done
}
