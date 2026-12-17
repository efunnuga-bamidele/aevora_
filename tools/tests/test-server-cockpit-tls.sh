#!/usr/bin/env bash
# Novrin Server (R44-40): https://<host>:9090 (Cockpit, and Novrin Server Control from other devices)
# carries a certificate signed by Caddy's local root, for the LAN, Tailscale and VPN names, in place of
# Cockpit's own self-signed one. "novrin-server cockpit-cert" runs in a temporary root with a real
# openssl-made root and a stub systemctl; the units and the server.sh wiring are checked statically.
# Usage: bash tools/tests/test-server-cockpit-tls.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
SRV="${REPO}/desktop/shell/runtime/server"
BIN="${SRV}/bin/novrin-server"
SERVER_SH="${REPO}/desktop/image/build_files/server.sh"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1" 2>/dev/null; }

TROOT="${WORK}/root"
AUTH="${TROOT}/var/lib/caddy/.local/share/caddy/pki/authorities/local"
DIR="${TROOT}/etc/cockpit/ws-certs.d"; CERT="${DIR}/50-novrin-server.cert"; KEY="${DIR}/50-novrin-server.key"
mkdir -p "${WORK}/bin" "${AUTH}" "${TROOT}/var/lib/novrin-server"
printf '#!/bin/sh\necho "systemctl $*" >> "%s/calls"\n' "${WORK}" > "${WORK}/bin/systemctl"
chmod +x "${WORK}/bin/systemctl"
mkroot() {  # a self-signed CA as Caddy's root.crt/root.key
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj "/CN=$1" -days 3650 \
        -addext 'basicConstraints=critical,CA:TRUE' -addext 'keyUsage=critical,keyCertSign,cRLSign' \
        -keyout "${AUTH}/root.key" -out "${AUTH}/root.crt" 2>/dev/null
}
run() { rm -f "${WORK}/calls"; NOVRIN_SERVER_ROOT="${TROOT}" PATH="${WORK}/bin:${PATH}" bash "${BIN}" cockpit-cert > "${WORK}/out" 2>&1; }
restarts() { grep -c 'try-restart cockpit.service' "${WORK}/calls" 2>/dev/null || echo 0; }
san() { openssl x509 -in "${CERT}" -noout -ext subjectAltName 2>/dev/null | tail -n +2 | tr -d ' '; }
printf 'NOVRIN_SERVER_NAME=atlas.local\n' > "${TROOT}/var/lib/novrin-server/caddy.env"

r=0; run || r=1; [[ ! -e "${CERT}" && ! -e "${WORK}/calls" ]] || r=1
result "no root from Caddy yet: nothing made, nothing restarted" "${r}"

mkroot root1
r=0; run || { cat "${WORK}/out"; r=1; }
openssl verify -CAfile "${AUTH}/root.crt" "${CERT}" > /dev/null 2>&1 || r=1
[[ "$(restarts)" -eq 1 ]] || r=1
result "the certificate is signed by Caddy's root, and Cockpit restarts once" "${r}"

r=0
[[ "$(san)" == "DNS:atlas.local,DNS:localhost,IPAddress:127.0.0.1,IPAddress:0:0:0:0:0:0:0:1,IPAddress:10.66.0.1" ]] || { san; r=1; }
openssl verify -CAfile "${AUTH}/root.crt" -verify_hostname atlas.local "${CERT}" > /dev/null 2>&1 || r=1
openssl verify -CAfile "${AUTH}/root.crt" -verify_ip 10.66.0.1 "${CERT}" > /dev/null 2>&1 || r=1
openssl verify -CAfile "${AUTH}/root.crt" -verify_hostname evil.example "${CERT}" > /dev/null 2>&1 && r=1
result "it names the LAN name, localhost, 127.0.0.1, ::1 and the VPN's 10.66.0.1 (and nothing else)" "${r}"

r=0
openssl x509 -in "${CERT}" -noout -ext basicConstraints,extendedKeyUsage 2>/dev/null | grep -q 'CA:FALSE' || r=1
openssl x509 -in "${CERT}" -noout -ext extendedKeyUsage 2>/dev/null | grep -q 'TLS Web Server Authentication' || r=1
openssl x509 -in "${CERT}" -noout -checkend $((31 * 86400)) > /dev/null 2>&1 && r=1
openssl x509 -in "${CERT}" -noout -checkend $((29 * 86400)) > /dev/null 2>&1 || r=1
result "a server certificate (CA:FALSE, serverAuth) for 30 days" "${r}"

r=0
[[ "$(stat -c %a "${KEY}")" == 600 && "$(stat -c %a "${CERT}")" == 644 ]] || r=1
[[ "$(openssl pkey -in "${KEY}" -pubout 2>/dev/null)" == "$(openssl x509 -in "${CERT}" -noout -pubkey 2>/dev/null)" ]] || r=1
grep -q 'PRIVATE KEY' "${WORK}/out" && r=1
result "the key is 0600 and matches the certificate; no key is printed" "${r}"

r=0; before="$(sha256sum "${CERT}")"; run || r=1
[[ "$(sha256sum "${CERT}")" == "${before}" && "$(restarts)" -eq 0 ]] || r=1
result "run again with nothing due: the same certificate, no restart" "${r}"

r=0; printf 'NOVRIN_SERVER_TS_NAME=atlas.tail1234.ts.net\n' >> "${TROOT}/var/lib/novrin-server/caddy.env"; run || r=1
openssl verify -CAfile "${AUTH}/root.crt" -verify_hostname atlas.tail1234.ts.net "${CERT}" > /dev/null 2>&1 || r=1
[[ "$(restarts)" -eq 1 ]] || r=1
result "a new Tailscale name: a new certificate that names it" "${r}"

r=0; mkroot root2; run || r=1
openssl verify -CAfile "${AUTH}/root.crt" "${CERT}" > /dev/null 2>&1 || r=1
[[ "$(restarts)" -eq 1 ]] || r=1
result "a rotated root: a new certificate signed by the new root, and Cockpit restarts" "${r}"

r=0
# Due: replace the certificate with one from the same root and key that ends within a day.
openssl req -new -x509 -key "${KEY}" -CA "${AUTH}/root.crt" -CAkey "${AUTH}/root.key" -subj /CN=atlas.local -days 1 \
    -addext "subjectAltName=DNS:atlas.local" -out "${CERT}" 2>/dev/null
run || r=1
openssl x509 -in "${CERT}" -noout -checkend $((20 * 86400)) > /dev/null 2>&1 || r=1
[[ "$(restarts)" -eq 1 ]] || r=1
result "a certificate ending within 10 days is renewed" "${r}"

r=0
for bad in 'bad name;x' 'atlas.local DNS:evil.example'; do
    printf 'NOVRIN_SERVER_NAME=%s\n' "${bad}" > "${TROOT}/var/lib/novrin-server/caddy.env"; before="$(sha256sum "${CERT}")"
    run && r=1
    [[ "$(sha256sum "${CERT}")" == "${before}" ]] || r=1
done
result "an unusable server name (also one with a space in it) is refused and changes nothing" "${r}"

r=0
long="$(printf 'a%.0s' {1..70}).local"
printf 'NOVRIN_SERVER_NAME=%s\n' "${long}" > "${TROOT}/var/lib/novrin-server/caddy.env"
run || { cat "${WORK}/out"; r=1; }
openssl verify -CAfile "${AUTH}/root.crt" -verify_hostname "${long}" "${CERT}" > /dev/null 2>&1 || r=1
result "a name longer than a CN can hold (70 characters) still gets its certificate" "${r}"

r=0
# A write that fails (the certificate folder swapped for a symlink) leaves no new key in the temp folder.
mkdir -p "${WORK}/tmp" "${WORK}/elsewhere"; mv "${DIR}" "${WORK}/certs.real"; ln -s "${WORK}/elsewhere" "${DIR}"
printf 'NOVRIN_SERVER_NAME=other.local\n' > "${TROOT}/var/lib/novrin-server/caddy.env"
rm -f "${WORK}/calls"; NOVRIN_SERVER_ROOT="${TROOT}" TMPDIR="${WORK}/tmp" PATH="${WORK}/bin:${PATH}" bash "${BIN}" cockpit-cert > "${WORK}/out" 2>&1 && r=1
[[ -z "$(find "${WORK}/tmp" -mindepth 1 -print -quit)" ]] || { find "${WORK}/tmp"; r=1; }
grep -q 'try-restart' "${WORK}/calls" 2>/dev/null && r=1
rm "${DIR}"; mv "${WORK}/certs.real" "${DIR}"
result "a failed write leaves no key behind and restarts nothing" "${r}"

r=0
U="${SRV}/systemd/novrin-cockpit-cert"
has "${U}.service" 'ExecStart=/usr/bin/novrin-server cockpit-cert' || r=1
has "${U}.service" 'Type=oneshot' || r=1
has "${U}.service" 'StartLimitBurst=5' || r=1
has "${U}.timer" 'Unit=novrin-cockpit-cert.service' || r=1
has "${U}.timer" 'OnBootSec=2min' || r=1
has "${U}.timer" 'WantedBy=timers.target' || r=1
has "${SRV}/systemd/novrin-ca-trust.service" 'ExecStartPost=/usr/bin/systemctl --no-block start novrin-cockpit-cert.service' || r=1
grep -q '^systemctl enable .*novrin-cockpit-cert\.timer' "${SERVER_SH}" || r=1
[[ "$(grep -c 'systemctl --no-block start novrin-cockpit-cert.service' "${BIN}")" -eq 2 ]] || r=1  # remote on and off
grep -qF 'for unit in novrin-cockpit-cert.service novrin-cockpit-cert.timer; do  # R44-40' "${REPO}/desktop/image/build_files/build.sh" || r=1
result "the service, its boot and daily timer, the run after a new root, enabled in server.sh, absent in Normal" "${r}"

r=0
# Cockpit keeps serving 9090 itself: no Caddy site or socket drop-in takes the port.
grep -rqE ':9090\b' "${SRV}/caddy" && r=1
[[ -e "${SRV}/systemd/cockpit-novrin-server.conf" ]] && r=1
result "Cockpit still serves 9090 itself (no Caddy site, no socket drop-in)" "${r}"

echo "cockpit-tls: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
