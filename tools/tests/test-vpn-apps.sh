#!/usr/bin/env bash
# Tests for the VPN apps (R8-9): Surfshark from Flathub on first start, NordVPN from its signed
# RPM repository in the image, its group made at boot and administrators added to it.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
GROUP_SCRIPT="${RT}/vpn/aevora-nordvpn-group"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1"; }
# Lines build.sh must hold exactly, ${...} and all (read literally from the quoted heredoc).
mapfile -t LIT <<'LINES'
put "${RUNTIME}/flatpak/aevora-surfshark.preinstall" /usr/share/flatpak/preinstall.d/aevora-surfshark.preinstall
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${NORD_EXCLUDE}" nordvpn nordvpn-gui
systemctl enable "${NORD_UNITS[@]}"
put "${RUNTIME}/vpn/aevora-nordvpn.sysusers.conf" /usr/lib/sysusers.d/aevora-nordvpn.conf
LINES

# Surfshark: Surfshark's own (verified) Flathub app, preinstalled on first start.
PRE="${RT}/flatpak/aevora-surfshark.preinstall"
has "${PRE}" '[Flatpak Preinstall com.surfshark.Surfshark]' && has "${PRE}" 'Branch=stable' && has "${PRE}" 'IsRuntime=false'
result "Surfshark preinstall names com.surfshark.Surfshark, stable, an app" $?
has "${BUILD}" "${LIT[0]}" \
    && grep -qF "assert_line /usr/share/flatpak/preinstall.d/aevora-surfshark.preinstall '[Flatpak Preinstall com.surfshark.Surfshark]'" "${BUILD}" \
    && grep -qF '[[ ! -e /var/lib/flatpak/app/com.surfshark.Surfshark ]]' "${BUILD}"
result "build.sh installs and asserts the Surfshark preinstall, never the app itself" $?

grep -qF 'mv /opt/nordvpn-gui /usr/lib/nordvpn-gui' "${BUILD}" \
    && grep -qF "'L+ /var/opt/nordvpn-gui - - - - /usr/lib/nordvpn-gui'" "${BUILD}"
result "the NordVPN app moves out of /opt (a link to /var/opt) and is linked back at boot" $?

# NordVPN: signed repository, nothing already in the image changes, the repository goes again.
has "${BUILD}" 'baseurl=https://repo.nordvpn.com/yum/nordvpn/centos/x86_64' && has "${BUILD}" 'gpgcheck=1' \
    && has "${BUILD}" 'gpgkey=https://repo.nordvpn.com/gpg/nordvpn_public.asc'
result "NordVPN comes from its repository with signatures checked" $?
has "${BUILD}" "${LIT[1]}" \
    && grep -qF 'installing NordVPN changed packages that were already in the image' "${BUILD}"
result "NordVPN's install may not change a package already in the image" $?
has "${BUILD}" 'rm -f /etc/yum.repos.d/nordvpn.repo' && grep -qF 'NordVPN repository left enabled' "${BUILD}"
result "the NordVPN repository file is removed and checked gone" $?
grep -qF '/usr/lib/tmpfiles.d/aevora-nordvpn.conf' "${BUILD}" && grep -qF 'NORD_VAR=/usr/share/aevora/nordvpn-var' "${BUILD}"
result "NordVPN's /var files are made at boot by tmpfiles (image /var reaches only new installs)" $?
has "${BUILD}" "${LIT[2]}" && has "${BUILD}" 'systemctl enable aevora-nordvpn-group.service' \
    && grep -qF 'NordVPN signing key not imported' "${BUILD}" && grep -qF 'NordVPN GUI missing' "${BUILD}"
result "build.sh enables the daemon and group service and asserts the command, GUI and key" $?
has "${RT}/vpn/aevora-nordvpn.sysusers.conf" 'g nordvpn -' \
    && has "${BUILD}" "${LIT[3]}"
result "the nordvpn group is made at boot by sysusers" $?
UNIT="${RT}/vpn/aevora-nordvpn-group.service"
has "${UNIT}" 'ExecStart=/usr/libexec/aevora/aevora-nordvpn-group' && has "${UNIT}" 'After=systemd-sysusers.service' \
    && has "${UNIT}" 'WantedBy=multi-user.target'
result "the group service runs at boot after sysusers" $?

# The group script, with stand-ins for getent, id and gpasswd.
mkdir -p "${WORK}/bin"
fake() { { echo '#!/usr/bin/env bash'; cat; } > "${WORK}/bin/$1"; chmod +x "${WORK}/bin/$1"; }
fake getent <<'SH'
case "$2" in
    wheel) echo "${WHEEL_LINE}" ;;
    nordvpn) if [[ -n "${HAS_NORD:-}" ]]; then echo "nordvpn:x:990:${NORD_MEMBERS:-}"; else exit 2; fi ;;
esac
SH
fake id <<'SH'
case ",${NORD_MEMBERS:-}," in *",$2,"*) echo "$2 wheel nordvpn" ;; *) echo "$2 wheel" ;; esac
SH
fake gpasswd <<'SH'
echo "$@" >> "${CALLS}"
SH
run() { env -i PATH="${WORK}/bin:/usr/bin:/bin" CALLS="${WORK}/calls" "$@" bash "${GROUP_SCRIPT}"; }

rm -f "${WORK}/calls"; run WHEEL_LINE="wheel:x:10:dele,sam" HAS_NORD=1 NORD_MEMBERS="sam"; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ "$(cat "${WORK}/calls")" == "-a dele nordvpn" ]]; }
result "administrators not yet in nordvpn are added; members are left alone" $?
rm -f "${WORK}/calls"; run WHEEL_LINE="wheel:x:10:dele" HAS_NORD=""; rc=$?
{ [[ ${rc} -eq 0 && ! -e "${WORK}/calls" ]]; }
result "no nordvpn group (NordVPN not installed): nothing happens" $?
rm -f "${WORK}/calls"; run WHEEL_LINE="wheel:x:10:" HAS_NORD=1; rc=$?
{ [[ ${rc} -eq 0 && ! -e "${WORK}/calls" ]]; }
result "no administrators: nothing happens" $?

echo "vpn apps: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
