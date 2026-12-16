# shellcheck shell=bash
# Headplane: a cookie secret (32 characters, made once) and its config, rendered on every start with
# the LAN and public names (mode 0600: it holds the cookie secret).
secret_put headplane COOKIE_SECRET
env_put headplane PUBLIC_NAME "$(env_get caddy NOVRIN_PUBLIC_NAME)"
mkdir -p "${APP_DIR}/data"
render_template "${CONFIG_DIR}/config.yaml" "${APP_DIR}/config/config.yaml" 0600
