#!/usr/bin/env bash
# R7-6: QML cannot call VirtualDesktopInfo.requestActivate (not Q_INVOKABLE in plasma-workspace 6.8).
# Workspace switching must go through the Pager's PagerModel.changePage.
# Usage: bash tools/tests/test-workspaces.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }

# 1. No QML id declared as VirtualDesktopInfo may have requestActivate/requestAddDesktop called on it.
bad=""
while IFS= read -r f; do
    for id in $(grep -oP 'VirtualDesktopInfo\s*\{\s*id:\s*\K\w+' "$f"); do
        grep -nE "\b${id}\.request(Activate|AddDesktop|RemoveDesktop)\(" "$f" && bad="${bad} ${f}"
    done
done < <(grep -rl 'VirtualDesktopInfo' "${RUNTIME}" --include=*.qml)
[[ -z "${bad}" ]]; result "no QML calls requestActivate on a VirtualDesktopInfo" $?

# 2. Both plasmoids import the pager module and switch with changePage.
for p in org.aevora.workspaces org.aevora.home; do
    f="${RUNTIME}/plasmoids/${p}/contents/ui/main.qml"
    grep -q '^import plasma\.applet\.org\.kde\.plasma\.pager' "$f"; result "${p} imports the pager module" $?
    grep -q 'changePage(' "$f"; result "${p} calls changePage" $?
done
echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
