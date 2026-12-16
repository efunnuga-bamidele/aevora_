# shellcheck shell=bash
# Headscale: its public name (Tailscale clients reach it on https://<public name>, port 443) comes
# from caddy.env. The config holds no secrets (Headscale makes its own keys in data/), so it is
# rendered on every start.
pub="$(env_get caddy NOVRIN_PUBLIC_NAME)"
[[ -n "${pub}" ]] || die "Headscale needs a public name first: novrin-server public-name <name> (or novrin-server duckdns <sub>)"
env_put headscale PUBLIC_NAME "${pub}"
mkdir -p "${APP_DIR}/data"
render_template "${CONFIG_DIR}/config.yaml" "${APP_DIR}/config/config.yaml"
