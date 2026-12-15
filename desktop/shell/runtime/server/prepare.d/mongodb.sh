# shellcheck shell=bash
# MongoDB: user "root" with a generated password (used on the first start only).
secret_put mongodb MONGO_INITDB_ROOT_PASSWORD
mkdir -p "${APP_DIR}/data"
