#!/usr/bin/env bash
# Acceptance cases for aevora-home (the Home launcher helper), with a fake application
# folder and stand-ins for the programs it starts.
# Usage: bash tools/tests/test-aevora-home.sh [path-to-aevora-home]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-home}"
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
app "${SYS}" missing-tool.desktop "Name=Missing tool" "TryExec=no-such-program-aevora"
app "${SYS}" tabbed.desktop "Name=Tab	Name" "Icon=x"
printf '[Desktop Entry]\nType=Link\nName=A link\nURL=https://example.org\n' > "${SYS}/link.desktop"
for t in gio notify-send waydroid wl-copy qdbus-qt6 loginctl systemctl; do fake "$t" <<< 'exit 0'; done
# The host's own programs without Aevora's helpers and Waydroid: on an installed Aevora,
# /usr/bin/aevora-echo would otherwise answer the "without ECHO" cases.
mkdir -p "${WORK}/sys"
IFS=: read -r -a host_path <<< "${PATH}"
for dir in "${host_path[@]}"; do
    for prog in "${dir}"/*; do
        name="${prog##*/}"
        case "${name}" in aevora-*|waydroid) continue ;; esac
        [[ -x "${prog}" && ! -e "${WORK}/sys/${name}" ]] && ln -s "${prog}" "${WORK}/sys/${name}"
    done
done
export PATH="${WORK}/bin:${WORK}/sys" HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" \
       XDG_DATA_HOME="${WORK}/home/.local/share" XDG_DATA_DIRS="${WORK}/share" CALLS="${LOG}" LANG=C
FAVS="${WORK}/home/.config/aevora/home-favourites"

out="$(python3 "${SCRIPT}" apps)"
ids="$(cut -f1 <<< "${out}" | sort | paste -sd,)"
same "apps lists only what KDE should show (hidden, other-desktop, overridden, links and missing tools left out)" \
    "${ids}" "kde-okular.desktop,org.kde.dolphin.desktop,org.kde.konsole.desktop,systemsettings.desktop,tabbed.desktop"

same "apps are sorted by name and a tab inside a name cannot break the columns" \
    "$(cut -f2 <<< "${out}" | paste -sd,)" "Dolphin,Konsole,Okular,System Settings,Tab Name"

# Waydroid's own launcher for the ECHO Android app is left out (ECHO (Android) opens it);
# its launchers for other Android apps stay (R8-8).
app "${USR}" waydroid.org.aevora.pocket.desktop "Name=Aevora ECHO" "Categories=X-WayDroid-App;"
app "${USR}" waydroid.com.example.notes.desktop "Name=Notes" "Categories=X-WayDroid-App;"
wids="$(python3 "${SCRIPT}" apps | cut -f1 | grep '^waydroid' | paste -sd,)"
rm -f "${USR}/waydroid.org.aevora.pocket.desktop" "${USR}/waydroid.com.example.notes.desktop"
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

saved="$(cat "${FAVS}")"
app "${SYS}" org.aevora.claude-desktop.desktop "Name=Claude Desktop"
printf '%s\n' org.kde.dolphin.desktop org.aevora.ai.claude.desktop > "${FAVS}"
same "a saved favourite for a replaced launcher shows its replacement" \
    "$(python3 "${SCRIPT}" favourites | paste -sd,)" "org.kde.dolphin.desktop,org.aevora.claude-desktop.desktop"
rm "${SYS}/org.aevora.claude-desktop.desktop"; printf '%s\n' "${saved}" > "${FAVS}"

before="$(cat "${FAVS}")"
python3 "${SCRIPT}" favourite add no-such.desktop 2>/dev/null; rc=$?
if [[ ${rc} -eq 2 && "$(cat "${FAVS}")" == "${before}" ]]; then ok=0; else ok=1; fi; result "an unknown app is refused and the favourites stay as they were" "${ok}"

# Favourites saved when Claude and ChatGPT were web launchers follow them to the desktop apps.
app "${SYS}" org.aevora.claude-desktop.desktop "Name=Claude" "Icon=org.aevora.ai.claude"
app "${SYS}" org.aevora.chatgpt-desktop.desktop "Name=ChatGPT" "Icon=org.aevora.ai.chatgpt"
cp "${FAVS}" "${WORK}/favs.keep"
printf '%s\n' org.kde.dolphin.desktop org.aevora.ai.claude.desktop org.aevora.ai.chatgpt.desktop \
    org.aevora.claude-desktop.desktop > "${FAVS}"
same "favourites saved for the old web launchers move to the desktop apps, once each" \
    "$(python3 "${SCRIPT}" favourites | paste -sd,)" \
    "org.kde.dolphin.desktop,org.aevora.claude-desktop.desktop,org.aevora.chatgpt-desktop.desktop"
# Release three: favourites saved with Claude but before ChatGPT's app get ChatGPT beside Claude,
# once; taking it out again sticks.
printf '%s\n' org.kde.dolphin.desktop org.aevora.claude-desktop.desktop systemsettings.desktop > "${FAVS}"
/usr/bin/rm -f "${FAVS}.chatgpt-added"
same "saved favourites with Claude get ChatGPT right after it" \
    "$(python3 "${SCRIPT}" favourites | paste -sd,)" \
    "org.kde.dolphin.desktop,org.aevora.claude-desktop.desktop,org.aevora.chatgpt-desktop.desktop,systemsettings.desktop"
printf '%s\n' org.kde.dolphin.desktop org.aevora.claude-desktop.desktop systemsettings.desktop > "${FAVS}"
same "once ChatGPT was added, removing it sticks" \
    "$(python3 "${SCRIPT}" favourites | paste -sd,)" \
    "org.kde.dolphin.desktop,org.aevora.claude-desktop.desktop,systemsettings.desktop"
cp "${WORK}/favs.keep" "${FAVS}"
grep -qx '    "org.aevora.chatgpt-desktop.desktop",' "${SCRIPT}"
result "the ChatGPT launcher is one of the default favourites" $?
grep -q 'applications:org.aevora.chatgpt-desktop.desktop' "${HERE}/../../desktop/shell/runtime/layouts/signature.js"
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

fake waydroid <<'BODY'
[[ "$1" == status ]] && printf 'Session:\tRUNNING\n'
[[ "$1 ${2:-}" == "app list" ]] && echo "Name: Aevora ECHO" && echo "packageName: org.aevora.pocket"
exit 0
BODY
: > "${LOG}"
python3 "${SCRIPT}" ask "what is the boiler pressure"
{ logged "waydroid app launch org.aevora.pocket" && grep -q "wl-copy -- what is the boiler pressure" "${LOG}"; }
result "ask with the Android ECHO opens it and copies the question" $?
grep -qx 'echo=android' <<< "$(python3 "${SCRIPT}" info)"; result "info reports the Android ECHO" $?

mkdir -p "${WORK}/home/.config/aevora"; echo 'package=com.example.echo' > "${WORK}/home/.config/aevora/echo.conf"
grep -qx 'echo=missing' <<< "$(python3 "${SCRIPT}" info)"
result "info looks for the package id aevora-echo remembered (Android running, ECHO gone)" $?
fake waydroid <<'BODY'
[[ "$1" == status ]] && printf 'Session:\tRUNNING\n'
[[ "$1 ${2:-}" == "app list" ]] && echo "Name: ECHO" && echo "packageName: com.example.echo"
exit 0
BODY
grep -qx 'echo=android' <<< "$(python3 "${SCRIPT}" info)"; result "info finds ECHO by its remembered package id" $?

# After a restart Android is stopped and lists nothing: what aevora-echo remembered counts.
fake waydroid <<'BODY'
[[ "$1" == status ]] && printf 'Session:\tSTOPPED\n'
exit 0
BODY
grep -qx 'echo=android' <<< "$(python3 "${SCRIPT}" info)"
result "Android stopped (after a restart): a remembered ECHO still counts as installed" $?
echo "package=\$(touch x) y" > "${WORK}/home/.config/aevora/echo.conf"
grep -qx 'echo=missing' <<< "$(python3 "${SCRIPT}" info)"; result "a damaged echo.conf does not count as ECHO installed" $?
rm -f "${WORK}/home/.config/aevora/echo.conf"

fake aevora-echo <<< 'exit 0'
fake waydroid <<< 'exit 0'
grep -qx 'echo=missing' <<< "$(python3 "${SCRIPT}" info)"; result "the ECHO launcher alone does not count as ECHO installed" $?
: > "${LOG}"
python3 "${SCRIPT}" ask "it's 5 bar; is that ok"
sleep 0.5
{ logged "aevora-echo it's 5 bar; is that ok" && ! grep -q -e "waydroid app launch" -e "notify-send" "${LOG}"; }
result "ask hands over to aevora-echo (which sets ECHO up if needed) with the question as one argument" $?

# Release seven: the native ECHO is "the" ECHO. Home's box, its chips and Open hand over to it,
# the question after --ask as one argument; the Android one is not touched.
cat > "${WORK}/bin/aevora-echo-native" <<'SH'
#!/usr/bin/bash
if [[ $# -gt 0 ]]; then printf '%s\0' "$@"; fi > "${CALLS}.args"
echo "aevora-echo-native $*" >> "${CALLS}"
SH
chmod +x "${WORK}/bin/aevora-echo-native"
native_args() {  # wait up to 3 s for the stand-in, then print its arguments as a Python list
    logged "^aevora-echo-native" && python3 -I -c 'import sys; print(open(sys.argv[1], "rb").read().split(b"\0")[:-1])' "${LOG}.args"
}
grep -qx 'echo=native' <<< "$(python3 "${SCRIPT}" info)"; result "info reports the native ECHO when it is installed" $?
: > "${LOG}"
python3 "${SCRIPT}" ask "it's 5 bar; \$(touch pwned) is that ok" "--help"
same "ask hands the question to the native ECHO after --ask, as one argument" \
    "$(native_args)" "[b'--ask', b\"it's 5 bar; \$(touch pwned) is that ok --help\"]"
{ ! grep -q -e "^aevora-echo " -e "waydroid" "${LOG}" && [[ ! -e pwned ]]; }
result "the Android ECHO is not opened when the native one is there" $?
: > "${LOG}"
python3 "${SCRIPT}" ask
same "Open (no question) starts the native ECHO without --ask" "$(native_args)" "[]"
mv "${WORK}/bin/aevora-echo-native" "${WORK}/aevora-echo-native.off"

: > "${LOG}"
python3 "${SCRIPT}" power restart
grep -q "qdbus-qt6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptReboot" "${LOG}"
result "restart asks through KDE's own confirmation screen" $?

: > "${LOG}"
python3 "${SCRIPT}" power explode 2>/dev/null; rc=$?
{ [[ ${rc} -eq 2 ]] && [[ ! -s "${LOG}" ]]; }; result "an unknown power action is refused and nothing runs" $?

echo "aevora-home: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
