# shellcheck shell=bash
# Node-RED: editor login (user admin). settings.js is written once; it holds only the bcrypt hash of the
# generated password, never the password itself.
secret_put nodered ADMIN_PASSWORD
if [[ ! -f "${APP_DIR}/settings.js" ]]; then
    hash="$(secret_get nodered ADMIN_PASSWORD | caddy hash-password)"
    content="$(cat "${CONFIG_DIR}/settings.js")"
    (umask 077; printf '%s\n' "${content//@HASH@/"${hash}"}" > "${APP_DIR}/settings.js.new")
    chmod 0600 "${APP_DIR}/settings.js.new"; mv -f "${APP_DIR}/settings.js.new" "${APP_DIR}/settings.js"
fi
# The image runs Node-RED as uid 1000.
chown -R 1000:1000 "${APP_DIR}" || echo "novrin-server: could not give ${APP_DIR} to the node-red user" >&2
