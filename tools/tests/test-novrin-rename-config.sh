#!/usr/bin/env bash
# Novrin rename: kconf_update/novrin-rename.py carries a person's settings, folders, autostart
# entries and per-user units from the Aevora names to the Novrin names, once. Only where the Novrin
# twin is installed; never over something already at the new name; a second run changes nothing.
# Run against a scratch home made with mktemp -d; the real home is never read.
# Usage: bash tools/tests/test-novrin-rename-config.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
SCRIPT="${RT}/kconf_update/novrin-rename.py"
UPD="${RT}/kconf_update/novrin-rename.upd"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
has() { grep -qxF -- "$2" "$1"; }

H="${WORK}/home"
C="${H}/.config"
SYS="${WORK}/share"       # stands in for /usr/share (XDG_DATA_DIRS)
XDG="${WORK}/etc-xdg"     # stands in for /etc/xdg (XDG_CONFIG_DIRS)
UNITS="${WORK}/units"     # stands in for /usr/lib/systemd/user
BIN="${WORK}/bin"         # PATH: python3 and a systemctl that records its calls
PY="$(command -v python3)"
mkdir -p "${BIN}"
printf '#!/bin/sh\necho "$@" >> "%s/systemctl.log"\n' "${WORK}" > "${BIN}/systemctl"
chmod +x "${BIN}/systemctl"
run() {  # the update as kconf_update runs it, against the scratch home; stderr to ${WORK}/log
    env -i PATH="${BIN}" HOME="${H}" XDG_CONFIG_HOME="${C}" XDG_DATA_HOME="${H}/.local/share" \
        XDG_STATE_HOME="${H}/.local/state" XDG_CACHE_HOME="${H}/.cache" XDG_DATA_DIRS="${SYS}" \
        XDG_CONFIG_DIRS="${XDG}" "${PY}" -I "${SCRIPT}" 2>"${WORK}/log"
}
fresh() {
    rm -rf "${H}" "${SYS}" "${XDG}" "${UNITS}" "${WORK}/systemctl.log"
    mkdir -p "${C}/Kvantum" "${C}/autostart" "${XDG}/autostart" "${UNITS}" "${H}/.local/share" "${H}/.local/state"
    # The Novrin twins the image installs (AevoraSage's icons, org.aevora.gone and aevora-gone have none).
    for d in plasma/look-and-feel/org.novrin.dusk.desktop plasma/look-and-feel/org.novrin.dawn.desktop \
        icons/NovrinDark icons/NovrinCursorsDark Kvantum/NovrinDark aurorae/themes/NovrinDusk \
        plasma/desktoptheme/novrin kwin/scripts/org.novrin.snaplayouts wallpapers/Novrin; do mkdir -p "${SYS}/${d}"; done
    mkdir -p "${SYS}/color-schemes" "${SYS}/applications"
    : > "${SYS}/color-schemes/NovrinDusk.colors"
    for a in org.novrin.echo org.novrin.files; do printf '[Desktop Entry]\nName=x\n' > "${SYS}/applications/${a}.desktop"; done
    printf '[Desktop Entry]\nName=Novrin Welcome\nExec=novrin-welcome\n' > "${XDG}/autostart/org.novrin.welcome.desktop"
    : > "${UNITS}/novrin-shield-realtime.path"
    cat > "${C}/kdeglobals" <<'EOT'
[General]
ColorScheme=AevoraDusk
font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1

[Icons]
Theme=AevoraSage

[KDE]
DefaultDarkLookAndFeel=org.aevora.dusk.desktop
LookAndFeelPackage=org.aevora.dusk.desktop
widgetStyle=kvantum
EOT
    printf '[Mouse]\ncursorTheme=AevoraCursorsDark\n' > "${C}/kcminputrc"
    cat > "${C}/kwinrc" <<'EOT'
[Plugins]
blurEnabled=true
org.aevora.snaplayoutsEnabled=true

[org.kde.kdecoration2]
library=org.kde.kwin.aurorae
theme=__aurorae__svg__AevoraDusk
EOT
    printf '[Theme]\nname=aevora\n' > "${C}/plasmarc"
    printf '[KSplash]\nTheme=org.aevora.dawn.desktop\n' > "${C}/ksplashrc"
    printf '[Greeter][Wallpaper][org.kde.image][General]\nImage=file://%s/wallpapers/Aevora/\n' "${SYS}" > "${C}/kscreenlockerrc"
    printf '[Containments][1][Wallpaper][org.kde.image][General]\nImage=file://%s/wallpapers/Aevora/\n\n[Containments][1][General]\nImage=file://%s/wallpapers/Aevora/\n' \
        "${SYS}" "${SYS}" > "${C}/plasma-org.kde.plasma.desktop-appletsrc"
    printf '[General]\ntheme=AevoraDark\n' > "${C}/Kvantum/kvantum.kvconfig"
    cat > "${C}/mimeapps.list" <<'EOT'
[Default Applications]
x-scheme-handler/echo=org.aevora.echo.desktop;
inode/directory=org.aevora.files.desktop;org.kde.dolphin.desktop;
text/plain=org.aevora.gone.desktop;

[Added Associations]
inode/directory=org.aevora.files.desktop;
EOT
    printf '[Desktop Entry]\nName=Aevora Welcome\nExec=aevora-welcome\nHidden=true\n' > "${C}/autostart/org.aevora.welcome.desktop"
    printf '[Desktop Entry]\nName=Mine\nExec=mine\n' > "${C}/autostart/mine.desktop"
    mkdir -p "${C}/aevora" "${H}/.local/state/aevora" "${H}/.local/share/aevora/vpn" "${H}/.local/state/aevora-shield"
    echo 'vpn=on' > "${C}/aevora/vpn.conf"
    echo 'x' > "${H}/.local/state/aevora/update.log"
    echo 'k' > "${H}/.local/share/aevora/vpn/key.conf"
    echo 'a' > "${H}/.local/state/aevora-shield/allowlist"
    mkdir -p "${C}/systemd/user/default.target.wants"
    ln -s "${UNITS}/aevora-shield-realtime.path" "${C}/systemd/user/default.target.wants/aevora-shield-realtime.path"
    ln -s "${UNITS}/aevora-gone.service" "${C}/systemd/user/default.target.wants/aevora-gone.service"
}
tree() { (cd "${H}" && find . -printf '%p %y %l\n' | sort && find . -type f -print0 | sort -z | xargs -0 sha256sum); }

[[ -f "${SCRIPT}" && -f "${UPD}" ]]
result "the update and its script exist" $?
has "${UPD}" 'Id=novrin-2027-01-rename' && has "${UPD}" 'Script=novrin-rename.py,python3'
result "the update runs novrin-rename.py once (Id novrin-2027-01-rename)" $?

# values_rewritten
fresh; run; rc=$?
result "values_rewritten: the update exits 0" "${rc}"
has "${C}/kdeglobals" 'LookAndFeelPackage=org.novrin.dusk.desktop' && has "${C}/kdeglobals" 'DefaultDarkLookAndFeel=org.novrin.dusk.desktop'
result "values_rewritten: kdeglobals [KDE] LookAndFeelPackage and DefaultDarkLookAndFeel" $?
has "${C}/kdeglobals" 'ColorScheme=NovrinDusk'
result "values_rewritten: kdeglobals [General] ColorScheme" $?
has "${C}/kdeglobals" 'widgetStyle=kvantum' && has "${C}/kdeglobals" 'font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
result "values_rewritten: kdeglobals widgetStyle kvantum and other keys untouched" $?
has "${C}/kdeglobals" 'Theme=AevoraSage' && grep -qF 'AevoraSage' "${WORK}/log"
result "values_rewritten: icon theme whose Novrin twin is not installed is left alone and logged" $?
has "${C}/kcminputrc" 'cursorTheme=NovrinCursorsDark'
result "values_rewritten: kcminputrc [Mouse] cursorTheme" $?
has "${C}/kwinrc" 'theme=__aurorae__svg__NovrinDusk'
result "values_rewritten: kwinrc [org.kde.kdecoration2] theme" $?
has "${C}/kwinrc" 'org.novrin.snaplayoutsEnabled=true' && ! grep -q 'org.aevora.snaplayouts' "${C}/kwinrc" && has "${C}/kwinrc" 'blurEnabled=true'
result "values_rewritten: kwinrc [Plugins] snap layouts script key renamed, others kept" $?
has "${C}/plasmarc" 'name=novrin'
result "values_rewritten: plasmarc [Theme] name" $?
has "${C}/ksplashrc" 'Theme=org.novrin.dawn.desktop'
result "values_rewritten: ksplashrc [KSplash] Theme" $?
has "${C}/kscreenlockerrc" "Image=file://${SYS}/wallpapers/Novrin/"
result "values_rewritten: lock screen wallpaper" $?
grep -A1 -F '[Containments][1][Wallpaper]' "${C}/plasma-org.kde.plasma.desktop-appletsrc" | grep -qxF "Image=file://${SYS}/wallpapers/Novrin/" \
    && grep -A1 -F '[Containments][1][General]' "${C}/plasma-org.kde.plasma.desktop-appletsrc" | grep -qxF "Image=file://${SYS}/wallpapers/Aevora/"
result "values_rewritten: desktop wallpaper, and only in the wallpaper group" $?
has "${C}/Kvantum/kvantum.kvconfig" 'theme=NovrinDark'
result "values_rewritten: Kvantum theme" $?
has "${C}/mimeapps.list" 'x-scheme-handler/echo=org.novrin.echo.desktop;' \
    && has "${C}/mimeapps.list" 'inode/directory=org.novrin.files.desktop;org.kde.dolphin.desktop;' \
    && has "${C}/mimeapps.list" 'inode/directory=org.novrin.files.desktop;' \
    && has "${C}/mimeapps.list" 'text/plain=org.aevora.gone.desktop;'
result "values_rewritten: mimeapps.list desktop IDs with a Novrin twin; one without stays" $?
[[ -f "${C}/autostart/org.novrin.welcome.desktop" && ! -e "${C}/autostart/org.aevora.welcome.desktop" ]] \
    && has "${C}/autostart/org.novrin.welcome.desktop" 'Hidden=true' && has "${C}/autostart/org.novrin.welcome.desktop" 'Exec=novrin-welcome' \
    && has "${C}/autostart/mine.desktop" 'Exec=mine'
result "values_rewritten: autostart override follows the new name (still hidden), others untouched" $?
W="${C}/systemd/user/default.target.wants"
[[ "$(readlink "${W}/novrin-shield-realtime.path")" == "${UNITS}/novrin-shield-realtime.path" && ! -L "${W}/aevora-shield-realtime.path" ]] \
    && [[ -L "${W}/aevora-gone.service" && ! -e "${W}/novrin-gone.service" ]]
result "units: a per-user enabled unit is enabled under its Novrin name; one with no twin is left" $?
grep -qxF -- '--user daemon-reload' "${WORK}/systemctl.log" && grep -qxF -- '--user start --no-block novrin-shield-realtime.path' "${WORK}/systemctl.log"
result "units: the re-enabled unit is started for this session" $?

# dirs_moved
[[ "$(cat "${C}/novrin/vpn.conf")" == vpn=on && "$(cat "${H}/.local/state/novrin/update.log")" == x \
    && "$(cat "${H}/.local/share/novrin/vpn/key.conf")" == k && "$(cat "${H}/.local/state/novrin-shield/allowlist")" == a ]] \
    && [[ ! -e "${C}/aevora" && ! -e "${H}/.local/state/aevora" && ! -e "${H}/.local/share/aevora" && ! -e "${H}/.local/state/aevora-shield" ]]
result "dirs_moved: config, state, data (and Shield's state) folders move to their novrin names" $?

# idempotent_second_run
tree > "${WORK}/one"
run; rc=$?
tree > "${WORK}/two"
[[ ${rc} -eq 0 ]] && cmp -s "${WORK}/one" "${WORK}/two"
result "idempotent_second_run: a second run leaves a byte-identical tree" $?

# keeps_existing_target
fresh
mkdir -p "${C}/novrin"; echo mine > "${C}/novrin/x"
printf '[Desktop Entry]\nName=Mine\n' > "${C}/autostart/org.novrin.welcome.desktop"
echo theirs > "${C}/aevora/x"
run
[[ "$(cat "${C}/novrin/x")" == mine && "$(cat "${C}/aevora/x")" == theirs ]] \
    && grep -qF "kept ${C}/aevora/x: ${C}/novrin/x exists" "${WORK}/log"
result "keeps_existing_target: ~/.config/novrin/x survives, ~/.config/aevora (with its x) stays, logged" $?
# merges_missing_entries: something at login made ~/.local/state/novrin before the update ran.
[[ "$(cat "${C}/novrin/vpn.conf")" == vpn=on && ! -e "${C}/aevora/vpn.conf" ]]
result "merges_missing_entries: an entry missing in the existing new folder moves in" $?
mkdir -p "${H}/.local/state/novrin"; echo stamp > "${H}/.local/state/novrin/stamp"
mkdir -p "${H}/.local/state/aevora"; echo old > "${H}/.local/state/aevora/stamp"; echo n > "${H}/.local/state/aevora/new.log"
run
[[ "$(cat "${H}/.local/state/novrin/new.log")" == n && "$(cat "${H}/.local/state/novrin/stamp")" == stamp \
    && "$(cat "${H}/.local/state/aevora/stamp")" == old && ! -e "${H}/.local/state/aevora/new.log" ]] \
    && grep -qF "kept ${H}/.local/state/aevora/stamp: ${H}/.local/state/novrin/stamp exists" "${WORK}/log"
result "merges_missing_entries: missing entries move, a clash stays in the old folder and is logged" $?
rm "${H}/.local/state/novrin/stamp"; run
[[ ! -e "${H}/.local/state/aevora" && "$(cat "${H}/.local/state/novrin/stamp")" == old ]]
result "merges_missing_entries: once nothing clashes the old folder empties and goes" $?
has "${C}/autostart/org.novrin.welcome.desktop" 'Name=Mine' && [[ -f "${C}/autostart/org.aevora.welcome.desktop" ]]
result "keeps_existing_target: an autostart file already at the new name is not overwritten" $?

# appletsrc_plugins_rewritten: widgets named before the rename load as placeholders that do not
# report their old type, so the update renames plugin= before plasmashell reads the file. The
# applet ids stay, so settings, shortcuts, panel order and desktop positions stay with them.
fresh
mkdir -p "${SYS}/plasma/plasmoids/org.novrin.dock" "${SYS}/plasma/plasmoids/org.novrin.weather"
A="${C}/plasma-org.kde.plasma.desktop-appletsrc"
cat > "${A}" <<'EOT'
[ActionPlugins][0]
RightButton;NoModifier=org.kde.contextmenu

[Containments][1]
activityId=a1
formfactor=0
location=0
plugin=org.kde.plasma.folder

[Containments][1][Applets][31]
immutability=1
plugin=org.aevora.weather

[Containments][1][Applets][31][Configuration][General]
city=Lagos

[Containments][1][Applets][31][Configuration][General][Units]
temperature=C

[Containments][1][General]
ItemGeometries-1920x1080=Applet-31:1200,80,320,240,0;
ItemGeometriesHorizontal=Applet-31:1200,80,320,240,0;

[Containments][2]
location=4
plugin=org.kde.panel

[Containments][2][Applets][40]
immutability=1
plugin=org.aevora.dock

[Containments][2][Applets][40][Configuration][General]
launchers=applications:org.kde.konsole.desktop
magnification=1.75

[Containments][2][Applets][40][Shortcuts]
global=Meta+D

[Containments][2][Applets][41]
plugin=org.aevora.gone

[Containments][2][General]
AppletOrder=40;41
EOT
sed -e 's/^plugin=org\.aevora\.weather$/plugin=org.novrin.weather/' -e 's/^plugin=org\.aevora\.dock$/plugin=org.novrin.dock/' "${A}" > "${WORK}/appletsrc.want"
run
cmp -s "${A}" "${WORK}/appletsrc.want" && grep -qxF 'plugin=org.aevora.gone' "${A}" && grep -qF 'org.aevora.gone' "${WORK}/log"
result "appletsrc_plugins_rewritten: plugin= names the twin, ids and every other byte unchanged, a missing twin stays" $?
run
cmp -s "${A}" "${WORK}/appletsrc.want"
result "appletsrc_plugins_rewritten: a second run changes nothing" $?

# tray_lists_rewritten: the tray's item lists live on its inner containment ([Containments][8],
# reached from the panel's tray through SystrayContainmentId). Items with an installed twin are
# renamed in place, in order; a duplicate left by the rename keeps its first position; an item
# without a twin and every other item stay as they are.
fresh
for p in storage shield vpn; do mkdir -p "${SYS}/plasma/plasmoids/org.novrin.${p}"; done
A="${C}/plasma-org.kde.plasma.desktop-appletsrc"
cat > "${A}" <<'EOT'
[Containments][2]
location=3
plugin=org.kde.panel

[Containments][2][Applets][5]
immutability=1
plugin=org.kde.plasma.systemtray

[Containments][2][Applets][5][Configuration]
SystrayContainmentId=8

[Containments][8]
formfactor=2
location=3
plugin=org.kde.plasma.private.systemtray

[Containments][8][Applets][21]
immutability=1
plugin=org.aevora.vpn

[Containments][8][Applets][22]
plugin=org.aevora.gone

[Containments][8][General]
extraItems=org.aevora.storage,org.novrin.storage,org.kde.plasma.volume,org.aevora.shield
hiddenItems=org.kde.plasma.clipboard,org.aevora.gone,org.kde.plasma.clipboard
knownItems=org.novrin.vpn,org.aevora.vpn,org.kde.plasma.battery
shownItems=org.kde.kdeconnect,org.kde.plasma.volume,org.kde.plasma.networkmanagement,org.kde.plasma.battery,org.aevora.storage,org.aevora.shield,org.aevora.vpn
EOT
sed -e 's/^plugin=org\.aevora\.vpn$/plugin=org.novrin.vpn/' \
    -e 's/^extraItems=.*/extraItems=org.novrin.storage,org.kde.plasma.volume,org.novrin.shield/' \
    -e 's/^knownItems=.*/knownItems=org.novrin.vpn,org.kde.plasma.battery/' \
    -e 's/^shownItems=.*/shownItems=org.kde.kdeconnect,org.kde.plasma.volume,org.kde.plasma.networkmanagement,org.kde.plasma.battery,org.novrin.storage,org.novrin.shield,org.novrin.vpn/' \
    "${A}" > "${WORK}/tray.want"
run
cmp -s "${A}" "${WORK}/tray.want" && grep -qF 'org.aevora.gone' "${WORK}/log"
result "tray_lists_rewritten: the Chuwi's shownItems name the Novrin widgets, in order; a missing twin and other items stay; duplicates keep the first" $?
run
cmp -s "${A}" "${WORK}/tray.want"
result "tray_lists_rewritten: a second run changes nothing" $?

# untouched_unrelated
fresh
printf '[General]\nColorScheme=BreezeDark\n\n[Icons]\nTheme=breeze-dark\n' > "${C}/kdeglobals"
cp "${C}/kdeglobals" "${WORK}/kdeglobals.before"
run
cmp -s "${C}/kdeglobals" "${WORK}/kdeglobals.before"
result "untouched_unrelated: a kdeglobals with no Aevora values is byte-identical afterwards" $?

# Installed next to the other once-per-person updates.
grep -qxF "put \"\${RUNTIME}/kconf_update/novrin-rename.upd\" /usr/share/kconf_update/novrin-rename.upd" "${BUILD}" \
    && grep -qxF "put \"\${RUNTIME}/kconf_update/novrin-rename.py\" /usr/share/kconf_update/novrin-rename.py" "${BUILD}"
result "build.sh installs the update and its script" $?

echo "novrin rename config: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
