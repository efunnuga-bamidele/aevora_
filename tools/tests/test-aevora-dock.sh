#!/usr/bin/env bash
# Acceptance cases for aevora-dock (and `aevora-quick dock`), with a stand-in qdbus that records
# the script sent to the desktop shell and runs it against the stand-in panels of
# test-plasma-update-dock.js' kind (here: just the reply line).
# Usage: bash tools/tests/test-aevora-dock.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="${HERE}/../../desktop/shell/runtime/bin"
UPDATE="${HERE}/../../desktop/shell/runtime/plasma-updates/aevora-2026-12-dock.js"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
mkdir -p "${WORK}/bin"
# qdbus-qt6 stand-in: keeps the script, answers like evaluateScript with what the script prints.
cat > "${WORK}/bin/qdbus-qt6" <<'EOF'
#!/usr/bin/bash
printf '%s' "$4" > "${SENT}"
to="$(sed -n '1s/^var AEVORA_DOCK_TO = "\(.*\)";$/\1/p' "${SENT}")"
grep -q 'print("aevora-dock: apply ' "${SENT}" && to=apply
echo "aevora-dock: ${to} ${REPLY_COUNT:-1}"
EOF
chmod +x "${WORK}/bin/qdbus-qt6"
MAGNIFY="${HERE}/../../desktop/shell/runtime/plasmoids/org.aevora.dock/contents/code/magnify.js"
APPLY="${HERE}/../../desktop/shell/runtime/lib/aevora/dock-apply.js"
export PATH="${WORK}/bin:${BIN}:${PATH}" SENT="${WORK}/sent.js" AEVORA_DOCK_SCRIPT="${UPDATE}" AEVORA_DOCK_MAGNIFY="${MAGNIFY}" AEVORA_DOCK_APPLY="${APPLY}"

out="$(bash "${BIN}/aevora-dock" classic)"; st=$?
[[ ${st} -eq 0 && "${out}" == "aevora-dock: dock is now classic" ]]
result "classic: asks the shell and reports the change" $?
[[ "$(head -n1 "${SENT}")" == 'var AEVORA_DOCK_TO = "classic";' ]] && [[ "$(tail -n +2 "${SENT}")" == "$(cat "${UPDATE}")" ]]
result "classic: sends the update script itself, told to go to classic" $?

out="$(REPLY_COUNT=0 bash "${BIN}/aevora-dock" aevora)"; st=$?
[[ ${st} -eq 0 && "${out}" == *"no dock to change"* ]]
result "aevora: says so when there is nothing to change" $?

err="$(REPLY_COUNT=unavailable bash "${BIN}/aevora-dock" aevora 2>&1 >/dev/null)"; st=$?
[[ ${st} -eq 1 && "${err}" == *"not installed; nothing changed"* ]]
result "aevora: an uninstalled dock is an error, nothing changed" $?

bash "${BIN}/aevora-dock" sideways 2>/dev/null; [[ $? -eq 2 ]]
result "anything else is refused with usage" $?
: > "${SENT}"
bash "${BIN}/aevora-dock" 2>/dev/null; [[ $? -eq 2 && ! -s "${SENT}" ]]
result "no argument: usage, nothing sent" $?

AEVORA_DOCK_SCRIPT="${WORK}/missing.js" bash "${BIN}/aevora-dock" classic 2>/dev/null; [[ $? -eq 1 ]]
result "a missing update script is an error" $?

# R8-4: `apply` sends the dock's geometry module (without its QML pragma) and the apply script.
out="$(bash "${BIN}/aevora-dock" apply)"; st=$?
[[ ${st} -eq 0 && "${out}" == "aevora-dock: settings applied" ]]
result "apply: asks the shell and reports" $?
{ ! grep -q '^\.pragma library$' "${SENT}"; } && grep -q '^function strutThickness(o) {$' "${SENT}" \
    && [[ "$(tail -n "$(wc -l < "${APPLY}")" "${SENT}")" == "$(cat "${APPLY}")" ]]
result "apply: sends magnify.js (pragma dropped) followed by dock-apply.js" $?
out="$(REPLY_COUNT=0 bash "${BIN}/aevora-dock" apply)"; st=$?
[[ ${st} -eq 0 && "${out}" == *"no Aevora Dock to apply settings to"* ]]
result "apply: says so when there is no Aevora Dock" $?
AEVORA_DOCK_APPLY="${WORK}/missing.js" bash "${BIN}/aevora-dock" apply 2>/dev/null; [[ $? -eq 1 ]]
result "apply: a missing apply script is an error" $?
if command -v node >/dev/null; then
    bash "${BIN}/aevora-dock" apply >/dev/null
    node -e 'const vm=require("vm"),fs=require("fs");const out=[];vm.runInNewContext(fs.readFileSync(process.argv[1],"utf8"),{panels:()=>[],knownWidgetTypes:["org.aevora.dock","org.aevora.dockstrut"],print:(s)=>out.push(s)});if(out[0]!=="aevora-dock: apply 0")process.exit(1)' "${SENT}"
    result "apply: the script sent runs and reports" $?
fi

out="$(bash "${BIN}/aevora-quick" dock aevora)"; st=$?
[[ ${st} -eq 0 && "${out}" == "aevora-dock: dock is now aevora" ]] && [[ "$(head -n1 "${SENT}")" == 'var AEVORA_DOCK_TO = "aevora";' ]]
result "aevora-quick dock aevora hands over to aevora-dock" $?

# The script sent really is runnable by the shell's engine: run it (node) against no panels.
if command -v node >/dev/null; then
    node -e 'const vm=require("vm"),fs=require("fs");const out=[];vm.runInNewContext(fs.readFileSync(process.argv[1],"utf8"),{panels:()=>[],gridUnit:18,knownWidgetTypes:["org.aevora.dock"],print:(s)=>out.push(s)});if(out[0]!=="aevora-dock: aevora 0")process.exit(1)' "${SENT}"
    result "the script sent runs and reports" $?
fi

# Release six (Chuwi, 6 Dec): in a panel the widget is sized from its own root Layout, and Plasma
# builds the dock's view only once the widget has a size; without a root width the dock never showed.
QML="$(dirname "$0")/../../desktop/shell/runtime/plasmoids/org.aevora.dock/contents/ui/main.qml"
root_block="$(awk '/^PlasmoidItem \{/{f=1} f&&/^    [A-Za-z]+[A-Za-z.]*:/{print} /^    TaskManager\.TasksModel/{exit}' "${QML}")"
grep -q '^    Layout.minimumWidth: Magnify.length(' <<< "${root_block}" && grep -q '^    Layout.fillHeight: true' <<< "${root_block}"
result "the widget asks for its resting width on its root item, so Plasma builds the dock" $?

echo "aevora-dock: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
