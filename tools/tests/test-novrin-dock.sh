#!/usr/bin/env bash
# Acceptance cases for novrin-dock (and `novrin-quick dock`), with a stand-in qdbus that records
# the script sent to the desktop shell and runs it against the stand-in panels of
# test-plasma-update-dock.js' kind (here: just the reply line).
# Usage: bash tools/tests/test-novrin-dock.sh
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
to="$(sed -n '1s/^var NOVRIN_DOCK_TO = "\(.*\)";$/\1/p' "${SENT}")"
grep -q 'print("novrin-dock: apply ' "${SENT}" && to=apply
echo "novrin-dock: ${to} ${REPLY_COUNT:-1}"
EOF
chmod +x "${WORK}/bin/qdbus-qt6"
MAGNIFY="${HERE}/../../desktop/shell/runtime/plasmoids/org.novrin.dock/contents/code/magnify.js"
APPLY="${HERE}/../../desktop/shell/runtime/lib/novrin/dock-apply.js"
export PATH="${WORK}/bin:${BIN}:${PATH}" SENT="${WORK}/sent.js" NOVRIN_DOCK_SCRIPT="${UPDATE}" NOVRIN_DOCK_MAGNIFY="${MAGNIFY}" NOVRIN_DOCK_APPLY="${APPLY}"

out="$(bash "${BIN}/novrin-dock" classic)"; st=$?
[[ ${st} -eq 0 && "${out}" == "novrin-dock: dock is now classic" ]]
result "classic: asks the shell and reports the change" $?
[[ "$(head -n1 "${SENT}")" == 'var NOVRIN_DOCK_TO = "classic";' ]] && [[ "$(tail -n +2 "${SENT}")" == "$(cat "${UPDATE}")" ]]
result "classic: sends the update script itself, told to go to classic" $?

out="$(REPLY_COUNT=0 bash "${BIN}/novrin-dock" novrin)"; st=$?
[[ ${st} -eq 0 && "${out}" == *"no dock to change"* ]]
result "novrin: says so when there is nothing to change" $?

err="$(REPLY_COUNT=unavailable bash "${BIN}/novrin-dock" novrin 2>&1 >/dev/null)"; st=$?
[[ ${st} -eq 1 && "${err}" == *"not installed; nothing changed"* ]]
result "novrin: an uninstalled dock is an error, nothing changed" $?

bash "${BIN}/novrin-dock" sideways 2>/dev/null; [[ $? -eq 2 ]]
result "anything else is refused with usage" $?
: > "${SENT}"
bash "${BIN}/novrin-dock" 2>/dev/null; [[ $? -eq 2 && ! -s "${SENT}" ]]
result "no argument: usage, nothing sent" $?

NOVRIN_DOCK_SCRIPT="${WORK}/missing.js" bash "${BIN}/novrin-dock" classic 2>/dev/null; [[ $? -eq 1 ]]
result "a missing update script is an error" $?

# R8-4: `apply` sends the dock's geometry module (without its QML pragma) and the apply script.
out="$(bash "${BIN}/novrin-dock" apply)"; st=$?
[[ ${st} -eq 0 && "${out}" == "novrin-dock: settings applied" ]]
result "apply: asks the shell and reports" $?
{ ! grep -q '^\.pragma library$' "${SENT}"; } && grep -q '^function strutThickness(o) {$' "${SENT}" \
    && [[ "$(tail -n "$(wc -l < "${APPLY}")" "${SENT}")" == "$(cat "${APPLY}")" ]]
result "apply: sends magnify.js (pragma dropped) followed by dock-apply.js" $?
out="$(REPLY_COUNT=0 bash "${BIN}/novrin-dock" apply)"; st=$?
[[ ${st} -eq 0 && "${out}" == *"no Novrin Dock to apply settings to"* ]]
result "apply: says so when there is no Novrin Dock" $?
NOVRIN_DOCK_APPLY="${WORK}/missing.js" bash "${BIN}/novrin-dock" apply 2>/dev/null; [[ $? -eq 1 ]]
result "apply: a missing apply script is an error" $?
if command -v node >/dev/null; then
    bash "${BIN}/novrin-dock" apply >/dev/null
    node -e 'const vm=require("vm"),fs=require("fs");const out=[];vm.runInNewContext(fs.readFileSync(process.argv[1],"utf8"),{panels:()=>[],knownWidgetTypes:["org.novrin.dock","org.novrin.dockstrut"],print:(s)=>out.push(s)});if(out[0]!=="novrin-dock: apply 0")process.exit(1)' "${SENT}"
    result "apply: the script sent runs and reports" $?
fi

out="$(bash "${BIN}/novrin-quick" dock novrin)"; st=$?
[[ ${st} -eq 0 && "${out}" == "novrin-dock: dock is now novrin" ]] && [[ "$(head -n1 "${SENT}")" == 'var NOVRIN_DOCK_TO = "novrin";' ]]
result "novrin-quick dock novrin hands over to novrin-dock" $?

# The script sent really is runnable by the shell's engine: run it (node) against no panels.
if command -v node >/dev/null; then
    node -e 'const vm=require("vm"),fs=require("fs");const out=[];vm.runInNewContext(fs.readFileSync(process.argv[1],"utf8"),{panels:()=>[],gridUnit:18,knownWidgetTypes:["org.novrin.dock"],print:(s)=>out.push(s)});if(out[0]!=="novrin-dock: novrin 0")process.exit(1)' "${SENT}"
    result "the script sent runs and reports" $?
fi

# Release six (Chuwi, 6 Dec): in a panel the widget is sized from its own root Layout, and Plasma
# builds the dock's view only once the widget has a size; without a root width the dock never showed.
QML="$(dirname "$0")/../../desktop/shell/runtime/plasmoids/org.novrin.dock/contents/ui/main.qml"
root_block="$(awk '/^PlasmoidItem \{/{f=1} f&&/^    [A-Za-z]+[A-Za-z.]*:/{print} /^    TaskManager\.TasksModel/{exit}' "${QML}")"
grep -q '^    Layout.minimumWidth: Magnify.length(' <<< "${root_block}" && grep -q '^    Layout.fillHeight: true' <<< "${root_block}"
result "the widget asks for its resting width on its root item, so Plasma builds the dock" $?

echo "novrin-dock: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
