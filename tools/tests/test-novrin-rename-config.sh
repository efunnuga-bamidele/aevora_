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
LISTS="${RT}/kconf_update/novrin-tray-and-pins.py"
LISTS_UPD="${RT}/kconf_update/novrin-tray-and-pins.upd"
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
run() {  # [script] the update as kconf_update runs it, against the scratch home; stderr to ${WORK}/log
    local script="${1:-${SCRIPT}}"
    env -i PATH="${BIN}" HOME="${H}" XDG_CONFIG_HOME="${C}" XDG_DATA_HOME="${H}/.local/share" \
        XDG_STATE_HOME="${H}/.local/state" XDG_CACHE_HOME="${H}/.cache" XDG_DATA_DIRS="${SYS}" \
        XDG_CONFIG_DIRS="${XDG}" "${PY}" -I "${script}" 2>"${WORK}/log"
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

# nested_tray_and_pins (the Chuwi, Plasma 6.8): the tray is a containment nested in the panel's
# applet slot, so its lists are in [Containments][P][Applets][T][General] and there is no
# SystrayContainmentId; the dock's pins are launchers= in its [Configuration][General], Start's
# favourites favorites=. Only the items with an installed twin change, in place; nothing else.
nested_fixture() {
    A="${C}/plasma-org.kde.plasma.desktop-appletsrc"
    cat > "${A}" <<'EOT'
[Containments][2823]
formfactor=2
location=3
plugin=org.kde.panel

[Containments][2823][Applets][2829]
formfactor=0
immutability=1
plugin=org.kde.plasma.systemtray
wallpaperplugin=org.kde.image

[Containments][2823][Applets][2829][Applets][2830]
immutability=1
plugin=org.novrin.shield

[Containments][2823][Applets][2829][Applets][2846]
immutability=1
plugin=org.kde.plasma.volume

[Containments][2823][Applets][2829][Applets][2846][Configuration][General]
migrated=true

[Containments][2823][Applets][2829][General]
aevoraAppIconLimit=6
aevoraLastWritten={"hidden":["org.kde.plasma.clipboard"\\,"org.kde.plasma.mediacontroller"]\\,"capped":[]}
extraItems=org.kde.plasma.volume,org.novrin.shield,org.aevora.shield,org.kde.plasma.weather
hiddenItems=org.kde.plasma.clipboard,org.kde.plasma.mediacontroller
shownItems=org.kde.kdeconnect,org.kde.plasma.volume,org.kde.plasma.networkmanagement,org.kde.plasma.battery,org.aevora.storage,org.aevora.shield,org.aevora.vpn

[Containments][2823][Applets][2848]
immutability=1
plugin=org.novrin.start

[Containments][2823][Applets][2848][Configuration][General]
favorites=applications:org.novrin.echo.desktop,applications:org.aevora.echo.desktop,org.aevora.files.desktop,applications:org.aevora.gone.desktop

[Containments][2823][General]
AppletOrder=2848;2829

[Containments][2850]
formfactor=2
location=4
plugin=org.kde.panel

[Containments][2850][Applets][2851]
immutability=1
plugin=org.novrin.dock

[Containments][2850][Applets][2851][Configuration][General]
launchers=preferred://filemanager,applications:com.google.Chrome.desktop,applications:org.kde.konsole.desktop,applications:io.github.kolunmi.Bazaar.desktop,applications:org.aevora.echo.desktop,applications:org.aevora.claude-desktop.desktop,applications:org.aevora.chatgpt-desktop.desktop,applications:org.kde.plasma-systemmonitor.desktop,applications:systemsettings.desktop,applications:brave-browser.desktop
stacks=xdg:DOWNLOAD,xdg:DOCUMENTS

[Containments][2850][General]
AppletOrder=2851
EOT
}
NESTED_SHOWN='shownItems=org.kde.kdeconnect,org.kde.plasma.volume,org.kde.plasma.networkmanagement,org.kde.plasma.battery,org.novrin.storage,org.novrin.shield,org.novrin.vpn'
NESTED_LAUNCHERS='launchers=preferred://filemanager,applications:com.google.Chrome.desktop,applications:org.kde.konsole.desktop,applications:io.github.kolunmi.Bazaar.desktop,applications:org.novrin.echo.desktop,applications:org.novrin.claude-desktop.desktop,applications:org.novrin.chatgpt-desktop.desktop,applications:org.kde.plasma-systemmonitor.desktop,applications:systemsettings.desktop,applications:brave-browser.desktop'
nested_want() {  # nested_want OUT: the fixture as it should be with every twin installed
    sed -e "s|^shownItems=.*|${NESTED_SHOWN}|" -e "s|^launchers=.*|${NESTED_LAUNCHERS}|" \
        -e 's|^extraItems=.*|extraItems=org.kde.plasma.volume,org.novrin.shield,org.kde.plasma.weather|' \
        -e 's#^aevora\(AppIconLimit\|LastWritten\)=#novrin\1=#' \
        -e 's|^favorites=.*|favorites=applications:org.novrin.echo.desktop,org.novrin.files.desktop,applications:org.aevora.gone.desktop|' \
        "${A}" > "$1"
}
nested_twins() {  # every twin the fixture names except org.aevora.gone
    for p in storage shield vpn; do mkdir -p "${SYS}/plasma/plasmoids/org.novrin.${p}"; done
    for a in org.novrin.claude-desktop org.novrin.chatgpt-desktop; do printf '[Desktop Entry]\nName=x\n' > "${SYS}/applications/${a}.desktop"; done
}
fresh; nested_twins; nested_fixture; nested_want "${WORK}/nested.want"
run
cmp -s "${A}" "${WORK}/nested.want"
result "nested_tray_and_pins: the nested tray's shownItems and the dock's launchers name the Novrin ids, in order; every other byte unchanged" $?
grep -qxF 'favorites=applications:org.novrin.echo.desktop,org.novrin.files.desktop,applications:org.aevora.gone.desktop' "${A}" \
    && grep -qxF 'extraItems=org.kde.plasma.volume,org.novrin.shield,org.kde.plasma.weather' "${A}"
result "nested_tray_and_pins: a duplicate the rename makes keeps its first place (tray list and Start favourites, bare id too)" $?
run
cmp -s "${A}" "${WORK}/nested.want"
result "nested_tray_and_pins: a second run changes nothing" $?

# pins_mixed_forms_and_any_prefix: bare and applications:-prefixed forms of one launcher are the same
# pin, so a rename that meets the other form keeps the first; a hyphen-style id (aevora-<name>.desktop)
# is renamed like org.aevora.<name>.desktop, where its twin is installed, and logged only if it is not.
fresh
A="${C}/plasma-org.kde.plasma.desktop-appletsrc"
printf '%s\n' '[Containments][5][Applets][6]' 'plugin=org.novrin.start' '' '[Containments][5][Applets][6][Configuration][General]' \
    'favorites=org.aevora.files.desktop,applications:org.novrin.files.desktop,applications:aevora-claude-code.desktop,applications:aevora-gone.desktop' \
    'launchers=applications:org.novrin.echo.desktop,org.aevora.echo.desktop' > "${A}"
printf '[Desktop Entry]\nName=x\n' > "${SYS}/applications/org.novrin.files.desktop"
printf '[Desktop Entry]\nName=x\n' > "${SYS}/applications/novrin-claude-code.desktop"
printf '[Desktop Entry]\nName=x\n' > "${SYS}/applications/org.novrin.echo.desktop"
run
grep -qxF 'favorites=org.novrin.files.desktop,applications:novrin-claude-code.desktop,applications:aevora-gone.desktop' "${A}" \
    && grep -qxF 'launchers=applications:org.novrin.echo.desktop' "${A}"
result "pins_mixed_forms_and_any_prefix: bare and applications: forms are one pin (first kept); aevora-<name>.desktop renamed" $?
! grep -qF 'novrin-claude-code.desktop is not installed' "${WORK}/log" && grep -qF 'aevora-gone.desktop' "${WORK}/log"
result "pins_mixed_forms_and_any_prefix: only the pin with no twin is logged" $?

fresh; nested_fixture
for p in storage shield; do mkdir -p "${SYS}/plasma/plasmoids/org.novrin.${p}"; done
printf '[Desktop Entry]\nName=x\n' > "${SYS}/applications/org.novrin.claude-desktop.desktop"
run
grep -qxF 'shownItems=org.kde.kdeconnect,org.kde.plasma.volume,org.kde.plasma.networkmanagement,org.kde.plasma.battery,org.novrin.storage,org.novrin.shield,org.aevora.vpn' "${A}" \
    && grep -qF 'applications:org.novrin.echo.desktop,applications:org.novrin.claude-desktop.desktop,applications:org.aevora.chatgpt-desktop.desktop,' "${A}" \
    && grep -qF 'org.aevora.vpn' "${WORK}/log" && grep -qF 'org.aevora.chatgpt-desktop.desktop' "${WORK}/log"
result "nested_tray_and_pins: an item whose twin is not installed stays where it is, and is logged" $?

# tray_cap_keys: the tray cap (lib/novrin/tray-cap.js) reads novrinAppIconLimit, novrinCappedItems,
# novrinUserReleased and novrinLastWritten from the tray's General group; machines renamed from the
# old brand still store them under the old prefix, so the cap saw no limit. Same groups as the lists
# (inner and nested); the value stays byte for byte; a key already at the new name wins and the old
# line goes; nothing else changes.
fresh; nested_twins; nested_fixture; nested_want "${WORK}/nested.want"
run
grep -qxF 'novrinAppIconLimit=6' "${A}" \
    && grep -qxF 'novrinLastWritten={"hidden":["org.kde.plasma.clipboard"\\,"org.kde.plasma.mediacontroller"]\\,"capped":[]}' "${A}" \
    && ! grep -q '^aevora\(AppIconLimit\|CappedItems\|UserReleased\|LastWritten\)=' "${A}" && cmp -s "${A}" "${WORK}/nested.want"
result "tray_cap_keys: the nested tray's aevoraAppIconLimit and aevoraLastWritten become novrin keys, values intact, nothing else changes" $?
run
cmp -s "${A}" "${WORK}/nested.want"
result "tray_cap_keys: a second run changes nothing" $?
fresh; nested_twins; nested_fixture
sed -i -e 's|^aevoraAppIconLimit=6$|aevoraAppIconLimit=6\nnovrinAppIconLimit=3\naevoraCappedItems=a;b\naevoraUserReleased=x|' "${A}"
run
grep -qxF 'novrinAppIconLimit=3' "${A}" && ! grep -q '^aevoraAppIconLimit=' "${A}" \
    && [[ "$(grep -c '^novrinAppIconLimit=' "${A}")" -eq 1 ]] && grep -qxF 'novrinCappedItems=a;b' "${A}" \
    && grep -qxF 'novrinUserReleased=x' "${A}" && grep -qxF 'novrinLastWritten={"hidden":["org.kde.plasma.clipboard"\\,"org.kde.plasma.mediacontroller"]\\,"capped":[]}' "${A}"
result "tray_cap_keys: a key already at the new name is kept and the old line is dropped; the other keys are renamed" $?
cp "${A}" "${WORK}/keys.once"; run
cmp -s "${A}" "${WORK}/keys.once"
result "tray_cap_keys: a second run over that file changes nothing" $?
fresh; nested_twins
cat > "${C}/plasma-org.kde.plasma.desktop-appletsrc" <<'EOT'
[Containments][8][General]
aevoraAppIconLimit=5

[Containments][9][Applets][4][Configuration][General]
aevoraAppIconLimit=7

[Containments][9][General]
aevoraAppIconLimit=8
EOT
A="${C}/plasma-org.kde.plasma.desktop-appletsrc"
run
printf '[Containments][8][General]\nnovrinAppIconLimit=5\n\n[Containments][9][Applets][4][Configuration][General]\naevoraAppIconLimit=7\n\n[Containments][9][General]\nnovrinAppIconLimit=8\n' | cmp -s - "${A}"
result "tray_cap_keys: the inner containment's keys are renamed too; a group that is not a tray General is left alone" $?

# rename_lists_rerun: machines where the first pass already ran (kconf_update keeps its Id) get the
# list rewrite from a second update with its own Id, which touches nothing but those lists.
[[ -f "${LISTS}" && -f "${LISTS_UPD}" ]] && has "${LISTS_UPD}" 'Id=novrin-2027-01-rename-lists' \
    && has "${LISTS_UPD}" 'Script=novrin-tray-and-pins.py,python3' && ! grep -q '^Id=novrin-2027-01-rename$' "${LISTS_UPD}"
result "rename_lists_rerun: a second update (Id novrin-2027-01-rename-lists) runs novrin-tray-and-pins.py" $?
fresh; nested_twins; nested_fixture; nested_want "${WORK}/nested.want"
cp "${C}/kdeglobals" "${WORK}/kdeglobals.before"
run "${LISTS}"; rc=$?
[[ ${rc} -eq 0 ]] && cmp -s "${A}" "${WORK}/nested.want" && cmp -s "${C}/kdeglobals" "${WORK}/kdeglobals.before" \
    && [[ -d "${C}/aevora" && -f "${C}/autostart/org.aevora.welcome.desktop" ]]
result "rename_lists_rerun: it rewrites the tray lists and pins and nothing else (settings, folders, autostart stay)" $?
run "${LISTS}"
cmp -s "${A}" "${WORK}/nested.want"
result "rename_lists_rerun: a second run changes nothing" $?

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
grep -qxF "put \"\${RUNTIME}/kconf_update/novrin-tray-and-pins.upd\" /usr/share/kconf_update/novrin-tray-and-pins.upd" "${BUILD}" \
    && grep -qxF "put \"\${RUNTIME}/kconf_update/novrin-tray-and-pins.py\" /usr/share/kconf_update/novrin-tray-and-pins.py" "${BUILD}"
result "build.sh installs the list-rewrite update and its script" $?

echo "novrin rename config: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
