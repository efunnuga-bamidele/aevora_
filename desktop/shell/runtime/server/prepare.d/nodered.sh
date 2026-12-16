# shellcheck shell=bash
# Node-RED: editor login (user admin). settings.js is written once; it holds only the bcrypt hash of the
# generated password, never the password itself.
secret_put nodered ADMIN_PASSWORD
if [[ ! -f "${APP_DIR}/settings.js" ]]; then
    hash="$(secret_get nodered ADMIN_PASSWORD | caddy hash-password)"
    content="$(cat "${CONFIG_DIR}/settings.js")"
    printf '%s\n' "${content//@HASH@/"${hash}"}" | safe_write "${APP_DIR}/settings.js" 0600
fi
# The image runs Node-RED as uid 1000 (so APP_DIR is that user's: no symlink in it is followed).
chown -R --no-dereference 1000:1000 "${APP_DIR}" || echo "novrin-server: could not give ${APP_DIR} to the node-red user" >&2
