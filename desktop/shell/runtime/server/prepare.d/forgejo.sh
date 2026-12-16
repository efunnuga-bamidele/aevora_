# shellcheck shell=bash
# Forgejo: every non-secret setting is rewritten on each start into /var/lib/novrin-server/forgejo.env
# (FORGEJO__section__KEY, applied to app.ini by the image); SECRET_KEY and INTERNAL_TOKEN are made
# once in secrets/forgejo.env. The data folder belongs to uid 1000, the image's git user.
f="${STATE}/forgejo.env"
name="$(server_name)"
cat > "${f}.new" <<ENV
USER_UID=1000
USER_GID=1000
FORGEJO__database__DB_TYPE=sqlite3
FORGEJO__database__PATH=/data/gitea/forgejo.db
FORGEJO__server__HTTP_ADDR=127.0.0.1
FORGEJO__server__HTTP_PORT=13010
FORGEJO__server__ROOT_URL=https://${name}:8410/
FORGEJO__server__DOMAIN=${name}
FORGEJO__server__SSH_DOMAIN=${name}
FORGEJO__server__START_SSH_SERVER=true
FORGEJO__server__SSH_PORT=2222
FORGEJO__server__SSH_LISTEN_PORT=2222
FORGEJO__service__DISABLE_REGISTRATION=true
FORGEJO__security__INSTALL_LOCK=true
FORGEJO__packages__ENABLED=true
FORGEJO__actions__ENABLED=true
FORGEJO__log__MODE=console
FORGEJO__log__LEVEL=Info
ENV
chmod 0644 "${f}.new"; mv -f "${f}.new" "${f}"
[[ -n "$(secret_get forgejo FORGEJO__security__SECRET_KEY)" ]] \
    || kv_put "${SECRETS}/forgejo.env" FORGEJO__security__SECRET_KEY "$(random_secret)$(random_secret)"
[[ -n "$(secret_get forgejo FORGEJO__security__INTERNAL_TOKEN)" ]] \
    || kv_put "${SECRETS}/forgejo.env" FORGEJO__security__INTERNAL_TOKEN "$(random_secret)$(random_secret)"
chown 1000:1000 "${APP_DIR}"
