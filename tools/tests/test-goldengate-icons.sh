#!/usr/bin/env bash
# Release B: Novrin Golden Gate, Novrin Lucent's icons. make-goldengate-icons.py turns a fixture
# WhiteSur into four themes (light, dark, tinted, clear) with the right Inherits and Directories,
# real PNGs at each size, aliases as links, Novrin's own app names skipped, COPYING and NOTICE,
# the dark invert only for allow-listed icons, and the tinted and clear filters; it fails without
# rsvg-convert or when a render fails. build.sh runs it before prune-looks.py and asserts the themes.
# Usage: bash tools/tests/test-goldengate-icons.sh
# shellcheck disable=SC2016  # the quoted strings are build.sh source text to find, not expansions
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
GEN="${REPO}/desktop/shell/runtime/tools/make-goldengate-icons.py"
BUILD="${REPO}/desktop/image/build_files/build.sh"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT

# --- fixture: a tiny WhiteSur and an applications folder ------------------------------------------
W="${WORK}/WhiteSur"; A="${WORK}/applications"; OUT="${WORK}/icons"
mkdir -p "${W}/apps/scalable" "${A}/sub"
cat > "${W}/apps/scalable/alpha.svg" <<'SVG'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">
<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16"><rect x="1" y="1" width="14" height="14" rx="3" fill="#2a7cf6"/></svg>
SVG
# Pale icon, allow-listed for the dark invert; its own id starts with the polish's prefix.
cat > "${W}/apps/scalable/brave-browser.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><defs><linearGradient id="ngg-o"><stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#e44"/></linearGradient></defs><circle cx="32" cy="32" r="28" fill="url(#ngg-o)"/></svg>
SVG
cat > "${W}/apps/scalable/org.novrin.files.svg" <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32" fill="#0a0"/></svg>
SVG
ln -s alpha.svg "${W}/apps/scalable/beta.svg"
# WhiteSur also draws printer as a status icon, and a -symbolic icon must stay recolourable:
# neither may be taken over by the glass themes, though both are some app's Icon=.
mkdir -p "${W}/status/16"
cp "${W}/apps/scalable/org.novrin.files.svg" "${W}/apps/scalable/printer.svg"
cp "${W}/apps/scalable/printer.svg" "${W}/status/16/printer.svg"
cp "${W}/apps/scalable/printer.svg" "${W}/apps/scalable/gamma-symbolic.svg"
printf 'GNU GENERAL PUBLIC LICENSE\nVersion 3\n' > "${WORK}/COPYING"
desk() { printf '[Desktop Entry]\nType=Application\nName=%s\nIcon=%s\n\n[Desktop Action new]\nIcon=alpha\n' "$2" "$2" > "$1"; }
desk "${A}/beta.desktop" beta
desk "${A}/sub/files.desktop" org.novrin.files
desk "${A}/none.desktop" not-in-whitesur
desk "${A}/path.desktop" /opt/thing/alpha.png
desk "${A}/print.desktop" printer
desk "${A}/sym.desktop" gamma-symbolic
NOTE="vinceliuice/WhiteSur-icon-theme 2026-09-10 (73d8040)"
gen() { python3 -I "${GEN}" --src "${W}" --applications "${A}" --license "${WORK}/COPYING" --source-note "${NOTE}" "$@"; }

gen --out "${OUT}" --extra brave-browser --dark-invert brave-browser --emit-svg --sizes 32,64 --jobs 2 > "${WORK}/log" 2>&1; rc=$?
[[ ${rc} -eq 0 ]] || cat "${WORK}/log"
result "the generator succeeds on the fixture" "${rc}"
grep -q '^make-goldengate-icons: 3 icons (2 drawings), 2 sizes, 4 themes' "${WORK}/log"
result "one-line summary: 3 icons from 2 drawings" $?

for n in printer gamma-symbolic; do
    [[ -z "$(find "${OUT}" -name "${n}.*")" ]]
    result "${n}: left to WhiteSur (drawn outside apps, or symbolic)" $?
done

png_size() { od -An -tu1 -j16 -N8 "$1" | awk '{ printf "%d %d", $1*16777216+$2*65536+$3*256+$4, $5*16777216+$6*65536+$7*256+$8 }'; }
is_png() { [[ "$(od -An -c -j1 -N3 "$1" | tr -d ' ')" == PNG ]]; }
# Menus and the task switcher ask for 16-24 px and large views for 256: by default every one is drawn.
gen --out "${WORK}/sz" --jobs 2 > /dev/null 2>&1
grep -qx 'Directories=apps/16,apps/22,apps/24,apps/32,apps/48,apps/64,apps/128,apps/256' "${WORK}/sz/NovrinGoldenGate/index.theme" 2>/dev/null \
    && [[ "$(png_size "${WORK}/sz/NovrinGoldenGate/apps/16/alpha.png")" == "16 16" ]] \
    && [[ "$(png_size "${WORK}/sz/NovrinGoldenGate/apps/256/alpha.png")" == "256 256" ]]
result "default sizes: 16, 22, 24, 32, 48, 64, 128 and 256 px" $?

# --- Novrin's tray icons stay: --status-from links Novrin's status folders in -----------------------
mkdir -p "${WORK}/st/light" "${WORK}/st/dark"
printf '<svg xmlns="http://www.w3.org/2000/svg"/>' > "${WORK}/st/light/battery-050.svg"
cp "${WORK}/st/light/battery-050.svg" "${WORK}/st/dark/"
gen --out "${WORK}/st/out" --sizes 32 --jobs 2 --status-from "${WORK}/st/light" "${WORK}/st/dark" > "${WORK}/st/log" 2>&1
st_ok=$?
for row in NovrinGoldenGate:light NovrinGoldenGate-Dark:dark NovrinGoldenGate-Tinted:dark NovrinGoldenGate-Clear:dark; do
    T="${WORK}/st/out/${row%%:*}"
    [[ ${st_ok} -eq 0 && -L "${T}/status" && "$(readlink "${T}/status")" == "${WORK}/st/${row#*:}" \
        && -s "${T}/status/battery-050.svg" ]] \
        && grep -qx 'Directories=apps/32,status' "${T}/index.theme" \
        && awk '/^\[status\]$/ { s = 1; next } /^\[/ { s = 0 } s' "${T}/index.theme" | grep -qx 'Context=Status'
    result "${row%%:*}: Novrin's ${row#*:} status icons linked in and listed" $?
done
grep -qF -- '--status-from /usr/share/icons/Novrin/scalable/status /usr/share/icons/NovrinDark/scalable/status' "${BUILD}"
result "build.sh links Novrin's and NovrinDark's status icons into the themes" $?
grep -qxF -- '    --dark-invert brave-browser com.brave.Browser' "${BUILD}"
result "build.sh has the pale second browser inverted in the dark theme (its name stays out of runtime/)" $?

# --- the four themes ------------------------------------------------------------------------------
for row in NovrinGoldenGate:WhiteSur NovrinGoldenGate-Dark:WhiteSur-dark NovrinGoldenGate-Tinted:WhiteSur-dark NovrinGoldenGate-Clear:WhiteSur-dark; do
    t="${row%%:*}"; T="${OUT}/${t}"; idx="${T}/index.theme"
    { grep -qx "Inherits=${row#*:}" "${idx}" && grep -qx 'Directories=apps/32,apps/64' "${idx}" \
        && grep -qx 'Comment=Novrin Golden Gate — WhiteSur with a glass polish' "${idx}"; } 2>/dev/null
    result "${t}: index.theme inherits ${row#*:}, lists apps/32 and apps/64" $?
    awk '/^\[apps\/32\]$/ { s = 1; next } /^\[/ { s = 0 } s' "${idx}" 2>/dev/null | tr '\n' ' ' | grep -qx 'Size=32 Type=Fixed Context=Applications  '
    result "${t}: [apps/32] Size=32 Type=Fixed Context=Applications" $?
    ok=0
    for s in 32 64; do
        for n in alpha brave-browser; do
            f="${T}/apps/${s}/${n}.png"
            { [[ -f "${f}" && ! -L "${f}" ]] && is_png "${f}" && [[ "$(png_size "${f}")" == "${s} ${s}" ]]; } || { echo "  ${f}: not a ${s}x${s} PNG"; ok=1; }
        done
        [[ -L "${T}/apps/${s}/beta.png" && "$(readlink "${T}/apps/${s}/beta.png")" == alpha.png ]] || { echo "  ${s}/beta.png is not a link to alpha.png"; ok=1; }
    done
    result "${t}: PNGs of the right size at 32 and 64, the alias beta a relative link" "${ok}"
    [[ -z "$(find "${T}" -name 'org.novrin.*')" && ! -e "${T}/apps/64/not-in-whitesur.png" ]]
    result "${t}: org.novrin.* skipped, names WhiteSur lacks skipped" $?
    { cmp -s "${T}/COPYING" "${WORK}/COPYING" && grep -qF "${NOTE}" "${T}/NOTICE" && grep -q 'vinceliuice' "${T}/NOTICE" \
        && grep -qF 'https://github.com/vinceliuice/WhiteSur-icon-theme' "${T}/NOTICE" && grep -q 'GPL-3.0' "${T}/NOTICE"; } 2>/dev/null
    result "${t}: COPYING is WhiteSur's, NOTICE credits it with the source note" $?
done

# --- per-mode filters -----------------------------------------------------------------------------
D="${OUT}/NovrinGoldenGate-Dark/wrappers"
grep -q 'type="hueRotate" values="180"' "${D}/brave-browser.svg" 2>/dev/null
result "dark: the allow-listed brave-browser is inverted with its hue kept" $?
! grep -q 'hueRotate' "${D}/alpha.svg" 2>/dev/null && [[ -s "${D}/alpha.svg" ]]
result "dark: a non-listed icon gets the polish only" $?
! grep -q 'hueRotate' "${OUT}/NovrinGoldenGate/wrappers/brave-browser.svg"
result "light: no icon is inverted" $?
T="${OUT}/NovrinGoldenGate-Tinted/wrappers/alpha.svg"
grep -q 'type="saturate" values="0"' "${T}" && grep -q 'tableValues=".14 .9"' "${T}" && grep -q 'tableValues=".55 1"' "${T}"
result "tinted: greyscale washed into the blue tint" $?
C="${OUT}/NovrinGoldenGate-Clear/wrappers/alpha.svg"
grep -q 'type="saturate" values="0"' "${C}" && grep -q 'tableValues=".62 1"' "${C}" && grep -q 'feFuncA type="linear" slope=".85"' "${C}"
result "clear: pale greyscale, slightly see-through" $?
B="${OUT}/NovrinGoldenGate/wrappers/brave-browser.svg"
grep -q 'id="ngg1-o"' "${B}" && ! grep -q 'id="ngg-p"' "${B}" && ! grep -qE '<\?xml|<!DOCTYPE' "${OUT}/NovrinGoldenGate/wrappers/alpha.svg"
result "the polish's ids never clash with the icon's; XML declaration and doctype stripped" $?

# --- failures -------------------------------------------------------------------------------------
mkdir -p "${WORK}/bin"; ln -s "$(command -v python3)" "${WORK}/bin/python3"
PATH="${WORK}/bin" gen --out "${WORK}/norsvg" > "${WORK}/log" 2>&1; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'rsvg-convert' "${WORK}/log"
result "without rsvg-convert the generator fails and says so" $?
printf '<svg xmlns="http://www.w3.org/2000/svg"><g></svg>\n' > "${W}/apps/scalable/broken.svg"
gen --out "${WORK}/broken" --extra broken > "${WORK}/log" 2>&1; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'render failed' "${WORK}/log"
result "a render that fails makes the generator fail" $?

# --- build.sh -------------------------------------------------------------------------------------
gen_line="$(grep -n 'tools/make-goldengate-icons.py" --src /usr/share/icons/WhiteSur --out /usr/share/icons' "${BUILD}" | head -1 | cut -d: -f1)"
prune_line="$(grep -n '^python3 /ctx/prune-looks.py /$' "${BUILD}" | head -1 | cut -d: -f1)"
[[ -n "${gen_line}" && -n "${prune_line}" && "${gen_line}" -lt "${prune_line}" ]]
result "build.sh runs the generator before prune-looks.py" $?
sed -n "${gen_line:-1},${prune_line:-1}p" "${BUILD}" | grep -q -- '--applications /usr/share/applications --license /tmp/novrin-whitesur-COPYING' \
    && grep -q 'install -D -m 0644 "${LOOKS_SRC}/WhiteSur-icon-theme/COPYING" /tmp/novrin-whitesur-COPYING' "${BUILD}" \
    && grep -q 'fetch_pinned vinceliuice/WhiteSur-icon-theme "${WHITESUR_ICONS_TAG}" "${WHITESUR_ICONS_COMMIT}"' "${BUILD}" \
    && grep -q -- '--source-note "vinceliuice/WhiteSur-icon-theme ${WHITESUR_ICONS_TAG} (${WHITESUR_ICONS_COMMIT})"' "${BUILD}"
result "build.sh passes the installed apps, WhiteSur's COPYING and the pinned tag and commit" $?
block="$(sed -n "${gen_line:-1},${prune_line:-1}p" "${BUILD}")"
grep -qF 'for gg in NovrinGoldenGate:WhiteSur NovrinGoldenGate-Dark:WhiteSur-dark NovrinGoldenGate-Tinted:WhiteSur-dark NovrinGoldenGate-Clear:WhiteSur-dark; do' <<< "${block}" \
    && grep -qF 'gtk-update-icon-cache -f "${theme}"' <<< "${block}" && grep -qF 'assert_line "${theme}/index.theme" "Inherits=${gg#*:}"' <<< "${block}" \
    && grep -qF 'for icon in org.kde.dolphin org.kde.konsole systemsettings; do' <<< "${block}" \
    && grep -qF 'test -s "${theme}/apps/64/${icon}.png"' <<< "${block}" && grep -qF "iname 'org.novrin.*'" <<< "${block}"
result "build.sh caches and asserts the four themes (Inherits, COPYING, NOTICE, dock icons, no Novrin app)" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
