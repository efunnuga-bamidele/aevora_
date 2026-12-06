#!/usr/bin/env bash
# R7-6/R8-2: QML cannot call VirtualDesktopInfo.requestActivate (not Q_INVOKABLE in plasma-workspace
# 6.8). Workspace switching goes through KWin's D-Bus property via `aevora-quick desktop <id>`.
# Usage: bash tools/tests/test-workspaces.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }

# 1. No QML id declared as VirtualDesktopInfo may have requestActivate/requestAddDesktop called on it.
bad=""
while IFS= read -r f; do
    while IFS= read -r id; do
        grep -nE "\b${id}\.request(Activate|AddDesktop|RemoveDesktop)\(" "$f" && bad="${bad} ${f}"
    done < <(grep -oP 'VirtualDesktopInfo\s*\{\s*id:\s*\K\w+' "$f")
done < <(grep -rl 'VirtualDesktopInfo' "${RUNTIME}" --include=*.qml)
[[ -z "${bad}" ]]; result "no QML calls requestActivate on a VirtualDesktopInfo" $?

# 2. R8-2: the Pager's QML module (plasma.applet.org.kde.plasma.pager) is private to its applet
#    plugin and cannot be imported by another plasmoid (the Chuwi logged the failed import), so no
#    plasmoid imports it; switchTo runs `aevora-quick desktop <id>` with the id VirtualDesktopInfo gives.
for p in org.aevora.workspaces org.aevora.home; do
    d="${RUNTIME}/plasmoids/${p}/contents/ui"
    ! grep -rq 'plasma\.applet\.org\.kde\.plasma\.pager' "${d}"; result "${p} does not import the pager module" $?
    [[ ! -e "${d}/DesktopSwitcher.qml" ]]; result "${p} has no DesktopSwitcher.qml left to install" $?
    grep -q '"aevora-quick desktop " + id' "${d}/main.qml"; result "${p} switchTo runs aevora-quick desktop <id>" $?
    grep -q 'desktops.desktopIds\[index\]' "${d}/main.qml"; result "${p} takes the id from VirtualDesktopInfo" $?
done
echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
