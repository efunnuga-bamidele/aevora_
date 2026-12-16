# shellcheck shell=bash
#: novrin-server forgejo runner-register
#:                                   Forgejo Runner: register it with a token from Forgejo (read from the
#:                                   terminal, never a command-line argument), then start it
cmd_main() {
    [[ $# -eq 1 && "$1" == runner-register ]] || usage
    app forgejorunner
    need_root
    local token rt data="${STATE}/forgejorunner/data" answers=""
    if [[ -t 0 ]]; then
        read -rsp "Runner registration token (Forgejo: Site administration, Actions, Runners): " token; echo
    else
        read -r token || true
    fi
    [[ -n "${token}" ]] || die "no token given"
    ( cmd_prepare forgejorunner )  # config.yml and the runtime paths (the unit waits for .runner)
    rt="$(env_get forgejorunner XDG_RUNTIME_DIR)"
    [[ -f "${data}/.runner" ]] && answers="y"$'\n'  # re-registering replaces the old registration
    # Interactive register reads instance, token, name and labels from stdin: the token stays off argv.
    # 127.0.0.1:13010: same host, the runner uses the host network; no TLS on loopback.
    printf '%s%s\n%s\n%s\n%s\n' "${answers}" "http://127.0.0.1:13010" "${token}" "$(uname -n | cut -d. -f1)" \
        "docker:docker://node:20-bookworm" \
        | runuser -u novrin-runner -- env "XDG_RUNTIME_DIR=${rt}" podman run --rm -i --network host --user 0:0 \
            -v "${data}:/data:Z" "$(runner_image)" forgejo-runner register --config /data/config.yml \
        || die "registration failed"
    systemctl restart novrin-forgejo-runner.service
    echo "Forgejo Runner is registered and running."
}
runner_image() { sed -n 's|^    \([a-z0-9.]*/forgejo/runner:[^ ]*\) .*|\1|p' "${ROOT}/usr/lib/systemd/system/novrin-forgejo-runner.service"; }
