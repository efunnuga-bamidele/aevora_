# shellcheck shell=bash
# Mongo Express: MongoDB's root password copied into its connection URL on every start (so a changed
# password follows; it is made here if MongoDB has not started yet, and MongoDB keeps the same one).
# Its own basic auth (admin/pass by default) is off: Caddy asks for the web password instead.
secret_put mongodb MONGO_INITDB_ROOT_PASSWORD
me_urlencode() {  # percent-encode everything but RFC 3986 unreserved characters
    local s="$1" out="" c i
    for ((i = 0; i < ${#s}; i++)); do
        c="${s:i:1}"
        case "${c}" in [A-Za-z0-9._~-]) out+="${c}" ;; *) out+="$(printf '%%%02X' "'${c}")" ;; esac
    done
    printf '%s' "${out}"
}
f="${SECRETS}/mongoexpress.env"
kv_put "${f}" ME_CONFIG_MONGODB_URL \
    "mongodb://root:$(me_urlencode "$(secret_get mongodb MONGO_INITDB_ROOT_PASSWORD)")@novrin-mongodb:27017/"
kv_put "${f}" ME_CONFIG_MONGODB_ENABLE_ADMIN true
kv_put "${f}" ME_CONFIG_BASICAUTH false
secret_put mongoexpress ME_CONFIG_SITE_SESSIONSECRET  # the image's default is "secret"
