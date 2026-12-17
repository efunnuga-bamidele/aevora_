#!/usr/bin/env bash
# Tests for the database browser apps (R45-1, R45-2): Mongo Express for MongoDB and RedisInsight for
# Valkey. Their catalog rows (off by default, their database as the dependency, ports no other app
# uses), their quadlets (digest-pinned, published on 127.0.0.1 only, secrets from an EnvironmentFile,
# never in the unit), their Caddy snippets (LAN only, the web password), what prepare writes (run in a
# temporary root: the env files 0600 with the database's password, Mongo Express's own login off), and
# that turning one on pulls in its database. Usage: bash tools/tests/test-server-db-guis.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SRV="$(cd "${HERE}/../../desktop/shell/runtime/server" && pwd)"
BIN="${SRV}/bin/novrin-server"
CATALOG="${SRV}/apps.tsv"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
bad() { echo "     $*"; }
field() { awk -F'\t' -v id="$1" -v n="$2" 'NR > 1 && $1 == id { print $n }' "${CATALOG}"; }

# id dependency public-port internal-port container-port
APPS=("mongoexpress mongodb 8421 13031 8081" "redisinsight valkey 8422 13032 5540")

# --- catalog rows --------------------------------------------------------------------------------------
for a in "${APPS[@]}"; do
    read -r id dep port internal _ <<< "${a}"
    r=0
    [[ "$(field "${id}" 4)" == off ]] || { bad "${id}: default is not off"; r=1; }
    [[ "$(field "${id}" 3)" == databases ]] || { bad "${id}: category is not databases"; r=1; }
    [[ "$(field "${id}" 9)" == "${dep}" ]] || { bad "${id}: deps is not ${dep}"; r=1; }
    [[ "$(field "${id}" 6)" == "${port}" && "$(field "${id}" 7)" == "${internal}" ]] \
        || { bad "${id}: port/internal are not ${port}/${internal}"; r=1; }
    [[ "$(field "${id}" 8)" == "novrin-${id}.service" ]] || { bad "${id}: units is not novrin-${id}.service"; r=1; }
    others="$(awk -F'\t' -v id="${id}" 'NR > 1 && $1 != id { print $6; print $7 }' "${CATALOG}" | sed 's/^direct://; s/^127\.0\.0\.1://')"
    for p in "${port}" "${internal}"; do
        grep -qxF "${p}" <<< "${others}" && { bad "${id}: port ${p} is used by another app"; r=1; }
    done
    result "apps.tsv: ${id} is off by default, needs ${dep}, and has ports ${port}/${internal} no other app uses" "${r}"
done

# --- quadlets ------------------------------------------------------------------------------------------
for a in "${APPS[@]}"; do
    read -r id dep _ internal cport <<< "${a}"
    f="${SRV}/quadlets/novrin-${id}.container"
    r=0
    if [[ ! -f "${f}" ]]; then bad "quadlets/novrin-${id}.container is missing"; r=1; else
        grep -qE '^Image=[a-z0-9.-]+/[a-z0-9._/-]+:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$' "${f}" \
            || { bad "${id}: Image= is not <repo>:<tag>@sha256:<digest>"; r=1; }
        { [[ "$(grep -c '^PublishPort=' "${f}")" -eq 1 ]] && grep -qxF "PublishPort=127.0.0.1:${internal}:${cport}" "${f}"; } \
            || { bad "${id}: PublishPort is not only 127.0.0.1:${internal}:${cport}"; r=1; }
        grep -qxF 'Network=novrin.network' "${f}" || { bad "${id}: not on novrin.network"; r=1; }
        grep -qxF "EnvironmentFile=/var/lib/novrin-server/secrets/${id}.env" "${f}" \
            || { bad "${id}: no EnvironmentFile=/var/lib/novrin-server/secrets/${id}.env"; r=1; }
        grep -qxF "ExecStartPre=/usr/bin/novrin-server prepare ${id}" "${f}" || { bad "${id}: no prepare ExecStartPre"; r=1; }
        grep -qxF 'OnFailure=novrin-server-alert@%n.service' "${f}" || { bad "${id}: no OnFailure alert"; r=1; }
        { grep -qxF "Requires=novrin-${dep}.service" "${f}" && grep -qE "^After=.*novrin-${dep}\.service" "${f}"; } \
            || { bad "${id}: does not require and start after novrin-${dep}.service"; r=1; }
        ! grep -q '^\[Install\]' "${f}" || { bad "${id}: has [Install] (it is off by default)"; r=1; }
        # No secret in the unit: no password, key, session secret or credentialed URL on an
        # Environment= or Exec= line (they are in the secrets file).
        ! grep -qiE '^(Environment|Exec|PodmanArgs)=.*(PASSWORD|SECRET|_KEY|BASICAUTH|mongodb://)' "${f}" \
            || { bad "${id}: a secret is set in the unit itself"; r=1; }
    fi
    result "quadlet ${id}: pinned image, 127.0.0.1 only, secrets file, prepare, alert, needs ${dep}, no secret text" "${r}"
done

# --- Caddy ---------------------------------------------------------------------------------------------
for a in "${APPS[@]}"; do
    read -r id _ port internal _ <<< "${a}"
    f="${SRV}/caddy/apps/${id}.caddyfile"
    # shellcheck disable=SC2016 # literal {$NOVRIN_WEB_HASH}
    [[ -f "${f}" ]] && awk -v port="${port}" -v internal="${internal}" '
        $0 == "{$NOVRIN_SERVER_NAME}:" port ", {$NOVRIN_SERVER_TS_NAME:localhost}:" port " {" { s = 1 }
        /^\timport novrin_private$/ { p = 1 }
        /^\tbasic_auth \{$/ { b = 1; next } b && /^\t\tadmin \{\$NOVRIN_WEB_HASH\}$/ { h = 1 } b && /^\t\}$/ { b = 0 }
        $0 == "\treverse_proxy 127.0.0.1:" internal { x = 1 }
        END { exit !(s && p && h && x) }' "${f}"
    result "caddy ${id}: port ${port} on the LAN and Tailscale names, novrin_private, basic_auth with the web password, to ${internal}" $?
done

# --- prepare in a temporary root -----------------------------------------------------------------------
T="${WORK}/root"
mkdir -p "${T}/usr/share/novrin-server" "${T}/var/lib/novrin-server/secrets"
cp "${CATALOG}" "${T}/usr/share/novrin-server/apps.tsv"
cp -r "${SRV}/prepare.d" "${SRV}/config" "${SRV}/commands.d" "${T}/usr/share/novrin-server/"
mkdir -p "${T}/usr/share/containers/systemd"; cp -r "${SRV}/quadlets"/. "${T}/usr/share/containers/systemd/"
export NOVRIN_SERVER_ROOT="${T}"
SEC="${T}/var/lib/novrin-server/secrets"
mode() { stat -c %a "$1"; }

printf 'MONGO_INITDB_ROOT_PASSWORD=MongoS3cretPw\n' > "${SEC}/mongodb.env"
"${BIN}" prepare mongoexpress > "${WORK}/out" 2>&1; rc=$?
ME="${SEC}/mongoexpress.env"
[[ ${rc} -eq 0 && -f "${ME}" && "$(mode "${ME}")" == 600 ]] \
    && grep -qx 'ME_CONFIG_MONGODB_URL=mongodb://root:MongoS3cretPw@novrin-mongodb:27017/' "${ME}" \
    && grep -qx 'ME_CONFIG_BASICAUTH=false' "${ME}" && grep -qx 'ME_CONFIG_MONGODB_ENABLE_ADMIN=true' "${ME}" \
    && ! grep -qiE 'BASICAUTH_(USERNAME|PASSWORD)' "${ME}"
result "prepare mongoexpress: secrets/mongoexpress.env 0600, MongoDB's root password in the URL, own login off" $?
sess="$(sed -n 's/^ME_CONFIG_SITE_SESSIONSECRET=//p' "${ME}")"
[[ ${#sess} -ge 32 && "${sess}" != secret ]]
result "prepare mongoexpress: a generated session secret, not the image's default" $?

printf 'MONGO_INITDB_ROOT_PASSWORD=New:Pw@1/x\n' > "${SEC}/mongodb.env"
"${BIN}" prepare mongoexpress > "${WORK}/out" 2>&1; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'ME_CONFIG_MONGODB_URL=mongodb://root:New%3APw%401%2Fx@novrin-mongodb:27017/' "${ME}" \
    && [[ "$(grep -c '^ME_CONFIG_MONGODB_URL=' "${ME}")" -eq 1 && "$(sed -n 's/^ME_CONFIG_SITE_SESSIONSECRET=//p' "${ME}")" == "${sess}" ]]
result "prepare mongoexpress again: a changed MongoDB password follows, percent-encoded; the session secret stays" $?

rm -f "${SEC}/mongodb.env" "${ME}"
"${BIN}" prepare mongoexpress > "${WORK}/out" 2>&1; rc=$?
pw="$(sed -n 's/^MONGO_INITDB_ROOT_PASSWORD=//p' "${SEC}/mongodb.env" 2>/dev/null)"
[[ ${rc} -eq 0 && -n "${pw}" ]] && grep -qxF "ME_CONFIG_MONGODB_URL=mongodb://root:${pw}@novrin-mongodb:27017/" "${ME}"
result "prepare mongoexpress before MongoDB ever started: MongoDB's password is made once and used" $?

printf 'VALKEY_PASSWORD=ValkeyS3cretPw\n' > "${SEC}/valkey.env"
"${BIN}" prepare redisinsight > "${WORK}/out" 2>&1; rc=$?
RI="${SEC}/redisinsight.env"
[[ ${rc} -eq 0 && -f "${RI}" && "$(mode "${RI}")" == 600 ]] \
    && grep -qx 'RI_REDIS_HOST=novrin-valkey' "${RI}" && grep -qx 'RI_REDIS_PORT=6379' "${RI}" \
    && grep -qx 'RI_REDIS_ALIAS=Valkey (Novrin)' "${RI}" && grep -qx 'RI_REDIS_PASSWORD=ValkeyS3cretPw' "${RI}" \
    && [[ "$(sed -n 's/^RI_ENCRYPTION_KEY=//p' "${RI}" | wc -c)" -gt 32 && -d "${T}/var/lib/novrin-server/redisinsight/data" ]]
result "prepare redisinsight: secrets/redisinsight.env 0600 with the Valkey connection and password, an encryption key, the data folder" $?
key="$(sed -n 's/^RI_ENCRYPTION_KEY=//p' "${RI}")"
printf 'VALKEY_PASSWORD=ChangedValkeyPw\n' > "${SEC}/valkey.env"
"${BIN}" prepare redisinsight > "${WORK}/out" 2>&1; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'RI_REDIS_PASSWORD=ChangedValkeyPw' "${RI}" && [[ "$(grep -c '^RI_REDIS_PASSWORD=' "${RI}")" -eq 1 ]] \
    && [[ "$(sed -n 's/^RI_ENCRYPTION_KEY=//p' "${RI}")" == "${key}" ]]
result "prepare redisinsight again: a changed Valkey password follows; the encryption key stays" $?
# shellcheck disable=SC2016 # literal ${APP_DIR}
grep -qF 'chown -R --no-dereference 1000:1000 "${APP_DIR}/data"' "${SRV}/prepare.d/redisinsight.sh"
result "prepare redisinsight gives the data folder to uid 1000 (the image's node user)" $?

# --- enable --dry-run: the database comes too ---------------------------------------------------------
STUBS="${WORK}/bin"; mkdir -p "${STUBS}"
cat > "${STUBS}/systemctl" <<'STUB'
#!/usr/bin/env bash
# Every unit is off.
[[ "$1" == is-enabled ]] && exit 1
exit 0
STUB
chmod +x "${STUBS}/systemctl"
for a in "${APPS[@]}"; do
    read -r id dep _ <<< "${a}"
    PATH="${STUBS}:${PATH}" "${BIN}" enable "${id}" --dry-run --json > "${WORK}/out" 2> "${WORK}/err" \
        && jq -e --arg id "${id}" --arg dep "${dep}" '. == {id: $id, pulls: [$dep], already_on: []}' "${WORK}/out" > /dev/null
    result "enable ${id} --dry-run --json: it pulls in ${dep}" $?
done

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
