# shellcheck shell=bash
# RedisInsight: the Valkey connection (Valkey speaks the Redis protocol), with Valkey's password copied
# in on every start (it is made here if Valkey has not started yet; Valkey keeps the same one).
# RI_ENCRYPTION_KEY encrypts the passwords RedisInsight stores in its data folder.
secret_put valkey VALKEY_PASSWORD
f="${SECRETS}/redisinsight.env"
kv_put "${f}" RI_REDIS_HOST novrin-valkey
kv_put "${f}" RI_REDIS_PORT 6379
kv_put "${f}" RI_REDIS_ALIAS "Valkey (Novrin)"
kv_put "${f}" RI_REDIS_PASSWORD "$(secret_get valkey VALKEY_PASSWORD)"
secret_put redisinsight RI_ENCRYPTION_KEY
mkdir -p "${APP_DIR}/data"
# The image runs RedisInsight as uid 1000 (node), so the data folder is that user's.
chown -R --no-dereference 1000:1000 "${APP_DIR}/data" || echo "novrin-server: could not give ${APP_DIR}/data to the redisinsight user" >&2
