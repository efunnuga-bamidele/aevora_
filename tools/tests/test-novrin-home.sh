#!/usr/bin/env bash
# Acceptance cases for novrin-home (the Home launcher helper), with a fake application
# folder and stand-ins for the programs it starts.
# Usage: bash tools/tests/test-novrin-home.sh [path-to-novrin-home]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/novrin-home}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
same() {  # same DESCRIPTION ACTUAL EXPECTED
    if [[ "$2" == "$3" ]]; then result "$1" 0; else result "$1" 1; echo "     got: $2"; fi
}
logged() {  # logged PATTERN: wait up to 3 s for a detached stand-in to log PATTERN
    for _ in $(seq 30); do grep -q -- "$1" "${LOG}" 2>/dev/null && return 0; sleep 0.1; done
    return 1
}
app() {  # app DIR FILE [extra lines]: write a desktop entry
    local dir="$1" file="$2"; shift 2
    mkdir -p "$(dirname "${dir}/${file}")"
    { echo "[Desktop Entry]"; echo "Type=Application"; echo "Exec=true"; printf '%s\n' "$@"; } > "${dir}/${file}"
}
mkdir -p "${WORK}/bin" "${WORK}/home"
SYS="${WORK}/share/applications"; USR="${WORK}/home/.local/share/applications"
app "${SYS}" org.kde.konsole.desktop "Name=Konsole" "Name[de]=Terminal" "Icon=utilities-terminal"
app "${SYS}" systemsettings.desktop "Name=System Settings" "Icon=preferences-system"
app "${SYS}" org.kde.dolphin.desktop "Name=Dolphin" "Icon=system-file-manager"
app "${SYS}" hidden.desktop "Name=Hidden helper" "NoDisplay=true"
app "${SYS}" gnome-only.desktop "Name=GNOME only" "OnlyShowIn=GNOME;"
app "${SYS}" overridden.desktop "Name=Overridden"
app "${USR}" overridden.desktop "Name=Overridden" "Hidden=true"
app "${SYS}" kde/okular.desktop "Name=Okular" "Icon=okular"
app "${SYS}" missing-tool.desktop "Name=Missing tool" "TryExec=no-such-program-novrin"
app "${SYS}" tabbed.desktop "Name=Tab	Name" "Icon=x"
printf '[Desktop Entry]\nType=Link\nName=A link\nURL=https://example.org\n' > "${SYS}/link.desktop"
for t in gio notify-send waydroid wl-copy qdbus-qt6 loginctl systemctl; do fake "$t" <<< 'exit 0'; done
# The host's own programs without Novrin's helpers and Waydroid: on an installed Novrin,
# /usr/bin/novrin-echo-native would otherwise answer the "without ECHO" cases.
mkdir -p "${WORK}/sys"
IFS=: read -r -a host_path <<< "${PATH}"
for dir in "${host_path[@]}"; do
    for prog in "${dir}"/*; do
        name="${prog##*/}"
        case "${name}" in novrin-*|waydroid) continue ;; esac
        [[ -x "${prog}" && ! -e "${WORK}/sys/${name}" ]] && ln -s "${prog}" "${WORK}/sys/${name}"
    done
done
export PATH="${WORK}/bin:${WORK}/sys" HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" \
       XDG_DATA_HOME="${WORK}/home/.local/share" XDG_DATA_DIRS="${WORK}/share" CALLS="${LOG}" LANG=C
FAVS="${WORK}/home/.config/novrin/home-favourites"

out="$(python3 "${SCRIPT}" apps)"
ids="$(cut -f1 <<< "${out}" | sort | paste -sd,)"
same "apps lists only what KDE should show (hidden, other-desktop, overridden, links and missing tools left out)" \
    "${ids}" "kde-okular.desktop,org.kde.dolphin.desktop,org.kde.konsole.desktop,systemsettings.desktop,tabbed.desktop"

same "apps are sorted by name and a tab inside a name cannot break the columns" \
    "$(cut -f2 <<< "${out}" | paste -sd,)" "Dolphin,Konsole,Okular,System Settings,Tab Name"

# Waydroid's own launcher for the old ECHO phone app (still installed in Waydroid from before
# E15) is left out: the native ECHO is the only ECHO. Its launchers for other Android apps stay.
app "${USR}" waydroid.org.novrin.pocket.desktop "Name=Novrin ECHO" "Categories=X-WayDroid-App;"
app "${USR}" waydroid.com.example.notes.desktop "Name=Notes" "Categories=X-WayDroid-App;"
wids="$(python3 "${SCRIPT}" apps | cut -f1 | grep '^waydroid' | paste -sd,)"
rm -f "${USR}/waydroid.org.novrin.pocket.desktop" "${USR}/waydroid.com.example.notes.desktop"
same "apps leaves out Waydroid's copy of ECHO and keeps its other Android apps" "${wids}" "waydroid.com.example.notes.desktop"

grep -qx $'org.kde.konsole.desktop\tKonsole\tutilities-terminal\t1' <<< "${out}"
result "a default favourite is marked in the list" $?

grep -q $'^org.kde.konsole.desktop\tTerminal\t' <<< "$(LANG=de_DE.UTF-8 python3 "${SCRIPT}" apps)"
result "app names follow the user's language" $?

same "first use: the default favourites that are installed, in order" \
    "$(python3 "${SCRIPT}" favourites | paste -sd,)" "org.kde.dolphin.desktop,org.kde.konsole.desktop,systemsettings.desktop"

python3 "${SCRIPT}" favourite add kde-okular.desktop && python3 "${SCRIPT}" favourite remove org.kde.konsole.desktop
same "adding and removing a favourite is kept" \
    "$(python3 "${SCRIPT}" favourites | paste -sd,)" "org.kde.dolphin.desktop,systemsettings.desktop,kde-okular.desktop"

before="$(cat "${FAVS}")"
python3 "${SCRIPT}" favourite add no-such.desktop 2>/dev/null; rc=$?
if [[ ${rc} -eq 2 && "$(cat "${FAVS}")" == "${before}" ]]; then ok=0; else ok=1; fi; result "an unknown app is refused and the favourites stay as they were" "${ok}"

grep -qx '    "org.novrin.chatgpt-desktop.desktop",' "${SCRIPT}"
result "the ChatGPT launcher is one of the default favourites" $?
grep -A1 -xF '    "com.google.Chrome.desktop",' "${SCRIPT}" | tail -n 1 | grep -qxF '    "org.novrin.server-control.desktop",'
result "R44-31: Novrin Server Control is a default favourite, right after the browser (skipped where missing)" $?
grep -q 'applications:org.novrin.chatgpt-desktop.desktop' "${HERE}/../../desktop/shell/runtime/layouts/signature.js"
result "the ChatGPT launcher is in the dock layout" $?

: > "${LOG}"
python3 "${SCRIPT}" launch kde-okular.desktop
logged "gio launch ${SYS}/kde/okular.desktop"; result "launch opens the app from its own entry" $?

: > "${LOG}"
python3 "${SCRIPT}" launch hidden.desktop 2>/dev/null; rc=$?
sleep 0.5
{ [[ ${rc} -eq 2 ]] && ! grep -q "^gio" "${LOG}"; }; result "launch refuses anything that is not a listed app" $?

: > "${LOG}"
python3 "${SCRIPT}" ask "what is the boiler pressure"; rc=$?
{ [[ ${rc} -eq 1 ]] && grep -q "notify-send .*ECHO isn't installed yet" "${LOG}"; }
result "ask without ECHO says so plainly" $?
grep -qx 'echo=missing' <<< "$(python3 "${SCRIPT}" info)"; result "info reports ECHO as missing" $?

# E15: the Android ECHO is gone. Waydroid with the old ECHO phone app still in it, or a stray
# novrin-echo, is not ECHO: Home says ECHO is missing and opens neither.
fake waydroid <<'BODY'
[[ "$1" == status ]] && printf 'Session:\tRUNNING\n'
[[ "$1 ${2:-}" == "app list" ]] && echo "Name: Novrin ECHO" && echo "packageName: org.novrin.pocket"
exit 0
BODY
fake novrin-echo <<< 'exit 0'
mkdir -p "${WORK}/home/.config/novrin"; echo 'package=org.novrin.pocket' > "${WORK}/home/.config/novrin/echo.conf"
grep -qx 'echo=missing' <<< "$(python3 "${SCRIPT}" info)"; result "info knows only the native ECHO (Android ECHO in Waydroid: missing)" $?
: > "${LOG}"
python3 "${SCRIPT}" ask "what is the boiler pressure"; rc=$?
sleep 0.5
{ [[ ${rc} -eq 1 ]] && grep -q "notify-send .*ECHO isn't installed yet" "${LOG}" \
  && ! grep -q -e "^novrin-echo " -e "^waydroid" -e "^wl-copy" "${LOG}"; }
result "ask without the native ECHO opens neither Waydroid nor novrin-echo" $?
rm -f "${WORK}/home/.config/novrin/echo.conf"

# Release seven: the native ECHO is "the" ECHO. Home's box, its chips and Open hand over to it,
# the question after --ask as one argument.
cat > "${WORK}/bin/novrin-echo-native" <<'SH'
#!/usr/bin/bash
if [[ $# -gt 0 ]]; then printf '%s\0' "$@"; fi > "${CALLS}.args"
echo "novrin-echo-native $*" >> "${CALLS}"
SH
chmod +x "${WORK}/bin/novrin-echo-native"
native_args() {  # wait up to 3 s for the stand-in, then print its arguments as a Python list
    logged "^novrin-echo-native" && python3 -I -c 'import sys; print(open(sys.argv[1], "rb").read().split(b"\0")[:-1])' "${LOG}.args"
}
grep -qx 'echo=native' <<< "$(python3 "${SCRIPT}" info)"; result "info reports the native ECHO when it is installed" $?
: > "${LOG}"
python3 "${SCRIPT}" ask "it's 5 bar; \$(touch pwned) is that ok" "--help"
same "ask hands the question to the native ECHO after --ask, as one argument" \
    "$(native_args)" "[b'--ask', b\"it's 5 bar; \$(touch pwned) is that ok --help\"]"
{ ! grep -q -e "^novrin-echo " -e "waydroid" "${LOG}" && [[ ! -e pwned ]]; }
result "nothing else is opened when the native ECHO is there" $?
: > "${LOG}"
python3 "${SCRIPT}" ask
same "Open (no question) starts the native ECHO without --ask" "$(native_args)" "[]"
mv "${WORK}/bin/novrin-echo-native" "${WORK}/novrin-echo-native.off"

: > "${LOG}"
python3 "${SCRIPT}" power restart
grep -q "qdbus-qt6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptReboot" "${LOG}"
result "restart asks through KDE's own confirmation screen" $?

: > "${LOG}"
python3 "${SCRIPT}" power explode 2>/dev/null; rc=$?
{ [[ ${rc} -eq 2 ]] && [[ ! -s "${LOG}" ]]; }; result "an unknown power action is refused and nothing runs" $?

echo "novrin-home: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
