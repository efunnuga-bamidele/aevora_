#!/usr/bin/env bash
# R42: desktop apps the Server edition leaves out; the Normal edition (personal) keeps them all.
# DeepSeek, Perplexity, Install Local AI Apps, Install Code Editor, Install Engineering Kit, VS Code,
# Waydroid, VLC and Elisa (no media preinstall at all), Bottles, the Netflix web app; the Emoji
# Selector stays installed but hidden. Static checks on build.sh: the novrin_has_desktop_apps helper,
# every install line for these apps inside an `if novrin_has_desktop_apps; then` block, Server's
# seds run on copies of the real files with their counts, and the per-edition assertions.
# Usage: bash tools/tests/test-server-apps.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
RT="${ROOT}/desktop/shell/runtime"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

DEF="$(grep -n -m1 -E '^novrin_has_desktop_apps\(\) \{ \[\[ "\$\{NOVRIN_EDITION:-personal\}" != server \]\]; \}' "${BUILD}" | cut -d: -f1)"
USE="$(grep -n -E 'novrin_has_desktop_apps' "${BUILD}" | grep -v -E '^[0-9]+:novrin_has_desktop_apps\(\)' | head -1 | cut -d: -f1)"
[[ -n "${DEF}" && -n "${USE}" && "${DEF}" -lt "${USE}" ]]
result "build.sh defines novrin_has_desktop_apps (NOVRIN_EDITION != server) before using it" $?

# --- every install line for these apps is inside a guard ------------------------------------------
cat > "${WORK}/markers" <<'M'
put "${RUNTIME}/applications/org.novrin.bundle.${entry}.desktop"
for app in perplexity deepseek install-local; do
put "${RUNTIME}/flatpak/novrin-vscode.preinstall"
put_exec "${RUNTIME}/bin/novrin-vscode"
put "${RUNTIME}/applications/org.novrin.vscode.desktop"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${WD_EXCLUDE}" waydroid
put "${RUNTIME}/systemd/novrin-waydroid.tmpfiles.conf"
firewall-offline-cmd --zone=trusted --add-interface=waydroid0
for icon in deepseek perplexity vscode; do
put "${RUNTIME}/flatpak/novrin-media.preinstall"
put "${RUNTIME}/flatpak/novrin-bottles.preinstall"
put "${RUNTIME}/applications/org.novrin.netflix.desktop"
put "${RUNTIME}/icons/Novrin/scalable/apps/org.novrin.netflix.svg"
M
awk -v markers="${WORK}/markers" -v out="${WORK}" '
    BEGIN { while ((getline m < markers) > 0) { want[++n] = m; seen[n] = 0 } }
    /^if novrin_has_desktop_apps; then$/ { depth++; next }
    /^fi  # novrin_has_desktop_apps$/ { if (--depth < 0) { print "line " NR ": fi without its if" > (out "/bad"); depth = 0 }; next }
    {
        hit = 0
        for (i = 1; i <= n; i++) if (index($0, want[i])) { seen[i]++; hit = 1 }
        if ($0 ~ /^(put|put_exec|dnf) .*(deepseek|perplexity|install-local|bundle\.|vscode|waydroid|netflix|novrin-media|novrin-bottles|videolan|elisa)/) hit = 1
        if (hit && depth == 0) print "line " NR " unguarded: " $0 > (out "/bad")
    }
    END {
        if (depth != 0) print "a guard is never closed" > (out "/bad")
        for (i = 1; i <= n; i++) if (!seen[i]) print "marker missing: " want[i] > (out "/bad")
    }' "${BUILD}"
[[ ! -s "${WORK}/bad" ]]
result "every install line for these apps is inside an if novrin_has_desktop_apps block" $?
[[ -s "${WORK}/bad" ]] && sed 's/^/    /' "${WORK}/bad"
grep -qxF "    novrin_has_desktop_apps || [[ \"\${ifc}\" != waydroid0 ]] || continue  # Server: no Waydroid, no bridge to trust" "${BUILD}"
result "the trusted-zone check skips waydroid0 in Server" $?

# --- Server's seds, run on copies: the line(s) after COMMENT, with FROM replaced by TO ------------
server_line() {  # server_line COMMENT FROM TO
    local line
    line="$(grep -A2 -xF -- "$1" "${BUILD}" | sed -n '2,3p' | sed -z 's/ \\\n */ /')"
    [[ -n "${line}" ]] || { echo "    build.sh has no line after: $1"; return 1; }
    line="${line//"$2"/"$3"}"
    ( eval "${line//novrin_has_desktop_apps/false}" )
}
cp "${RT}/bin/novrin-welcome" "${WORK}/welcome"
server_line '# Server: no local AI apps, so the tour skips their step (five lines: the question over three, the call, fi).' \
        /usr/bin/novrin-welcome "${WORK}/welcome" \
    && grep -qF 'novrin-bundle --choose ai' "${RT}/bin/novrin-welcome" \
    && ! grep -qF 'novrin-bundle' "${WORK}/welcome" && ! grep -qF 'Install AI apps' "${WORK}/welcome" \
    && [[ "$(diff "${RT}/bin/novrin-welcome" "${WORK}/welcome" | grep -c '^<')" -eq 5 ]] \
    && bash -n "${WORK}/welcome" && grep -qF 'novrin-quick theme' "${WORK}/welcome"
result "Server's tour drops the local AI step (five lines) and stays valid bash" $?
server_line '# Server: the tour'"'"'s opening line no longer names Install Local AI Apps.' \
        /usr/bin/novrin-welcome "${WORK}/welcome" \
    && ! grep -qF 'Install Local AI Apps' "${WORK}/welcome" && grep -qF '(Desktop Layout).' "${WORK}/welcome"
result "Server's tour opening line names only Desktop Layout" $?
grep -qxF 'novrin_has_desktop_apps || ! rpm -q Sunshine > /dev/null || rpm -e Sunshine' "${BUILD}" \
    && grep -qF 'echo "Server edition: Sunshine is installed"' "${BUILD}"
result "Server removes Aurora's Sunshine RPM and asserts it is gone" $?
# Loops that install for both editions name only the apps Server keeps.
grep -qxF 'for app in gemini copilot; do' "${BUILD}" \
    && grep -qxF 'for icon in chatgpt claude gemini copilot github-copilot; do' "${BUILD}"
result "the both-editions loops name none of the removed apps (they are in guarded loops)" $?
# shellcheck disable=SC2016 # build.sh's own text, matched literally
grep -qF 'novrin_has_desktop_apps || rm -f "/usr/share/icons/${theme}"/scalable/apps/org.novrin.ai.{deepseek,perplexity,vscode}.svg' "${BUILD}" \
    && grep -qF 'echo "Server edition: icons of removed apps' "${BUILD}"
result "Server drops the removed apps' icons from the Novrin themes and asserts none is left" $?
cp "${RT}/kde-mimeapps.list" "${WORK}/mime"
server_line '# Server: no VLC or Elisa, so their video and audio lines go (each type once per section); those types stay unset.' \
        /etc/xdg/kde-mimeapps.list "${WORK}/mime" \
    && grep -qF 'org.videolan.VLC' "${RT}/kde-mimeapps.list" && grep -qF 'org.kde.elisa' "${RT}/kde-mimeapps.list" \
    && ! grep -qiE 'vlc|elisa' "${WORK}/mime" \
    && [[ "$(diff "${RT}/kde-mimeapps.list" "${WORK}/mime" | grep -c '^<')" -eq 50 ]] \
    && [[ "$(diff "${RT}/kde-mimeapps.list" "${WORK}/mime" | grep -c '^>')" -eq 0 ]]
result "Server's kde-mimeapps.list loses its 24 VLC and 26 Elisa lines and nothing else" $?
cp "${RT}/kde-mimeapps.list" "${WORK}/mime-win"
server_line '# Server: no Bottles, so no Windows-program handler: its five .exe/.msi lines go from each section.' \
        /etc/xdg/kde-mimeapps.list "${WORK}/mime-win" \
    && ! grep -q 'windows-app' "${WORK}/mime-win" \
    && [[ "$(diff "${RT}/kde-mimeapps.list" "${WORK}/mime-win" | grep -c '^<')" -eq 10 ]] \
    && [[ "$(diff "${RT}/kde-mimeapps.list" "${WORK}/mime-win" | grep -c '^>')" -eq 0 ]]
result "Server's kde-mimeapps.list loses its ten Windows-program lines and nothing else" $?
printf '[Desktop Entry]\nName=Emoji Selector\nNoDisplay=false\n\n[Desktop Action x]\nName=X\n' > "${WORK}/emojier"
server_line '# Server: the Emoji Selector (plasma-desktop, kept) is hidden from the menu.' \
        /usr/share/applications/org.kde.plasma.emojier.desktop "${WORK}/emojier" \
    && [[ "$(sed -n 2p "${WORK}/emojier")" == NoDisplay=true && "$(grep -c '^NoDisplay=' "${WORK}/emojier")" -eq 1 ]]
result "Server hides the Emoji Selector with NoDisplay=true (package kept)" $?

# --- the old names (compat) of these apps go in Server: exactly these ten -------------------------
COMPAT="$(grep -o -E "grep -l -E '\^\(exec novrin-vscode [^']*'" "${BUILD}" | head -1 | sed "s/^grep -l -E '//; s/'\$//")"
got="$(cd "${RT}/compat" && grep -l -E "${COMPAT}" bin/* applications/*.desktop 2>/dev/null | sort | tr '\n' ' ')"
pre="applications/org.$(printf '%s' a e v o r a)"
want="${pre}.ai.deepseek.desktop ${pre}.ai.install-local.desktop ${pre}.ai.perplexity.desktop ${pre}.bundle.developer.desktop ${pre}.bundle.engineering.desktop ${pre}.netflix.desktop ${pre}.vscode.desktop ${pre}.windows-app.desktop bin/$(printf '%s' a e v o r a)-run-exe bin/$(printf '%s' a e v o r a)-vscode "
[[ -n "${COMPAT}" && "${got}" == "${want}" ]]
result "build.sh drops exactly the ten old names of these apps in Server" $?
[[ "${got}" == "${want}" ]] || echo "    got: ${got}"

# --- per-edition assertions, after server.sh ---------------------------------------------------------
sed -n '/^# >>> novrin_has_desktop_apps/,/^# <<< novrin_has_desktop_apps/p' "${BUILD}" > "${WORK}/assert"
NORMAL="$(sed -n '/^if novrin_has_desktop_apps; then$/,/^else$/p' "${WORK}/assert")"
SERVER="$(sed -n '/^else$/,/^fi  # novrin_has_desktop_apps$/p' "${WORK}/assert")"
ok=0
for p in org.novrin.ai.deepseek.desktop org.novrin.ai.perplexity.desktop org.novrin.ai.install-local.desktop \
         org.novrin.bundle.developer.desktop org.novrin.bundle.engineering.desktop org.novrin.vscode.desktop /usr/bin/novrin-vscode \
         novrin-vscode.preinstall /usr/bin/waydroid waydroid-container.service novrin-waydroid.conf novrin-media.preinstall \
         novrin-bottles.preinstall org.novrin.netflix.desktop org.novrin.netflix.svg org.novrin.ai.vscode.svg; do
    grep -qF -- "${p}" <<<"${NORMAL}" || { echo "    Normal assertion lacks ${p}"; ok=1; }
    grep -qF -- "${p}" <<<"${SERVER}" || { echo "    Server assertion lacks ${p}"; ok=1; }
done
for p in "[[ -e \"\${p}\" ]]" 'novrin-bundle --choose ai' '-eq 50' 'query-interface=waydroid0'; do
    grep -qF -- "${p}" <<<"${NORMAL}" || { echo "    Normal assertion lacks ${p}"; ok=1; }
done
for p in "[[ ! -e \"\${p}\" && ! -L \"\${p}\" ]]" 'rpm -q waydroid' 'query-interface=waydroid0' "grep -qiE 'vlc|elisa'" \
         'org\.videolan\.VLC|org\.kde\.elisa' 'com\.usebottles\.bottles' "grep -qF 'novrin-bundle' /usr/bin/novrin-welcome" \
         "assert_line /usr/share/applications/org.kde.plasma.emojier.desktop 'NoDisplay=true'"; do
    grep -qF -- "${p}" <<<"${SERVER}" || { echo "    Server assertion lacks ${p}"; ok=1; }
done
SRC="$(grep -n -m1 -F 'source /ctx/server.sh' "${BUILD}" | cut -d: -f1)"
AT="$(grep -n -m1 '^# >>> novrin_has_desktop_apps' "${BUILD}" | cut -d: -f1)"
[[ -n "${SRC}" && -n "${AT}" && "${AT}" -gt "${SRC}" ]] || { echo "    the assertions are not after server.sh"; ok=1; }
[[ "${ok}" -eq 0 ]]
result "build.sh asserts these apps are in Normal and absent from Server, after server.sh" $?

# Normal-only checks of these apps sit behind the predicate (they would fail in Server).
ok=0
for l in "assert_line /usr/share/applications/org.novrin.ai.deepseek.desktop 'Exec=novrin-web-app deepseek'" \
         "assert_line /usr/share/applications/org.novrin.ai.perplexity.desktop 'Exec=novrin-web-app perplexity'" \
         "assert_line /usr/share/applications/org.novrin.netflix.desktop 'Exec=novrin-web-app netflix'" \
         "assert_line /usr/share/applications/org.novrin.vscode.desktop 'Exec=novrin-vscode'" \
         "assert_line /usr/share/flatpak/preinstall.d/novrin-media.preinstall '[Flatpak Preinstall org.videolan.VLC]'" \
         "assert_line /usr/share/flatpak/preinstall.d/novrin-media.preinstall '[Flatpak Preinstall org.kde.elisa]'" \
         "assert_line /etc/xdg/kde-mimeapps.list 'audio/mpeg=org.kde.elisa.desktop'" \
         'test -s /usr/share/flatpak/preinstall.d/novrin-bottles.preinstall' \
         '[[ -x /usr/bin/waydroid ]] || { echo "waydroid missing" >&2; exit 1; }' \
         "[[ \"\$(systemctl is-enabled waydroid-container.service)\" == enabled ]] \\"; do
    L="${l}" awk '/^if novrin_has_desktop_apps; then$/ { d++ } /^fi  # novrin_has_desktop_apps$/ { d-- }
        $0 == ENVIRON["L"] { found = 1; if (d == 0) bad = 1 } END { exit (found && !bad) ? 0 : 1 }' "${BUILD}" \
        || { echo "    not guarded (or missing): ${l}"; ok=1; }
done
grep -qxF "for icon in chatgpt claude gemini copilot github-copilot \$(novrin_has_desktop_apps && echo deepseek perplexity vscode); do" "${BUILD}" || ok=1
[[ "${ok}" -eq 0 ]]
result "the Normal checks of these apps run in Normal only" $?

# Nothing pins these apps (layouts, Home, Start), so no Server drop is needed.
! grep -rqE 'org\.novrin\.(ai\.(deepseek|perplexity|install-local)|bundle\.|vscode|netflix)|com\.visualstudio|videolan|elisa|usebottles|emojier' \
    "${RT}"/layouts/*.js "${RT}/bin/novrin-home" "${RT}/plasmoids/org.novrin.start/contents/config/main.xml"
result "no layout, Home favourite or Start favourite pins these apps" $?

echo "server apps: ${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
