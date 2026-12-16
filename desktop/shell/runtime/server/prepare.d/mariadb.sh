# shellcheck shell=bash
# MariaDB: generated root password.
secret_put mariadb MARIADB_ROOT_PASSWORD
mkdir -p "${APP_DIR}/data"
