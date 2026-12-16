# shellcheck shell=bash
#: novrin-server garage init [--capacity SIZE] [BUCKET...]
#:                                   Garage: one-time layout (SIZE, default 100G), the access key "novrin",
#:                                   and each BUCKET made with read/write/owner for that key
cmd_main() {
    [[ "${1:-}" == init ]] || usage
    shift
    local capacity=100G node b
    if [[ "${1:-}" == --capacity ]]; then
        [[ $# -ge 2 ]] || usage
        capacity="$2"; shift 2
    fi
    app garage
    need_root
    garage_cli status > /dev/null || die "Garage is not running (novrin-server enable garage)"
    if garage_cli layout show | grep -q 'Current cluster layout version: 0$'; then
        node="$(garage_cli node id -q | cut -d@ -f1)"
        [[ -n "${node}" ]] || die "could not read Garage's node id"
        garage_cli layout assign -z dc1 -c "${capacity}" "${node}"
        garage_cli layout apply --version 1
    else
        echo "Garage's layout is already set (garage layout show)."
    fi
    if garage_cli key info novrin > /dev/null 2>&1; then
        echo "The access key \"novrin\" exists already:"
        garage_cli key info --show-secret novrin
    else
        garage_cli key create novrin
    fi
    for b in "$@"; do
        garage_cli bucket info "${b}" > /dev/null 2>&1 || garage_cli bucket create "${b}"
        garage_cli bucket allow --read --write --owner "${b}" --key novrin
    done
    echo "S3 endpoint: https://$(server_name):8418  (region garage, path-style addressing)"
}
garage_cli() { podman exec novrin-garage /garage "$@"; }
