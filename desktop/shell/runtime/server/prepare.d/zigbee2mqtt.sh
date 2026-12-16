# shellcheck shell=bash
# Zigbee2MQTT: configuration.yaml is written once (afterwards Zigbee2MQTT and you own it); secret.yaml
# follows the Mosquitto password. The adapter is yours: without serial.port the start fails.
secret_put mosquitto MQTT_PASSWORD
# APP_DIR is read-write in a container that runs as root: safe_write follows no symlink in it.
printf 'password: %s\n' "$(secret_get mosquitto MQTT_PASSWORD)" | safe_write "${APP_DIR}/secret.yaml" 0600
[[ -f "${APP_DIR}/configuration.yaml" ]] || render_template "${CONFIG_DIR}/configuration.yaml" "${APP_DIR}/configuration.yaml" 0644
# serial.port only inside the serial: block (frontend has a port: too).
if ! awk '
    /^serial:/ { in_serial = 1; next }
    /^[^ \t#]/ { in_serial = 0 }
    in_serial && /^[ \t]+port:[ \t]*[^ \t#]/ { found = 1 }
    END { exit !found }
' "${APP_DIR}/configuration.yaml"; then
    die "Zigbee2MQTT needs your adapter: novrin-server device zigbee2mqtt /dev/serial/by-id/<yours>, then set serial.port in /var/lib/novrin-server/zigbee2mqtt/configuration.yaml"
fi
