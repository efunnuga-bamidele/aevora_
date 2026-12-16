# shellcheck shell=bash
# novrin-server duckdns: a free <sub>.duckdns.org public name, kept pointing at this machine's public
# address by novrin-duckdns.timer. The token is read from the terminal (or stdin) and kept only in
# secrets/duckdns.curl (0600), a curl config file, so it never appears in a command line or in ps.
#:   novrin-server duckdns <subdomain> | off | status
#:                                           a free <subdomain>.duckdns.org public name, updated every
#:                                           5 minutes (asks for the DuckDNS token; root) | stop | show
# shellcheck source=/dev/null # commands.d/public-name.sh: public_name_set, public_name_readable
source "${SHARE}/commands.d/public-name.sh"
DUCKDNS_CURL="${SECRETS}/duckdns.curl"
DUCKDNS_LAST_OK="${STATE}/duckdns.last-ok"
duckdns_update() {  # DuckDNS answers OK or KO, both with HTTP 200; fails unless OK
    local body
    [[ -f "${DUCKDNS_CURL}" ]] || die "DuckDNS is off (novrin-server duckdns <subdomain>)"
    if ! body="$(curl -fsS --max-time 20 -K "${DUCKDNS_CURL}")"; then
        echo "novrin-server: DuckDNS did not answer" >&2; return 1
    fi
    if [[ "${body}" != OK ]]; then
        echo "novrin-server: DuckDNS refused the update (it answered '${body:0:16}'): check the subdomain and the token" >&2
        return 1
    fi
    date -u '+%Y-%m-%d %H:%M:%S UTC' > "${DUCKDNS_LAST_OK}"
    chmod 0644 "${DUCKDNS_LAST_OK}"
}
duckdns_on() {  # duckdns_on SUB
    local sub="${1%.duckdns.org}" token tmp
    [[ "${sub}" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] \
        || die "usage: novrin-server duckdns <subdomain> (the part before .duckdns.org: lowercase letters, digits, -)"
    if [[ -t 0 ]]; then
        read -rsp "DuckDNS token (shown at the top of duckdns.org once signed in): " token || true
        echo >&2
    else
        read -r token || true
    fi
    [[ "${token}" =~ ^[A-Za-z0-9-]{16,64}$ ]] || die "that is not a DuckDNS token (letters, digits and -, like 1a2b3c4d-...)"
    secrets_dir
    tmp="$(umask 077; mktemp "${DUCKDNS_CURL}.XXXXXX")"
    printf 'url = "https://www.duckdns.org/update?domains=%s&token=%s&ip="\n' "${sub}" "${token}" > "${tmp}"
    chmod 0600 "${tmp}"; mv -f "${tmp}" "${DUCKDNS_CURL}"
    duckdns_update || { rm -f "${DUCKDNS_CURL}"; exit 1; }
    echo "DuckDNS: ${sub}.duckdns.org now points at this network's public address."
    public_name_set "${sub}.duckdns.org"
    systemctl enable --now novrin-duckdns.timer || die "novrin-duckdns.timer did not start"
}
cmd_main() {
    case "${1:-}" in
        off)
            [[ $# -eq 1 ]] || usage
            need_root
            systemctl disable --now novrin-duckdns.timer || true
            rm -f "${DUCKDNS_CURL}" "${DUCKDNS_LAST_OK}"
            echo "DuckDNS updates stopped. The public name stays; remove it with: novrin-server public-name clear" ;;
        status)
            [[ $# -eq 1 ]] || usage
            echo "timer=$(systemctl is-enabled novrin-duckdns.timer 2>/dev/null || true)"
            if [[ -f "${DUCKDNS_LAST_OK}" ]]; then echo "last_ok=$(cat "${DUCKDNS_LAST_OK}")"; else echo "last_ok=never"; fi ;;
        update)  # novrin-duckdns.service
            [[ $# -eq 1 ]] || usage
            need_root
            duckdns_update ;;
        ""|-*) usage ;;
        *)
            [[ $# -eq 1 ]] || usage
            need_root
            duckdns_on "$1" ;;
    esac
}
