# shellcheck shell=bash
# Jellyfin: config and cache; the media folder (read-only in the container) is where you copy films,
# shows and music. The admin is made in the first-run wizard.
mkdir -p "${APP_DIR}/config" "${APP_DIR}/cache" "${STATE}/media"
