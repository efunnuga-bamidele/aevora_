# shellcheck shell=bash
# Netdata: folders, and a small config written once (edit it freely afterwards). Key names are Netdata v2's:
# [db] db / update every / dbengine page cache size, [web] bind to. Cloud stays off: an agent that is never
# claimed never connects; cloud.conf is written only so that the setting is explicit.
mkdir -p "${APP_DIR}/config/cloud.d" "${APP_DIR}/lib" "${APP_DIR}/cache"
if [[ ! -f "${APP_DIR}/config/netdata.conf" ]]; then
    cat > "${APP_DIR}/config/netdata.conf" <<'CONF'
[db]
	db = dbengine
	update every = 2
	dbengine page cache size = 32MiB

[web]
	bind to = 0.0.0.0
CONF
fi
if [[ ! -f "${APP_DIR}/config/cloud.d/cloud.conf" ]]; then
    printf '[global]\n\tenabled = no\n' > "${APP_DIR}/config/cloud.d/cloud.conf"
fi
