#!/usr/bin/env bash
# Tests for the VPN apps (R37): NordVPN (R8-9) and Surfshark are gone from both editions; Novrin VPN
# 2.0, a WireGuard client for the person's own Novrin Server, is the only VPN in the image.
# Usage: bash tools/tests/test-vpn-apps.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
INITRAMFS="${ROOT}/desktop/image/build_files/initramfs.sh"
LOCK="${ROOT}/desktop/image/build_files/apps.lock"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }

# Code lines only: comments may still explain what was removed. Read through <(...), not a pipe:
# with pipefail, grep -q stopping early fails the pipeline at random (SIGPIPE).
code() { grep -v '^[[:space:]]*#' "$1"; }

! grep -rqiE 'surfshark' "${RT}/flatpak"
result "no Surfshark preinstall (flatpak preinstall uninstalls it from machines that have it)" $?
[[ ! -e "${RT}/vpn" ]]
result "the NordVPN group script, unit and sysusers file are gone" $?
! grep -qiE 'repo\.nordvpn\.com|dnf .*nordvpn|put.*(nordvpn|surfshark)|systemctl enable .*nordvpn' <(code "${BUILD}")
result "build.sh neither installs NordVPN nor ships the Surfshark preinstall" $?
grep -qF '/usr/share/flatpak/preinstall.d/novrin-surfshark.preinstall' <(code "${BUILD}") \
    && grep -qF '/usr/bin/nordvpn' <(code "${BUILD}") \
    && grep -qF 'a NordVPN package is still installed' "${BUILD}"
result "build.sh checks the built image has no NordVPN or Surfshark" $?
! grep -qF 'nordvpn' <(code "${INITRAMFS}")
result "the initramfs no longer allows NordVPN's ld.so.conf.d entry" $?
grep -qE '^novrin-vpn 2\.[0-9]+\.[0-9]+ https://github\.com/efunnuga-bamidele/novrin-vpn/releases/download/v2\.' "${LOCK}"
result "apps.lock pins Novrin VPN 2.x (WireGuard to the person's own server)" $?

grep -qxF 'rpm -q qrencode >/dev/null || dnf -y install --setopt=install_weak_deps=False qrencode' "${BUILD}"
result "qrencode (needed by Novrin VPN 2.0) is installed before the apps' no-extras transaction" $?

echo "vpn apps: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
