# shellcheck shell=bash
# commands.d/samba-user.sh: who may use the Samba share. Each is a local login account with its own
# Samba password (separate from the login one). Sourced by novrin-server; every subcommand needs root.
# "add" reads the password as one line from stdin, never from the command line.
#:   novrin-server samba-user list [--json] the accounts that have a Samba password
#:   novrin-server samba-user add <user>    give a login account a Samba password (one line on stdin)
#:   novrin-server samba-user remove <user> take an account's Samba password away

samba_name_ok() { [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "invalid user name"; }

samba_login_ok() {  # samba_login_ok USER: a local login account (uid 1000 or more, not nobody)
    local uid
    uid="$(getent passwd "$1" | cut -d: -f3)" || true
    [[ "${uid}" =~ ^[0-9]+$ ]] || die "no such account: $1"
    [[ "${uid}" -ge 1000 && "${uid}" -ne 65534 ]] || die "$1 is not a login account"
}

samba_list() {  # samba_list [--json]
    local users=()
    mapfile -t users < <(pdbedit -L | cut -d: -f1 | sed '/^$/d')
    if [[ "${1:-}" == --json ]]; then
        jq -cn '{users: $ARGS.positional}' --args "${users[@]}"
    elif [[ ${#users[@]} -gt 0 ]]; then
        printf '%s\n' "${users[@]}"
    fi
}

samba_add() {
    local pw=""
    IFS= read -r pw || true
    [[ -n "${pw}" ]] || die "empty password"
    printf '%s\n%s\n' "${pw}" "${pw}" | smbpasswd -s -a "$1"  # printf is a builtin: never in argv
}

cmd_main() {
    case "${1:-}" in
        list)
            [[ $# -eq 1 || ($# -eq 2 && "$2" == --json) ]] || usage
            need_root; samba_list "${2:-}" ;;
        add)
            [[ $# -eq 2 ]] || usage
            samba_name_ok "$2"; samba_login_ok "$2"
            need_root; samba_add "$2" ;;
        remove)
            [[ $# -eq 2 ]] || usage
            samba_name_ok "$2"
            need_root; smbpasswd -x "$2" ;;
        *) usage ;;
    esac
}
