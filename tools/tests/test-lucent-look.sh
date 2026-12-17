#!/usr/bin/env bash
# Release A: Novrin Lucent, the optional light and dark desktop style. Each Global Theme
# org.novrin.lucent[-dark].desktop names its colour scheme, icons, Plasma style, window frame,
# pointer, wallpaper and Kvantum application style; those sources exist with the Lucent values
# (accent, window background, blur and contrast, the three gem buttons); and build.sh installs
# every Lucent piece and asserts it in the image.
# Usage: bash tools/tests/test-lucent-look.sh
# shellcheck disable=SC2016  # the quoted strings are build.sh source text to find, not expansions
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
RUNTIME="${REPO}/desktop/shell/runtime"
ART="${REPO}/desktop/shell/artwork"
BUILD="${REPO}/desktop/image/build_files/build.sh"
pass=0; fail=0
# grep -q exits at its first match, and under pipefail the writer then dies of SIGPIPE: read it all.
has() { grep "$@" >/dev/null; }
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
# ini_get <file> <section header as written, e.g. [kdeglobals][Icons]> <key>: the key's value in that section.
ini_get() {
    awk -v sec="$2" -v key="$3" '
        /^\[/ { insec = ($0 == sec); next }
        insec && index($0, key "=") == 1 { print substr($0, length(key) + 2); exit }
    ' "$1"
}
is() { [[ "$(ini_get "$1" "$2" "$3")" == "$4" ]]; }

# --- the two Global Themes ------------------------------------------------------------------------
# look id, colour scheme / window frame / Kvantum theme, icons, pointer, wallpaper
for row in "lucent NovrinLucent NovrinGoldenGate NovrinCursors Novrin" \
           "lucent-dark NovrinLucentDark NovrinGoldenGate-Dark NovrinCursorsDark NovrinGlassNavy"; do
    read -r look theme icons cursor wallpaper <<< "${row}"
    lnf="${RUNTIME}/look-and-feel/org.novrin.${look}.desktop"
    d="${lnf}/contents/defaults"
    grep -qF "\"Id\": \"org.novrin.${look}.desktop\"" "${lnf}/metadata.json" 2>/dev/null
    result "${look}: metadata.json names org.novrin.${look}.desktop" $?
    [[ -s "${d}" ]]; result "${look}: contents/defaults present" $?
    [[ -s "${d}" ]] || continue
    is "${d}" '[kdeglobals][General]' ColorScheme "${theme}"
    result "${look}: colour scheme ${theme}" $?
    # Golden Gate is generated at image build time (make-goldengate-icons.py), not kept in the sources.
    { is "${d}" '[kdeglobals][Icons]' Theme "${icons}" \
        && grep -qF "for gg in NovrinGoldenGate:WhiteSur NovrinGoldenGate-Dark:WhiteSur-dark" "${BUILD}" \
        && grep -qF "${icons}:" <<< "$(grep -F 'for gg in NovrinGoldenGate:' "${BUILD}")"; }
    result "${look}: icons ${icons} (Novrin Golden Gate, generated and asserted by build.sh)" $?
    is "${d}" '[plasmarc][Theme]' name novrin-lucent
    result "${look}: Plasma style novrin-lucent" $?
    { is "${d}" '[kwinrc][org.kde.kdecoration2]' library org.kde.kwin.aurorae \
        && is "${d}" '[kwinrc][org.kde.kdecoration2]' theme "__aurorae__svg__${theme}"; }
    result "${look}: window frame __aurorae__svg__${theme}" $?
    { is "${d}" '[kcminputrc][Mouse]' cursorTheme "${cursor}" && [[ -d "${RUNTIME}/cursors/${cursor}" ]]; }
    result "${look}: pointer ${cursor}" $?
    { is "${d}" '[Wallpaper]' Image "${wallpaper}" && [[ -d "${ART}/wallpapers/${wallpaper}" ]]; }
    result "${look}: wallpaper ${wallpaper}" $?
    is "${d}" '[kdeglobals][KDE]' widgetStyle kvantum
    result "${look}: application style kvantum" $?
done

# --- colour schemes -------------------------------------------------------------------------------
# scheme, window background, accent (Kvantum and Plasma take the accent from DecorationFocus)
for row in "NovrinLucent 247,248,252 61,92,224" "NovrinLucentDark 27,31,46 109,134,255"; do
    read -r scheme bg accent <<< "${row}"
    c="${RUNTIME}/color-schemes/${scheme}.colors"
    { [[ -s "${c}" ]] && is "${c}" '[Colors:Window]' BackgroundNormal "${bg}" \
        && is "${c}" '[Colors:Window]' DecorationFocus "${accent}" \
        && is "${c}" '[Colors:View]' DecorationFocus "${accent}"; }
    result "${scheme}.colors: window background ${bg}, accent ${accent}" $?
done

# --- Plasma style novrin-lucent -------------------------------------------------------------------
P="${RUNTIME}/desktoptheme/novrin-lucent"
missing=""
for f in metadata.json plasmarc widgets/panel-background.svg dialogs/background.svg widgets/tooltip.svg \
         widgets/background.svg widgets/tasks.svg solid/widgets/panel-background.svg \
         solid/dialogs/background.svg translucent/widgets/panel-background.svg translucent/dialogs/background.svg; do
    [[ -s "${P}/${f}" ]] || missing+=" ${f}"
done
[[ -z "${missing}" ]]; result "novrin-lucent: every file build.sh asserts is present${missing:+ (missing:${missing})}" $?
grep -qF '"Id": "novrin-lucent"' "${P}/metadata.json" 2>/dev/null
result "novrin-lucent: metadata id" $?
{ is "${P}/plasmarc" '[ContrastEffect]' enabled true && is "${P}/plasmarc" '[ContrastEffect]' contrast 0.22 \
    && is "${P}/plasmarc" '[ContrastEffect]' intensity 1.0 && is "${P}/plasmarc" '[ContrastEffect]' saturation 1.7 \
    && is "${P}/plasmarc" '[BlurBehindEffect]' enabled true; }
result "novrin-lucent: plasmarc blur on, contrast 0.22, intensity 1.0, saturation 1.7" $?

# --- window frames (Aurorae) ----------------------------------------------------------------------
for theme in NovrinLucent NovrinLucentDark; do
    A="${RUNTIME}/aurorae/${theme}"
    missing=""
    for f in metadata.desktop "${theme}rc" decoration.svg close.svg minimize.svg maximize.svg restore.svg; do
        [[ -s "${A}/${f}" ]] || missing+=" ${f}"
    done
    [[ -z "${missing}" ]]; result "${theme} frame: all seven files${missing:+ (missing:${missing})}" $?
    gems=0
    for colour in '#14b8a6' '#3e5ee0' '#ec5a5a'; do
        cat "${A}"/close.svg "${A}"/minimize.svg "${A}"/maximize.svg "${A}"/restore.svg 2>/dev/null \
            | has -iF "${colour}" || gems=1
    done
    result "${theme} frame: teal, blue and rose gem buttons" "${gems}"
done

# --- Kvantum application styles -------------------------------------------------------------------
for theme in NovrinLucent NovrinLucentDark; do
    K="${RUNTIME}/kvantum/${theme}"
    { [[ -s "${K}/${theme}.kvconfig" && -s "${K}/${theme}.svg" ]] \
        && is "${K}/${theme}.kvconfig" '[%General]' composite true \
        && is "${K}/${theme}.kvconfig" '[%General]' popup_blurring true \
        && [[ "$(ini_get "${K}/${theme}.kvconfig" '[%General]' menu_blur_radius)" =~ ^[1-9][0-9]*$ ]]; }
    result "${theme} Kvantum: kvconfig and svg, translucent blurred pop-ups" $?
done

# --- build.sh installs them -----------------------------------------------------------------------
grep -qE '^for lnf in .*org\.novrin\.lucent\.desktop org\.novrin\.lucent-dark\.desktop .*org\.novrin\.glass-ember\.desktop; do$' "${BUILD}"
result "build.sh installs both Lucent Global Themes" $?
grep -A1 -x 'for scheme in NovrinLucent NovrinLucentDark; do' "${BUILD}" \
    | has -xF '    put "${RUNTIME}/color-schemes/${scheme}.colors" "/usr/share/color-schemes/${scheme}.colors"'
result "build.sh installs both Lucent colour schemes" $?
grep -A2 -x 'for theme in NovrinLucent NovrinLucentDark; do' "${BUILD}" \
    | has -xF '        put "${RUNTIME}/aurorae/${theme}/${f}" "/usr/share/aurorae/themes/${theme}/${f}"'
result "build.sh installs both Lucent window frames" $?
[[ "$(grep -cx 'for style in novrin-mac novrin-eleven novrin-glass novrin-lucent; do' "${BUILD}")" -eq 2 ]] \
    && grep -A2 -x 'for style in novrin-mac novrin-eleven novrin-glass novrin-lucent; do' "${BUILD}" \
        | has -F 'put "${src}" "/usr/share/plasma/desktoptheme/${style}/'
result "build.sh installs and asserts the Plasma style novrin-lucent" $?
kv="$(grep -nx 'LUCENT_KV_THEMES=(NovrinLucent NovrinLucentDark)' "${BUILD}" | cut -d: -f1)"
aliases="$(grep -n '^# <Theme>Dark aliases' "${BUILD}" | cut -d: -f1)"
{ [[ -n "${kv}" && -n "${aliases}" && "${kv}" -lt "${aliases}" ]] \
    && grep -qxF 'KV_THEMES+=("${LUCENT_KV_THEMES[@]}")' "${BUILD}" \
    && grep -A1 -xF 'for theme in "${LUCENT_KV_THEMES[@]}"; do' "${BUILD}" \
        | has -F 'put "${RUNTIME}/kvantum/${theme}/${theme}.kvconfig"'; }
result "build.sh installs both Lucent Kvantum themes before the <Theme>Dark aliases" $?

# --- build.sh asserts them in the image -----------------------------------------------------------
{ grep -qxF '    assert_line "${lnf}/contents/defaults" "ColorScheme=${theme}"' "${BUILD}" \
    && grep -qxF "    assert_line \"\${lnf}/contents/defaults\" 'name=novrin-lucent'" "${BUILD}" \
    && grep -qxF '    assert_line "${lnf}/contents/defaults" "theme=__aurorae__svg__${theme}"' "${BUILD}" \
    && grep -qF 'test -s "/usr/share/color-schemes/${theme}.colors" || { echo "colour scheme ${theme} missing"' "${BUILD}" \
    && grep -qF 'test -s "/usr/share/aurorae/themes/${theme}/${f}" || { echo "window frame ${theme} missing ${f}"' "${BUILD}" \
    && grep -qF '{ test -s "/usr/share/Kvantum/${theme}/${theme}.kvconfig" && test -s "/usr/share/Kvantum/${theme}/${theme}.svg"; }' "${BUILD}"; }
result "build.sh asserts each Lucent look, colour scheme, window frame and Kvantum theme" $?
grep -qE '^for lnf in .*org\.novrin\.lucent\.desktop org\.novrin\.lucent-dark\.desktop; do .*$' "${BUILD}" \
    && grep -A1 -E '^for lnf in .*org\.novrin\.lucent\.desktop org\.novrin\.lucent-dark\.desktop; do' "${BUILD}" \
        | has -F 'missing after pruning'
result "build.sh re-checks both Lucent looks after pruning" $?

echo "lucent look: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
