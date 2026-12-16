# shellcheck shell=bash
# PostgreSQL: superuser "postgres" with a generated password; other apps get their own role and
# database through pg_ensure_db (see README.md).
secret_put postgres POSTGRES_PASSWORD
mkdir -p "${APP_DIR}/data"
