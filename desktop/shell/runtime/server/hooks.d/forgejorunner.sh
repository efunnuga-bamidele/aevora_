# shellcheck shell=bash
# Forgejo Runner: Forgejo first (its dependency; a plain unit app skips the catalog's deps), then
# the runner user's rootless Podman: a subuid/subgid range, lingering, and its podman.socket.
RUNNER=novrin-runner
SUBIDS=1879048192:65536  # far above useradd's ranges (524288 + 65536 per user)
hook_pre_enable() {
    enable_app forgejo forgejorunner
    local f uid
    for f in /etc/subuid /etc/subgid; do
        grep -q "^${RUNNER}:" "${ROOT}${f}" 2>/dev/null || echo "${RUNNER}:${SUBIDS}" >> "${ROOT}${f}"
    done
    loginctl enable-linger "${RUNNER}"
    # Lingering starts the user manager in the background; start waits until it is up.
    uid="$(id -u "${RUNNER}")"
    systemctl start "user@${uid}.service"
    systemctl --user -M "${RUNNER}@" enable --now podman.socket
}
hook_post_enable() {
    echo "Forgejo Runner: register it once with a token from Forgejo (Site administration, Actions, Runners):"
    echo "  sudo novrin-server forgejo runner-register"
    echo "A CI job runs code from your repositories with this runner's containers: register only repositories you trust."
}
