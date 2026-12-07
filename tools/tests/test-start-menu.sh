#!/usr/bin/env bash
# Aevora Start (the Eleven look's Start menu) and the AI category it shows.
#  - Every AI app lands in the AI menu: the rules of desktop/shell/runtime/ai/menu/aevora-ai.menu
#    (installed to applications-merged, so KDE's menus and Start's categories both have it) are
#    evaluated against the Categories= of every AI launcher the repository ships, and against the
#    desktop ids of the local AI apps the AI bundle installs from Flathub (they carry no Aevora
#    category, so the menu must name them).
#  - Start's All apps has category browsing ("All" first, then AI, then KDE's categories) and the
#    lower half of the Pinned page a Recommended section from a recent-usage model.
#  - build.sh asserts each of these on the built image, and those asserts hold for the source.
# Usage: bash tools/tests/test-start-menu.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RT="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
QML="${RT}/plasmoids/org.aevora.start/contents/ui/main.qml"
MENU="${RT}/ai/menu/aevora-ai.menu"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
has() { grep -qF -- "$2" "$1"; }

# --- The AI menu ------------------------------------------------------------------------------
# AI launchers the repository ships: everything under ai/applications, and the shown entries in
# applications/ for an AI assistant (ECHO, ChatGPT, Claude, Copilot, Gemini, DeepSeek, Perplexity).
ai_entries=()
while IFS= read -r f; do
    grep -qx 'NoDisplay=true' "${f}" && continue
    ai_entries+=("${f}")
done < <( { find "${RT}/ai/applications" -name '*.desktop'
            find "${RT}/applications" "${RT}/echo" -name '*.desktop' \
                | grep -iE '/[^/]*(echo|chatgpt|claude|copilot|gemini|deepseek|perplexity)[^/]*\.desktop$'; } | sort -u)
names=" $(for f in "${ai_entries[@]}"; do basename "${f}"; done | tr '\n' ' ')"
missing=""
for want in org.aevora.echo.desktop org.aevora.chatgpt-desktop.desktop org.aevora.claude-desktop.desktop \
            aevora-claude-code.desktop org.aevora.ai.gemini.desktop org.aevora.ai.copilot.desktop \
            org.aevora.ai.deepseek.desktop org.aevora.ai.perplexity.desktop org.aevora.github-copilot.desktop \
            org.aevora.ai.install-local.desktop; do
    [[ "${names}" == *" ${want} "* ]] || missing+=" ${want}"
done
[[ -z "${missing}" ]]
result "the AI launchers are found (${#ai_entries[@]})${missing:+; missing:${missing}}" $?

# Local AI apps the AI bundle installs (Flatpak ids; their exported entry is <id>.desktop).
bundle_ids=()
while IFS='|' read -r id _; do
    [[ -z "${id}" || "${id}" == \#* ]] || bundle_ids+=("${id}")
done < "${RT}/bundles/ai.list"
[[ ${#bundle_ids[@]} -ge 2 ]]
result "the AI bundle's apps are found (${#bundle_ids[@]})" $?

# Evaluate the menu's AI submenu (Include/Exclude with Category, Filename, And, Or, Not, All) for
# each entry: desktop id and Categories=. A Flatpak entry is matched by its desktop id alone.
unmatched="$(python3 - "${MENU}" "${ai_entries[@]}" -- "${bundle_ids[@]}" <<'PY'
import os, sys
import xml.etree.ElementTree as ET

menu, rest = sys.argv[1], sys.argv[2:]
sep = rest.index("--")
files, flatpaks = rest[:sep], rest[sep + 1:]
root = ET.parse(menu).getroot()
ai = [m for m in root.iter("Menu") if (m.findtext("Directory") or "") == "aevora-ai.directory"]
if root.findtext("Name") != "Applications" or len(ai) != 1:
    print("menu: no single AI submenu below Applications")
    sys.exit(0)
ai = ai[0]

def match(rule, did, cats):
    tag = rule.tag
    if tag == "Category":
        return (rule.text or "").strip() in cats
    if tag == "Filename":
        return (rule.text or "").strip() == did
    if tag == "All":
        return True
    kids = list(rule)
    if tag == "And":
        return all(match(k, did, cats) for k in kids)
    if tag in ("Or", "Include", "Exclude"):
        return any(match(k, did, cats) for k in kids)
    if tag == "Not":
        return not any(match(k, did, cats) for k in kids)
    raise SystemExit(f"menu: unknown rule <{tag}>")

def included(did, cats):
    inside = False
    for rule in ai:
        if rule.tag == "Include" and match(rule, did, cats):
            inside = True
        elif rule.tag == "Exclude" and match(rule, did, cats):
            inside = False
    return inside

def categories(path):
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("Categories="):
                return {c for c in line.strip()[len("Categories="):].split(";") if c}
    return set()

for path in files:
    did = os.path.basename(path)
    if not included(did, categories(path)):
        print(f"{did} (Categories={';'.join(sorted(categories(path)))})")
for app in flatpaks:
    if not included(app + ".desktop", set()):
        print(f"{app}.desktop (Flatpak from the AI bundle)")
PY
)"
[[ -n "${unmatched}" ]] && while IFS= read -r line; do echo "     not in AI: ${line}"; done <<< "${unmatched}"
[[ -z "${unmatched}" ]]
result "every AI app is matched by the AI menu (aevora-ai.menu)" $?

has "${RT}/ai/menu/aevora-ai.directory" 'Name=AI'
result "the AI menu is called AI" $?
has "${BUILD}" "put \"\${RUNTIME}/ai/menu/aevora-ai.menu\" /etc/xdg/menus/applications-merged/aevora-ai.menu"
result "build.sh merges the AI menu into the applications menu" $?

# --- Start: categories ------------------------------------------------------------------------
has "${QML}" 'id: categoryList' && has "${QML}" 'property var categories' \
    && has "${QML}" 'i18nc("all the apps, not one category", "All")'
result "Start: All apps has a category list with All first" $?
# Categories are the Kicker root model's groups, the AI group put first, the A-Z list the default.
has "${QML}" 'rootModel.modelForRow(i)' && has "${QML}" 'cats.unshift(ai)' \
    && has "${QML}" 'root.category = -1'
result "Start: categories come from Kicker, AI first, All (A-Z) by default" $?
has "${QML}" 'model: root.showAll ? (root.category < 0 ? root.appsModel : root.categories[root.category].model) : null'
result "Start: choosing a category filters the apps list" $?

# --- Start: Recommended -----------------------------------------------------------------------
has "${QML}" 'Kicker.RecentUsageModel' && has "${QML}" 'id: recentModel'
result "Start: Recommended uses Kicker's recent-usage model" $?
has "${QML}" 'i18n("Recommended")' && has "${QML}" 'readonly property bool hasRecent: recentModel.count > 0' \
    && has "${QML}" 'Math.min(recentModel.count, root.recentMax)' && has "${QML}" 'readonly property int recentMax: 6'
result "Start: Recommended shows at most 6 items and hides when there are none" $?
! grep -nE '#[0-9a-fA-F]{6}\b|"(white|black)"' "${QML}"
result "Start: no hard-coded colours (theme colours only)" $?

# --- build.sh asserts, and they hold for the source ---------------------------------------------
QML_IMG=/usr/share/plasma/plasmoids/org.aevora.start/contents/ui/main.qml
ok=0
for pat in 'Kicker.RecentUsageModel' 'id: categoryList'; do
    has "${BUILD}" "grep -q '${pat}' ${QML_IMG}" || { echo "     build.sh lacks the assert for ${pat}"; ok=1; }
    grep -q "${pat}" "${QML}" || { echo "     the assert for ${pat} fails on the source"; ok=1; }
done
result "build.sh asserts Start's categories and Recommended (and they hold for main.qml)" "${ok}"
ok=0
has "${BUILD}" "assert_line /usr/share/applications/aevora-claude-code.desktop 'Categories=Development;X-Aevora-AI;'" || ok=1
grep -qxF 'Categories=Development;X-Aevora-AI;' "${RT}/applications/aevora-claude-code.desktop" || ok=1
has "${BUILD}" "<Filename>\${id}.desktop</Filename>" || ok=1
for id in "${bundle_ids[@]}"; do has "${MENU}" "<Filename>${id}.desktop</Filename>" || ok=1; done
result "build.sh asserts Claude Code and the bundle's apps are in the AI menu (and they hold)" "${ok}"

echo "start menu: ${pass} passed, ${fail} failed"
exit $(( fail > 0 ))
