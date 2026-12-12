#!/usr/bin/env bash
# R22 boot health: faults a live audit found at boot, fixed image-side.
#  1. flatpak-preinstall no longer holds the boot target (drop-in sets DefaultDependencies=no,
#     so multi-user.target adds no After= on it) but is still pulled in and still a oneshot.
#  2. systemd-remount-fs is skipped on ostree boots and grub-boot-success needs a writable /boot.
#  3. plugdev, named by udev rules in the image, is declared in sysusers.d.
# Usage: bash tools/tests/test-boot-health.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
SYS="${REPO}/desktop/image/system_files"
BUILD="${REPO}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1" 2>/dev/null; }
# Last value of KEY across the unit's drop-ins (later files win, as systemd reads them).
effective() { local key="$1"; shift; cat "$@" 2>/dev/null | sed -n "s/^${key}=//p" | tail -1; }

# --- 1. flatpak-preinstall does not hold the boot target -------------------------------------
FP="${SYS}/usr/lib/systemd/system/flatpak-preinstall.service.d/50-aevora.conf"
[[ "$(effective DefaultDependencies "${FP}")" == no ]]
result "flatpak-preinstall drop-in turns off default dependencies (no implicit After= from multi-user.target)" $?
{ has "${FP}" 'Requires=sysinit.target' && has "${FP}" 'After=sysinit.target basic.target' \
    && has "${FP}" 'Conflicts=shutdown.target' && has "${FP}" 'Before=shutdown.target'; }
result "the service defaults it drops come back (sysinit, basic, stopped at shutdown)" $?
! grep -qE '^(Before|RequiredBy|WantedBy)=.*(multi-user|graphical)\.target' "${FP}"
result "the drop-in orders it before no boot target" $?
! grep -qE '^(Type|ExecStart|RemainAfterExit|Restart)=' "${FP}"
result "it stays the vendor oneshot (aevora-bundle reads ActiveState=activating while it runs)" $?
grep -qF 'FP_DROPIN=/usr/lib/systemd/system/flatpak-preinstall.service.d/50-aevora.conf' "${BUILD}" \
    && grep -qF 'systemctl is-enabled flatpak-preinstall.service' "${BUILD}"
result "build.sh asserts the drop-in and that the preinstall is still enabled" $?

# --- 2. remount-fs and grub-boot-success no longer fail every boot -----------------------------
RM="${SYS}/usr/lib/systemd/system/systemd-remount-fs.service.d/50-aevora.conf"
[[ "$(effective ConditionPathExists "${RM}")" == '!/run/ostree-booted' ]]
result "systemd-remount-fs is skipped on ostree boots (fstab root options cannot apply to composefs)" $?
GB="${SYS}/usr/lib/systemd/user/grub-boot-success.service.d/50-aevora.conf"
[[ "$(effective ConditionPathIsReadWrite "${GB}")" == /boot ]]
result "grub-boot-success runs only when /boot is writable" $?
! grep -rqE '(^|[^a-z])(sed|tee|cp|install|put)[^#]*/etc/fstab' "${BUILD}" && [[ ! -e "${SYS}/etc/fstab" ]]
result "the image never writes /etc/fstab" $?
grep -qF "systemd-remount-fs.service.d/50-aevora.conf 'ConditionPathExists=!/run/ostree-booted'" "${BUILD}" \
    && grep -qF "grub-boot-success.service.d/50-aevora.conf 'ConditionPathIsReadWrite=/boot'" "${BUILD}"
result "build.sh asserts both drop-ins" $?

# --- 3. plugdev is declared --------------------------------------------------------------------
SU="${SYS}/usr/lib/sysusers.d/aevora-plugdev.conf"
grep -qE '^g[[:space:]]+plugdev[[:space:]]+-$' "${SU}" 2>/dev/null
result "sysusers.d declares the plugdev group the u2f, zsa and Logitech udev rules name" $?
grep -qF "assert_line /usr/lib/sysusers.d/aevora-plugdev.conf 'g plugdev -'" "${BUILD}" \
    && grep -qF 'GROUP[[:space:]]*:?=[[:space:]]*"plugdev"' "${BUILD}"
result "build.sh asserts plugdev is declared" $?

echo "boot health: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
