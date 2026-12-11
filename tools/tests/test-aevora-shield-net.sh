#!/usr/bin/env bash
# Acceptance cases for aevora-shield-net (Aevora Shield: firewall, encrypted DNS, USB protection,
# score) and its NetworkManager dispatcher, with stand-ins for the system tools they call.
# Usage: bash tools/tests/test-aevora-shield-net.sh [path-to-aevora-shield-net] [path-to-dispatcher]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
SCRIPT="${1:-${RUNTIME}/libexec/aevora-shield-net}"
DISPATCHER="${2:-${RUNTIME}/networkmanager/60-aevora-open-wifi}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/root" "${WORK}/state"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
# Stand-in state lives in ${STATE}/<name>; a missing file means the tool prints nothing.
fake firewall-cmd <<'BODY'
case "$1" in
    --state) cat "${STATE}/fw-state" 2>/dev/null; [[ -s "${STATE}/fw-state" ]] ;;
    --get-default-zone) cat "${STATE}/fw-default" 2>/dev/null ;;
    --get-active-zones) cat "${STATE}/fw-active" 2>/dev/null ;;
    --set-default-zone=*) printf '%s\n' "${1#*=}" > "${STATE}/fw-default" ;;
esac
BODY
fake nmcli <<'BODY'
case "$*" in
    "-t -f UUID,TYPE connection show --active") cat "${STATE}/nm-active" 2>/dev/null ;;
    "-t connection show "*) cat "${STATE}/nm-conn-$4" 2>/dev/null ;;
    "connection modify "*) exit 0 ;;
esac
BODY
fake resolvectl <<'BODY'
case "$1" in dnsovertls) cat "${STATE}/dot" 2>/dev/null ;; dns) echo "Global: 9.9.9.9#dns.quad9.net" ;; esac
BODY
fake systemctl <<'BODY'
case "$1" in
    is-active) cat "${STATE}/active-$2" 2>/dev/null || echo inactive ;;
    is-enabled) cat "${STATE}/enabled-$2" 2>/dev/null || echo disabled ;;
esac
exit 0
BODY
fake usbguard <<'BODY'
cat "${STATE}/policy"
BODY
fake getenforce <<'BODY'
cat "${STATE}/selinux" 2>/dev/null
BODY
fake mokutil <<'BODY'
cat "${STATE}/sb" 2>/dev/null
BODY
fake bootctl <<< 'exit 1'
fake pkexec <<< 'exit 0'
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" STATE="${WORK}/state"
R="${WORK}/root"
run() { AEVORA_SHIELD_NET_TEST_ROOT="${R}" bash "${SCRIPT}" "$@"; }

# --- firewall status --------------------------------------------------------------------------
echo running > "${STATE}/fw-state"; echo aevora-home > "${STATE}/fw-default"
printf 'aevora-home (default)\n  interfaces: wlp2s0\ntrusted\n  interfaces: waydroid0 tailscale0\n' > "${STATE}/fw-active"
out="$(run firewall status)"
grep -qx 'running=yes' <<< "${out}" && grep -qx 'default_zone=aevora-home' <<< "${out}" \
    && grep -qx 'active_zones=aevora-home,trusted' <<< "${out}" && grep -qx 'mode=home' <<< "${out}" \
    && grep -qx 'open_wifi=on' <<< "${out}"
result "firewall status reads running, default zone, active zones, mode and open Wi-Fi" $?
: > "${STATE}/fw-state"; echo FedoraWorkstation > "${STATE}/fw-default"
out="$(run firewall status)"
grep -qx 'running=no' <<< "${out}" && grep -qx 'mode=custom' <<< "${out}"
result "firewall status: stopped, and a non-Aevora default zone reads as custom" $?

# --- firewall mode ----------------------------------------------------------------------------
echo running > "${STATE}/fw-state"; echo aevora-home > "${STATE}/fw-default"
printf 'u-wifi:802-11-wireless\nu-eth:802-3-ethernet\nu-wd:bridge\nu-lo:loopback\nu-vpn:wireguard\n' > "${STATE}/nm-active"
: > "${LOG}"
run firewall mode public; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'firewall-cmd --set-default-zone=aevora-public' "${LOG}" \
    && grep -qx 'nmcli connection modify u-wifi connection.zone aevora-public' "${LOG}" \
    && grep -qx 'nmcli connection modify u-eth connection.zone aevora-public' "${LOG}"
result "mode public switches the default zone and the Wi-Fi and wired connections' zones" $?
! grep -qE 'connection modify u-(wd|lo|vpn) ' "${LOG}"
result "mode public leaves bridges (Waydroid), loopback and VPN connections alone" $?
[[ "$(run firewall status | grep '^mode=')" == mode=public ]]
result "status reports public after the switch" $?
: > "${LOG}"
run firewall mode home && grep -qx 'firewall-cmd --set-default-zone=aevora-home' "${LOG}" \
    && grep -qx 'nmcli connection modify u-wifi connection.zone aevora-home' "${LOG}"
result "mode home switches both back to aevora-home" $?
: > "${LOG}"
bash "${SCRIPT}" firewall mode public; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'pkexec /usr/libexec/aevora-shield-net firewall mode public' "${LOG}" \
    && ! grep -q '^firewall-cmd --set-default-zone' "${LOG}"
result "a normal user's mode change goes through pkexec, not straight to firewall-cmd" $?

# --- open Wi-Fi dispatcher --------------------------------------------------------------------
dispatch() { AEVORA_SHIELD_NET_TEST_ROOT="${R}" CONNECTION_UUID="$1" bash "${DISPATCHER}" wlp2s0 "$2"; }
printf 'connection.id:Cafe\nconnection.type:802-11-wireless\nconnection.zone:\n' > "${STATE}/nm-conn-u-open"
printf 'connection.id:Home\nconnection.type:802-11-wireless\nconnection.zone:\n802-11-wireless-security.key-mgmt:wpa-psk\n' > "${STATE}/nm-conn-u-wpa"
printf 'connection.id:Cafe2\nconnection.type:802-11-wireless\nconnection.zone:aevora-home\n' > "${STATE}/nm-conn-u-chosen"
: > "${LOG}"; dispatch u-open up
grep -qx 'nmcli connection modify u-open connection.zone aevora-public' "${LOG}"
result "dispatcher puts an open Wi-Fi network in aevora-public" $?
: > "${LOG}"; dispatch u-wpa up
! grep -q 'connection modify' "${LOG}"; result "dispatcher leaves a WPA network alone" $?
: > "${LOG}"; dispatch u-chosen up
! grep -q 'connection modify' "${LOG}"; result "dispatcher keeps a zone already chosen for an open network" $?
: > "${LOG}"; dispatch u-open down
! grep -q 'connection modify' "${LOG}"; result "dispatcher ignores events other than up" $?
run firewall open-wifi off; : > "${LOG}"; dispatch u-open up
! grep -q 'connection modify' "${LOG}" && [[ "$(run firewall status | grep '^open_wifi=')" == open_wifi=off ]]
result "open-wifi off stops the dispatcher and shows in status" $?
run firewall open-wifi on; : > "${LOG}"; dispatch u-open up
grep -q 'connection modify u-open' "${LOG}"; result "open-wifi on turns it back on" $?

# --- DNS --------------------------------------------------------------------------------------
mkdir -p "${R}/usr/lib/systemd/resolved.conf.d"
cp "${RUNTIME}/systemd/aevora-dns.resolved.conf" "${R}/usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf"
[[ "$(run dns status | grep '^mode=')" == mode=opportunistic ]]
result "dns status reads the image default as opportunistic" $?
: > "${LOG}"
run dns strict; rc=$?
DROPIN="${R}/etc/systemd/resolved.conf.d/60-aevora-dns.conf"
[[ ${rc} -eq 0 ]] && grep -qx '\[Resolve\]' "${DROPIN}" \
    && grep -qx 'DNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net' "${DROPIN}" \
    && grep -qx 'DNSOverTLS=yes' "${DROPIN}" && grep -qx 'DNSSEC=allow-downgrade' "${DROPIN}" \
    && [[ "$(grep -c '^DNSOverTLS=' "${DROPIN}")" -eq 1 ]] && grep -qx 'systemctl restart systemd-resolved.service' "${LOG}"
result "dns strict writes Quad9 over TLS (always) and restarts resolved" $?
[[ "$(run dns status | grep '^mode=')" == mode=strict ]]; result "dns status reads strict from /etc" $?
run dns off
grep -qx 'DNSOverTLS=no' "${DROPIN}" && ! grep -q '^DNS=' "${DROPIN}"
result "dns off leaves the network's own DNS, unencrypted" $?
[[ -z "$(find "${R}/etc/systemd/resolved.conf.d" -name '.*')" ]]; result "no temporary files are left behind" $?

# --- USB --------------------------------------------------------------------------------------
mkdir -p "${R}/sys/bus/usb/devices/1-1:1.0" "${R}/sys/bus/usb/devices/usb1"
echo 03 > "${R}/sys/bus/usb/devices/1-1:1.0/bInterfaceClass"
HUB='allow id 1d6b:0002 serial "0000:00:14.0" name "xHCI Host Controller" hash "h1" with-interface 09:00:00 with-connect-type ""'
KBD='allow id 046d:c52b serial "" name "USB Receiver" hash "h2" parent-hash "h1" with-interface { 03:01:01 03:01:02 03:00:00 } with-connect-type "hotplug"'
printf '%s\n' "${HUB}" > "${STATE}/policy"
: > "${LOG}"
run usb on 2>/dev/null; rc=$?
[[ ${rc} -eq 1 && ! -e "${R}/etc/usbguard/rules.conf" ]] && ! grep -q 'systemctl enable' "${LOG}"
result "usb on refuses when the policy has no HID rule while a keyboard is plugged in" $?
printf '%s\n%s\n' "${HUB}" "${KBD}" > "${STATE}/policy"
: > "${LOG}"
run usb on; rc=$?
[[ ${rc} -eq 0 && "$(stat -c %a "${R}/etc/usbguard/rules.conf")" == 600 ]] \
    && diff -q "${STATE}/policy" "${R}/etc/usbguard/rules.conf" >/dev/null \
    && grep -qx 'systemctl enable --now usbguard.service' "${LOG}"
result "usb on writes the generated policy with mode 0600, then enables usbguard" $?
rm -rf "${R}/sys/bus/usb/devices/1-1:1.0" "${R}/etc/usbguard"; printf '%s\n' "${HUB}" > "${STATE}/policy"
run usb on; [[ $? -eq 0 && -s "${R}/etc/usbguard/rules.conf" ]]
result "usb on with no HID device plugged in is allowed" $?
: > "${LOG}"; run usb off
grep -qx 'systemctl disable --now usbguard.service' "${LOG}"; result "usb off disables usbguard" $?

# --- score ------------------------------------------------------------------------------------
mkdir -p "${R}/usr/lib/sysctl.d"
cp "${RUNTIME}/systemd/aevora-hardening.sysctl.conf" "${R}/usr/lib/sysctl.d/60-aevora-hardening.conf"
while IFS='=' read -r key value; do
    key="${key//[[:space:]]/}"; value="${value//[[:space:]]/}"
    [[ -z "${key}" || "${key}" == \#* ]] && continue
    mkdir -p "$(dirname "${R}/proc/sys/${key//.//}")"; echo "${value}" > "${R}/proc/sys/${key//.//}"
done < "${R}/usr/lib/sysctl.d/60-aevora-hardening.conf"
echo running > "${STATE}/fw-state"; echo aevora-home > "${STATE}/fw-default"; echo 'Global: opportunistic' > "${STATE}/dot"
echo active > "${STATE}/active-usbguard.service"; echo Enforcing > "${STATE}/selinux"
echo 'SecureBoot enabled' > "${STATE}/sb"; echo enabled > "${STATE}/enabled-uupd.timer"
out="$(run score)"
[[ "$(grep -c '=yes$' <<< "${out}")" -eq 7 ]] && grep -qx 'firewall_mode=home' <<< "${out}" && grep -qx 'score=100' <<< "${out}"
result "score is 100 when every check passes" $?
echo 1 > "${R}/proc/sys/kernel/kptr_restrict"; rm "${STATE}/active-usbguard.service"; echo 'SecureBoot disabled' > "${STATE}/sb"
out="$(run score)"
grep -qx 'hardening=no' <<< "${out}" && grep -qx 'usbguard=no' <<< "${out}" && grep -qx 'secure_boot=no' <<< "${out}" \
    && grep -qx 'score=65' <<< "${out}"
result "score drops hardening (15), USBGuard (10) and Secure Boot (10): 65" $?
: > "${STATE}/fw-state"; : > "${STATE}/fw-default"; echo 'Global: no' > "${STATE}/dot"; echo Permissive > "${STATE}/selinux"
rm "${STATE}/sb" "${STATE}/enabled-uupd.timer"
out="$(run score)"
grep -qx 'firewall_mode=unknown' <<< "${out}" && grep -qx 'secure_boot=unknown' <<< "${out}" && grep -qx 'score=0' <<< "${out}"
result "score is 0 when nothing passes" $?

# --- unknown commands -------------------------------------------------------------------------
all2=0
for args in "" "bogus" "firewall" "firewall mode" "firewall mode office" "firewall apps on" "dns loud" \
            "usb maybe" "usb on now" "score now" "dns status extra"; do
    # shellcheck disable=SC2086  # word splitting of the case is intended
    run ${args} >/dev/null 2>&1; [[ $? -eq 2 ]] || { echo "  '${args}' did not exit 2"; all2=1; }
done
result "unknown commands and arguments exit 2" ${all2}

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
