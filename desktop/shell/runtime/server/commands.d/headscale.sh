# shellcheck shell=bash
# novrin-server headscale: Headscale's CLI for the everyday jobs (root). Keys are printed once and
# never stored: copy them when they are shown.
#:   novrin-server headscale user add <name> | key <user> | apikey | nodes
#:                                           Headscale: add a user, a pre-auth key (reusable, 90 days),
#:                                           an API key for Headplane (90 days), list the devices
#:   novrin-server headscale approve-exit <node-id> | join-help
#:                                           let a device be an exit node | how devices join
hs() { podman exec novrin-headscale headscale "$@" || die "headscale failed (is it on? novrin-server status headscale)"; }
hs_user_id() {  # hs_user_id NAME: the user's numeric ID, for preauthkeys --user
    # One object per line: a user's "id" and "name" come before its nested created_at.
    # No such user: empty, not a failed pipeline (pipefail and errexit would skip the caller's message).
    hs users list -o json-line | tr '{' '\n' | { grep -F "\"name\":\"$1\"" || true; } \
        | sed -n 's/.*"id":"\{0,1\}\([0-9][0-9]*\).*/\1/p' | head -n 1
}
cmd_main() {
    local name='^[a-z0-9][a-z0-9._-]*$' id pub
    need_root
    case "${1:-} ${2:-}" in
        "user add")
            [[ $# -eq 3 && "$3" =~ ${name} ]] || die "usage: novrin-server headscale user add <name> (lowercase letters, digits, . _ -)"
            hs users create "$3" ;;
        key\ *)
            [[ $# -eq 2 && "$2" =~ ${name} ]] || die "usage: novrin-server headscale key <user>"
            id="$(hs_user_id "$2")"
            [[ -n "${id}" ]] || die "no Headscale user '$2' (novrin-server headscale user add $2)"
            hs preauthkeys create --user "${id}" --reusable --expiration 90d ;;
        "apikey ")
            hs apikeys create --expiration 90d ;;
        "nodes ")
            hs nodes list ;;
        approve-exit\ *)
            [[ $# -eq 2 && "$2" =~ ^[0-9]+$ ]] || die "usage: novrin-server headscale approve-exit <node-id> (the ID from: novrin-server headscale nodes)"
            hs nodes approve-routes --identifier "$2" --routes 0.0.0.0/0,::/0 ;;
        "join-help ")
            pub="$(env_get caddy NOVRIN_PUBLIC_NAME)"
            [[ -n "${pub}" ]] || die "no public name yet: novrin-server public-name <name> (or novrin-server duckdns <sub>)"
            cat <<HELP
Make a key first: sudo novrin-server headscale key <user>

Linux (the tailscale package):
  sudo tailscale up --login-server https://${pub}
  (or add --authkey <key> to skip the browser step)

Android (the official Tailscale app): before signing in, open the menu (three dots) > Settings >
  Accounts > the three dots > Use an alternate server, enter https://${pub}, then sign in.

iPad and iPhone (the official Tailscale app): tap the account icon (top right) > Log in..., then
  the options menu (top right) > Use custom coordination server, enter https://${pub}, sign in.

Windows (the official Tailscale app): in a terminal, run
  tailscale login --login-server https://${pub}

The sign-in page then shows a "headscale nodes register ..." command: run that command here,
  starting with "sudo podman exec novrin-headscale" instead of "headscale".
A device already on Tailscale's own servers: tailscale logout first, then the steps above.
HELP
            ;;
        *) usage ;;
    esac
}
