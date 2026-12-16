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
printf '#!/bin/sh\necho update-ca-trust >> "%s/calls"\n' "${WORK}" > "${WORK}/bin/update-ca-trust"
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

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
