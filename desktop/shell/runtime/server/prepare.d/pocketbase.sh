# shellcheck shell=bash
# PocketBase: runs as novrin-pocketbase (config/pocketbase/novrin-pocketbase.sysusers) and keeps its
# data in APP_DIR/pb_data. Not DynamicUser/StateDirectory: /var/lib/private is outside the backups.
# Run as root (ExecStartPre=+), so the folder is the service user's before PocketBase starts.
chown novrin-pocketbase:novrin-pocketbase "${APP_DIR}"
chmod 0750 "${APP_DIR}"
