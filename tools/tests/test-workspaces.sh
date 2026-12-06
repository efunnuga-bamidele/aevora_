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

# 2. The pager import lives only in DesktopSwitcher.qml (loaded through a Loader), so a failed
#    import cannot break main.qml; main.qml switches via switchTo.
for p in org.aevora.workspaces org.aevora.home; do
    d="${RUNTIME}/plasmoids/${p}/contents/ui"
    ! grep -q '^import plasma\.applet\.org\.kde\.plasma\.pager' "${d}/main.qml"; result "${p} main.qml does not import the pager module" $?
    grep -q '^import plasma\.applet\.org\.kde\.plasma\.pager' "${d}/DesktopSwitcher.qml"; result "${p} DesktopSwitcher.qml imports the pager module" $?
    grep -q 'changePage(' "${d}/DesktopSwitcher.qml"; result "${p} DesktopSwitcher.qml calls changePage" $?
    grep -q 'source: "DesktopSwitcher.qml"' "${d}/main.qml"; result "${p} loads DesktopSwitcher through a Loader" $?
    grep -q 'switchTo(' "${d}/main.qml"; result "${p} main.qml switches via switchTo" $?
done
echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
