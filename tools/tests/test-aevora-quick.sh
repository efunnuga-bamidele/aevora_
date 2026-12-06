#!/usr/bin/env bash
# Acceptance cases for aevora-quick (the Control Centre helper), with stand-ins for the
# system tools it calls. Usage: bash tools/tests/test-aevora-quick.sh [path-to-aevora-quick]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${1:-${HERE}/../../desktop/shell/runtime/bin/aevora-quick}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin" "${WORK}/home"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
fake kreadconfig6 <<'BODY'
case "$*" in
    *--file*) cat "${FAKEROOT}/widgetstyle" 2>/dev/null ;;   # kdeglobals: [KDE] widgetStyle
    *) cat "${FAKEROOT}/lnf" 2>/dev/null ;;
esac
BODY
fake kwriteconfig6 <<< 'exit 0'
fake plasma-apply-lookandfeel <<'BODY'
printf '%s' "$2" > "${FAKEROOT}/lnf"
BODY
for t in nmcli wpctl qdbus-qt6 bluetoothctl; do fake "$t" <<< 'exit 1'; done
export PATH="${WORK}/bin:${PATH}" HOME="${WORK}/home" XDG_CONFIG_HOME="${WORK}/home/.config" CALLS="${LOG}" FAKEROOT="${WORK}"

printf 'org.aevora.ember.desktop' > "${WORK}/lnf"
out="$(bash "${SCRIPT}" status)"
grep -qx 'theme=ember' <<< "${out}"; result "status reports the active Aevora theme" $?

printf 'org.kde.breeze.desktop' > "${WORK}/lnf"
out="$(bash "${SCRIPT}" status)"
grep -qx 'theme=dawn' <<< "${out}"; result "a non-Aevora theme reads as dawn" $?

: > "${LOG}"; printf 'org.aevora.ember.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style
grep -q -- "kwriteconfig6 --file ${WORK}/home/.config/Kvantum/kvantum.kvconfig --group General --key theme AevoraEmberDark$" "${LOG}"
result "sync-style points Kvantum at the Ember dark theme, named in full" $?

: > "${LOG}"; printf 'org.aevora.dusk.desktop' > "${WORK}/lnf"
bash "${SCRIPT}" sync-style
grep -q -- "--key theme AevoraDark$" "${LOG}"; result "Dusk names AevoraDark in full (widgetStyle is kvantum)" $?
printf 'org.aevora.dawn.desktop' > "${WORK}/lnf"; : > "${LOG}"
bash "${SCRIPT}" sync-style
grep -q -- "--key theme Aevora$" "${LOG}"; result "Dawn names Aevora" $?

# R7-1: kdeglobals without [KDE] widgetStyle made Qt fall back to kvantum-dark (white, unstyled menus).
KG="--file ${WORK}/home/.config/kdeglobals --group KDE --key widgetStyle kvantum"
: > "${LOG}"; rm -f "${WORK}/widgetstyle"
bash "${SCRIPT}" sync-style
grep -qx "kwriteconfig6 ${KG}" "${LOG}"; result "sync-style writes widgetStyle=kvantum into kdeglobals when it is absent" $?
: > "${LOG}"; echo kvantum-dark > "${WORK}/widgetstyle"
bash "${SCRIPT}" sync-style
grep -qx "kwriteconfig6 ${KG}" "${LOG}"; result "sync-style replaces a different widgetStyle (kvantum-dark)" $?
: > "${LOG}"; echo kvantum > "${WORK}/widgetstyle"
bash "${SCRIPT}" sync-style
! grep -q "^kwriteconfig6 .*--key widgetStyle" "${LOG}"; result "sync-style leaves widgetStyle=kvantum alone" $?
rm -f "${WORK}/widgetstyle"

# R5 looks that are not Control Centre dots keep their own Kvantum theme (widgetStyle=kvantum).
for pair in mac:AevoraMacDawn macdusk:AevoraMacDusk eleven:AevoraElevenDawn; do
    : > "${LOG}"; printf 'org.aevora.%s.desktop' "${pair%%:*}" > "${WORK}/lnf"
    bash "${SCRIPT}" sync-style
    grep -q -- "--group General --key theme ${pair#*:}$" "${LOG}"
    result "sync-style keeps the ${pair%%:*} look's Kvantum theme ${pair#*:}" $?
done
printf 'org.aevora.macdusk.desktop' > "${WORK}/lnf"
out="$(bash "${SCRIPT}" status)"
grep -qx 'theme=macdusk' <<< "${out}"; result "status reports a Mac look as itself, not dawn" $?
bash "${SCRIPT}" theme mac 2>/dev/null; rc=$?
if [[ ${rc} -eq 2 ]]; then ok=0; else ok=1; fi; result "theme mac is not a picker choice (refused)" "${ok}"

: > "${LOG}"
bash "${SCRIPT}" theme graphite
{ grep -q "plasma-apply-lookandfeel -a org.aevora.graphite.desktop" "${LOG}" && grep -q -- "--key theme AevoraGraphiteDark$" "${LOG}"; }
result "theme graphite applies the Global Theme and matches the style" $?

: > "${LOG}"
bash "${SCRIPT}" theme neon 2>/dev/null; rc=$?
{ [[ ${rc} -eq 2 ]] && ! grep -q plasma-apply "${LOG}"; }; result "an unknown theme is refused and nothing changes" $?

bash "${SCRIPT}" volume 101 2>/dev/null; rc=$?
if [[ ${rc} -eq 2 ]]; then ok=0; else ok=1; fi; result "volume above 100 is refused" "${ok}"

# Phone tile: shown and opened only where KDE Connect is installed.
fake kdeconnect-app <<< 'exit 0'
out="$(bash "${SCRIPT}" status)"
grep -qx 'phone=yes' <<< "${out}"; result "status reports KDE Connect for the Phone tile" $?
fake kdeconnect-cli <<< 'echo 0123abcd'
out="$(bash "${SCRIPT}" status)"
grep -qx 'phone=connected' <<< "${out}"; result "a paired phone in reach reads as connected (green tile)" $?
fake kdeconnect-cli <<< 'echo "No devices found" >&2'
out="$(bash "${SCRIPT}" status)"
grep -qx 'phone=yes' <<< "${out}"; result "no phone in reach leaves the Phone tile off" $?
: > "${LOG}"
bash "${SCRIPT}" phone
grep -qx 'kdeconnect-app ' "${LOG}"; result "phone opens Aevora Link (kdeconnect-app)" $?
mkdir -p "${WORK}/bare"
for t in kreadconfig6 nmcli wpctl qdbus-qt6; do ln -sf "${WORK}/bin/${t}" "${WORK}/bare/${t}"; done
for t in timeout sed head awk; do ln -sf "$(command -v "${t}")" "${WORK}/bare/${t}"; done
out="$(PATH="${WORK}/bare" "$(command -v bash)" "${SCRIPT}" status)"
grep -qx 'phone=' <<< "${out}"; result "without KDE Connect the Phone tile is hidden" $?
PATH="${WORK}/bare" "$(command -v bash)" "${SCRIPT}" phone; rc=$?
if [[ ${rc} -eq 1 ]]; then ok=0; else ok=1; fi; result "phone without KDE Connect fails cleanly" "${ok}"

for t in nmcli wpctl qdbus-qt6 kreadconfig6 kdeconnect-cli; do fake "$t" <<< 'sleep 30'; done
start=$(date +%s); bash "${SCRIPT}" status >/dev/null; took=$(( $(date +%s) - start ))
if [[ ${took} -le 8 ]]; then ok=0; else ok=1; fi
result "status returns within 8 s even when every service hangs (${took} s)" "${ok}"

echo "aevora-quick: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
