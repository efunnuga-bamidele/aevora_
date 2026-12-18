#!/usr/bin/env bash
# Everyday tools (PROJECT_STATE item 10): Task Manager, Claude Code – Novrin, media players,
# phone link. Checks the runtime files, runs the Claude Code launcher with stand-ins, and checks
# that build.sh installs each piece and asserts it in the built image.
# Cheap and CI-safe: reads the repository only, no image build.
# Usage: bash tools/tests/test-everyday-tools.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
LAUNCHER="${RT}/bin/novrin-claude-code"
ENTRY="${RT}/applications/novrin-claude-code.desktop"
MEDIA="${RT}/flatpak/novrin-media.preinstall"
MIME="${RT}/kde-mimeapps.list"
QML="${RT}/plasmoids/org.novrin.controlcentre/contents/ui/main.qml"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
has() {  # has FILE EXACT-LINE
    grep -qxF -- "$2" "$1" 2>/dev/null
}
builds() {  # builds DESCRIPTION EXACT-LINE: build.sh contains this line
    has "${BUILD}" "$2"; result "$1" $?
}

# --- Task Manager --------------------------------------------------------------------
pinned=0
for layout in signature classic; do
    has "${RT}/layouts/${layout}.js" '    "applications:org.kde.plasma-systemmonitor.desktop",' || pinned=1
done
result "Task Manager is pinned in the Signature dock and the Classic taskbar" "${pinned}"
builds "build.sh renames System Monitor to Task Manager" "rename_app \"\${SYSMON}\" \"Task Manager\""
builds "build.sh adds Ctrl+Shift+Esc to its own shortcut" \
    "sed -i -e '/^\[Desktop Entry\]\$/,/^\[/s/^X-KDE-Shortcuts=.*/X-KDE-Shortcuts=Meta+Esc,Ctrl+Shift+Esc/' \"\${SYSMON}\""
builds "build.sh asserts the name" "assert_line \"\${SYSMON}\" 'Name=Task Manager'"
builds "build.sh asserts the shortcut" "assert_line \"\${SYSMON}\" 'X-KDE-Shortcuts=Meta+Esc,Ctrl+Shift+Esc'"
grep -qF 'Ctrl+Shift+Esc claimed by' "${BUILD}"; result "build.sh checks nothing else claims Ctrl+Shift+Esc" $?
grep -qF '"Task Manager not pinned in the dock"' "${BUILD}"; result "build.sh checks the dock pin in the theme layout" $?

# rename_app, run on a copy: every language renamed, actions untouched.
sed -n '/^rename_app() {/,/^}/p' "${BUILD}" > "${WORK}/rename.sh"
printf '%s\n' '[Desktop Entry]' 'Name=System Monitor' 'Name[en_GB]=System Monitor' 'Name[pt]=Monitor' \
    'Exec=plasma-systemmonitor' '' '[Desktop Action overview]' 'Name=Open Overview Page' \
    'Name[pt]=Abrir' > "${WORK}/app.desktop"
bash -c "source '${WORK}/rename.sh' && rename_app '${WORK}/app.desktop' 'Task Manager'" 2>/dev/null
[[ "$(grep -c '^Name' "${WORK}/app.desktop")" -eq 3 ]] && has "${WORK}/app.desktop" 'Name=Task Manager' \
    && has "${WORK}/app.desktop" 'Name=Open Overview Page' && has "${WORK}/app.desktop" 'Name[pt]=Abrir'
result "rename_app renames the app in every language and keeps its actions' names" $?

# --- Claude Code – Novrin -------------------------------------------------------------
has "${ENTRY}" 'Name=Claude Code – Novrin' && has "${ENTRY}" 'Icon=novrin' \
    && has "${ENTRY}" 'Exec=konsole -e bash -l /usr/bin/novrin-claude-code'
result "launcher entry: owner's name and icon, Konsole with a login shell" $?
builds "build.sh installs the launcher helper" "put_exec \"\${RUNTIME}/bin/novrin-claude-code\" /usr/bin/novrin-claude-code"
builds "build.sh installs the launcher entry" \
    "put \"\${RUNTIME}/applications/novrin-claude-code.desktop\" /usr/share/applications/novrin-claude-code.desktop"
builds "build.sh asserts the launcher command" \
    "assert_line /usr/share/applications/novrin-claude-code.desktop 'Exec=konsole -e bash -l /usr/bin/novrin-claude-code'"
! grep -q 'novrin-claude-code' "${RT}/layouts/signature.js"; result "the launcher is not added to the dock" $?

# The source folder's name from before the rename (one-release fallback), read from compat/ so this
# test carries no old name.
OLD_SOURCE="$(head -n 1 "${RT}/compat/claude-code-old-source")"
[[ -n "${OLD_SOURCE}" && "${OLD_SOURCE}" != */* ]]; result "the old source folder name is one plain folder name" $?
builds "build.sh installs the old source folder name" \
    "put \"\${RUNTIME}/compat/claude-code-old-source\" /usr/share/novrin/compat/claude-code-old-source"
mkdir -p "${WORK}/bin" "${WORK}/home/novrin_" "${WORK}/nobin"
cat > "${WORK}/bin/claude" <<'EOF'
#!/usr/bin/bash
echo "claude $* in $(pwd)" >> "${CALLS}"
[[ "$*" != --continue || -z "${NO_CONVERSATION:-}" ]]
EOF
chmod +x "${WORK}/bin/claude"
run_launcher() {  # run_launcher PATH-DIR [ENV...]
    local dir="$1"; shift
    env -i HOME="${WORK}/home" PATH="${dir}:/usr/bin:/bin" CALLS="${WORK}/calls" NOVRIN_COMPAT_DIR="${RT}/compat" "$@" \
        "$(command -v bash)" "${LAUNCHER}" < /dev/null > "${WORK}/out" 2>&1
}
: > "${WORK}/calls"; run_launcher "${WORK}/bin"
has "${WORK}/calls" "claude --continue in ${WORK}/home/novrin_" && [[ "$(wc -l < "${WORK}/calls")" -eq 1 ]]
result "continues the last conversation in ~/novrin_" $?

: > "${WORK}/calls"; run_launcher "${WORK}/bin" NO_CONVERSATION=1
has "${WORK}/calls" "claude  in ${WORK}/home/novrin_"; result "starts a new conversation when there is none" $?

mkdir -p "${WORK}/home/${OLD_SOURCE}"
: > "${WORK}/calls"; run_launcher "${WORK}/bin"
has "${WORK}/calls" "claude --continue in ${WORK}/home/novrin_"; result "with both source folders it opens ~/novrin_" $?

rmdir "${WORK}/home/novrin_"
: > "${WORK}/calls"; run_launcher "${WORK}/bin"
has "${WORK}/calls" "claude --continue in ${WORK}/home/${OLD_SOURCE}" && ! grep -q 'home folder' "${WORK}/out"
result "with only the pre-rename source folder it opens that one" $?

rmdir "${WORK}/home/${OLD_SOURCE}"
: > "${WORK}/calls"; run_launcher "${WORK}/bin"
has "${WORK}/calls" "claude --continue in ${WORK}/home" \
    && grep -qF "not in ${WORK}/home/novrin_: starting in your home folder" "${WORK}/out"
result "with neither source folder it says so and starts in the home folder" $?

mkdir -p "${WORK}/home/${OLD_SOURCE}"
: > "${WORK}/calls"; run_launcher "${WORK}/bin" NOVRIN_SOURCE="${WORK}/home/missing"
has "${WORK}/calls" "claude --continue in ${WORK}/home" && grep -q 'starting in your home folder' "${WORK}/out"
result "NOVRIN_SOURCE wins: a missing one starts in the home folder, not the old folder" $?
rmdir "${WORK}/home/${OLD_SOURCE}"; mkdir -p "${WORK}/home/novrin_"

: > "${WORK}/calls"; run_launcher "${WORK}/bin" NO_CONVERSATION=1 NOVRIN_CLAUDE_RETRY_WINDOW=0
[[ "$(wc -l < "${WORK}/calls")" -eq 1 ]] && grep -q 'stopped with an error' "${WORK}/out"
result "a conversation that ran and then failed is not followed by a second one" $?

builds "the shortcut daemon reads the edited Task Manager entry" \
    "ln -sf \"\${SYSMON}\" /usr/share/kglobalaccel/org.kde.plasma-systemmonitor.desktop"

# An empty PATH folder: the launcher needs only shell built-ins to get this far.
env -i HOME="${WORK}/home" PATH="${WORK}/nobin" "$(command -v bash)" "${LAUNCHER}" < /dev/null > "${WORK}/out" 2>&1
rc=$?
[[ ${rc} -eq 1 ]] && grep -q 'Claude Code is not installed' "${WORK}/out"
result "without Claude Code it explains and stops (rc ${rc})" $?

# --- Media players ---------------------------------------------------------------------
has "${MEDIA}" '[Flatpak Preinstall org.videolan.VLC]' && has "${MEDIA}" '[Flatpak Preinstall org.kde.elisa]' \
    && [[ "$(grep -c '^Branch=stable$' "${MEDIA}")" -eq 2 && "$(grep -c '^IsRuntime=false$' "${MEDIA}")" -eq 2 ]]
result "VLC and Elisa preinstall from Flathub (stable apps)" $?
builds "build.sh installs the media preinstall" \
    "put \"\${RUNTIME}/flatpak/novrin-media.preinstall\" /usr/share/flatpak/preinstall.d/novrin-media.preinstall"
builds "build.sh asserts the media preinstall" \
    "assert_line /usr/share/flatpak/preinstall.d/novrin-media.preinstall '[Flatpak Preinstall org.kde.elisa]'"
grep -qF 'is not a known MIME type' "${BUILD}"; result "build.sh checks every media type is known to shared-mime-info" $?
defaults="$(sed -n '/^\[Default Applications\]$/,/^\[/p' "${MIME}")"
added="$(sed -n '/^\[Added Associations\]$/,$p' "${MIME}")"
ok=0
for t in video/mp4 video/matroska video/webm video/vnd.avi video/quicktime video/mpeg; do
    grep -qxF "${t}=org.videolan.VLC.desktop" <<<"${defaults}" || ok=1
    grep -qxF "${t}=org.videolan.VLC.desktop;" <<<"${added}" || ok=1
done
result "VLC is the default for common video types" "${ok}"
ok=0
for t in audio/mpeg audio/mp4 audio/flac audio/ogg audio/vnd.wave audio/x-opus+ogg; do
    grep -qxF "${t}=org.kde.elisa.desktop" <<<"${defaults}" || ok=1
    grep -qxF "${t}=org.kde.elisa.desktop;" <<<"${added}" || ok=1
done
result "Elisa is the default for common music types" "${ok}"
grep -qxF 'application/x-ms-dos-executable=org.novrin.windows-app.desktop' <<<"${defaults}"
result "existing Windows-program defaults are kept" $?
# A key appears once in each section (the two sections may carry the same line).
[[ -z "$(grep -E '^[a-z]+/[^=]+=' <<<"${defaults}" | cut -d= -f1 | sort | uniq -d)" \
   && -z "$(grep -E '^[a-z]+/[^=]+=' <<<"${added}" | cut -d= -f1 | sort | uniq -d)" ]]; result "no duplicate entries" $?

# --- Phone link ------------------------------------------------------------------------
builds "build.sh names KDE Connect Novrin Link" \
    'rename_app /usr/share/applications/org.kde.kdeconnect.app.desktop "Novrin Link"'
builds "build.sh opens kdeconnect in the default firewall zone" \
    "firewall-offline-cmd --zone=\"\${FW_ZONE}\" --add-service=kdeconnect"
builds "build.sh asserts the Novrin Link name" \
    "assert_line /usr/share/applications/org.kde.kdeconnect.app.desktop 'Name=Novrin Link'"
grep -qF -- '--query-service=kdeconnect' "${BUILD}" && grep -qF 'ports: 1714-1764/tcp 1714-1764/udp' "${BUILD}"
result "build.sh checks the zone has kdeconnect and its ports" $?
grep -qF 'KDE Connect is no longer a default system tray entry' "${BUILD}"; result "build.sh checks the tray entry is on by default" $?
# The tray is tidied (Dele, 6 Dec: macOS-like, few icons), but the phone link must stay in
# view: listed as shown, never hidden, in the layout and in the update for existing desktops.
tray_ok=0
for f in "${RT}"/layouts/signature.js "${RT}"/plasma-updates/aevora-2026-12-tray.js; do
    grep -qE '"org\.kde\.kdeconnect"' "$f" || { echo "     no kdeconnect in $f"; tray_ok=1; }
    if grep -qE '"org\.kde\.kdeconnect"' <<<"$(grep -A6 -E '(NOVRIN_TRAY_HIDDEN|var hidden) =' "$f")"; then
        echo "     kdeconnect hidden in $f"; tray_ok=1
    fi
done
result "the tidy tray keeps the phone link shown" "${tray_ok}"
grep -qF 'root.run("novrin-quick phone")' "${QML}" && grep -qF 'title: i18n("Phone")' "${QML}" \
    && grep -qF 'visible: root.phone !== ""' "${QML}" && grep -qF 'else if (key === "phone") phone = value;' "${QML}"
result "Control Centre has a Phone tile, shown when KDE Connect is installed" $?

# R49-1: the panel stops above the dock and scrolls (it ran off the bottom of a 1920x1200 screen,
# hiding the last rows behind the dock). The height is capped to the screen, the content scrolls,
# and nothing pins the panel to the full content height any more.
grep -qF 'Layout.preferredHeight: Math.min(fullHeight, screenRoom)' "${QML}" \
    && grep -qF 'Screen.desktopAvailableHeight - Kirigami.Units.gridUnit * 10)' "${QML}" \
    && grep -qF 'Layout.maximumHeight: Layout.preferredHeight' "${QML}" \
    && grep -qxF 'import QtQuick.Window' "${QML}" \
    && grep -qF 'QQC2.ScrollView {' "${QML}" \
    && grep -qF 'width: scroller.availableWidth' "${QML}" && grep -qF 'anchors.margins: Kirigami.Units.smallSpacing' "${QML}" \
    && ! grep -qF 'Layout.preferredHeight: grid.implicitHeight' "${QML}"
result "Control Centre stops above the dock and scrolls when taller than the screen" $?

echo "everyday tools: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
