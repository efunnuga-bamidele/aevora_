#!/usr/bin/env bash
# Render a Novrin Plasma look in a disposable nested KDE session and save a 1920x1080 shot.
#
#   tools/look-screenshot.sh <look-id> <out.png> [--open-start] [--open-app <command>]
#
# <look-id> is the part of org.novrin.<look-id>.desktop (dawn, eleven, mac, ...).
# --open-app starts <command> (dolphin, systemsettings, konsole, ...) in the session once the shell is
# up and waits for its main window before the shot. There is no right click / context menu option:
# nothing available in the nested session can synthesise input (no ydotool/kdotool; uinput would
# reach the live session).
# The look's runtime pieces are taken from this checkout, laid out as /usr/share would be under
# .scratch/look-root/share, and put first in XDG_DATA_DIRS. The session has its own private bus
# (a dbus-daemon with a bus config that only listens on a socket in the session's own
# XDG_RUNTIME_DIR and activates nothing), a fresh HOME and XDG_* directories, an empty environment
# (no WAYLAND_DISPLAY, DISPLAY or DBUS_SESSION_BUS_ADDRESS of the live desktop) and a virtual KWin
# output. Nothing talks to the live session's bus. KWin and Plasma run on the host (through
# distrobox-host-exec when run from a container: a Novrin host has dbus-broker, which needs
# systemd, but no dbus-daemon, so the bus daemon comes from where this script runs). Every process of the
# session is recorded by pid and any still running at the end is stopped by that pid.
set -euo pipefail

die() { echo "look-screenshot: $*" >&2; exit 1; }
[[ $# -ge 2 ]] || die "usage: $0 <look-id> <out.png> [--open-start] [--open-app <command>]"
LOOK=$1
OUT=$2
shift 2
OPEN_START=0
OPEN_APP=
while [[ $# -gt 0 ]]; do
    case $1 in
        --open-start) OPEN_START=1 ;;
        --open-app)
            [[ $# -ge 2 ]] || die "--open-app needs a command"
            OPEN_APP=$2
            shift ;;
        *) die "unknown option: $1" ;;
    esac
    shift
done
[[ ${LOOK} =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]] || die "look id must be lower-case letters and digits, hyphen-joined: ${LOOK}"
# The command is run by the session's sh, split on spaces: plain words only, nothing the shell expands.
[[ -z ${OPEN_APP} || ${OPEN_APP} =~ ^[A-Za-z0-9][A-Za-z0-9._/=:\ -]*$ ]] \
    || die "--open-app takes a command of plain words: ${OPEN_APP}"

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
RUNTIME=${REPO}/desktop/shell/runtime
ART=${REPO}/desktop/shell/artwork
LNF=org.novrin.${LOOK}.desktop
[[ -d ${RUNTIME}/look-and-feel/${LNF} ]] || die "no look ${LNF} in ${RUNTIME}/look-and-feel"
mkdir -p "$(dirname "${OUT}")"
OUT=$(cd "$(dirname "${OUT}")" && pwd)/$(basename "${OUT}")

ROOT=${REPO}/.scratch/look-root
SHARE=${ROOT}/share
SESSION=${ROOT}/session
# Only this script's own scratch tree under the gitignored .scratch is replaced.
rm -rf "${SHARE}" "${SESSION}" "${ROOT}/inner.sh" "${ROOT}/host.sh" "${ROOT}/bus.conf" "${ROOT}/pids.top" \
    "${ROOT}/pids.tree" "${ROOT}/app.cmd" "${ROOT:?}/bin"

# --- the look's runtime pieces, where build.sh puts them under /usr/share ----------------------
mkdir -p "${SHARE}/plasma/look-and-feel" "${SHARE}/plasma/desktoptheme" "${SHARE}/plasma/plasmoids" \
    "${SHARE}/color-schemes" "${SHARE}/wallpapers" "${SHARE}/novrin/layouts" "${SHARE}/icons"
cp -r "${RUNTIME}/desktoptheme/." "${SHARE}/plasma/desktoptheme/"
cp -r "${RUNTIME}/plasmoids/." "${SHARE}/plasma/plasmoids/"
cp "${RUNTIME}/color-schemes/"*.colors "${SHARE}/color-schemes/"
cp "${RUNTIME}/layouts/signature.js" "${RUNTIME}/layouts/classic.js" "${RUNTIME}/layouts/developer.js" \
    "${SHARE}/novrin/layouts/"
cp -r "${RUNTIME}/icons/." "${SHARE}/icons/"
# Lucent's Golden Gate icons are generated at image build time (build.sh): the same here, from the
# host's WhiteSur, with Novrin's status icons linked in as the image links them.
if [[ ${LOOK} == lucent || ${LOOK} == lucent-dark ]]; then
    WS=/usr/share/icons/WhiteSur
    [[ -d ${WS} ]] || WS=/run/host/usr/share/icons/WhiteSur
    [[ -d ${WS}/apps/scalable ]] || die "Lucent's icons need WhiteSur in /usr/share/icons"
    APPS=/usr/share/applications
    [[ -d /run/host${APPS} ]] && APPS=/run/host${APPS}
    printf 'GPL-3.0: see WhiteSur-icon-theme\n' > "${ROOT}/COPYING"
    python3 -I "${RUNTIME}/tools/make-goldengate-icons.py" --src "${WS}" --out "${SHARE}/icons" \
        --applications "${APPS}" --license "${ROOT}/COPYING" --source-note look-screenshot --sizes 48,64,128 \
        --status-from "${SHARE}/icons/Novrin/scalable/status" "${SHARE}/icons/NovrinDark/scalable/status" \
        --extra org.kde.dolphin system-file-manager org.kde.konsole utilities-terminal systemsettings \
                preferences-system plasmadiscover org.kde.discover brave-browser org.kde.elisa \
        --dark-invert brave-browser com.brave.Browser >/dev/null
fi
mkdir -p "${SHARE}/aurorae/themes"   # the window frames, as build.sh puts them in /usr/share/aurorae/themes
cp -r "${RUNTIME}/aurorae/." "${SHARE}/aurorae/themes/"
# Task Manager's Startup apps page and its face (build.sh: /usr/share/ksysguard/sensorfaces and
# /usr/share/plasma-systemmonitor), and the helper the face runs, first on the session's PATH.
mkdir -p "${SHARE}/ksysguard/sensorfaces" "${SHARE}/plasma-systemmonitor" "${ROOT}/bin"
cp -r "${RUNTIME}/sensorfaces/." "${SHARE}/ksysguard/sensorfaces/"
cp "${RUNTIME}/systemmonitor/"*.page "${SHARE}/plasma-systemmonitor/"
cp "${RUNTIME}/bin/novrin-startup" "${ROOT}/bin/"
for wp in "${ART}"/wallpapers/*/; do
    wp=$(basename "${wp}")
    mkdir -p "${SHARE}/wallpapers/${wp}/contents/images"
    cp "${ART}/wallpapers/${wp}/metadata.json" "${SHARE}/wallpapers/${wp}/"
    cp "${ART}/wallpapers/${wp}/contents/images/3840x2160.png" "${SHARE}/wallpapers/${wp}/contents/images/"
    # The Glass wallpapers are dark only: they have no images_dark.
    if [[ -e "${ART}/wallpapers/${wp}/contents/images_dark/3840x2160.png" ]]; then
        mkdir -p "${SHARE}/wallpapers/${wp}/contents/images_dark"
        cp "${ART}/wallpapers/${wp}/contents/images_dark/3840x2160.png" "${SHARE}/wallpapers/${wp}/contents/images_dark/"
    fi
done
for lnf_dir in "${RUNTIME}"/look-and-feel/*/; do
    lnf=$(basename "${lnf_dir}")
    dest=${SHARE}/plasma/look-and-feel/${lnf}
    mkdir -p "${dest}/contents/layouts"
    cp "${lnf_dir}/metadata.json" "${dest}/"
    cp "${lnf_dir}/contents/defaults" "${dest}/contents/"
    # As build.sh: Eleven has the Classic (taskbar) layout, every other look the Signature one.
    layout=signature.js
    [[ ${lnf} == org.novrin.eleven.desktop ]] && layout=classic.js
    cat "${RUNTIME}/layouts/global-theme-prelude.js" "${RUNTIME}/layouts/${layout}" \
        > "${dest}/contents/layouts/org.kde.plasma.desktop-layout.js"
done

# --- a fresh, private session environment -----------------------------------------------------
mkdir -p "${SESSION}/home" "${SESSION}/config" "${SESSION}/data" "${SESSION}/cache" "${SESSION}/state"
# The Kvantum themes, as build.sh installs them in /usr/share/Kvantum (with its <Theme>Dark
# aliases). Kvantum looks for themes only in $XDG_CONFIG_HOME/Kvantum, ~/.themes and a built-in
# /usr/share, never in XDG_DATA_DIRS, so they go in the session's own config: otherwise Qt apps
# would draw the host's installed themes. The theme the look picks is written into
# kvantum.kvconfig by novrin-quick sync-style in the session, as novrin-style-sync does.
KV=${SESSION}/config/Kvantum
mkdir -p "${KV}"
cp "${RUNTIME}/kvantum/kvantum.kvconfig" "${KV}/kvantum.kvconfig"
for kv_dir in "${RUNTIME}"/kvantum/*/; do
    theme=$(basename "${kv_dir}")
    mkdir -p "${KV}/${theme}"
    cp "${kv_dir}/${theme}.kvconfig" "${kv_dir}/${theme}.svg" "${KV}/${theme}/"
done
for kv_dir in "${RUNTIME}"/kvantum/*/; do
    theme=$(basename "${kv_dir}")
    [[ ${theme} == *Dark || -d ${KV}/${theme}Dark ]] && continue
    target=${theme}
    [[ ${theme} == *Dawn ]] && target=${theme%Dawn}Dusk
    mkdir -p "${KV}/${theme}Dark"
    for ext in kvconfig svg; do
        ln -s "../${target}/${target}.${ext}" "${KV}/${theme}Dark/${theme}Dark.${ext}"
    done
done
# Lucent's KWin settings are written by `novrin-quick theme`, not by the look package: the same
# corners and button row here, so the shot shows the frame as a person who picked it sees it.
if [[ ${LOOK} == lucent || ${LOOK} == lucent-dark ]]; then
    mkdir -p "${SESSION}/config"
    printf '[Round-Corners]\nSize=16\nInactiveCornerRadius=16\n\n[org.kde.kdecoration2]\nButtonsOnLeft=\nButtonsOnRight=IAX\n' \
        >> "${SESSION}/config/kwinrc"
fi
printf '%s\n' "${OPEN_APP}" > "${ROOT}/app.cmd"
# The runtime directory holds the bus and Wayland sockets, whose paths must stay under 108 bytes,
# so it is a fresh 0700 directory in /tmp (shared with the host), removed again on exit.
RUNTIME_DIR=$(mktemp -d /tmp/novrin-look-XXXXXX)
trap 'rm -rf "${RUNTIME_DIR}"' EXIT

# Runs inside the nested KWin, on its private bus: apply the look, start the shell, take the shot.
cat > "${ROOT}/inner.sh" <<'EOF_INNER'
#!/bin/sh
# $1 scratch root, $2 look package, $3 output file, $4 open the launcher (1/0),
# $5 novrin-quick of this checkout; $S/app.cmd the app to open (empty: none)
S=$1 LNF=$2 OUT=$3 OPEN=$4 QUICK=$5
APP=$(cat "$S/app.cmd")
log() { echo "[look-screenshot] $*" >&2; }
snapshot() {  # every descendant of the recorded session root: "pid comm" lines
    ps -eo pid=,ppid=,comm= | awk -v root="$(cat "$S/pids.top")" '
        { parent[$1] = $2; comm[$1] = $3; n[NR] = $1 }
        END {
            keep[root] = 1
            do { added = 0
                 for (i = 1; i <= NR; i++) { p = n[i]
                     if (!(p in keep) && (parent[p] in keep)) { keep[p] = 1; added = 1 } }
            } while (added)
            for (p in keep) if (p in comm) print p, comm[p]
        }' > "$S/pids.tree.new" && mv "$S/pids.tree.new" "$S/pids.tree"
}
log "bus $DBUS_SESSION_BUS_ADDRESS, wayland $WAYLAND_DISPLAY"
plasma-apply-lookandfeel -a "$LNF" >&2 || log "plasma-apply-lookandfeel failed"
bash "$QUICK" sync-style >&2 || log "novrin-quick sync-style failed"
log "kvantum $(grep '^theme=' "$XDG_CONFIG_HOME/Kvantum/kvantum.kvconfig")"
wait_name() {  # $1 bus name: up to 60 s
    i=0
    until qdbus-qt6 "$1" / >/dev/null 2>&1; do
        i=$((i + 1)); [ "$i" -ge 60 ] && { log "$1 did not come up"; return 1; }
        sleep 1
    done
}
# The private bus activates nothing, so the shell's daemons are started here.
/usr/libexec/kactivitymanagerd >"$S/kactivitymanagerd.log" 2>&1 &
KAMD_PID=$!
wait_name org.kde.ActivityManager
# The System widget (org.novrin.sysmon) reads its sensors from ksystemstats.
ksystemstats >"$S/ksystemstats.log" 2>&1 &
KSS_PID=$!
wait_name org.kde.ksystemstats1
QT_FORCE_STDERR_LOGGING=1 plasmashell --no-respawn >"$S/plasmashell.log" 2>&1 &
SHELL_PID=$!
wait_name org.kde.plasmashell
sleep 12
kill -0 "$SHELL_PID" 2>/dev/null || log "plasmashell exited"
log "shell: $(qdbus-qt6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
    'print(desktops().length + " desktops, " + panels().length + " panels")' 2>&1)"
snapshot
APP_PID=
if [ -n "$APP" ]; then
    # shellcheck disable=SC2086  # app.cmd holds plain words (checked), split on purpose
    $APP >"$S/app.log" 2>&1 &
    APP_PID=$!
    snapshot
    # Its window: a KDE app puts each main window on the bus as /<app>/<Class>_<n> once it exists.
    svc='' win='' i=0
    while [ -z "$win" ] && [ "$i" -lt 60 ]; do
        for name in $(qdbus-qt6 2>/dev/null | sed "s/^ *//" | grep '^org\.kde\.'); do
            [ "$(qdbus-qt6 org.freedesktop.DBus / org.freedesktop.DBus.GetConnectionUnixProcessID "$name" 2>/dev/null)" \
                = "$APP_PID" ] || continue
            svc=$name
            win=$(qdbus-qt6 "$name" 2>/dev/null | sed "s/^ *//" | grep -E '^/[^/]+/[^/]+_[0-9]+$' | head -n 1)
            break
        done
        i=$((i + 1)); [ -n "$win" ] || sleep 1
    done
    if [ -n "$win" ]; then log "app window $svc $win"; else log "no window from $APP (pid $APP_PID)"; fi
    sleep 6   # mapped, laid out and painted
    snapshot
fi
if [ "$OPEN" = 1 ]; then
    qdbus-qt6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu >&2 \
        || log "activateLauncherMenu failed"
    sleep 4
fi
spectacle -b -n -f -o "$OUT" >&2 || log "spectacle failed"
snapshot
# shellcheck disable=SC2086  # APP_PID is empty without --open-app
kill $APP_PID "$SHELL_PID" "$KAMD_PID" "$KSS_PID" 2>/dev/null
# shellcheck disable=SC2086
wait $APP_PID "$SHELL_PID" "$KAMD_PID" "$KSS_PID" 2>/dev/null
exit 0
EOF_INNER
chmod 0755 "${ROOT}/inner.sh"

# Runs on the host: records its own pid (it becomes timeout, the root of the host-side tree).
# plasma-apply-lookandfeel writes most of a look (icon theme, widget style, Plasma style, cursor,
# window decoration) into $XDG_CONFIG_HOME/kdedefaults, which startplasma puts first in
# XDG_CONFIG_DIRS; without it the session would read /etc/xdg's Dawn defaults instead (light icons
# on Dusk's dark bar). Only the colour groups go straight into kdeglobals.
cat > "${ROOT}/host.sh" <<'EOF_HOST'
#!/bin/sh
S=$1 LNF=$2 OUT=$3 OPEN=$4 DATA=$5 BUS=$6 RUN=$7 QUICK=$8
echo $$ > "$S/pids.top"
X=$S/session
exec timeout -k 10 300 env -i PATH="$S/bin:/usr/bin:/bin" LANG=C.UTF-8 DBUS_SESSION_BUS_ADDRESS="$BUS" \
    HOME="$X/home" XDG_CONFIG_HOME="$X/config" XDG_DATA_HOME="$X/data" XDG_CACHE_HOME="$X/cache" \
    XDG_STATE_HOME="$X/state" XDG_RUNTIME_DIR="$RUN" XDG_DATA_DIRS="$DATA" \
    XDG_CONFIG_DIRS="$X/config/kdedefaults:/etc/xdg" \
    XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 \
    kwin_wayland --virtual --width 1920 --height 1080 --no-lockscreen \
        --exit-with-session "$S/inner.sh $S $LNF $OUT $OPEN $QUICK"
EOF_HOST
chmod 0755 "${ROOT}/host.sh"

# The private bus: one socket in the session's runtime directory, no service activation.
BUS_SOCKET=${RUNTIME_DIR}/bus
cat > "${ROOT}/bus.conf" <<EOF_BUS
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path=${BUS_SOCKET}</listen>
  <auth>EXTERNAL</auth>
  <pidfile>${SESSION}/bus.pid</pidfile>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF_BUS

HOST=()
if [[ -e /run/.containerenv || -e /.dockerenv ]]; then
    command -v distrobox-host-exec >/dev/null || die "in a container without distrobox-host-exec"
    HOST=(distrobox-host-exec)
fi
command -v dbus-daemon >/dev/null || die "dbus-daemon not found"

rm -f "${OUT}"
status=0
# The private bus daemon runs where this script runs, forked and recorded by pid (bus.pid). It is
# not the parent of the host command: distrobox-host-exec itself needs the caller's own bus.
env -i PATH=/usr/bin:/bin dbus-daemon --config-file="${ROOT}/bus.conf" --fork
"${HOST[@]}" /bin/sh "${ROOT}/host.sh" "${ROOT}" "${LNF}" "${OUT}" "${OPEN_START}" \
    "${SHARE}:/usr/local/share:/usr/share" "unix:path=${BUS_SOCKET}" "${RUNTIME_DIR}" \
    "${RUNTIME}/bin/novrin-quick" > "${ROOT}/session.log" 2>&1 || status=$?
# Stop the private bus daemon by its recorded pid (if the pid still names dbus-daemon).
bus_pid=$(cat "${SESSION}/bus.pid")
[[ $(cat "/proc/${bus_pid}/comm" 2>/dev/null) == dbus-daemon ]] && kill "${bus_pid}"

# Stop whatever of the recorded session tree is still running, by pid (and only if the pid still
# names the same program).
leftover=0
if [[ -s ${ROOT}/pids.tree ]]; then
    while read -r pid comm; do
        if "${HOST[@]}" sh -c "[ \"\$(cat /proc/${pid}/comm 2>/dev/null)\" = '${comm}' ]"; then
            echo "stopping leftover ${comm} (pid ${pid})" >&2
            "${HOST[@]}" kill "${pid}" 2>/dev/null || true
            leftover=1
        fi
    done < "${ROOT}/pids.tree"
fi
[[ ${leftover} == 0 ]] || sleep 2

[[ -s ${OUT} ]] || die "no screenshot (session exit ${status}); see ${ROOT}/session.log and ${ROOT}/plasmashell.log"
echo "${OUT}"
