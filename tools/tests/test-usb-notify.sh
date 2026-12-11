#!/usr/bin/env bash
# Acceptance cases for aevora-usb-notify (a notification with Allow / Keep blocked when USBGuard
# blocks a newly plugged-in device), fed recorded "usbguard watch" output through a stand-in, and
# for its user unit and build.sh lines.
# Usage: bash tools/tests/test-usb-notify.sh [path-to-aevora-usb-notify]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
SCRIPT="${1:-${RUNTIME}/libexec/aevora-usb-notify}"
UNIT="${RUNTIME}/systemd/aevora-usb-notify.service"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/state"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
fake systemctl <<'BODY'
[[ -e "${STATE}/active" ]]
BODY
fake usbguard <<'BODY'
[[ "$1" == watch ]] && cat "${STATE}/watch"
BODY
fake notify-send <<'BODY'
cat "${STATE}/choice" 2>/dev/null
BODY
fake pkexec <<< 'exit 0'
fake sleep <<< 'exit 0'
export PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" STATE="${WORK}/state" AEVORA_USB_NOTIFY_ONCE=1 AEVORA_USB_NOTIFY_WAIT=0
run() { : > "${LOG}"; timeout 10 bash "${SCRIPT}"; }

# Recorded "usbguard watch" (usbguard 1.1.x format): a keyboard plugged in and allowed by the
# rules, a USB stick blocked, then the person allowing it from the command line.
ALLOWED_INSERT='[IPC] Connected
[device] PresenceChanged: id=21
 event=Insert
 target=block
 device_rule=block id 046d:c52b serial "" name "USB Receiver" hash "h2" parent-hash "h1" via-port "1-2" with-interface { 03:01:01 } with-connect-type "hotplug"
[device] PolicyApplied: id=21
 target_new=allow
 device_rule=allow id 046d:c52b serial "" name "USB Receiver" hash "h2" parent-hash "h1" via-port "1-2" with-interface { 03:01:01 } with-connect-type "hotplug"
 rule_id=1'
BLOCKED_INSERT='[device] PresenceChanged: id=22
 event=Insert
 target=block
 device_rule=block id 0781:5581 serial "4C530001" name "Ultra USB 3.0" hash "h7" parent-hash "h1" via-port "2-1" with-interface 08:06:50 with-connect-type "hotplug"
[device] PolicyApplied: id=22
 target_new=block
 device_rule=block id 0781:5581 serial "4C530001" name "Ultra USB 3.0" hash "h7" parent-hash "h1" via-port "2-1" with-interface 08:06:50 with-connect-type "hotplug"
 rule_id=4294967294'
ALLOWED_BY_HAND='[device] PolicyChanged: id=22
 target_old=block
 target_new=allow
 device_rule=allow id 0781:5581 serial "4C530001" name "Ultra USB 3.0" hash "h7" parent-hash "h1" via-port "2-1" with-interface 08:06:50 with-connect-type "hotplug"
 rule_id=5
[device] PresenceChanged: id=22
 event=Remove
 target=allow
 device_rule=allow id 0781:5581 serial "4C530001" name "Ultra USB 3.0" hash "h7" parent-hash "h1" via-port "2-1" with-interface 08:06:50 with-connect-type "hotplug"'

touch "${STATE}/active"
printf '%s\n%s\n%s\n' "${ALLOWED_INSERT}" "${BLOCKED_INSERT}" "${ALLOWED_BY_HAND}" > "${STATE}/watch"
echo keep > "${STATE}/choice"
run; rc=$?
[[ ${rc} -eq 0 && "$(grep -c '^notify-send ' "${LOG}")" -eq 1 ]] \
    && grep -qF 'USB device blocked Ultra USB 3.0 was blocked by Aevora Shield.' "${LOG}" \
    && grep -qF -- '--action=allow=Allow --action=keep=Keep blocked' "${LOG}"
result "a blocked device: one notification naming it, with Allow and Keep blocked" $?
! grep -q '^pkexec' "${LOG}"; result "Keep blocked runs nothing" $?

echo allow > "${STATE}/choice"; run
grep -qx 'pkexec /usr/libexec/aevora-shield-net usb allow 22' "${LOG}"
result "Allow runs pkexec aevora-shield-net usb allow <id>" $?

printf '%s\n%s\n' "${ALLOWED_INSERT}" "${ALLOWED_BY_HAND}" > "${STATE}/watch"; run
! grep -q '^notify-send' "${LOG}"; result "allowed devices, insert events and a person's own allow notify nothing" $?

printf '[device] PolicyApplied: id=23\n target_new=block\n device_rule=block id 1234:5678 serial "" name "<b>x</b>&" hash "h"\n rule_id=4294967294\n' > "${STATE}/watch"
echo keep > "${STATE}/choice"; run
grep -qF 'USB device blocked bx/b was blocked by Aevora Shield.' "${LOG}"
result "markup characters in a device name are dropped" $?

rm "${STATE}/active"; run; rc=$?
[[ ${rc} -eq 0 ]] && ! grep -q '^usbguard' "${LOG}" && ! grep -q '^notify-send' "${LOG}" && grep -q '^sleep ' "${LOG}"
result "usbguard not running: no watch, no notification, a quiet wait" $?

grep -qx 'Restart=on-failure' "${UNIT}" && grep -qE '^RestartSec=[1-9][0-9]*$' "${UNIT}" \
    && grep -qx 'ExecStart=/usr/libexec/aevora/aevora-usb-notify' "${UNIT}" && grep -qx 'WantedBy=plasma-workspace.target' "${UNIT}" \
    && grep -qx 'ConditionUser=!plasma-setup' "${UNIT}"
result "user unit: restarts only on failure, after a pause, in the Plasma session" $?
grep -qF "put_exec \"\${RUNTIME}/libexec/aevora-usb-notify\" /usr/libexec/aevora/aevora-usb-notify" "${BUILD}" \
    && grep -qx 'systemctl --global enable aevora-usb-notify.service' "${BUILD}" \
    && grep -q 'plasma-workspace.target.wants/aevora-usb-notify.service' "${BUILD}"
result "build.sh installs the notifier and enables it for everyone" $?
grep -qx 'Devices=list,listen' "${RUNTIME}/usbguard/IPCAccessControl-wheel" \
    && ! grep -qE 'modify|Policy|Parameters' "${RUNTIME}/usbguard/IPCAccessControl-wheel" \
    && grep -qF '/etc/usbguard/IPCAccessControl.d/:wheel' "${BUILD}" \
    && grep -qF "s|^IPCAllowedGroups=.*|IPCAllowedGroups=|" "${BUILD}" && grep -qF "! grep -qE '^IPCAllowedGroups=.*[^[:space:]]'" "${BUILD}"
result "wheel may list and watch USB devices but not change them (IPC access control file)" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
