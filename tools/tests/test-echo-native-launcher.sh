#!/usr/bin/env bash
# Release seven: the native ECHO is "the" ECHO. Its launcher keeps the id the dock and Home pin
# (org.aevora.echo.desktop), the icon is Dele's companion avatar, and the old Android icon copy of
# org.aevora.echo.desktop is dropped once per user. E15: the Android ECHO (Waydroid) is removed,
# and its launcher copy and state files are dropped once per user too.
# Usage: bash tools/tests/test-echo-native-launcher.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
has() { grep -qxF -- "$2" "$1"; }
builds() { grep -qF -- "$1" "${BUILD}"; }

NATIVE="${RT}/applications/org.aevora.echo.desktop"
{ has "${NATIVE}" 'Name=ECHO' && has "${NATIVE}" 'Exec=aevora-echo-native' && has "${NATIVE}" 'Icon=org.aevora.echo' \
  && has "${NATIVE}" 'StartupWMClass=org.aevora.echo'; }
result "org.aevora.echo.desktop is ECHO: the native window, with the avatar icon" $?
{ [[ ! -e "${RT}/applications/org.aevora.echo-android.desktop" && ! -e "${RT}/bin/aevora-echo" \
     && ! -e "${RT}/libexec/aevora-echo-arm" ]]; }
result "the Android ECHO (launcher, aevora-echo, aevora-echo-arm) is gone (E15)" $?
[[ ! -e "${RT}/applications/org.aevora.echo-native.desktop" ]]
result "no second native launcher (ECHO (native) is gone)" $?
grep -q 'app.setDesktopFileName("org.aevora.echo")' "${RT}/echo/echo_ui/main.py"
result "the window says it is org.aevora.echo, so the dock's pin lights up for it" $?
has "${RT}/applications/org.aevora.echo-link.desktop" 'Icon=org.aevora.echo'
result "the browser's ECHO link handler shows the avatar too" $?

# The dock and Home keep their pin: the id did not change, so nothing needs moving.
{ grep -qF '"applications:org.aevora.echo.desktop"' "${RT}/layouts/signature.js" \
  && grep -qF '"org.aevora.echo.desktop"' "${RT}/bin/aevora-home"; }
result "the dock layout and Home's favourites still pin org.aevora.echo.desktop" $?

# The installed files.
{ builds "put \"\${RUNTIME}/applications/org.aevora.echo.desktop\" /usr/share/applications/org.aevora.echo.desktop" \
  && ! builds 'org.aevora.echo-android.desktop" /usr' && ! builds '/bin/aevora-echo" /usr' && ! builds 'aevora-echo-arm" /usr' \
  && ! builds 'org.aevora.echo-native.desktop" /usr' \
  && builds "grep -qxF 'Exec=aevora-echo-native' /usr/share/applications/org.aevora.echo.desktop"; }
result "build.sh installs ECHO, not the Android ECHO, and checks ECHO starts the native window" $?
{ builds "find \"\${RUNTIME}/echo/icons/hicolor\" -type f -name 'org.aevora.echo.png' -print0" \
  && builds "put \"\${f}\" \"/usr/share/aevora/echo/companions/\${f##*/}\"" \
  && builds "put \"\${RUNTIME}/kconf_update/aevora-echo-native-launcher.upd\" /usr/share/kconf_update/aevora-echo-native-launcher.upd" \
  && builds "put \"\${RUNTIME}/kconf_update/aevora-echo-native-launcher.py\" /usr/share/kconf_update/aevora-echo-native-launcher.py" \
  && builds "put \"\${RUNTIME}/kconf_update/aevora-echo-android-cleanup.upd\" /usr/share/kconf_update/aevora-echo-android-cleanup.upd" \
  && builds "put \"\${RUNTIME}/kconf_update/aevora-echo-android-cleanup.py\" /usr/share/kconf_update/aevora-echo-android-cleanup.py" \
  && builds 'for f in aevora-echo-native-launcher aevora-echo-android-cleanup; do'; }
result "build.sh installs the icon sizes, the companion art and the one-time ECHO updates, and asserts the updates" $?
# E24: the companion on the desktop is its own program, and the image build checks what it needs.
{ builds "put_exec \"\${RUNTIME}/bin/aevora-echo-pet\" /usr/bin/aevora-echo-pet" \
  && [[ -x "${RT}/bin/aevora-echo-pet" ]] && head -1 "${RT}/bin/aevora-echo-pet" | grep -qxF '#!/usr/bin/python3 -I' \
  && builds 'test -d /usr/lib64/qt6/qml/org/kde/layershell' && builds 'PetAvatar PetLayer PetFloating'; }
result "build.sh installs aevora-echo-pet (executable) and checks layer-shell and the companion's QML" $?

# Icon: every hicolor size, square PNG of that size (read from the PNG header, no Pillow needed).
ok=0
for size in 16 22 24 32 48 64 128 256 512; do
    png="${RT}/echo/icons/hicolor/${size}x${size}/apps/org.aevora.echo.png"
    got="$(python3 -I -c 'import struct, sys
d = open(sys.argv[1], "rb").read(24)
assert d[:8] == b"\x89PNG\r\n\x1a\n" and d[12:16] == b"IHDR"
print("%dx%d" % struct.unpack(">II", d[16:24]))' "${png}" 2>/dev/null)"
    [[ "${got}" == "${size}x${size}" ]] || { ok=1; echo "     ${png}: ${got:-not a PNG}"; }
done
result "the org.aevora.echo icon is there at every size from 16 to 512" "${ok}"
# Made from the avatar by the generator: run it again (where Pillow is installed) and compare.
if python3 -I -c 'import PIL' 2>/dev/null; then
    python3 -I "${RT}/tools/make-echo-icon.py" "${RT}/echo/companions/dele-aevora.png" "${WORK}/icons" \
        && diff -r "${WORK}/icons/hicolor" "${RT}/echo/icons/hicolor" >/dev/null
    result "the icon files are what tools/make-echo-icon.py makes from dele-aevora.png" $?
fi
ok=0
for name in bolt clover dele-aevora dele-engineer dele-maker dele-mono dele-smart dele-tech dele-traveller \
            dele-weekend ember maple mika orbit pip rowan pet pet-activities pet-role-activities; do
    [[ "$(head -c 8 "${RT}/echo/companions/${name}.png" | od -An -tx1 | tr -d ' \n')" == 89504e470d0a1a0a ]] \
        || { ok=1; echo "     missing: ${name}.png"; }
done
[[ "$(find "${RT}/echo/companions" -type f | wc -l)" -eq 19 ]] || ok=1
result "the 16 companion characters and the 3 pet sheets are in the repository, nothing else" "${ok}"

# The one-time update (kconf_update): drops aevora-echo's old icon copy, keeps anything else.
UPD="${RT}/kconf_update/aevora-echo-native-launcher"
{ has "${UPD}.upd" 'Version=6' && has "${UPD}.upd" 'Id=aevora-2026-12-echo-native-launcher' \
  && has "${UPD}.upd" 'Script=aevora-echo-native-launcher.py,python3'; }
result "the update runs once per user through kconf_update" $?
APPS="${WORK}/data/applications"; mkdir -p "${APPS}"
printf '[Desktop Entry]\nType=Application\nName=ECHO\nExec=aevora-echo\nIcon=/home/d/.local/share/waydroid/data/icons/org.aevora.pocket.png\n' \
    > "${APPS}/org.aevora.echo.desktop"
XDG_DATA_HOME="${WORK}/data" python3 -I "${UPD}.py"
[[ ! -e "${APPS}/org.aevora.echo.desktop" ]]
result "aevora-echo's old icon copy of org.aevora.echo.desktop is removed, so the pin opens the native ECHO" $?
printf '[Desktop Entry]\nType=Application\nName=My ECHO\nExec=aevora-echo-native\n' > "${APPS}/org.aevora.echo.desktop"
XDG_DATA_HOME="${WORK}/data" python3 -I "${UPD}.py"
has "${APPS}/org.aevora.echo.desktop" 'Name=My ECHO'
result "a copy the person made themselves is left alone" $?
XDG_DATA_HOME="${WORK}/nothing-here" python3 -I "${UPD}.py"
result "no copy at all: nothing to do, no error" $?

# E15, the one-time cleanup (kconf_update): the Android ECHO's launcher copy (only aevora-echo's
# own) and its state files go; the native ECHO's folders and anything else stay.
CLEAN="${RT}/kconf_update/aevora-echo-android-cleanup"
{ has "${CLEAN}.upd" 'Version=6' && has "${CLEAN}.upd" 'Id=aevora-2026-12-echo-android-cleanup' \
  && has "${CLEAN}.upd" 'Script=aevora-echo-android-cleanup.py,python3' \
  && [[ "$(grep -h '^Id=' "${RT}"/kconf_update/*.upd | sort | uniq -d)" == "" ]]; }
result "the cleanup runs once per user through kconf_update, under its own Id" $?
H="${WORK}/home"
mkdir -p "${H}/data/applications" "${H}/config/aevora/echo" "${H}/state/aevora" "${H}/data/aevora/echo"
printf '[Desktop Entry]\nType=Application\nName=ECHO (Android)\nExec=aevora-echo\nIcon=/x/org.aevora.pocket.png\n' \
    > "${H}/data/applications/org.aevora.echo-android.desktop"
echo 'package=org.aevora.pocket' > "${H}/config/aevora/echo.conf"
: > "${H}/state/aevora/echo.lock"; echo 'waydroid output' > "${H}/state/aevora/echo.log"
echo 'keep' > "${H}/config/aevora/echo/settings.json"; echo 'keep' > "${H}/data/aevora/echo/history.db"
echo 'keep' > "${H}/config/aevora/home-favourites"; echo 'keep' > "${H}/state/aevora/other.log"
clean() { env -i PATH="${PATH}" HOME="${H}/nohome" XDG_DATA_HOME="${H}/data" XDG_CONFIG_HOME="${H}/config" \
              XDG_STATE_HOME="${H}/state" python3 -I "${CLEAN}.py"; }
clean; rc=$?
{ [[ ${rc} -eq 0 ]] && [[ ! -e "${H}/data/applications/org.aevora.echo-android.desktop" ]] \
  && [[ ! -e "${H}/config/aevora/echo.conf" && ! -e "${H}/state/aevora/echo.lock" && ! -e "${H}/state/aevora/echo.log" ]]; }
result "the Android ECHO's launcher copy, echo.conf, echo.lock and echo.log are removed" $?
{ has "${H}/config/aevora/echo/settings.json" keep && has "${H}/data/aevora/echo/history.db" keep \
  && has "${H}/config/aevora/home-favourites" keep && has "${H}/state/aevora/other.log" keep; }
result "the native ECHO's folders and other Aevora files are left alone" $?
printf '[Desktop Entry]\nType=Application\nName=My Android ECHO\nExec=waydroid app launch org.aevora.pocket\n' \
    > "${H}/data/applications/org.aevora.echo-android.desktop"
clean; rc=$?
{ [[ ${rc} -eq 0 ]] && has "${H}/data/applications/org.aevora.echo-android.desktop" 'Name=My Android ECHO'; }
result "a launcher copy the person made themselves is left alone; a second run is quiet" $?
env -i PATH="${PATH}" HOME="${WORK}/empty-home" python3 -I "${CLEAN}.py"
result "nothing to clean (no XDG variables, empty home): no error" $?

echo "echo-native-launcher: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
