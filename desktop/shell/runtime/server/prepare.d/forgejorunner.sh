# shellcheck shell=bash
# Forgejo Runner (as root, ExecStartPre=+): data folder for novrin-runner, its runtime paths for the
# unit, and config.yml. Jobs reach Forgejo by its HTTPS name: Caddy's root certificate is copied in
# and given to job containers (Node and git trust it), with the name mapped to this host.
uid="$(id -u novrin-runner)"
rt="/run/user/${uid}"
env_put forgejorunner XDG_RUNTIME_DIR "${rt}"
env_put forgejorunner DOCKER_SOCKET "${rt}/podman/podman.sock"
chmod 0644 "${STATE}/forgejorunner.env"
mkdir -p "${APP_DIR}/data"
ca="${APP_DIR}/caddy-root.crt"
# APP_DIR belongs to novrin-runner: every write in it goes through safe_write (no symlink is followed).
if [[ -f "${ROOT}${CADDY_CA}" ]]; then safe_write "${ca}" 0644 < "${ROOT}${CADDY_CA}"; fi
name="$(server_name)"
safe_write "${APP_DIR}/data/config.yml" 0644 <<YML
# Written by "novrin-server prepare forgejorunner" on every start.
log:
  level: info
runner:
  file: /data/.runner
  capacity: 1
  envs:
    NODE_EXTRA_CA_CERTS: /etc/novrin-caddy-root.crt
    GIT_CONFIG_COUNT: "1"
    GIT_CONFIG_KEY_0: http.https://${name}:8410/.sslCAInfo
    GIT_CONFIG_VALUE_0: /etc/novrin-caddy-root.crt
container:
  network: ""
  privileged: false
  options: --add-host=${name}:host-gateway -v ${ca}:/etc/novrin-caddy-root.crt:ro
  valid_volumes:
    - ${ca}
  docker_host: "-"
YML
chown -R --no-dereference novrin-runner:novrin-runner "${APP_DIR}"
chmod 0750 "${APP_DIR}"
