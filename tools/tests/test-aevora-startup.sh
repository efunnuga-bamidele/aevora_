#!/usr/bin/env bash
# Acceptance cases for aevora-startup (Task Manager's Startup apps page), in a temporary
# XDG_CONFIG_HOME and XDG_CONFIG_DIRS with a stand-in systemctl.
# Usage: bash tools/tests/test-aevora-startup.sh [path-to-aevora-startup]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-startup}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
U="${WORK}/config"; SYS="${WORK}/xdg"; SYS2="${WORK}/xdg2"
mkdir -p "${WORK}/bin" "${U}/autostart" "${U}/systemd/user" "${SYS}/autostart" "${SYS2}/autostart" "${WORK}/home"
LOG="${WORK}/calls.log"; : > "${LOG}"
# systemctl: logs its arguments; is-enabled reads the state from $FAKEROOT/state-<unit>.
cat > "${WORK}/bin/systemctl" <<'BODY'
#!/usr/bin/bash
echo "systemctl $*" >> "${CALLS}"
if [[ "$1 $2" == "--user is-enabled" ]]; then cat "${FAKEROOT}/state-$3" 2>/dev/null || echo disabled; fi
exit 0
BODY
chmod +x "${WORK}/bin/systemctl"
export PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" XDG_CONFIG_HOME="${U}" \
    XDG_CONFIG_DIRS="${SYS}:${SYS2}" CALLS="${LOG}" FAKEROOT="${WORK}"
desktop() {  # desktop FILE NAME [extra lines...]
    local f=$1 n=$2; shift 2
    { echo '[Desktop Entry]'; echo 'Type=Application'; echo "Name=${n}"; echo "Exec=${n,,} --tray"
      echo "Icon=${n,,}"; printf '%s\n' "$@"; echo; echo '[Desktop Action Quit]'; echo 'Name=Quit'; } > "${f}"
}
desktop "${U}/autostart/aevora-chat.desktop" "Aevora Chat"
desktop "${U}/autostart/com.surfshark.Surfshark.desktop" "Surfshark"
desktop "${SYS}/autostart/spice-vdagent.desktop" "Spice"
desktop "${SYS}/autostart/org.kde.plasmashell.desktop" "Plasma"
desktop "${SYS}/autostart/polkit-kde-authentication-agent-1.desktop" "Polkit"
desktop "${SYS}/autostart/org.aevora.welcome.desktop" "Welcome"
desktop "${SYS}/autostart/xdg-user-dirs.desktop" "Userdirs"
desktop "${SYS}/autostart/gnome-only.desktop" "GnomeOnly" 'OnlyShowIn=GNOME;'
desktop "${SYS}/autostart/not-kde.desktop" "NotKde" 'NotShowIn=KDE;XFCE;'
desktop "${SYS}/autostart/quiet.desktop" "Quiet" 'NoDisplay=true'
desktop "${SYS}/autostart/overridden.desktop" "Overridden"
desktop "${U}/autostart/overridden.desktop" "Overridden" 'Hidden=true'
desktop "${SYS2}/autostart/spice-vdagent.desktop" "Shadowed"
desktop "${SYS2}/autostart/later.desktop" "Later"
desktop "${U}/autostart/mine-quiet.desktop" "MineQuiet" 'NoDisplay=true'
cat > "${U}/systemd/user/drivesync-agent.service" <<'EOF'
[Unit]
Description=DriveSync background agent

[Service]
ExecStart=%h/.local/bin/drivesync-agent

[Install]
WantedBy=default.target
EOF
printf '[Unit]\nDescription=Off one\n[Service]\nExecStart=/bin/true\n[Install]\nWantedBy=graphical-session.target\n' \
    > "${U}/systemd/user/paused.service"
printf '[Unit]\nDescription=Timer only\n[Service]\nExecStart=/bin/true\n[Install]\nWantedBy=timers.target\n' \
    > "${U}/systemd/user/backup.service"
echo enabled > "${WORK}/state-drivesync-agent.service"

row() { awk -F '\t' -v id="$1" '$1 == id' <<< "${out}"; }
field() { row "$1" | cut -f "$2"; }
out="$(bash "${SCRIPT}" list)"; rc=$?
[[ ${rc} -eq 0 ]]; result "list exits 0" $?
[[ -z "$(awk -F '\t' 'NF != 7' <<< "${out}")" ]]; result "every list line has seven tab-separated fields" $?
[[ "$(row aevora-chat)" == $'aevora-chat\tautostart\tAevora Chat\tyes\taevora chat\taevora chat --tray\tuser' ]]
result "a user autostart entry is listed with its name, icon, command and source user" $?
[[ "$(field spice-vdagent 3) $(field spice-vdagent 7)" == "Spice user" ]]
result "a system autostart entry is listed (the first config dir wins over a later one)" $?
[[ "$(field later 3)" == Later ]]; result "every XDG_CONFIG_DIRS entry is read" $?
[[ "$(field overridden 4)" == no ]]; result "a user override with Hidden=true turns a system entry off" $?
[[ -z "$(row gnome-only)$(row not-kde)" ]]; result "OnlyShowIn without KDE and NotShowIn=KDE are skipped" $?
[[ -z "$(row quiet)" && -n "$(row mine-quiet)" ]]; result "NoDisplay=true is skipped for system files, kept for user files" $?
for id in org.kde.plasmashell polkit-kde-authentication-agent-1 org.aevora.welcome xdg-user-dirs; do
    [[ "$(field "${id}" 7)" == system ]]; result "${id} is marked system" $?
done
[[ "$(field com.surfshark.Surfshark 7)" == user && "$(field aevora-chat 7)" == user ]]
result "the user's own apps (aevora-chat in ~/.config, Surfshark) are not system" $?
[[ "$(row drivesync-agent.service)" == $'drivesync-agent.service\tservice\tdrivesync-agent\tyes\tsystem-run\tDriveSync background agent\tuser' ]]
result "a user unit WantedBy=default.target is listed as an enabled service" $?
[[ "$(field paused.service 4)" == no ]]; result "a graphical-session.target unit reports systemctl's disabled state" $?
[[ -z "$(row backup.service)" ]]; result "a unit not wanted by the session targets is not listed" $?

SYSCOPY="$(cat "${SYS}/autostart/spice-vdagent.desktop")"
bash "${SCRIPT}" disable spice-vdagent >/dev/null; rc=$?
[[ ${rc} -eq 0 ]]; result "disable of a system autostart entry exits 0" $?
[[ "$(cat "${SYS}/autostart/spice-vdagent.desktop")" == "${SYSCOPY}" ]]; result "disable leaves the system file untouched" $?
[[ "$(sed -n '/^\[Desktop Entry\]$/,/^\[/p' "${U}/autostart/spice-vdagent.desktop" | grep -c '^Hidden=true$')" -eq 1 ]]
result "disable writes Hidden=true into [Desktop Entry] of a user copy" $?
! sed -n '/^\[Desktop Action Quit\]$/,$p' "${U}/autostart/spice-vdagent.desktop" | grep -q Hidden
result "Hidden=true is not written into other groups" $?
out="$(bash "${SCRIPT}" list)"
[[ "$(field spice-vdagent 4)" == no ]]; result "list reports the disabled entry as off" $?
bash "${SCRIPT}" disable spice-vdagent >/dev/null
[[ "$(grep -c '^Hidden=' "${U}/autostart/spice-vdagent.desktop")" -eq 1 ]]; result "disabling twice keeps one Hidden line" $?
bash "${SCRIPT}" enable spice-vdagent >/dev/null; rc=$?
[[ ${rc} -eq 0 ]] && ! grep -q '^Hidden=' "${U}/autostart/spice-vdagent.desktop"
result "enable removes Hidden from the user copy" $?
out="$(bash "${SCRIPT}" list)"
[[ "$(field spice-vdagent 4)" == yes ]]; result "list reports the enabled entry as on" $?
bash "${SCRIPT}" enable overridden >/dev/null
out="$(bash "${SCRIPT}" list)"
[[ "$(field overridden 4)" == yes ]]; result "enable turns a hidden user override back on" $?

: > "${LOG}"
msg="$(bash "${SCRIPT}" disable drivesync-agent.service)"; rc=$?
[[ ${rc} -eq 0 ]] && grep -qx 'systemctl --user disable drivesync-agent.service' "${LOG}"
result "disable of a service runs systemctl --user disable" $?
! grep -qE ' (stop|disable --now|mask)' "${LOG}"; result "disable of a service does not stop it" $?
grep -q 'next time you sign in' <<< "${msg}" && grep -q 'keeps running' <<< "${msg}"
result "disable of a service says it only changes the next sign-in" $?
: > "${LOG}"
bash "${SCRIPT}" enable paused.service >/dev/null
grep -qx 'systemctl --user enable paused.service' "${LOG}"; result "enable of a service runs systemctl --user enable" $?

for bad in nope ../../etc/passwd backup.service ''; do
    : > "${LOG}"
    bash "${SCRIPT}" disable "${bad}" 2>/dev/null; rc=$?
    [[ ${rc} -eq 2 ]] && ! grep -q -- '--user disable' "${LOG}"
    result "unknown id '${bad}' exits 2 and changes nothing" $?
done
bash "${SCRIPT}" bogus 2>/dev/null; [[ $? -eq 2 ]]; result "an unknown command exits 2" $?
bash "${SCRIPT}" disable org.kde.plasmashell 2>/dev/null; rc=$?
[[ ${rc} -eq 3 && ! -e "${U}/autostart/org.kde.plasmashell.desktop" ]]; result "a system item is not changed (exit 3)" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
