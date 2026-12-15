# shellcheck shell=bash
# Vaultwarden: its public address (rewritten on every start) and open sign-ups, written once so that
# SIGNUPS_ALLOWED=false in /var/lib/novrin-server/vaultwarden.env stays. No ADMIN_TOKEN: /admin is off.
env_put vaultwarden DOMAIN "https://$(server_name):8408"
[[ -n "$(env_get vaultwarden SIGNUPS_ALLOWED)" ]] || env_put vaultwarden SIGNUPS_ALLOWED true
mkdir -p "${APP_DIR}/data"
