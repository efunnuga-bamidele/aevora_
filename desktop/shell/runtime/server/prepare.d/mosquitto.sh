# shellcheck shell=bash
# Mosquitto: login required. The password is generated once; entry.sh hashes it into config/passwd on the
# first start only (passwd.plain is written only while passwd is missing, then deleted by entry.sh).
mkdir -p "${APP_DIR}/config" "${APP_DIR}/data"
cp "${CONFIG_DIR}/mosquitto.conf" "${APP_DIR}/config/mosquitto.conf"
install -m 0755 "${CONFIG_DIR}/entry.sh" "${APP_DIR}/config/entry.sh"
secret_put mosquitto MQTT_PASSWORD
kv_put "${SECRETS}/mosquitto.env" MQTT_USER novrin
if [[ ! -f "${APP_DIR}/config/passwd" ]]; then
    (umask 077; printf 'novrin:%s\n' "$(secret_get mosquitto MQTT_PASSWORD)" > "${APP_DIR}/config/passwd.plain")
    chmod 0600 "${APP_DIR}/config/passwd.plain"
fi
# The image runs Mosquitto as uid 1883.
chown -R 1883:1883 "${APP_DIR}/config" "${APP_DIR}/data" || echo "novrin-server: could not give ${APP_DIR} to the mosquitto user" >&2
