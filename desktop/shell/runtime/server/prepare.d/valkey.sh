# shellcheck shell=bash
# Valkey: generated password, written into valkey.conf (0600) in the data folder, where the image's
# entrypoint hands it to the valkey user.
secret_put valkey VALKEY_PASSWORD
mkdir -p "${APP_DIR}/data"
render_template "${CONFIG_DIR}/valkey.conf" "${APP_DIR}/data/valkey.conf" 0600
