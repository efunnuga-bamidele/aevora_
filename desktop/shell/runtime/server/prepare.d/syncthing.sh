# shellcheck shell=bash
# Syncthing: one folder for its config and the synced folders; the image's entrypoint gives the
# folder itself to UID/GID 1000. The GUI user and password are set on the first visit.
mkdir -p "${APP_DIR}"
