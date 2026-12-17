#!/usr/bin/env bash
# R5-looks: Novrin Mac Dawn and Mac Dusk Global Themes; the stock (Fedora, Aurora, KDE) looks
# removed by allow-list while Plasma's fallbacks stay (prune-looks.py, run on a scratch tree);
# build.sh runs the pruning after every package and asserts the result; and existing users on
# a removed look move to Novrin Dawn once (novrin-looks-fallback, with stub commands).
# Usage: bash tools/tests/test-looks.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="${HERE}/../.."
RUNTIME="${REPO}/desktop/shell/runtime"
BUILD="${REPO}/desktop/image/build_files/build.sh"
PRUNE="${REPO}/desktop/image/build_files/prune-looks.py"
FALLBACK="${RUNTIME}/libexec/novrin-looks-fallback"
UNIT="${RUNTIME}/systemd/novrin-looks-fallback.service"
LNF="${RUNTIME}/look-and-feel"
WORK="$(mktemp -d)"; trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
has() { grep -qxF -- "$2" "$1"; }

# --- Novrin Mac Dawn and Mac Dusk -------------------------------------------------------
meta() { python3 -c 'import json, sys; k = json.load(open(sys.argv[1]))["KPlugin"]; print(k["Id"] + "|" + k["Name"])' "$1"; }
mac="${LNF}/org.novrin.mac.desktop"; dusk="${LNF}/org.novrin.macdusk.desktop"
[[ "$(meta "${mac}/metadata.json" 2>/dev/null)" == "org.novrin.mac.desktop|Novrin Mac Dawn" ]]
result "Novrin Mac keeps its id and is named Novrin Mac Dawn" $?
[[ "$(meta "${dusk}/metadata.json" 2>/dev/null)" == "org.novrin.macdusk.desktop|Novrin Mac Dusk" ]]
result "Novrin Mac Dusk package exists with its own id" $?
{ has "${mac}/contents/defaults" 'ColorScheme=NovrinDawn' && has "${mac}/contents/defaults" 'widgetStyle=kvantum' \
    && has "${mac}/contents/defaults" 'Theme=WhiteSur' && has "${mac}/contents/defaults" 'theme=__aurorae__svg__WhiteSur'; }
result "Mac Dawn: Dawn colours and application style, WhiteSur icons and window buttons" $?
{ has "${dusk}/contents/defaults" 'ColorScheme=NovrinDusk' && has "${dusk}/contents/defaults" 'widgetStyle=kvantum' \
    && has "${dusk}/contents/defaults" 'Theme=WhiteSur-dark' && has "${dusk}/contents/defaults" 'theme=__aurorae__svg__WhiteSur-dark' \
    && has "${dusk}/contents/defaults" 'name=novrin-mac' && has "${dusk}/contents/defaults" 'Theme=org.novrin.dawn.desktop'; }
result "Mac Dusk: Dusk colours and application style, WhiteSur-dark icons and window buttons" $?
grep -qE '^for lnf in .*org\.novrin\.mac\.desktop org\.novrin\.macdusk\.desktop .*; do$' "${BUILD}" \
    && grep -q 'assert_line /usr/share/plasma/look-and-feel/org.novrin.macdusk.desktop/contents/defaults' "${BUILD}"
result "build.sh installs Mac Dusk with the Signature layout and checks it" $?

# --- R5 wiring: every look names Novrin's own Plasma style and cursor theme ---------------
# look: Plasma style, cursor, widgetStyle (every look sets plain kvantum explicitly, R7-1: without
# [KDE] widgetStyle Qt falls back to kvantum-dark, which drew Kvantum's default for a missing
# <theme>Dark; novrin-quick names the theme in full).
while read -r look style cursor widget scheme; do
    d="${LNF}/org.novrin.${look}.desktop/contents/defaults"
    { has "${d}" "name=${style}" && has "${d}" "cursorTheme=${cursor}" && has "${d}" "widgetStyle=${widget}" \
        && has "${d}" "ColorScheme=${scheme}"; }
    result "look ${look}: Plasma style ${style}, cursor ${cursor}, ${widget}" $?
done <<'MAP'
dawn novrin NovrinCursors kvantum NovrinDawn
coast novrin NovrinCursors kvantum NovrinCoast
sage novrin NovrinCursors kvantum NovrinSage
dusk novrin NovrinCursorsDark kvantum NovrinDusk
ember novrin NovrinCursorsDark kvantum NovrinEmber
graphite novrin NovrinCursorsDark kvantum NovrinGraphite
mac novrin-mac NovrinMacCursors kvantum NovrinDawn
macdusk novrin-mac NovrinMacCursors kvantum NovrinDusk
eleven novrin-eleven NovrinElevenCursors kvantum NovrinDawn
MAP
# L7: Coast, Sage, Ember and Graphite each show their own recoloured wallpaper, installed by build.sh.
wp=0
for look in coast sage ember graphite; do
    name="Novrin${look^}"
    has "${LNF}/org.novrin.${look}.desktop/contents/defaults" "Image=${name}" || wp=1
    [[ -s "${REPO}/desktop/shell/artwork/wallpapers/${name}/contents/images_dark/3840x2160.png" ]] || wp=1
done
grep -qx 'for wp in Novrin NovrinCoast NovrinSage NovrinEmber NovrinGraphite; do' "${BUILD}" || wp=1
result "Coast, Sage, Ember and Graphite looks use their own wallpaper, and build.sh installs it" "${wp}"
{ grep -qx 'cursorTheme=NovrinCursors' "${RUNTIME}/look/kcminputrc" && grep -q 'for cfg in kwinrc breezerc klaunchrc kcminputrc' "${BUILD}" \
    && grep -q "assert_line \"\${f}\" 'cursorTheme=NovrinCursors'" "${BUILD}"; }
result "new users start with the NovrinCursors pointer (image default, merged and asserted)" $?
{ [[ -d "${RUNTIME}/desktoptheme/novrin-mac" && -d "${RUNTIME}/desktoptheme/novrin-eleven" ]] \
    && [[ -d "${RUNTIME}/cursors/NovrinElevenCursors" ]]; }
result "the styles and cursors the looks name exist in the runtime sources" $?
# R39-2: the glass looks' Plasma style and window frame are generated, committed and installed.
# shellcheck disable=SC2016  # the quoted string is build.sh source text to find, not an expansion
{ [[ -s "${RUNTIME}/desktoptheme/novrin-glass/translucent/dialogs/background.svg" && -s "${RUNTIME}/aurorae/NovrinGlass/decoration.svg" ]] \
    && grep -A2 -x 'for style in novrin-mac novrin-eleven novrin-glass novrin-lucent; do' "${BUILD}" \
        | grep -qF 'put "${src}" "/usr/share/plasma/desktoptheme/${style}/' \
    && grep -qx 'for theme in NovrinDawn NovrinDusk NovrinGlass; do' "${BUILD}"; }
result "build.sh installs the glass looks' Plasma style novrin-glass and window frame NovrinGlass" $?
# prune-looks.py runs after the R5-styles block, and knows cursor themes live in /usr/share/icons.
[[ "$(grep -n 'R5-styles: Novrin' "${BUILD}" | head -1 | cut -d: -f1)" -lt "$(grep -n '^python3 /ctx/prune-looks.py' "${BUILD}" | cut -d: -f1)" ]]
result "build.sh installs the R5 styles before prune-looks runs" $?
grep -q 'return ICONS / value / "cursor' "${PRUNE}" && grep -q '("kcminputrc", "Mouse", "cursorTheme"): "cursor"' "${PRUNE}"
result "prune-looks checks cursor themes under /usr/share/icons" $?

# --- Pruning on a scratch tree ------------------------------------------------------------
R="${WORK}/root"; S="${R}/usr/share"
mk() { mkdir -p "$(dirname "$1")"; printf '%b' "${2:-x\n}" > "$1"; }
icon() { mk "${S}/icons/$1/index.theme" "[Icon Theme]\nName=$1\n${2:+Inherits=$2\n}Directories=scalable\n"; }
make_root() {
    rm -rf "${R}"
    for d in "${LNF}"/org.novrin.*; do
        mkdir -p "${S}/plasma/look-and-feel/${d##*/}"; cp -R "${d}/." "${S}/plasma/look-and-feel/${d##*/}/"
    done
    mk "${S}/plasma/look-and-feel/org.novrin.dawn.desktop/contents/splash/Splash.qml"
    for p in org.kde.breeze.desktop org.kde.breezedark.desktop org.fedoraproject.fedora.desktop; do
        mk "${S}/plasma/look-and-feel/${p}/metadata.json" '{}\n'
        mk "${S}/plasma/look-and-feel/${p}/contents/splash/Splash.qml"
    done
    mk "${S}/plasma/look-and-feel/org.kde.breeze.desktop/contents/defaults" \
        '[kdeglobals][KDE]\nwidgetStyle=Breeze\n\n[kdeglobals][General]\nColorScheme=BreezeLight\n\n[kdeglobals][Icons]\nTheme=breeze\n\n[plasmarc][Theme]\nname=default\n\n[Wallpaper]\nImage=Next\n\n[kcminputrc][Mouse]\ncursorTheme=breeze_cursors\n\n[kwinrc][org.kde.kdecoration2]\nlibrary=org.kde.breeze\ntheme=Breeze\n\n[ksplashrc][KSplash]\nTheme=org.kde.breeze.desktop\n'
    mk "${S}/plasma/look-and-feel/org.kde.breezedark.desktop/contents/defaults" '[kdeglobals][General]\nColorScheme=BreezeDark\n'
    for t in novrin novrin-mac novrin-eleven novrin-glass novrin-lucent default breeze-dark breeze-light oxygen; do mk "${S}/plasma/desktoptheme/${t}/metadata.json" '{}\n'; done
    for c in "${RUNTIME}"/color-schemes/*.colors; do mk "${S}/color-schemes/${c##*/}"; done
    for c in BreezeLight BreezeDark BreezeClassic Fedora; do mk "${S}/color-schemes/${c}.colors"; done
    icon hicolor; icon default breeze_cursors; icon breeze hicolor; icon breeze-dark breeze,hicolor
    icon breeze_cursors; mk "${S}/icons/breeze_cursors/cursors/left_ptr"
    icon Breeze_Light; mk "${S}/icons/Breeze_Light/cursors/left_ptr"
    icon Adwaita AdwaitaLegacy,hicolor; icon AdwaitaLegacy; mk "${S}/icons/Adwaita/cursors/left_ptr"
    icon oxygen hicolor; icon Fedora-legacy hicolor; icon Novrin breeze,hicolor; icon NovrinDark breeze-dark,hicolor
    icon NovrinCoast Novrin; icon NovrinSage Novrin; icon NovrinEmber NovrinDark  # per-look tray themes
    for c in NovrinCursors NovrinCursorsDark NovrinMacCursors NovrinElevenCursors; do icon "${c}"; mk "${S}/icons/${c}/cursors/left_ptr"; done
    icon Novrin-cursors breeze_cursors; mk "${S}/icons/Novrin-cursors/cursors/left_ptr"
    icon WhiteSur hicolor,breeze; icon WhiteSur-dark WhiteSur,hicolor; icon Fluent hicolor; icon Colloid Fedora-legacy,hicolor
    icon Papirus breeze,hicolor
    # Novrin Golden Gate (Lucent's icons), generated before pruning (make-goldengate-icons.py)
    icon NovrinGoldenGate WhiteSur; icon NovrinGoldenGate-Dark WhiteSur-dark
    icon NovrinGoldenGate-Tinted WhiteSur-dark; icon NovrinGoldenGate-Clear WhiteSur-dark
    mk "${S}/icons/.Fluent-base/22/panel/battery-060.svg"; ln -s ../.Fluent-base/22 "${S}/icons/Fluent/22"  # Fluent's shared base
    for a in NovrinDawn NovrinDusk NovrinGlass NovrinLucent NovrinLucentDark WhiteSur WhiteSur-dark Fluent-round Fluent-round-dark Plastik-svg; do mk "${S}/aurorae/themes/${a}/decoration.svg"; done
    for k in Novrin NovrinDark NovrinMacDawn KvArc KvGnome; do mk "${S}/Kvantum/${k}/${k}.kvconfig"; done
    mk "${S}/wallpapers/Novrin/metadata.json" '{}\n'; mk "${S}/wallpapers/Novrin/contents/images/3840x2160.png"
    for wp in NovrinCoast NovrinSage NovrinEmber NovrinGraphite NovrinGlassNavy NovrinGlassViolet NovrinGlassEmerald NovrinGlassEmber; do
        mk "${S}/wallpapers/${wp}/metadata.json" '{}\n'; mk "${S}/wallpapers/${wp}/contents/images/3840x2160.png"
    done
    ln -s Novrin "${S}/wallpapers/Default"
    mk "${S}/wallpapers/Next/metadata.json" '{}\n'; mk "${S}/wallpapers/F43/metadata.json" '{}\n'
    mk "${S}/wallpapers/aurora-wallpaper-1.png"
    mk "${S}/backgrounds/f43/default/f43-01-day.png"; mk "${S}/backgrounds/novrin-extra/a.png"
    mk "${S}/sddm/themes/01-breeze-fedora/Main.qml"
    mkdir -p "${R}/etc/systemd/system"; ln -s /usr/lib/systemd/system/plasmalogin.service "${R}/etc/systemd/system/display-manager.service"
    for d in "${R}/etc/xdg" "${S}/kde-settings/kde-profile/default/xdg"; do
        cp "${RUNTIME}/kdeglobals" "${d}/kdeglobals" 2>/dev/null || { mkdir -p "${d}"; cp "${RUNTIME}/kdeglobals" "${d}/kdeglobals"; }
        mk "${d}/plasmarc" '[Theme]\nname=novrin\n'
        mk "${d}/kwinrc" '[org.kde.kdecoration2]\nlibrary=org.kde.kwin.aurorae\ntheme=__aurorae__svg__NovrinDawn\n'
        mk "${d}/ksplashrc" '[KSplash]\nTheme=org.novrin.dawn.desktop\n'
        mk "${d}/kscreenlockerrc" '[Greeter][Wallpaper][org.kde.image][General]\nImage=file:///usr/share/wallpapers/Novrin/\n'
    done
    mk "${R}/usr/lib/plasmalogin/defaults.conf" '[Greeter]\nImage=file:///usr/share/wallpapers/Novrin/contents/images/3840x2160.png\n'
}
prune() { python3 -I "${PRUNE}" "${R}" > "${WORK}/log" 2>&1; }
gone() { local p; for p in "$@"; do [[ ! -e "${S}/$p" && ! -L "${S}/$p" ]] || { echo "  still there: $p"; return 1; }; done; }
kept() { local p; for p in "$@"; do [[ -e "${S}/$p" ]] || { echo "  missing: $p"; return 1; }; done; }

make_root; prune; rc=$?
[[ ${rc} -eq 0 ]] || cat "${WORK}/log"
result "pruning a stock tree succeeds and its checks pass" "${rc}"
gone plasma/look-and-feel/org.kde.breezedark.desktop plasma/look-and-feel/org.fedoraproject.fedora.desktop \
     plasma/desktoptheme/breeze-dark plasma/desktoptheme/breeze-light plasma/desktoptheme/oxygen \
     color-schemes/BreezeLight.colors color-schemes/Fedora.colors icons/oxygen icons/Breeze_Light \
     aurorae/themes/Plastik-svg Kvantum/KvArc Kvantum/KvGnome wallpapers/F43 wallpapers/aurora-wallpaper-1.png \
     backgrounds/f43 sddm/themes/01-breeze-fedora
result "stock Global Themes, styles, colours, icons, cursors, window styles, Kvantum, wallpapers, unused SDDM themes go" $?
kept plasma/look-and-feel/org.novrin.mac.desktop/metadata.json plasma/look-and-feel/org.novrin.macdusk.desktop/metadata.json \
     plasma/look-and-feel/org.novrin.dawn.desktop/metadata.json plasma/look-and-feel/org.kde.breeze.desktop/metadata.json \
     plasma/desktoptheme/novrin plasma/desktoptheme/default color-schemes/NovrinDawn.colors color-schemes/NovrinDusk.colors \
     icons/hicolor icons/breeze icons/breeze-dark icons/breeze_cursors/cursors icons/Adwaita icons/default \
     icons/Novrin icons/NovrinDark icons/NovrinCoast icons/NovrinSage icons/NovrinEmber icons/NovrinGoldenGate icons/NovrinGoldenGate-Dark icons/NovrinGoldenGate-Tinted icons/NovrinGoldenGate-Clear icons/WhiteSur icons/WhiteSur-dark icons/Fluent icons/Colloid icons/Papirus \
     aurorae/themes/NovrinDawn aurorae/themes/WhiteSur-dark aurorae/themes/Fluent-round Kvantum/Novrin Kvantum/NovrinDark \
     wallpapers/Novrin/contents/images/3840x2160.png backgrounds/novrin-extra
result "Novrin's looks, the curated looks and Plasma's fallbacks stay (org.novrin.*, Breeze Global Theme, default style, Breeze icons)" $?
kept plasma/desktoptheme/novrin-mac Kvantum/NovrinMacDawn icons/Novrin-cursors/cursors
result "any look named novrin... stays, including ones added later" $?
kept icons/.Fluent-base/22/panel/battery-060.svg icons/Fluent/22/panel/battery-060.svg \
    && [[ -z "$(find "${S}/icons" -xtype l)" ]]
result "Fluent's hidden shared base stays, so no Fluent icon is left a dangling link (R22)" $?
kept icons/AdwaitaLegacy icons/Fedora-legacy
result "icon themes a kept theme inherits stay, however deep" $?
{ has "${S}/icons/breeze/index.theme" 'Hidden=true' && has "${S}/icons/breeze-dark/index.theme" 'Hidden=true' \
    && has "${S}/icons/Adwaita/index.theme" 'Hidden=true' && ! has "${S}/icons/Novrin/index.theme" 'Hidden=true' \
    && [[ "$(sed -n '1,2p' "${S}/icons/breeze/index.theme")" == $'[Icon Theme]\nHidden=true' ]]; }
result "Breeze, Breeze Dark and Adwaita icons are hidden from the lists (Hidden=true in [Icon Theme])" $?
[[ -L "${S}/wallpapers/Next" && "$(readlink "${S}/wallpapers/Next")" == Novrin && "$(readlink "${S}/wallpapers/Default")" == Novrin ]]
result "Next and Default are links to the Novrin wallpaper" $?
{ has "${S}/plasma/look-and-feel/org.kde.breeze.desktop/contents/defaults" 'ColorScheme=NovrinDawn' \
    && has "${S}/plasma/look-and-feel/org.kde.breeze.desktop/contents/defaults" 'library=org.kde.breeze'; }
result "the Breeze fallback Global Theme names Novrin Dawn's colours, nothing removed" $?
grep -qx 'prune-looks: removing /usr/share/plasma/look-and-feel/org.kde.breezedark.desktop' "${WORK}/log"
result "every removal is logged" $?
prune; rc=$?
[[ ${rc} -eq 0 ]] || cat "${WORK}/log"
result "pruning again (an update of an already pruned tree) still passes" "${rc}"

make_root; mk "${R}/etc/xdg/kscreenlockerrc" '[Greeter][Wallpaper][org.kde.image][General]\nImage=file:///usr/share/wallpapers/F43/\n'
prune; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'still points at removed /usr/share/wallpapers/F43' "${WORK}/log"
result "a configuration still pointing at a removed wallpaper stops the build" $?
make_root; rm -rf "${S}/icons/WhiteSur-dark"
prune; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'org.novrin.macdusk.desktop: kdeglobals\[Icons\] Theme names a missing item' "${WORK}/log"
result "a Global Theme naming a missing icon theme stops the build" $?
make_root; rm -rf "${S}/plasma/look-and-feel/org.kde.breeze.desktop"
prune; rc=$?
[[ ${rc} -ne 0 ]] && grep -q 'Breeze fallback Global Theme missing' "${WORK}/log"
result "a missing Breeze fallback Global Theme stops the build" $?
make_root; ln -sfn /usr/lib/systemd/system/sddm.service "${R}/etc/systemd/system/display-manager.service"
prune; kept sddm/themes/01-breeze-fedora/Main.qml
result "SDDM themes stay when SDDM is the login screen" $?

# build.sh runs the pruning after the last package install and before the final checks.
last_install="$(grep -nE '(dnf -y install|install\.sh -d /usr/share/icons|cp -R .*AURORAE_DIR)' "${BUILD}" | tail -1 | cut -d: -f1)"
prune_line="$(grep -nxF 'python3 /ctx/prune-looks.py /' "${BUILD}" | cut -d: -f1)"
verified_line="$(grep -nxF 'echo "Novrin defaults verified"' "${BUILD}" | cut -d: -f1)"
[[ -n "${prune_line}" && -n "${last_install}" && "${prune_line}" -gt "${last_install}" && "${prune_line}" -lt "${verified_line}" ]]
result "build.sh prunes after every package that ships looks, before its final checks" $?
after="$(sed -n "${prune_line:-1},\$p" "${BUILD}")"
grep -qF 'Breeze fallback Global Theme removed' <<< "${after}" && grep -qF "assert_line \"/usr/share/icons/\${theme}/index.theme\" 'Hidden=true'" <<< "${after}" \
    && grep -qF 'org.novrin.macdusk.desktop org.novrin.eleven.desktop; do' <<< "${after}" \
    && grep -qF 'Novrin wallpaper removed' <<< "${after}"
result "build.sh asserts after pruning: every Novrin look, the fallbacks, hidden Breeze icons, the wallpaper" $?

# --- One-time move to Novrin Dawn -------------------------------------------------------
B="${WORK}/bin"; H="${WORK}/home"; D="${WORK}/data"
mkdir -p "${B}"
cat > "${B}/kreadconfig6" <<'SH'
#!/usr/bin/env bash
while (( $# )); do case "$1" in --file) f="$2"; shift 2 ;; --group) g="$2"; shift 2 ;; --key) k="$2"; shift 2 ;; *) shift ;; esac; done
[[ -f "${XDG_CONFIG_HOME}/${f}" ]] || exit 0
awk -v g="[${g}]" -v k="${k}" '/^\[/ { in_g = ($0 == g); next } in_g && index($0, k "=") == 1 { print substr($0, length(k) + 2) }' "${XDG_CONFIG_HOME}/${f}"
SH
cat > "${B}/plasma-apply-lookandfeel" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "${APPLY_LOG}"
exit "${APPLY_RC:-0}"
SH
chmod +x "${B}/kreadconfig6" "${B}/plasma-apply-lookandfeel"
user() {  # user KDEGLOBALS-TEXT: a person with that kdeglobals and a fresh state
    rm -rf "${H}" "${D}"; mkdir -p "${H}/.config"
    mkdir -p "${D}/plasma/look-and-feel/org.novrin.dawn.desktop" "${D}/plasma/look-and-feel/org.kde.breeze.desktop" \
        "${D}/icons/Novrin" "${D}/icons/breeze" "${D}/plasma/desktoptheme/novrin" "${D}/aurorae/themes/NovrinDawn" "${D}/icons/breeze_cursors/cursors"
    : > "${D}/plasma/look-and-feel/org.novrin.dawn.desktop/metadata.json"; : > "${D}/plasma/look-and-feel/org.kde.breeze.desktop/metadata.json"
    : > "${D}/icons/Novrin/index.theme"; : > "${D}/icons/breeze/index.theme"
    mkdir -p "${D}/color-schemes"; : > "${D}/color-schemes/NovrinDawn.colors"
    printf '%b' "$1" > "${H}/.config/kdeglobals"
    printf '[Theme]\nname=novrin\n' > "${H}/.config/plasmarc"
    printf '[org.kde.kdecoration2]\ntheme=__aurorae__svg__NovrinDawn\n' > "${H}/.config/kwinrc"
    printf '[Mouse]\ncursorTheme=breeze_cursors\n' > "${H}/.config/kcminputrc"
    : > "${WORK}/apply.log"
}
login() { env -i PATH="${B}:${PATH}" HOME="${H}" XDG_CONFIG_HOME="${H}/.config" XDG_DATA_DIRS="${D}" \
              APPLY_LOG="${WORK}/apply.log" APPLY_RC="${APPLY_RC:-0}" bash "${FALLBACK}" > "${WORK}/fallback.out" 2>&1; }
stamped() { [[ -e "${H}/.local/state/novrin/looks-fallback-r5" ]]; }

user '[KDE]\nLookAndFeelPackage=org.novrin.dawn.desktop\n[General]\nColorScheme=NovrinDawn\n[Icons]\nTheme=Novrin\n'; login
{ [[ ! -s "${WORK}/apply.log" ]] && stamped; }
result "a person on installed looks: nothing changes, done once" $?
user '[KDE]\nLookAndFeelPackage=org.kde.breezedark.desktop\n[General]\nColorScheme=NovrinDawn\n[Icons]\nTheme=Novrin\n'; login
{ [[ "$(cat "${WORK}/apply.log")" == '-a org.novrin.dawn.desktop' ]] && stamped; }
result "a removed Global Theme moves to Novrin Dawn, keeping the panels (no --resetLayout)" $?
login
[[ "$(wc -l < "${WORK}/apply.log")" -eq 1 ]]
result "it happens once: the next login changes nothing" $?
user '[KDE]\nLookAndFeelPackage=org.novrin.dawn.desktop\n[General]\nColorScheme=BreezeDark\n[Icons]\nTheme=Novrin\n'; login
[[ "$(cat "${WORK}/apply.log")" == '-a org.novrin.dawn.desktop' ]]
result "removed colours move to Novrin Dawn" $?
user '[KDE]\nLookAndFeelPackage=org.novrin.dawn.desktop\n[General]\nColorScheme=NovrinDawn\n[Icons]\nTheme=oxygen\n'; login
[[ "$(cat "${WORK}/apply.log")" == '-a org.novrin.dawn.desktop' ]]
result "removed icons move to Novrin Dawn" $?
user '[KDE]\nLookAndFeelPackage=org.kde.breeze.desktop\n[Icons]\nTheme=breeze\n'; login
[[ ! -s "${WORK}/apply.log" ]]
result "a deliberate choice of the kept Breeze look or icons is left alone" $?
user '[KDE]\nLookAndFeelPackage=org.kde.breezetwilight.desktop\n'; APPLY_RC=1 login
{ ! stamped; }
result "if switching fails, it is tried again at the next login" $?
grep -qx 'After=plasma-plasmashell.service' "${UNIT}" && grep -qx 'WantedBy=plasma-workspace.target' "${UNIT}" \
    && grep -qF 'systemctl --global enable novrin-looks-fallback.service' "${BUILD}" \
    && grep -qF "put_exec \"\${RUNTIME}/libexec/novrin-looks-fallback\" /usr/libexec/novrin/novrin-looks-fallback" "${BUILD}"
result "the one-time move is installed and runs after the desktop has started" $?

# R7-1: no look says kvantum-dark, build.sh asserts widgetStyle=kvantum for each, and the Dark aliases are built.
! grep -rq 'widgetStyle=kvantum-dark' "${LNF}" "${RUNTIME}/kdeglobals"
result "no look-and-feel defaults (or the image kdeglobals) leave widgetStyle to kvantum-dark" $?
for l in dawn dusk coast sage ember graphite mac macdusk eleven; do
    [[ "$(grep -c '^widgetStyle=' "${LNF}/org.novrin.${l}.desktop/contents/defaults")" -eq 1 ]] \
        && has "${LNF}/org.novrin.${l}.desktop/contents/defaults" '[kdeglobals][KDE]'
    result "look ${l}: sets [kdeglobals][KDE] widgetStyle explicitly" $?
done
{ grep -q "for lnf in dusk ember graphite macdusk; do" "${BUILD}" && ! grep -q "widgetStyle=kvantum-dark" "${BUILD}" \
    && grep -q '<Theme>Dark aliases' "${BUILD}" && grep -qF "ln -s \"../\${target}/\${target}.\${ext}\"" "${BUILD}"; }
result "build.sh asserts widgetStyle=kvantum on the dark looks and links the <Theme>Dark aliases" $?

# R22: GTK 3 apps follow the look (gtk-theme-name was empty, so they drew Adwaita): novrin-quick's
# gtk_theme_of gives Breeze on the light looks and Breeze-Dark on the dark ones, and sync-style writes it.
eval "$(sed -n '/^gtk_theme_of() {/,/^}/p' "${RUNTIME}/bin/novrin-quick")"
while read -r look want; do
    [[ "$(gtk_theme_of "${look}")" == "${want}" ]]
    result "look ${look}: GTK theme ${want}" $?
done <<'MAP'
dawn Breeze
coast Breeze
sage Breeze
mac Breeze
eleven Breeze
dusk Breeze-Dark
ember Breeze-Dark
graphite Breeze-Dark
macdusk Breeze-Dark
MAP
grep -q -- '--key gtk-theme-name.*gtk_theme_of' "${RUNTIME}/bin/novrin-quick"
result "novrin-quick sync-style writes gtk-theme-name into gtk-3.0/settings.ini" $?

# R22: every look's splash names the one package that ships contents/splash (build.sh installs Splash.qml
# under Dawn only), so a look whose Theme names itself would start with no splash.
grep -qF 'SPLASH=/usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/splash' "${BUILD}"
result "build.sh installs the Novrin splash under org.novrin.dawn.desktop" $?
for l in dawn dusk coast sage ember graphite mac macdusk eleven; do
    d="${LNF}/org.novrin.${l}.desktop/contents/defaults"
    [[ "$(grep -c '^\[ksplashrc\]\[KSplash\]$' "${d}")" -eq 1 && "$(grep -A1 '^\[ksplashrc\]\[KSplash\]$' "${d}" | tail -1)" == 'Theme=org.novrin.dawn.desktop' ]]
    result "look ${l}: splash is the Novrin splash (org.novrin.dawn.desktop)" $?
done

# R22: build.sh sets Fluent's Inherits= whatever line upstream ships, or adds one under [Icon Theme].
eval "$(sed -n '/^fluent_inherits()/,/^}/p' "${BUILD}")"
FI="${WORK}/fluent-inherits"; mkdir -p "${FI}"
printf '[Icon Theme]\nName=Fluent\nInherits=hicolor\n' > "${FI}/a"
printf '[Icon Theme]\nName=Fluent\nInherits=Adwaita,hicolor\n\n[22/panel]\nSize=22\n' > "${FI}/b"
printf '[Icon Theme]\nName=Fluent\n\n[22/panel]\nSize=22\n' > "${FI}/c"
for f in a b c; do fluent_inherits "${FI}/${f}" breeze,hicolor; done
[[ "$(grep -c '^Inherits=' "${FI}/a" "${FI}/b" "${FI}/c" | cut -d: -f2 | tr -d '\n')" == 111 ]] \
    && grep -qx 'Inherits=breeze,hicolor' "${FI}/a" && grep -qx 'Inherits=breeze,hicolor' "${FI}/b" \
    && [[ "$(sed -n 2p "${FI}/c")" == 'Inherits=breeze,hicolor' ]] && grep -qx 'Size=22' "${FI}/c"
result "build.sh: Fluent's Inherits= is replaced whatever upstream ships, or added under [Icon Theme]" $?
grep -qxF "assert_line /usr/share/icons/Fluent-light/index.theme 'Inherits=breeze,hicolor'" "${BUILD}"
result "build.sh asserts Fluent-light's Inherits= too" $?
awk '/^\[/{g=$0} g=="[Keyboard]" && $0=="NumLock=0"{f=1} END{exit !f}' "${RUNTIME}/look/kcminputrc" \
    && grep -q "assert_line \"\${f}\" 'NumLock=0'" "${BUILD}"
result "R36: Num Lock is on at start ([Keyboard] NumLock=0 in the system kcminputrc), and build.sh asserts it" $?

echo "looks: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
