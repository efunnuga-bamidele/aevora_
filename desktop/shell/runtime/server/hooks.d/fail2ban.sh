# shellcheck shell=bash
# fail2ban: Novrin's jails (sshd, Caddy's 401/403 answers, Vaultwarden's failed logins) go into
# /etc/fail2ban before it starts; "disable fail2ban" takes them out again.
f2b_files() {  # every file under config/fail2ban (jails, filters, actions), relative to it
    (cd "${SHARE}/config/fail2ban" && find . -type f -name '*.conf' -o -type f -name '*.local') | sed 's|^\./||'
}
hook_pre_enable() {
    local f
    while IFS= read -r f; do install -D -m 0644 "${SHARE}/config/fail2ban/${f}" "${ROOT}/etc/fail2ban/${f}"; done < <(f2b_files)
}
hook_post_disable() {
    local f
    while IFS= read -r f; do rm -f "${ROOT}/etc/fail2ban/${f}"; done < <(f2b_files)
}
