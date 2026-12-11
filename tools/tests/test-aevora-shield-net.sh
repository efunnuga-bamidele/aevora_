#!/usr/bin/env bash
# Acceptance cases for aevora-shield-net (Aevora Shield: firewall, encrypted DNS, USB protection,
# score) and its NetworkManager dispatcher, with stand-ins for the system tools they call.
# Usage: bash tools/tests/test-aevora-shield-net.sh [path-to-aevora-shield-net] [path-to-dispatcher]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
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
    "-g "*" connection show "*) [[ -f "${STATE}/nm-conn-$5" ]] || exit 10
        sed -n "s/^$2://p" "${STATE}/nm-conn-$5" ;;
    "connection modify "*) exit 0 ;;
esac
BODY
fake resolvectl <<'BODY'
case "$1" in
    dnsovertls) cat "${STATE}/dot" 2>/dev/null ;;
    dns) echo "Global: 9.9.9.9#dns.quad9.net" ;;
    domain) cat "${STATE}/domains" 2>/dev/null ;;
esac
BODY
fake systemctl <<'BODY'
case "$1" in
    is-active) cat "${STATE}/active-$2" 2>/dev/null || echo inactive ;;
    is-enabled) cat "${STATE}/enabled-$2" 2>/dev/null || echo disabled ;;
esac
exit 0
BODY
fake usbguard <<'BODY'
case "$1" in
    list-devices) cat "${STATE}/blocked" 2>/dev/null ;;
    allow-device) exit 0 ;;
    *) cat "${STATE}/policy" ;;
esac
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
: > "${LOG}"; dispatch u-wpa up
[[ "$(grep -c '^nmcli -g ' "${LOG}")" -eq 3 ]] && ! grep -E '^nmcli ' "${LOG}" | grep -vqE '^nmcli -g [^ ,]+ connection show u-wpa$'
result "dispatcher reads one property per nmcli -g call, never the full terse output" $?

# --- DNS --------------------------------------------------------------------------------------
mkdir -p "${R}/usr/lib/systemd/resolved.conf.d"
cp "${RUNTIME}/systemd/aevora-dns.resolved.conf" "${R}/usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf"
[[ "$(run dns status | grep '^mode=')" == mode=opportunistic ]]
result "dns status reads the image default as opportunistic" $?
: > "${LOG}"
run dns strict; rc=$?
DROPIN="${R}/etc/systemd/resolved.conf.d/60-aevora-dns.conf"
[[ ${rc} -eq 0 ]] && grep -qx '\[Resolve\]' "${DROPIN}" && grep -qx 'Domains=~.' "${DROPIN}" \
    && grep -qx 'DNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net' "${DROPIN}" \
    && grep -qx 'DNSOverTLS=yes' "${DROPIN}" && grep -qx 'DNSSEC=allow-downgrade' "${DROPIN}" \
    && [[ "$(grep -c '^DNSOverTLS=' "${DROPIN}")" -eq 1 ]] && grep -qx 'systemctl restart systemd-resolved.service' "${LOG}"
result "dns strict writes Quad9 over TLS (always) and restarts resolved" $?
[[ "$(run dns status | grep '^mode=')" == mode=strict ]]; result "dns status reads strict from /etc" $?
run dns opportunistic
grep -qx 'DNSOverTLS=opportunistic' "${DROPIN}" && grep -qx 'Domains=~.' "${DROPIN}" \
    && grep -qx 'Domains=~.' "${RUNTIME}/systemd/aevora-dns.resolved.conf"
result "dns opportunistic and the image default route every lookup without its own domain (~.) to Quad9" $?
run dns off
grep -qx 'DNSOverTLS=no' "${DROPIN}" && ! grep -q '^DNS=' "${DROPIN}"
result "dns off leaves the network's own DNS, unencrypted" $?
[[ -z "$(find "${R}/etc/systemd/resolved.conf.d" -name '.*')" ]]; result "no temporary files are left behind" $?

# --- USB --------------------------------------------------------------------------------------
HUB='allow id 1d6b:0002 serial "0000:00:14.0" name "xHCI Host Controller" hash "h1" with-interface 09:00:00 with-connect-type ""'
KBD='allow id 046d:c52b serial "" name "USB Receiver" hash "h2" parent-hash "h1" with-interface { 03:01:01 03:01:02 03:00:00 } with-connect-type "hotplug"'
HID='allow with-interface one-of { 03:*:* }'
printf '%s\n%s\n' "${HUB}" "${KBD}" > "${STATE}/policy"
: > "${LOG}"
run usb on; rc=$?
[[ ${rc} -eq 0 && "$(stat -c %a "${R}/etc/usbguard/rules.conf")" == 600 ]] \
    && diff -q <(printf '%s\n' "${HID}"; cat "${STATE}/policy") "${R}/etc/usbguard/rules.conf" >/dev/null
result "usb on writes an allow-every-HID-device rule, then the generated policy, mode 0600" $?
grep -qx 'usbguard generate-policy --no-ports-sn' "${LOG}"
result "usb on does not pin devices without a serial number to their port (--no-ports-sn)" $?
grep -qx 'systemctl enable usbguard.service' "${LOG}" && grep -qx 'systemctl restart usbguard.service' "${LOG}"
result "usb on enables usbguard and restarts it" $?
printf '%s\n' "${HUB}" > "${STATE}/policy"; : > "${LOG}"
run usb on; rc=$?
[[ ${rc} -eq 0 && "$(head -n 1 "${R}/etc/usbguard/rules.conf")" == "${HID}" ]] \
    && ! grep -q 'USB Receiver' "${R}/etc/usbguard/rules.conf" && grep -qx 'systemctl restart usbguard.service' "${LOG}"
result "a second usb on reloads new rules, and keyboards stay allowed when the policy lists none" $?
: > "${LOG}"; run usb off
grep -qx 'systemctl disable --now usbguard.service' "${LOG}"; result "usb off disables usbguard" $?

# usb blocked / allow: recorded "usbguard list-devices --blocked" output ("<id>: <rule>").
cat > "${STATE}/blocked" <<'EOF'
7: block id 0781:5581 serial "4C530001" name "Ultra USB 3.0" hash "h7" parent-hash "h1" via-port "2-1" with-interface 08:06:50 with-connect-type "hotplug"
12: block id 1a86:7523 serial "" name "USB2.0-Serial" hash "h12" parent-hash "h1" via-port "1-3" with-interface { ff:01:02 } with-connect-type "hotplug"
EOF
: > "${LOG}"
out="$(bash "${SCRIPT}" usb blocked)"; rc=$?
[[ ${rc} -eq 0 ]] && diff -q <(printf '7\t0781:5581\tUltra USB 3.0\tyes\t2-1\n12\t1a86:7523\tUSB2.0-Serial\tno\t1-3\n') <(printf '%s\n' "${out}") >/dev/null \
    && grep -qx 'usbguard list-devices --blocked' "${LOG}" && ! grep -q '^pkexec' "${LOG}"
result "usb blocked lists id, vendor:product, name, serial present and port, without pkexec" $?
: > "${LOG}"; run usb allow 12; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'usbguard allow-device -p 12' "${LOG}"
result "usb allow <blocked id> allows it for good (allow-device -p)" $?
all=0
for id in 'x7' '7;x' '-1' '7 ' '' '1e3'; do
    : > "${LOG}"; run usb allow "${id}" >/dev/null 2>&1; rc=$?
    if [[ ${rc} -eq 0 ]] || grep -q '^usbguard' "${LOG}"; then echo "  '${id}' accepted (exit ${rc})"; all=1; fi
done
result "usb allow rejects a non-numeric id before asking usbguard anything" ${all}
: > "${LOG}"; run usb allow 9 >/dev/null 2>&1; rc=$?
[[ ${rc} -eq 1 ]] && ! grep -q 'allow-device' "${LOG}"
result "usb allow refuses a device that is not blocked" $?
: > "${LOG}"; bash "${SCRIPT}" usb allow 12; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'pkexec /usr/libexec/aevora-shield-net usb allow 12' "${LOG}" && ! grep -q 'allow-device' "${LOG}"
result "a normal user's usb allow goes through pkexec" $?

# --- score ------------------------------------------------------------------------------------
mkdir -p "${R}/usr/lib/sysctl.d"
cp "${RUNTIME}/systemd/aevora-hardening.sysctl.conf" "${R}/usr/lib/sysctl.d/60-aevora-hardening.conf"
while IFS='=' read -r key value; do
    key="${key//[[:space:]]/}"; value="${value//[[:space:]]/}"
    [[ -z "${key}" || "${key}" == \#* ]] && continue
    mkdir -p "$(dirname "${R}/proc/sys/${key//.//}")"; echo "${value}" > "${R}/proc/sys/${key//.//}"
done < "${R}/usr/lib/sysctl.d/60-aevora-hardening.conf"
echo running > "${STATE}/fw-state"; echo aevora-home > "${STATE}/fw-default"; echo 'Global: yes' > "${STATE}/dot"
echo 'Global: ~.' > "${STATE}/domains"
echo active > "${STATE}/active-usbguard.service"; echo Enforcing > "${STATE}/selinux"
echo 'SecureBoot enabled' > "${STATE}/sb"; echo enabled > "${STATE}/enabled-uupd.timer"
out="$(run score)"
[[ "$(grep -c '=yes$' <<< "${out}")" -eq 7 ]] && grep -qx 'firewall_mode=home' <<< "${out}" && grep -qx 'score=100' <<< "${out}"
result "score is 100 when every check passes (strict DNS: 15)" $?
echo 'Global: opportunistic' > "${STATE}/dot"
out="$(run score)"
grep -qx 'dns_encrypted=yes' <<< "${out}" && grep -qx 'score=95' <<< "${out}"
result "opportunistic DNS with Domains=~. scores 10 of 15" $?
: > "${STATE}/domains"
out="$(run score)"
grep -qx 'dns_encrypted=no' <<< "${out}" && grep -qx 'score=85' <<< "${out}"
result "opportunistic DNS without Domains=~. scores nothing" $?
echo 'Global: yes' > "${STATE}/dot"; echo 'Global: ~.' > "${STATE}/domains"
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

# --- firewall zones ---------------------------------------------------------------------------
python3 - "${RUNTIME}/firewalld" <<'PY'
import sys, xml.etree.ElementTree as ET
home = ET.parse(f"{sys.argv[1]}/aevora-home.xml").getroot()
pub = ET.parse(f"{sys.argv[1]}/aevora-public.xml").getroot()
ports = lambda z: {(p.get("port"), p.get("protocol")) for p in z.findall("port")}
services = lambda z: {s.get("name") for s in z.findall("service")}
ok = ({("1025-65535", "tcp"), ("1025-65535", "udp")} <= ports(home)
      and {"ssh", "dhcpv6-client", "mdns", "kdeconnect"} <= services(home)
      and not ports(pub) and services(pub) == {"dhcpv6-client"} and pub.get("target") == "DROP")
sys.exit(0 if ok else 1)
PY
result "aevora-home opens what FedoraWorkstation did (1025-65535 tcp/udp, ssh); aevora-public stays strict" $?
grep -q 'for port in 1025-65535/tcp 1025-65535/udp; do' "${BUILD}" && grep -qF "query-port=\"\${port}\"" "${BUILD}" \
    && grep -q 'for svc in dhcpv6-client ssh mdns kdeconnect; do' "${BUILD}" \
    && grep -q 'zone=aevora-public --list-ports' "${BUILD}" && grep -qF "grep -qx 'Domains=~.' /usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf" "${BUILD}"
result "build.sh asserts the home zone's ports and ssh, no public ports, and Domains=~." $?

# --- polkit rule ------------------------------------------------------------------------------
node - "${RUNTIME}/polkit/49-aevora-shield-net.rules" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
let rule;
const polkit = { addRule: f => { rule = f; }, Result: { YES: "yes", AUTH_ADMIN_KEEP: "auth_admin_keep" } };
new Function("polkit", src)(polkit);
const admin = { local: true, active: true, isInGroup: g => g === "wheel" };
const ask = (cmd, subject = admin, id = "org.aevora.shield-net.manage") =>
    rule({ id, lookup: k => (k === "command_line" ? cmd : undefined) }, subject);
const X = "/usr/libexec/aevora-shield-net ";
const want = [
    ["firewall mode public", "yes"], ["firewall open-wifi on", "yes"], ["dns strict", "yes"],
    ["dns opportunistic", "yes"], ["usb on", "yes"],
    ["firewall mode home", "auth_admin_keep"], ["firewall open-wifi off", "auth_admin_keep"],
    ["dns off", "auth_admin_keep"], ["usb off", "auth_admin_keep"],
    ["usb allow 7", "auth_admin_keep"], ["usb allow 123", "auth_admin_keep"],
    ["usb on now", undefined], ["firewall status", undefined], ["dns strict; usb off", undefined],
    ["usb allow 7;x", undefined], ["usb allow -1", undefined], ["usb allow ", undefined],
    ["usb allow x", undefined], ["usb allow 7 8", undefined], ["usb blocked", undefined],
];
const bad = want.filter(([c, r]) => ask(X + c) !== r);
if (ask("/usr/bin/evil usb on") !== undefined) bad.push(["another program", "-"]);
if (ask(X + "usb on", { ...admin, active: false }) !== undefined) bad.push(["inactive session", "-"]);
if (ask(X + "usb on", admin, "org.other") !== undefined) bad.push(["another action", "-"]);
bad.forEach(([c, r]) => console.log(`    ${c}: ${ask(X + c)}, want ${r}`));
process.exit(bad.length ? 1 : 0);
JS
result "polkit: no password only to strengthen; weakening asks for the admin password" $?

# --- unknown commands -------------------------------------------------------------------------
all2=0
for args in "" "bogus" "firewall" "firewall mode" "firewall mode office" "firewall apps on" "dns loud" \
            "usb maybe" "usb on now" "usb blocked now" "usb allow" "usb allow 7 8" "score now" "dns status extra"; do
    # shellcheck disable=SC2086  # word splitting of the case is intended
    run ${args} >/dev/null 2>&1; [[ $? -eq 2 ]] || { echo "  '${args}' did not exit 2"; all2=1; }
done
result "unknown commands and arguments exit 2" ${all2}

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
