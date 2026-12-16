#!/usr/bin/env bash
# Dark looks (Dusk, Mac Dusk) must not draw icons or images dark on their dark surfaces.
#   - every path that switches looks applies the whole Global Theme (icons, Plasma style, Kvantum),
#     not just the colour scheme: plasma-apply-colorscheme alone left Dawn's dark-stroked icons on
#     Dusk's dark bar (novrin-welcome did this);
#   - look-screenshot.sh renders a look as a real session would: Plasma writes a look's icon theme,
#     widget style, Plasma style and cursor into ~/.config/kdedefaults, which startplasma puts first
#     in XDG_CONFIG_DIRS; without it renders showed Dawn's icons, dark on dark;
#   - the dark looks name a dark icon theme whose symbolic icons fall back to a light colour;
#   - no near-black colour literal in our QML/HTML/CSS outside the commented allowlist below.
# Usage: bash tools/tests/test-dark-contrast.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
RUNTIME="${REPO}/desktop/shell/runtime"
LNF="${RUNTIME}/look-and-feel"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
defaults_key() {  # defaults_key LOOK GROUP-LINE KEY: value of KEY under GROUP-LINE in the look's defaults
    awk -v g="$2" -v k="$3" '$0 == g { in_g = 1; next } /^\[/ { in_g = 0 }
        in_g && index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' \
        "${LNF}/org.novrin.$1.desktop/contents/defaults"
}
luminance() {  # luminance R,G,B -> WCAG relative luminance (0..1)
    awk -F, 'function lin(c) { c /= 255; return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ^ 2.4 }
        { printf "%.4f\n", 0.2126 * lin($1) + 0.7152 * lin($2) + 0.0722 * lin($3) }' <<< "$1"
}
hex_rgb() {  # hex_rgb #rrggbb -> r,g,b
    local h="${1#\#}"
    printf '%d,%d,%d\n' "0x${h:0:2}" "0x${h:2:2}" "0x${h:4:2}"
}

# --- novrin-welcome's appearance choice applies the whole look -----------------------------------
mkdir -p "${WORK}/bin" "${WORK}/home"
LOG="${WORK}/calls.log"
fake() {  # fake NAME < body: a stand-in that logs its arguments, then runs the body
    { echo '#!/usr/bin/bash'; echo "echo \"$1 \$*\" >> \"\${CALLS}\""; cat; } > "${WORK}/bin/$1"
    chmod +x "${WORK}/bin/$1"
}
fake id <<'BODY'
echo alex
BODY
# kdialog: picks the dark appearance in the appearance list, answers "no" to everything else.
fake kdialog <<'BODY'
case "$*" in
    *"Choose an appearance"*) echo dusk ;;
    *) exit 1 ;;
esac
BODY
for tool in novrin-layout novrin-bundle novrin-quick plasma-apply-colorscheme plasma-apply-lookandfeel; do
    fake "${tool}" <<'BODY'
exit 0
BODY
done
: > "${LOG}"
PATH="${WORK}/bin:${PATH}" CALLS="${LOG}" HOME="${WORK}/home" XDG_CONFIG_HOME="" \
    bash "${RUNTIME}/bin/novrin-welcome" >/dev/null 2>&1
grep -qx 'novrin-quick theme dusk' "${LOG}"
result "welcome: choosing Dusk applies the whole Dusk look (novrin-quick theme dusk)" $?
! grep -q '^plasma-apply-colorscheme' "${LOG}"
result "welcome: does not apply only the colour scheme" $?

# --- no look switch anywhere applies only a colour scheme -----------------------------------------
hits="$(grep -rlIE '^[^#]*plasma-apply-colorscheme' "${RUNTIME}/bin" "${RUNTIME}/libexec" "${RUNTIME}/plasmoids" \
    "${RUNTIME}/welcome" "${RUNTIME}/setup" "${RUNTIME}/kconf_update" "${RUNTIME}/lib" 2>/dev/null)"
[[ -z "${hits}" ]]
result "no runtime script switches looks with plasma-apply-colorscheme alone${hits:+ (${hits//$'\n'/ })}" $?

# --- look-screenshot.sh reads the look's kdedefaults, as startplasma's sessions do -----------------
grep -qE "^[[:space:]]*XDG_CONFIG_DIRS=\"\\\$X/config/kdedefaults:/etc/xdg\"" "${REPO}/tools/look-screenshot.sh"
result "look-screenshot: the nested session has ~/.config/kdedefaults first in XDG_CONFIG_DIRS" $?

# --- the dark looks name dark icon themes and light-on-dark colours --------------------------------
for look in dusk macdusk ember graphite glass-navy glass-violet glass-emerald glass-ember; do
    scheme="$(defaults_key "${look}" '[kdeglobals][General]' ColorScheme)"
    icons="$(defaults_key "${look}" '[kdeglobals][Icons]' Theme)"
    case "${icons}" in NovrinDark|WhiteSur-dark) st=0 ;; *) st=1 ;; esac
    # A per-look tray theme (make-icons.py LOOKS) counts when it inherits NovrinDark.
    [[ ${st} -eq 0 ]] || ! grep -qx 'Inherits=NovrinDark' "${RUNTIME}/icons/${icons:-none}/index.theme" 2>/dev/null || st=0
    result "${look}: icon theme is a dark-surface theme (${icons:-none})" "${st}"
    colors="${RUNTIME}/color-schemes/${scheme}.colors"
    fg="$(awk -F= '/^\[Colors:Window\]/ { w = 1; next } /^\[/ { w = 0 } w && $1 == "ForegroundNormal" { print $2 }' "${colors}" 2>/dev/null)"
    bg="$(awk -F= '/^\[Colors:Window\]/ { w = 1; next } /^\[/ { w = 0 } w && $1 == "BackgroundNormal" { print $2 }' "${colors}" 2>/dev/null)"
    st=1
    [[ -n "${fg}" && -n "${bg}" ]] && awk -v f="$(luminance "${fg}")" -v b="$(luminance "${bg}")" \
        'BEGIN { exit !(f > b && (f + 0.05) / (b + 0.05) >= 7) }' && st=0
    result "${look}: ${scheme:-?} window text is light on its background (${fg:-?} on ${bg:-?})" "${st}"
done

# --- dark schemes select with white text on a fill it reads on (R13) -------------------------------
# KIO's Places panel draws a selected row's text in the normal (light) text colour when the window
# is inactive, so dark selection text on a light accent left one state or the other unreadable.
scheme_key() {  # scheme_key FILE GROUP KEY -> r,g,b
    awk -F= -v g="[$2]" -v k="$3" '$0 == g { in_g = 1; next } /^\[/ { in_g = 0 } in_g && $1 == k { print $2; exit }' "$1"
}
for colors in "${RUNTIME}"/color-schemes/*.colors; do
    bg="$(scheme_key "${colors}" Colors:Window BackgroundNormal)"
    awk -v l="$(luminance "${bg}")" 'BEGIN { exit !(l < 0.5) }' || continue
    sel="$(scheme_key "${colors}" Colors:Selection BackgroundNormal)"
    for key in ForegroundNormal ForegroundInactive; do
        fg="$(scheme_key "${colors}" Colors:Selection "${key}")"
        awk -v f="$(luminance "${fg}")" -v b="$(luminance "${sel}")" \
            'BEGIN { exit !(f > b && (f + 0.05) / (b + 0.05) >= 4.5) }'
        result "${colors##*/}: Selection ${key} ${fg} is light text at 4.5:1 on ${sel}" $?
    done
done

# --- NovrinDark's recolourable icons fall back to a light colour ----------------------------------
dark=()
mapfile -t dark_themes < <(grep -lx 'Inherits=NovrinDark' "${RUNTIME}"/icons/*/index.theme | xargs -r -n1 dirname)
while IFS= read -r svg; do
    fallback="$(grep -oE '\.ColorScheme-Text\{color:#[0-9a-fA-F]{6}' "${svg}" | head -n1 | grep -oE '#[0-9a-fA-F]{6}')"
    [[ -n "${fallback}" ]] || continue
    awk -v l="$(luminance "$(hex_rgb "${fallback}")")" 'BEGIN { exit !(l < 0.5) }' && dark+=("${svg#"${RUNTIME}/"}")
done < <(find "${RUNTIME}/icons/NovrinDark" "${dark_themes[@]}" -name '*.svg')
[[ ${#dark[@]} -eq 0 ]]
result "NovrinDark and the themes inheriting it: every ColorScheme-Text fallback is light${dark[*]:+ (dark: ${dark[*]})}" $?

# --- NovrinDark draws no black outline (lost on Dusk's dark surfaces) -----------------------------
black="$(grep -rlE 'stroke="#(000|000000)"' "${RUNTIME}/icons/NovrinDark" | sed "s|${RUNTIME}/||" | head -n 3)"
[[ -z "${black}" ]]
result "NovrinDark: no icon has a black outline${black:+ (${black//$'\n'/ })}" $?
grep -q 'stroke="#ffffff" stroke-opacity="0.35"' "${RUNTIME}/icons/NovrinDark/scalable/mimetypes/text-plain.svg"
result "NovrinDark: file-type pages have a light edge" $?

# --- look-screenshot.sh draws Qt apps with this checkout's Kvantum themes -------------------------
# Kvantum reads themes from $XDG_CONFIG_HOME/Kvantum and a built-in /usr/share, never XDG_DATA_DIRS,
# so renders drew the host's installed themes until the themes went into the session's config.
LS="${REPO}/tools/look-screenshot.sh"
grep -qE '^KV=\$\{SESSION\}/config/Kvantum$' "${LS}" \
    && grep -qF "cp \"\${kv_dir}/\${theme}.kvconfig\" \"\${kv_dir}/\${theme}.svg\" \"\${KV}/\${theme}/\"" "${LS}"
result "look-screenshot: the Kvantum themes go in the session's XDG_CONFIG_HOME/Kvantum" $?
grep -qF "bash \"\$QUICK\" sync-style" "${LS}"
result "look-screenshot: the session picks the look's Kvantum theme (novrin-quick sync-style)" $?

# --- no near-black colour literal in our QML, HTML and CSS -----------------------------------------
# Allowlist (file:pattern), each deliberate:
#   Tile.qml onGlyph   - the Control Centre picks near-black glyphs only on light accent fills (3:1 rule)
#   main.qml surface:  - the Control Centre's theme swatches show each look's own surface colour
#   Splash.qml color:  - the boot splash's own dark background, not drawn on a themed surface
ALLOW=(
    'plasmoids/org.novrin.controlcentre/contents/ui/Tile.qml:readonly property color onGlyph'
    'plasmoids/org.novrin.controlcentre/contents/ui/main.qml:surface: "#'
    'splash/Splash.qml:color: "#171719"'
)
bad=()
while IFS= read -r hit; do
    file="${hit%%:*}"; rest="${hit#*:}"; text="${rest#*:}"
    rel="${file#"${RUNTIME}/"}"
    [[ "${text}" =~ ^[[:space:]]*// ]] && continue
    ok=1
    for allow in "${ALLOW[@]}"; do
        [[ "${rel}" == "${allow%%:*}" && "${text}" == *"${allow#*:}"* ]] && { ok=0; break; }
    done
    [[ ${ok} -eq 0 ]] || bad+=("${rel}:${rest%%:*}")
done < <(grep -rnIE "(#000\b|#000000\b|['\"]black['\"]|['\"]#([0-2][0-9a-fA-F]){3}['\"])" \
    --include='*.qml' --include='*.html' --include='*.css' "${RUNTIME}")
[[ ${#bad[@]} -eq 0 ]]
result "no near-black colour literal in QML/HTML/CSS outside the allowlist${bad[*]:+ (${bad[*]})}" $?

echo "${pass} passed, ${fail} failed"
[[ "${fail}" -eq 0 ]]
