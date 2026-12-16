# shellcheck shell=bash
# Portainer: the admin password is made once (ADMIN_PASSWORD in secrets/portainer.env) and written as
# plain text, without a newline, to secrets/portainer-admin (root, 0600). The quadlet mounts that file
# read-only and passes --admin-password-file, so Portainer creates user "admin" with it on a fresh data
# folder instead of waiting for whoever opens it first. Rewritten on each start from the same value.
secret_put portainer ADMIN_PASSWORD
f="${SECRETS}/portainer-admin"
tmp="$(umask 077; mktemp "${SECRETS}/.portainer-admin.XXXXXX")"
printf '%s' "$(secret_get portainer ADMIN_PASSWORD)" > "${tmp}"
chown root:root "${tmp}"; chmod 0600 "${tmp}"; mv -f "${tmp}" "${f}"
