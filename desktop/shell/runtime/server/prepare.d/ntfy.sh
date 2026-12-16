# shellcheck shell=bash
# ntfy: deny-all by default; the user adds their own admin (novrin-server ntfy-user NAME). The
# system user "novrin-system" may only write to the topic novrin-alerts, with a generated token;
# both are provisioned declaratively in server.yml (0600, it holds the token).
env_put ntfy NOVRIN_SERVER_NAME "$(server_name)"
secret_put ntfy NTFY_SYSTEM_PASSWORD
if [[ -z "$(secret_get ntfy NTFY_TOKEN)" ]]; then  # ntfy tokens: "tk_" + 29 lowercase letters/digits
    kv_put "${SECRETS}/ntfy.env" NTFY_TOKEN "tk_$(LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom | head -c 29 || true)"
fi
if [[ -z "$(secret_get ntfy NTFY_SYSTEM_HASH)" ]]; then
    kv_put "${SECRETS}/ntfy.env" NTFY_SYSTEM_HASH "$(secret_get ntfy NTFY_SYSTEM_PASSWORD | caddy hash-password)"
fi
render_template "${CONFIG_DIR}/server.yml" "${APP_DIR}/server.yml" 0600
