# shellcheck shell=bash
# Caddy (runs as root through "+" in the caddy.service drop-in): the LAN name and the web login
# (user admin) for apps without a login of their own. The hash goes in on stdin.
[[ -n "$(env_get caddy NOVRIN_SERVER_NAME)" ]] || env_put caddy NOVRIN_SERVER_NAME "$(server_name)"
secret_put caddy WEB_PASSWORD
if [[ -z "$(env_get caddy NOVRIN_WEB_HASH)" ]]; then
    env_put caddy NOVRIN_WEB_HASH "$(secret_get caddy WEB_PASSWORD | caddy hash-password)"
fi
mkdir -p "${ETC}/caddy"
