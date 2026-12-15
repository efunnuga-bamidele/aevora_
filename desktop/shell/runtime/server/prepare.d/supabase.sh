# shellcheck shell=bash
# Supabase: the official compose project runs from APP_DIR (/var/lib/novrin-server/supabase).
# Settings go once into /var/lib/novrin-server/supabase.env and secrets once into
# secrets/supabase.env (both 0600); novrin-supabase.service passes both to docker compose
# (--env-file, the secrets last). Nothing here overwrites a value or a file that already exists.

# --- the project: copied on the first start; after an image update only files that are new -----
if [[ ! -f "${APP_DIR}/docker-compose.yml" ]]; then
    cp -a "${CONFIG_DIR}/." "${APP_DIR}/"
    rm -f "${APP_DIR}/env.example.upstream"  # upstream's demo values: reference only, never used
else
    while IFS= read -r -d '' f; do
        rel="${f#"${CONFIG_DIR}/"}"
        [[ "${rel}" == env.example.upstream ]] && continue
        if [[ ! -e "${APP_DIR}/${rel}" ]]; then
            mkdir -p "$(dirname "${APP_DIR}/${rel}")"
            cp -a "${f}" "${APP_DIR}/${rel}"
            echo "novrin-server: supabase: added ${rel} from the image" >&2
        elif ! cmp -s "${f}" "${APP_DIR}/${rel}"; then
            echo "novrin-server: supabase: ${rel} differs from the image's copy in ${CONFIG_DIR}; not merged" >&2
        fi
    done < <(find "${CONFIG_DIR}" -type f -print0)
fi
mkdir -p "${APP_DIR}/volumes/db/data" "${APP_DIR}/volumes/storage" "${APP_DIR}/volumes/snippets"

# --- settings (once; edit /var/lib/novrin-server/supabase.env, then restart) ----------------------
sb_setting() { grep -q "^$1=" "${STATE}/supabase.env" 2>/dev/null || env_put supabase "$1" "$2"; }
sb_url="https://$(server_name):8430"
sb_setting SUPABASE_PUBLIC_URL "${sb_url}"
sb_setting API_EXTERNAL_URL "${sb_url}/auth/v1"  # upstream's current form, with /auth/v1
sb_setting SITE_URL "${sb_url}"
sb_setting ADDITIONAL_REDIRECT_URLS ""
sb_setting POSTGRES_HOST db
sb_setting POSTGRES_DB postgres
sb_setting POSTGRES_PORT 5432
sb_setting POOLER_PROXY_PORT_TRANSACTION 6543
sb_setting POOLER_DEFAULT_POOL_SIZE 20
sb_setting POOLER_MAX_CLIENT_CONN 100
sb_setting POOLER_TENANT_ID novrin
sb_setting POOLER_DB_POOL_SIZE 5
sb_setting STUDIO_DEFAULT_ORGANIZATION "Novrin Server"
sb_setting STUDIO_DEFAULT_PROJECT Supabase
sb_setting OPENAI_API_KEY ""
sb_setting JWT_EXPIRY 3600
sb_setting DISABLE_SIGNUP false
sb_setting MAILER_URLPATHS_CONFIRMATION /auth/v1/verify
sb_setting MAILER_URLPATHS_INVITE /auth/v1/verify
sb_setting MAILER_URLPATHS_RECOVERY /auth/v1/verify
sb_setting MAILER_URLPATHS_EMAIL_CHANGE /auth/v1/verify
sb_setting ENABLE_EMAIL_SIGNUP true
sb_setting ENABLE_ANONYMOUS_USERS false
# Upstream's SMTP placeholders (supabase-mail does not exist). Without real SMTP no confirmation
# mail can arrive, so sign-ups are confirmed automatically; with SMTP set first, they are mailed.
sb_setting SMTP_ADMIN_EMAIL admin@example.com
sb_setting SMTP_HOST supabase-mail
sb_setting SMTP_PORT 2500
sb_setting SMTP_USER fake_mail_user
sb_setting SMTP_PASS fake_mail_password
sb_setting SMTP_SENDER_NAME fake_sender
if [[ "$(env_get supabase SMTP_HOST)" == supabase-mail ]]; then
    sb_setting ENABLE_EMAIL_AUTOCONFIRM true
else
    sb_setting ENABLE_EMAIL_AUTOCONFIRM false
fi
sb_setting ENABLE_PHONE_SIGNUP true
sb_setting ENABLE_PHONE_AUTOCONFIRM true
sb_setting GLOBAL_S3_BUCKET stub
sb_setting REGION stub
sb_setting STORAGE_TENANT_ID stub
sb_setting FUNCTIONS_VERIFY_JWT false
sb_setting PGRST_DB_SCHEMAS public,graphql_public
sb_setting PGRST_DB_MAX_ROWS 1000
sb_setting PGRST_DB_EXTRA_SEARCH_PATH public
sb_setting IMGPROXY_AUTO_WEBP true
sb_setting DOCKER_SOCKET_LOCATION /run/podman/podman.sock  # Vector, when analytics is turned on
# Upstream's newer asymmetric keys stay empty (the legacy HS256 keys below are used); upstream's
# utils/add-new-auth-keys.sh makes them (docs/supabase.md).
for k in SUPABASE_PUBLISHABLE_KEY SUPABASE_SECRET_KEY JWT_KEYS JWT_JWKS ANON_KEY_ASYMMETRIC SERVICE_ROLE_KEY_ASYMMETRIC; do
    sb_setting "${k}" ""
done

# --- secrets (once) ----------------------------------------------------------------------------------
sb_secret() {  # sb_secret KEY COMMAND...: the command's output, unless KEY already has a value
    [[ -n "$(secret_get supabase "$1")" ]] || kv_put "${SECRETS}/supabase.env" "$1" "$("${@:2}")"
}
sb_rand() { LC_ALL=C tr -dc "$1" < /dev/urandom | head -c "$2" || true; }  # sb_rand CHARSET LENGTH
secret_put supabase POSTGRES_PASSWORD
secret_put supabase JWT_SECRET            # >= 32 characters
secret_put supabase DASHBOARD_PASSWORD
sb_setting DASHBOARD_USERNAME supabase
sb_secret SECRET_KEY_BASE sb_rand 'A-Za-z0-9' 64       # >= 64
sb_secret VAULT_ENC_KEY sb_rand 'A-Za-z0-9' 32         # exactly 32
sb_secret REALTIME_DB_ENC_KEY sb_rand 'A-Za-z0-9' 16   # exactly 16
sb_secret PG_META_CRYPTO_KEY sb_rand 'A-Za-z0-9' 32    # >= 32
sb_secret LOGFLARE_PUBLIC_ACCESS_TOKEN sb_rand 'A-Za-z0-9' 32
sb_secret LOGFLARE_PRIVATE_ACCESS_TOKEN sb_rand 'A-Za-z0-9' 32
sb_secret S3_PROTOCOL_ACCESS_KEY_ID sb_rand 'a-f0-9' 32
sb_secret S3_PROTOCOL_ACCESS_KEY_SECRET sb_rand 'a-f0-9' 64

# The anon and service_role API keys: HS256 JWTs signed with JWT_SECRET, valid 5 years (as
# upstream's utils/generate-keys.sh). The secret goes in on stdin, never on a command line.
sb_jwt() {  # sb_jwt ROLE
    secret_get supabase JWT_SECRET | python3 -c '
import base64, hashlib, hmac, json, sys, time
secret = sys.stdin.read().strip().encode()
b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=").decode()
part = lambda o: b64(json.dumps(o, separators=(",", ":")).encode())
iat = int(time.time())
data = part({"alg": "HS256", "typ": "JWT"}) + "." + part({"role": sys.argv[1], "iss": "supabase", "iat": iat, "exp": iat + 5 * 365 * 24 * 3600})
print(data + "." + b64(hmac.new(secret, data.encode(), hashlib.sha256).digest()))
' "$1"
}
sb_secret ANON_KEY sb_jwt anon
sb_secret SERVICE_ROLE_KEY sb_jwt service_role
