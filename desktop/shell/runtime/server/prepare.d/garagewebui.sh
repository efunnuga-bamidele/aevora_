# shellcheck shell=bash
# Garage Web UI: secrets/garagewebui.env (0600) is rewritten on every start from Garage's own secrets
# and config, so it follows them: the admin API and S3 API on 127.0.0.1 (the container shares the
# host network with Garage), Garage's admin token, and its S3 region. AUTH_USER_PASS is left unset:
# Caddy's web password guards the page. Garage's prepare runs first (it is a dependency), so its
# token exists; if it does not, the UI would start without one, so stop here instead.
token="$(secret_get garage ADMIN_TOKEN)"
[[ -n "${token}" ]] || die "garagewebui: Garage has no admin token yet; turn on garage first (novrin-server enable garage)"
toml="${SHARE}/config/garage/garage.toml"
s3_port="$(sed -n '/^\[s3_api\]/,/^\[/s/^api_bind_addr = "127\.0\.0\.1:\([0-9]*\)"$/\1/p' "${toml}")"
admin_port="$(sed -n '/^\[admin\]/,/^\[/s/^api_bind_addr = "127\.0\.0\.1:\([0-9]*\)"$/\1/p' "${toml}")"
region="$(sed -n 's/^s3_region = "\([^"]*\)"$/\1/p' "${toml}")"
[[ -n "${s3_port}" && -n "${admin_port}" && -n "${region}" ]] || die "garagewebui: cannot read the ports and region from ${toml}"
secrets_dir
kv_put "${SECRETS}/garagewebui.env" API_BASE_URL "http://127.0.0.1:${admin_port}"
kv_put "${SECRETS}/garagewebui.env" API_ADMIN_KEY "${token}"
kv_put "${SECRETS}/garagewebui.env" S3_ENDPOINT_URL "http://127.0.0.1:${s3_port}"
kv_put "${SECRETS}/garagewebui.env" S3_REGION "${region}"
