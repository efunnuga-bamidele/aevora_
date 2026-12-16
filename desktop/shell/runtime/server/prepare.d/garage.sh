# shellcheck shell=bash
# Garage: the RPC secret (32 bytes, hex) and the admin and metrics tokens are made once into
# secrets/garage.env (0600) and never changed; the config is rendered on every start from
# config/garage/garage.toml into APP_DIR/garage.toml (0600), which the container reads
# (GARAGE_CONFIG_FILE). Metadata (SQLite) and data live in APP_DIR/meta and APP_DIR/data.
[[ -n "$(secret_get garage RPC_SECRET)" ]] \
    || kv_put "${SECRETS}/garage.env" RPC_SECRET "$(LC_ALL=C tr -dc 'a-f0-9' < /dev/urandom | head -c 64 || true)"
secret_put garage ADMIN_TOKEN
secret_put garage METRICS_TOKEN
mkdir -p "${APP_DIR}/meta" "${APP_DIR}/data"
render_template "${CONFIG_DIR}/garage.toml" "${APP_DIR}/garage.toml" 0600
