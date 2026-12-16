# shellcheck shell=bash
# Nextcloud: its own role and database in the shared PostgreSQL, the admin password for the automatic
# install (first start only), and the reverse-proxy settings Caddy needs (rewritten on every start).
secret_put nextcloud POSTGRES_PASSWORD
secret_put nextcloud NEXTCLOUD_ADMIN_PASSWORD
mkdir -p "${APP_DIR}/html" "${APP_DIR}/data"
# The data folder belongs to www-data (UID 33 in the image) and is closed to others.
if [[ "$(stat -c %u "${APP_DIR}/data")" != 33 ]]; then
    chown 33:33 "${APP_DIR}/data" || echo "novrin-server: could not give ${APP_DIR}/data to www-data" >&2
fi
chmod 0770 "${APP_DIR}/data"
ts_name="$(env_get caddy NOVRIN_SERVER_TS_NAME)"
# Read at the automatic install only; add names later with occ (see docs/files-media.md).
env_put nextcloud NEXTCLOUD_TRUSTED_DOMAINS "$(server_name)${ts_name:+ ${ts_name}} localhost"
# Caddy reaches the container through the published 127.0.0.1 port, seen from inside as the
# novrin network's gateway (10.x); nothing else can reach that port.
env_put nextcloud TRUSTED_PROXIES "127.0.0.1 10.0.0.0/8"
env_put nextcloud OVERWRITECLIURL "https://$(server_name):8402"
pg_ensure_db nextcloud nextcloud "$(secret_get nextcloud POSTGRES_PASSWORD)"
