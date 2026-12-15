# shellcheck shell=bash
# Immich (run by all three of its units): its own database password, and the shared Valkey's
# password copied in (it is made here if Valkey has not started yet; Valkey keeps the same one).
secret_put immich DB_PASSWORD
db_pw="$(secret_get immich DB_PASSWORD)"
[[ "$(secret_get immich POSTGRES_PASSWORD)" == "${db_pw}" ]] || kv_put "${SECRETS}/immich.env" POSTGRES_PASSWORD "${db_pw}"
secret_put valkey VALKEY_PASSWORD
redis_pw="$(secret_get valkey VALKEY_PASSWORD)"
[[ "$(secret_get immich REDIS_PASSWORD)" == "${redis_pw}" ]] || kv_put "${SECRETS}/immich.env" REDIS_PASSWORD "${redis_pw}"
mkdir -p "${APP_DIR}/library" "${APP_DIR}/postgres" "${APP_DIR}/model-cache"
