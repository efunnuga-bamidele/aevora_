# shellcheck shell=bash
# Mosquitto: login required. The password is generated once; entry.sh hashes it into config/passwd on the
# first start only (passwd.plain is written only while passwd is missing, then deleted by entry.sh).
mkdir -p "${APP_DIR}/config" "${APP_DIR}/data"
# config/ belongs to uid 1883: every write in it goes through safe_write (no symlink is followed).
safe_write "${APP_DIR}/config/mosquitto.conf" 0644 < "${CONFIG_DIR}/mosquitto.conf"
safe_write "${APP_DIR}/config/entry.sh" 0755 < "${CONFIG_DIR}/entry.sh"
secret_put mosquitto MQTT_PASSWORD
kv_put "${SECRETS}/mosquitto.env" MQTT_USER novrin
if [[ ! -f "${APP_DIR}/config/passwd" ]]; then
    printf 'novrin:%s\n' "$(secret_get mosquitto MQTT_PASSWORD)" | safe_write "${APP_DIR}/config/passwd.plain" 0600
fi
# The image runs Mosquitto as uid 1883.
chown -R --no-dereference 1883:1883 "${APP_DIR}/config" "${APP_DIR}/data" || echo "novrin-server: could not give ${APP_DIR} to the mosquitto user" >&2
