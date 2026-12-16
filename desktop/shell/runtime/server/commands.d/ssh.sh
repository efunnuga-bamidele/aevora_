# shellcheck shell=bash
# novrin-server ssh: the SSH server, keys only and only from Tailscale, the VPN and this machine
# (/etc/ssh/sshd_config.d/40-novrin-server.conf). Off by default; "on" refuses until your account
# has a public key in ~/.ssh/authorized_keys, so it can never start with nobody able to log in.
#:   novrin-server ssh on|off|status         SSH with keys only, over Tailscale and the VPN
ssh_home() {  # the invoking user's home folder (pkexec or sudo), under the test root
    local uid="${PKEXEC_UID:-${SUDO_UID:-}}" home
    [[ -n "${uid}" && "${uid}" != 0 ]] || return 1
    home="$(getent passwd "${uid}" | cut -d: -f6)"
    [[ -n "${home}" ]] || return 1
    echo "${ROOT}${home}"
}
ssh_on() { systemctl is-enabled --quiet sshd.service 2>/dev/null; }  # SSH starts at boot
ssh_keys() {  # ssh_keys FILE: how many keys it holds (lines that are not blank or comments)
    local n; n="$(grep -cvE '^[[:space:]]*(#|$)' "$1" 2>/dev/null || true)"; echo "${n:-0}"
}
cmd_main() {
    [[ $# -eq 1 ]] || usage
    local home keys
    case "$1" in
        on)
            need_root
            home="$(ssh_home)" || die "run this as your own user (not as root), so it can check your SSH keys"
            keys="$(ssh_keys "${home}/.ssh/authorized_keys")"
            if [[ "${keys}" -eq 0 ]]; then
                cat >&2 <<HELP
novrin-server: SSH stays off: ${home#"${ROOT}"}/.ssh/authorized_keys has no key, and passwords are not accepted.
On the device you will connect from, show its public key (make one with "ssh-keygen -t ed25519"):
  cat ~/.ssh/id_ed25519.pub
Paste that one line into ${home#"${ROOT}"}/.ssh/authorized_keys on this machine (ssh-copy-id cannot
work while SSH is off), then run "novrin-server ssh on" again:
  mkdir -p ~/.ssh && chmod 700 ~/.ssh && nano ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
HELP
                exit 1
            fi
            systemctl enable --now sshd.service || die "sshd did not start (journalctl -u sshd)"
            echo "SSH is on, keys only (${keys} key(s)), from Tailscale and the VPN: ssh <you>@<this machine's Tailscale name>, or 10.66.0.1 over the VPN." ;;
        off)
            need_root
            systemctl disable --now sshd.service || true
            echo "SSH is off." ;;
        status)
            if ssh_on; then echo "ssh=on"; else echo "ssh=off"; fi
            if home="$(ssh_home)"; then echo "keys=$(ssh_keys "${home}/.ssh/authorized_keys")"
            elif [[ -n "${HOME:-}" && "${EUID}" -ne 0 ]]; then echo "keys=$(ssh_keys "${HOME}/.ssh/authorized_keys")"
            fi ;;
        *) usage ;;
    esac
}
