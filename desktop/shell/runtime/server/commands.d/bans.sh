# shellcheck shell=bash
# commands.d/bans.sh: the addresses fail2ban has banned, per Novrin Server jail, and lifting a ban.
# Sourced by novrin-server, which provides the helpers. Both need root (fail2ban-client).
#:   novrin-server bans list [--json]       the addresses each jail has banned
#:   novrin-server bans unban <ip>          lift a ban (an IPv4 or IPv6 address), in every jail

bans_jails() {  # the jails Novrin Server ships: the [name] sections of jail.d, but not [DEFAULT]
    sed -n 's/^\[\([^]]*\)\][[:space:]]*$/\1/p' "${SHARE}"/config/fail2ban/jail.d/* 2>/dev/null \
        | grep -vx DEFAULT || true
}

bans_of() {  # bans_of JAIL: its banned addresses, one per line (none when the jail is not running)
    local status
    status="$(fail2ban-client status "$1" 2>/dev/null)" || return 0
    sed -n 's/.*Banned IP list:[[:space:]]*//p' <<< "${status}" | tr -s '[:space:]' '\n' | sed '/^$/d'
}

bans_ipv4() {
    local o='(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])'
    [[ "$1" =~ ^${o}\.${o}\.${o}\.${o}$ ]]
}

bans_ipv6() {  # 8 groups of 1-4 hex digits, or fewer with exactly one "::" (no IPv4 tail, no zone)
    local a="$1" h t g n=0
    [[ "${a}" =~ ^[0-9A-Fa-f:]{2,39}$ ]] || return 1
    if [[ "${a}" == *::* ]]; then
        h="${a%%::*}"; t="${a#*::}"
        [[ "${t}" != *::* ]] || return 1
    else
        h="${a}"; t=""
    fi
    [[ "${h}" != :* && "${h}" != *: && "${t}" != :* && "${t}" != *: ]] || return 1
    for g in ${h//:/ } ${t//:/ }; do
        [[ "${g}" =~ ^[0-9A-Fa-f]{1,4}$ ]] || return 1
        n=$((n + 1))
    done
    if [[ "${a}" == *::* ]]; then [[ ${n} -le 7 ]]; else [[ ${n} -eq 8 ]]; fi
}

bans_list() {  # bans_list [--json]
    local jail ips=() out=()
    while IFS= read -r jail; do
        mapfile -t ips < <(bans_of "${jail}")
        if [[ "${1:-}" == --json ]]; then
            out+=("$(jq -cn --arg name "${jail}" '{name: $name, banned: $ARGS.positional}' --args "${ips[@]}")")
        else
            echo "${jail}:${ips[*]:+ ${ips[*]}}"
        fi
    done < <(bans_jails)
    if [[ "${1:-}" == --json ]]; then
        jq -cn '{jails: [$ARGS.positional[] | fromjson]}' --args "${out[@]}"
    fi
}

cmd_main() {
    case "${1:-}" in
        list)
            [[ $# -eq 1 || ($# -eq 2 && "$2" == --json) ]] || usage
            need_root; bans_list "${2:-}" ;;
        unban)
            [[ $# -eq 2 ]] || usage
            bans_ipv4 "$2" || bans_ipv6 "$2" || die "not an IPv4 or IPv6 address: $2"
            need_root; fail2ban-client unban "$2" ;;
        *) usage ;;
    esac
}
