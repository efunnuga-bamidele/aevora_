# shellcheck shell=bash
# Paperless-ngx: secret key, the first login (user admin), its address for CSRF, and the shared
# Valkey (database 1) with its password (made here if Valkey has not started yet).
secret_put paperless PAPERLESS_SECRET_KEY
secret_put paperless PAPERLESS_ADMIN_PASSWORD
secret_put valkey VALKEY_PASSWORD
redis_url="redis://:$(secret_get valkey VALKEY_PASSWORD)@novrin-valkey:6379/1"
[[ "$(secret_get paperless PAPERLESS_REDIS)" == "${redis_url}" ]] || kv_put "${SECRETS}/paperless.env" PAPERLESS_REDIS "${redis_url}"
env_put paperless PAPERLESS_URL "https://$(server_name):8409"
mkdir -p "${APP_DIR}/data" "${APP_DIR}/media" "${APP_DIR}/consume" "${APP_DIR}/export"
