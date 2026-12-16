#!/usr/bin/env bash
# Novrin Server (R43): this machine trusts Caddy's local root certificate. "novrin-server ca-trust"
# runs in a temporary root with a real openssl-made CA and a stub update-ca-trust; the units and
# server.sh/build.sh wiring are checked statically.
# Usage: bash tools/tests/test-server-ca-trust.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
SRV="${REPO}/desktop/shell/runtime/server"
BIN="${SRV}/bin/novrin-server"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

CADDY_CA=/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt
TROOT="${WORK}/root"; SRC="${TROOT}${CADDY_CA}"; ANCHOR="${TROOT}/etc/pki/ca-trust/source/anchors/novrin-server-caddy.crt"
mkdir -p "${WORK}/bin" "$(dirname "${SRC}")"
printf '#!/bin/sh\necho update-ca-trust >> "%s/calls"\nmkdir -p "%s/root/etc/pki/ca-trust/extracted/pem" && touch "%s/root/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem"\n' \
    "${WORK}" "${WORK}" "${WORK}" > "${WORK}/bin/update-ca-trust"
chmod +x "${WORK}/bin/update-ca-trust"
run() { NOVRIN_SERVER_ROOT="${TROOT}" PATH="${WORK}/bin:${PATH}" bash "${BIN}" ca-trust > "${WORK}/out" 2>&1; }
calls() { if [[ -f "${WORK}/calls" ]]; then wc -l < "${WORK}/calls"; else echo 0; fi; }
mkca() {  # mkca NAME: a self-signed CA certificate (CA:TRUE) in WORK/NAME.crt
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj "/CN=$1" -days 2 \
        -addext 'basicConstraints=critical,CA:TRUE' -keyout "${WORK}/$1.key" -out "${WORK}/$1.crt" 2>/dev/null
}
mkca ca1; mkca ca2
# A leaf signed by ca1: no CA:TRUE.
openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj /CN=leaf -keyout "${WORK}/leaf.key" \
    -out "${WORK}/leaf.csr" 2>/dev/null
openssl x509 -req -in "${WORK}/leaf.csr" -CA "${WORK}/ca1.crt" -CAkey "${WORK}/ca1.key" -days 2 -out "${WORK}/leaf.crt" 2>/dev/null

run; r=$?
[[ ${r} -eq 0 && ! -e "${ANCHOR}" && "$(calls)" -eq 0 ]]
result "ca-trust: no root.crt yet, nothing happens" $?

cp "${WORK}/ca1.crt" "${SRC}"
run; r=$?
[[ ${r} -eq 0 && "$(openssl x509 -noout -fingerprint -sha256 -in "${ANCHOR}")" == "$(openssl x509 -noout -fingerprint -sha256 -in "${WORK}/ca1.crt")" \
    && "$(stat -c %a "${ANCHOR}")" == 644 && "$(calls)" -eq 1 ]]
result "ca-trust: the first root is copied to the anchors (0644) and update-ca-trust runs once" $?

run; r=$?
[[ ${r} -eq 0 && "$(calls)" -eq 1 ]]
result "ca-trust: an unchanged rerun does not run update-ca-trust" $?

cp "${WORK}/ca2.crt" "${SRC}"
run; r=$?
[[ ${r} -eq 0 && "$(openssl x509 -noout -fingerprint -sha256 -in "${ANCHOR}")" == "$(openssl x509 -noout -fingerprint -sha256 -in "${WORK}/ca2.crt")" \
    && "$(calls)" -eq 2 ]]
result "ca-trust: a rotated root replaces the anchor" $?

before="$(cat "${ANCHOR}")"
cp "${WORK}/leaf.crt" "${SRC}"
run; r=$?
[[ ${r} -ne 0 && "$(cat "${ANCHOR}")" == "${before}" && "$(calls)" -eq 2 ]] && grep -q 'not a CA certificate' "${WORK}/out"
result "ca-trust: a certificate without CA:TRUE is refused and the anchor is kept" $?

echo junk > "${SRC}"
run; r=$?
[[ ${r} -ne 0 && "$(cat "${ANCHOR}")" == "${before}" && "$(calls)" -eq 2 ]]
result "ca-trust: a file that is not a certificate is refused" $?
# "novrin-server ca": the download address and the anchor's SHA-256 fingerprint (R43-3).
ca_out="$(NOVRIN_SERVER_ROOT="${TROOT}" PATH="${WORK}/bin:${PATH}" bash "${BIN}" ca 2>&1)"
want_fp="$(openssl x509 -noout -fingerprint -sha256 -in "${ANCHOR}" | sed 's/^[^=]*=//')"
[[ -n "${want_fp}" ]] && grep -qF "SHA-256 fingerprint: ${want_fp}" <<< "${ca_out}" && grep -qE '^Download: https://[^/]+/novrin-ca\.crt$' <<< "${ca_out}"
result "ca: prints the download address and the anchor's SHA-256 fingerprint" $?
# Caddyfile: /novrin-ca.crt is served from the anchor in the LAN site (behind novrin_private), never a public site.
CF="${SRV}/caddy/Caddyfile"
awk '/^\{\$NOVRIN_SERVER_NAME\}/ { site = 1 } site && /import novrin_private/ { priv = 1 }
     site && priv && /handle \/novrin-ca\.crt/ { h = 1 } h && /root \* \/etc\/pki\/ca-trust\/source\/anchors$/ { r = 1 }
     h && /rewrite \* \/novrin-server-caddy\.crt$/ { w = 1 } h && /application\/x-x509-ca-cert/ { t = 1 }
     END { exit (r && w && t) ? 0 : 1 }' "${CF}" \
    && ! grep -rqF 'novrin-ca.crt' "${SRV}/caddy/public" "${SRV}/caddy/apps"
result "Caddyfile: the LAN site serves the anchor at /novrin-ca.crt as a CA certificate; no public site does" $?

# --- novrin-ca-trust-user: the root in each person's NSS database (Chrome, Brave) -------------------
USER_BIN="${SRV}/libexec/novrin-ca-trust-user"
NICK="Novrin Server (Caddy local CA)"
UANCHOR="${WORK}/user-anchor.crt"; DB="${WORK}/nssdb"; CU="${WORK}/certutil"
mkdir -p "${WORK}/cubin" "${CU}"
# A fake certutil: -N makes cert9.db, -A keeps the certificate, -L -n prints it, -D deletes it; each
# call is logged as its first argument, with -n's nickname and -d's database checked on the way.
cat > "${WORK}/cubin/certutil" <<'STUB'
#!/usr/bin/bash
set -u
CU="${FAKE_CERTUTIL_STATE:?}"; op="$1"; shift
echo "${op}" >> "${CU}/log"
db=""; nick=""; in=""; trust=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d) db="$2"; shift 2 ;; -n) nick="$2"; shift 2 ;; -i) in="$2"; shift 2 ;; -t) trust="$2"; shift 2 ;;
        *) shift ;;
    esac
done
[[ "${db}" == "${FAKE_CERTUTIL_DB:?}" ]] || { echo "certutil: wrong database ${db}" >&2; exit 1; }
[[ "${op}" == -N || "${nick}" == "${FAKE_CERTUTIL_NICK:?}" ]] || { echo "certutil: wrong nickname" >&2; exit 1; }
case "${op}" in
    -N) mkdir -p "${db#sql:}"; : > "${db#sql:}/cert9.db" ;;
    -A) [[ "${trust}" == "C,," ]] || exit 1; cp "${in}" "${CU}/cert" ;;
    -L) [[ -f "${CU}/cert" ]] || exit 255; cat "${CU}/cert" ;;
    -D) [[ -f "${CU}/cert" ]] || exit 255; rm -f "${CU}/cert" ;;
    *) exit 1 ;;
esac
STUB
chmod +x "${WORK}/cubin/certutil"
urun() {
    : > "${CU}/log"
    ANCHOR="${UANCHOR}" NSSDB="sql:${DB}" FAKE_CERTUTIL_STATE="${CU}" FAKE_CERTUTIL_DB="sql:${DB}" FAKE_CERTUTIL_NICK="${NICK}" \
        PATH="${WORK}/cubin:${PATH}" bash "${USER_BIN}" > "${WORK}/uout" 2>&1
}
ops() { paste -sd' ' "${CU}/log"; }
fp() { openssl x509 -noout -fingerprint -sha256 -in "$1"; }

urun; r=$?
[[ ${r} -eq 0 && ! -s "${CU}/log" && ! -e "${DB}" ]]
result "ca-trust-user: no anchor yet, certutil is not called" $?

cp "${WORK}/ca1.crt" "${UANCHOR}"
urun; r=$?
[[ ${r} -eq 0 && "$(ops)" == "-N -L -A" && -f "${DB}/cert9.db" && "$(fp "${CU}/cert")" == "$(fp "${WORK}/ca1.crt")" ]]
result "ca-trust-user: no database yet, it is made (-N) and the root added (-A, C,,)" $?

urun; r=$?
[[ ${r} -eq 0 && "$(ops)" == "-L" ]]
result "ca-trust-user: the same fingerprint is already there, nothing is added or deleted" $?

cp "${WORK}/ca2.crt" "${UANCHOR}"
urun; r=$?
[[ ${r} -eq 0 && "$(ops)" == "-L -D -A" && "$(fp "${CU}/cert")" == "$(fp "${WORK}/ca2.crt")" ]]
result "ca-trust-user: a rotated root, the old one is deleted (-D) and the new one added (-A)" $?

# --- units and image wiring ---------------------------------------------------------------------
P="${SRV}/systemd/novrin-ca-trust.path"; S="${SRV}/systemd/novrin-ca-trust.service"
grep -qx "PathChanged=${CADDY_CA}" "${P}" 2>/dev/null && grep -qx 'Unit=novrin-ca-trust.service' "${P}" \
    && grep -qx 'ExecStart=/usr/bin/novrin-server ca-trust' "${S}" 2>/dev/null && grep -qx 'Type=oneshot' "${S}" \
    && ! grep -qE '^(MemoryHigh|MemoryMax)=' "${P}" "${S}"
result "units: the path unit watches Caddy's root.crt and starts the oneshot ca-trust service (no memory ceiling)" $?

SERVER_SH="${REPO}/desktop/image/build_files/server.sh"; BUILD="${REPO}/desktop/image/build_files/build.sh"
grep -q "systemctl enable .*novrin-ca-trust.path novrin-ca-trust.service" "${SERVER_SH}" \
    && grep -q "for unit in .*novrin-ca-trust.path novrin-ca-trust.service; do" "${SERVER_SH}" \
    && grep -q -- "-o -name '\*.path'" "${SERVER_SH}" \
    && grep -q 'for unit in novrin-ca-trust.path novrin-ca-trust.service; do' "${BUILD}"
result "image: server.sh installs, enables and asserts the units; build.sh asserts they are absent in Normal" $?

UP="${SRV}/systemd/user/novrin-ca-trust-user.path"; US="${SRV}/systemd/user/novrin-ca-trust-user.service"
grep -qx 'PathChanged=/etc/pki/ca-trust/source/anchors/novrin-server-caddy.crt' "${UP}" 2>/dev/null \
    && grep -qx 'Unit=novrin-ca-trust-user.service' "${UP}" && grep -qx 'Type=oneshot' "${US}" 2>/dev/null \
    && grep -qx 'ExecStart=/usr/libexec/novrin-server/novrin-ca-trust-user' "${US}" \
    && grep -qx 'WantedBy=default.target' "${UP}" && grep -qx 'WantedBy=default.target' "${US}" \
    && ! grep -qE '^(MemoryHigh|MemoryMax)=' "${UP}" "${US}" && [[ -x "${USER_BIN}" ]] \
    && grep -qx 'ConditionUser=!@system' "${UP}" && grep -qx 'ConditionUser=!@system' "${US}"
result "user units: the path unit watches the anchor and starts the oneshot at login, not for system accounts (no memory ceiling)" $?
# Which database: ~/.pki/nssdb only when it already exists, else the Chromium 146+ location.
H="${WORK}/home"; mkdir -p "${H}"
dbrun() { : > "${CU}/log"; rm -f "${CU}/cert"; env -u NSSDB -u XDG_DATA_HOME HOME="${H}" ANCHOR="${UANCHOR}" FAKE_CERTUTIL_STATE="${CU}" FAKE_CERTUTIL_DB="$1" FAKE_CERTUTIL_NICK="${NICK}" \
    PATH="${WORK}/cubin:${PATH}" bash "${USER_BIN}" > "${WORK}/uout" 2>&1; }
dbrun "sql:${H}/.local/share/pki/nssdb" && [[ ! -e "${H}/.pki" && -f "${H}/.local/share/pki/nssdb/cert9.db" ]]
result "user script: with no database it makes the Chromium 146+ one (~/.local/share/pki/nssdb), never ~/.pki/nssdb" $?
rm -rf "${H:?}"/.local; mkdir -p "${H}/.pki/nssdb"; : > "${H}/.pki/nssdb/cert9.db"
dbrun "sql:${H}/.pki/nssdb" && [[ ! -e "${H}/.local/share/pki" ]]
result "user script: an existing ~/.pki/nssdb (the one Chrome then uses) gets the root" $?
rm -rf "${H:?}"/.pki "${H:?}"/.local; mkdir -p "${H}/.pki/nssdb"  # there, but no cert9.db yet
dbrun "sql:${H}/.pki/nssdb" && [[ ! -e "${H}/.local/share/pki" && -f "${H}/.pki/nssdb/cert9.db" ]]
result "user script: an empty ~/.pki/nssdb folder still decides (Chrome uses the folder it finds)" $?
rm -rf "${H:?}"/.pki; dbrun "sql:${H}/.local/share/pki/nssdb" && [[ "$(stat -c %a "${H}/.local/share/pki/nssdb")" == 700 ]]
result "user script: a database folder it makes is private (0700)" $?
# The anchor is unchanged but update-ca-trust never finished (bundle older than the anchor): run it again.
cp "${WORK}/ca2.crt" "${SRC}"; run  # back to a good root, anchor and bundle up to date
rm -f "${TROOT}/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem"; : > "${WORK}/calls"; run && [[ "$(calls)" -eq 1 ]] \
    && : > "${WORK}/calls" && run && [[ "$(calls)" -eq 0 ]]
result "ca-trust: an unchanged anchor whose update-ca-trust never finished gets it run again" $?
grep -qx 'Restart=on-failure' "${SRV}/systemd/novrin-ca-trust.service"
result "ca-trust unit: a run that read a half-written root.crt tries again (Restart=on-failure)" $?
out="$(bash "${BIN}" 2>&1)"; grep -qF 'Testing: NOVRIN_SERVER_ROOT prefixes' <<< "${out}" && ! grep -qF 'set -euo' <<< "${out}"
result "usage: prints the whole header, down to its last line" $?

# shellcheck disable=SC2016  # the quoted strings are server.sh/build.sh source text to find, not expansions
grep -qw nss-tools <<<"$(sed -n '/^SERVER_RPMS=(/,/)/p' "${SERVER_SH}")" \
    && grep -q 'put_exec "${SERVER}/libexec/novrin-ca-trust-user" /usr/libexec/novrin-server/novrin-ca-trust-user' "${SERVER_SH}" \
    && grep -q 'put "${SERVER}/systemd/user/${unit}" "/usr/lib/systemd/user/${unit}"' "${SERVER_SH}" \
    && grep -qx 'systemctl --global enable novrin-ca-trust-user.path novrin-ca-trust-user.service' "${SERVER_SH}" \
    && grep -q 'test -x /usr/libexec/novrin-server/novrin-ca-trust-user' "${SERVER_SH}" \
    && grep -q 'test -L "/etc/systemd/user/default.target.wants/${unit}"' "${SERVER_SH}" \
    && grep -q 'for unit in novrin-ca-trust-user.path novrin-ca-trust-user.service; do  # R43-2' "${BUILD}" \
    && grep -q '! -e /usr/libexec/novrin-server/novrin-ca-trust-user' "${BUILD}"
result "image: server.sh lists nss-tools, installs the helper and enables both user units for everyone; Normal asserts their absence" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
