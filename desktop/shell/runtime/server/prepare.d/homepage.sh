# shellcheck shell=bash
# Homepage: its config is generated from the catalog; only the names Caddy serves are allowed hosts.
ts_name="$(env_get caddy NOVRIN_SERVER_TS_NAME)"
env_put homepage HOMEPAGE_ALLOWED_HOSTS "$(server_name)${ts_name:+,${ts_name}},localhost,127.0.0.1:13000"
homepage_config
