# shellcheck shell=bash
# novrin-server connect: connection strings for the databases, MQTT and Supabase, for your apps on
# other devices. The host is this machine's Tailscale name (MagicDNS), else its Tailscale address.
# Passwords are printed only to a terminal (or with --secrets): a pipe or a log gets <password>.
#:   novrin-server connect [<app>] [--secrets|--no-secrets]
#:                                           connection strings (postgres, mariadb, valkey, mongodb, mosquitto, supabase)
# shellcheck source=/dev/null
source "${SHARE}/commands.d/expose.sh"  # expose_file, expose_ips; cmd_main is redefined below
CONNECT_APPS="postgres mariadb valkey mongodb mosquitto supabase"
connect_host() {  # the tailnet name, without its trailing dot; else the Tailscale IPv4
    local name
    name="$(tailscale status --json 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin).get("Self",{}).get("DNSName",""))' 2>/dev/null || true)"
    name="${name%.}"
    if [[ -z "${name}" ]]; then name="$(expose_ips | head -n 1)"; fi
    echo "${name}"
}
connect_one() {  # connect_one APP SHOW(yes|no) TAILNET-HOST
    local a="$1" show="$2" th="$3" host pw user note="" tenant api
    app "${a}"
    is_on || note="  (off: novrin-server enable ${a})"
    connect_secret() { if [[ "${show}" == yes ]]; then secret_get "$1" "$2"; else echo '<password>'; fi; }
    host=127.0.0.1
    if [[ "${a}" == mosquitto ]]; then host="${th:-127.0.0.1}"  # host network: the zones already filter 1883
    elif [[ -f "$(expose_file "${a}")" && -n "${th}" ]]; then host="${th}"
    fi
    echo "${a}:${note}"
    case "${a}" in
        postgres) echo "  postgresql://postgres:$(connect_secret postgres POSTGRES_PASSWORD)@${host}:5432/postgres" ;;
        mariadb) echo "  mysql://root:$(connect_secret mariadb MARIADB_ROOT_PASSWORD)@${host}:3306/" ;;
        valkey) echo "  redis://:$(connect_secret valkey VALKEY_PASSWORD)@${host}:6379/0" ;;
        mongodb) echo "  mongodb://root:$(connect_secret mongodb MONGO_INITDB_ROOT_PASSWORD)@${host}:27017/?authSource=admin" ;;
        mosquitto)
            user="$(secret_get mosquitto MQTT_USER)"
            echo "  mqtt://${user:-novrin}:$(connect_secret mosquitto MQTT_PASSWORD)@${host}:1883" ;;
        supabase)
            api="$(env_get caddy NOVRIN_SERVER_TS_NAME)"
            [[ -n "${api}" ]] || api="$(server_name)"
            tenant="$(env_get supabase POOLER_TENANT_ID)"
            pw="$(connect_secret supabase POSTGRES_PASSWORD)"
            echo "  API URL:  https://${api}:8430"
            echo "  anon key: $(if [[ "${show}" == yes ]]; then secret_get supabase ANON_KEY; else echo '<anon-key>'; fi)"
            echo "  Postgres (pooler, session):     postgresql://postgres.${tenant:-novrin}:${pw}@${host}:15432/postgres"
            echo "  Postgres (pooler, transaction): postgresql://postgres.${tenant:-novrin}:${pw}@${host}:16543/postgres" ;;
    esac
    if [[ "${host}" == 127.0.0.1 && "${a}" != mosquitto ]]; then
        echo "  (run \"novrin-server expose ${a} on\" to reach it over the tailnet)"
    fi
}
cmd_main() {
    local a="" show="" arg th n=0
    for arg in "$@"; do
        case "${arg}" in
            --secrets) show=yes ;;
            --no-secrets) show=no ;;
            -*) usage ;;
            *) [[ -z "${a}" ]] || usage; a="${arg}" ;;
        esac
    done
    if [[ -z "${show}" ]]; then
        if [[ -t 1 || -n "${NOVRIN_SERVER_FORCE_TTY:-}" ]]; then show=yes; else show=no; fi
    fi
    if [[ -n "${a}" && " ${CONNECT_APPS} " != *" ${a} "* ]]; then die "connect: '${a}' is not one of: ${CONNECT_APPS}"; fi
    [[ "${show}" == no ]] || need_root  # the secrets are root's
    th="$(connect_host)"
    if [[ -n "${a}" ]]; then connect_one "${a}" "${show}" "${th}"; return; fi
    for a in ${CONNECT_APPS}; do
        app "${a}"
        is_on || continue
        connect_one "${a}" "${show}" "${th}"; n=$((n + 1))
    done
    [[ ${n} -gt 0 ]] || echo "None of ${CONNECT_APPS// /, } is on (novrin-server enable <app>)."
    [[ -n "${th}" ]] || echo "Tailscale is not up: only this machine's addresses are shown (sudo tailscale up)." >&2
}
