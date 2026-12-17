#!/bin/bash
# Novrin desktop image build steps (ADR-0001 v0.3, section 1; desktop/shell/README.md).
set -ouex pipefail

ART=/ctx/shell/artwork
RUNTIME=/ctx/shell/runtime
PROFILE=/usr/share/kde-settings/kde-profile/default/xdg

# --- Novrin system files and edition -----------------------------------------
case "${NOVRIN_EDITION:-personal}" in  # R38-1: Normal is "personal"; "server" adds server.sh
    personal|server) ;;
    *) echo "unknown NOVRIN_EDITION '${NOVRIN_EDITION}': personal or server" >&2; exit 1 ;;
esac
cp -avf "/ctx/system_files"/. /
echo "${NOVRIN_EDITION:-personal}" > /usr/share/novrin/edition

# --- Validated install (039 P1) ------------------------------------------------------
# 1. The whole artwork tree is checked before anything is installed: fixed manifest, no
#    links or special files anywhere, format-aware allowlists for PNG, SVG, metadata, text.
#    Any error, including an unreadable file, stops the build.
python3 /ctx/validate-artwork.py "${ART}"
# 2. Every installed input must be a canonical path beneath /ctx: no symbolic link in any
#    component, a regular readable file. Validation errors fail closed.
require_file() {
    local real
    if ! real="$(realpath -e -- "$1")" || [[ "${real}" != "$1" || "${real}" != /ctx/* ]]; then
        echo "refusing to install '$1': not a canonical path beneath /ctx" >&2
        exit 1
    fi
    if [[ ! -f "${real}" || -L "${real}" || ! -r "${real}" ]]; then
        echo "refusing to install '$1': not a readable regular file" >&2
        exit 1
    fi
}
put() {
    require_file "$1"
    install -D -m 0644 "$1" "$2"
}
novrin_has_echo() { [[ "${NOVRIN_EDITION:-personal}" != server ]]; }  # novrin_has_echo: ECHO ships in Normal (personal) only, not in Server
novrin_has_desktop_apps() { [[ "${NOVRIN_EDITION:-personal}" != server ]]; }  # novrin_has_desktop_apps: R42, desktop apps Normal ships and Server leaves out (test-server-apps.sh)
install_plasmoid() {  # every file of a Novrin plasmoid's source tree (R8-1: fixed lists missed new files)
    local src
    while IFS= read -r -d '' src; do
        put "${src}" "/usr/share/plasma/plasmoids/$1/${src#"${RUNTIME}/plasmoids/$1/"}"
    done < <(find "${RUNTIME}/plasmoids/$1" -type f -print0)
}
put_exec() {
    require_file "$1"
    install -D -m 0755 "$1" "$2"
}

# --- R19: Fedora apps Novrin does not ship (Dele, R19) -------------------------------------
# Kate is the text editor (KWrite goes), Dolphin's search replaces KFind, Task Manager and
# Novrin Storage cover the journal viewer, disk-usage and partition tools, Novrin Welcome replaces
# Plasma Welcome. Nothing in the image requires any of them (rpm --whatrequires); plasma-workspace
# only recommends plasma-welcome, and every install below skips weak dependencies, so none comes
# back (the checks at the end prove it). Only these packages may go: their own dependencies stay.
# Firefox was a Flatpak preinstall, not a package: dropping it from the list makes flatpak
# preinstall uninstall it on existing machines too (the user chose this). Elisa stays.
R19_REMOVE=(kwrite kfind kjournald filelight kde-partitionmanager plasma-welcome input-remapper)
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
dnf -y remove --noautoremove "${R19_REMOVE[@]}"
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-after
printf '%s\n' "${R19_REMOVE[@]}" | sort -u > /tmp/rpms-wanted
if ! diff <(comm -23 /tmp/rpms-before /tmp/rpms-after) /tmp/rpms-wanted >&2; then
    echo "R19 removals took away more or fewer packages than listed (diff above)" >&2
    exit 1
fi
rm -rf /tmp/rpms-* /run/dnf
# input-remapper's unit was enabled in Aurora's image (89-aurora.preset); no link may dangle.
find /etc/systemd /usr/lib/systemd -name 'input-remapper*' -delete

# --- Step A: identity -----------------------------------------------------------
# ID stays "aurora" until the Aurora audit confirms nothing depends on it.
# Aurora's URLs are removed; no Novrin URLs until clearance (R61).
sed -i \
    -e 's/^NAME=.*/NAME="Novrin"/' \
    -e 's/^PRETTY_NAME=.*/PRETTY_NAME="Novrin"/' \
    -e 's/^DEFAULT_HOSTNAME=.*/DEFAULT_HOSTNAME="novrin"/' \
    -e 's/^LOGO=.*/LOGO=novrin/' \
    -e 's/^VARIANT=.*/VARIANT="Development build"/' \
    -e 's/^ANSI_COLOR=.*/ANSI_COLOR="0;38;2;47;111;235"/' \
    -e '/^HOME_URL=/d' -e '/^DOCUMENTATION_URL=/d' -e '/^SUPPORT_URL=/d' -e '/^BUG_REPORT_URL=/d' \
    /usr/lib/os-release
# Keys the parent may not set are added, so the edits above cannot silently do nothing.
grep -q '^DEFAULT_HOSTNAME=' /usr/lib/os-release || echo 'DEFAULT_HOSTNAME="novrin"' >> /usr/lib/os-release
grep -q '^VARIANT=' /usr/lib/os-release || echo 'VARIANT="Development build"' >> /usr/lib/os-release

put "${ART}/logos/novrin-logo-256.png" /usr/share/pixmaps/novrin-logo.png
put "${ART}/logos/novrin-boot-white-256.png" /usr/share/pixmaps/novrin-boot-white.png
put "${ART}/logos/novrin-mark.svg" /usr/share/icons/hicolor/scalable/apps/novrin.svg
# Boot splash (H4). Plymouth's default theme, bgrt, draws the firmware logo, a spinner and the
# spinner theme's watermark.png, which Aurora sets to its wordmark (kinoite-watermark.png is a
# copy). dracut also copies system-logo-white.png, Aurora's mark, into the initramfs. All of
# them become the Novrin mark; initramfs.sh rebuilds the initramfs in the next build step.
# The watermark is the validated white mark scaled to 64 px by fixed code.
assert_plymouth_theme() {
    if ! grep -qx 'Theme=bgrt' /usr/share/plymouth/plymouthd.defaults \
        || ! grep -qx 'ImageDir=/usr/share/plymouth/themes//spinner' /usr/share/plymouth/themes/bgrt/bgrt.plymouth \
        || grep -qE '^[[:space:]]*Theme[[:space:]]*=' /etc/plymouth/plymouthd.conf; then
        echo "boot splash is no longer bgrt drawing from the spinner theme: review H4" >&2
        exit 1
    fi
}
assert_plymouth_theme
sha256_of() { sha256sum < "$1" | cut -d' ' -f1; }
BOOT_WATERMARKS=()
while IFS= read -r -d '' f; do
    BOOT_WATERMARKS+=("${f}")
done < <(find /usr/share/plymouth/themes -name '*watermark*.png' -print0 | sort -z)
[[ " ${BOOT_WATERMARKS[*]} " == *" /usr/share/plymouth/themes/spinner/watermark.png "* ]] \
    || { echo "Plymouth spinner watermark not found: review H4" >&2; exit 1; }
BOOT_LOGO=/usr/share/pixmaps/system-logo-white.png
require_file "${ART}/logos/novrin-boot-white-256.png"
python3 - "${ART}/logos/novrin-boot-white-256.png" /tmp/novrin-watermark.png <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1])
im.load()
if im.size != (256, 256) or im.mode != "RGBA":
    sys.exit("boot logo: expected a 256x256 RGBA image")
im.resize((64, 64), Image.Resampling.LANCZOS).save(sys.argv[2], format="PNG")
PY
for f in "${BOOT_WATERMARKS[@]}"; do
    install -m 0644 /tmp/novrin-watermark.png "${f}"
done
rm -f /tmp/novrin-watermark.png
put "${ART}/logos/novrin-boot-white-256.png" "${BOOT_LOGO}"
# The panel launcher must follow the colour scheme (dark on Dawn, light on Dusk). Plasma
# recolours symbolic icons through the "current-color-scheme" stylesheet, so the validated
# source is rewritten here by fixed code: one fixed <style> element, one fixed class.
require_file "${ART}/logos/novrin-launcher-symbolic.svg"
python3 - "${ART}/logos/novrin-launcher-symbolic.svg" /tmp/novrin-launcher-symbolic.svg <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
style = '<style id="current-color-scheme" type="text/css">.ColorScheme-Text { color:#1d1d1f; }</style>'
out, n = re.subn(r'(<svg\b[^>]*>)', lambda m: m.group(1) + "\n  " + style, src, count=1)
out, k = re.subn(r'fill="currentColor"', 'fill="currentColor" class="ColorScheme-Text"', out)
if n != 1 or k < 1:
    sys.exit("launcher icon: expected one <svg> and at least one currentColor fill")
open(sys.argv[2], "w", encoding="utf-8").write(out)
PY
install -D -m 0644 /tmp/novrin-launcher-symbolic.svg /usr/share/icons/hicolor/symbolic/apps/novrin-launcher-symbolic.svg
install -D -m 0644 /tmp/novrin-launcher-symbolic.svg /usr/share/icons/hicolor/scalable/apps/novrin-launcher-symbolic.svg
rm -f /tmp/novrin-launcher-symbolic.svg
for about in /etc/xdg/kcm-about-distrorc "${PROFILE}/kcm-about-distrorc"; do
    # Variant: the company line under the system's name on About This System.
    printf '[General]\nLogoPath=/usr/share/pixmaps/novrin-logo.png\nVariant=Novrin OS, by BJTM Technologies\n' > "${about}"
done

# --- Step C (first part): wallpapers and colour schemes -------------------------
# L7: Coast, Sage, Ember and Graphite have their own recoloured Novrin wallpaper.
for wp in Novrin NovrinCoast NovrinSage NovrinEmber NovrinGraphite; do
    W="/usr/share/wallpapers/${wp}"
    put "${ART}/wallpapers/${wp}/metadata.json" "${W}/metadata.json"
    # D28: carry the wallpaper credit and licence with the installed package.
    put "${ART}/LICENSE.md" "${W}/LICENSE.md"
    for size in 3840x2160 5120x2880; do
        put "${ART}/wallpapers/${wp}/contents/images/${size}.png" "${W}/contents/images/${size}.png"
        put "${ART}/wallpapers/${wp}/contents/images_dark/${size}.png" "${W}/contents/images_dark/${size}.png"
    done
done
put "${RUNTIME}/color-schemes/NovrinDawn.colors" /usr/share/color-schemes/NovrinDawn.colors
put "${RUNTIME}/color-schemes/NovrinDusk.colors" /usr/share/color-schemes/NovrinDusk.colors
for scheme in NovrinCoast NovrinSage NovrinEmber NovrinGraphite; do
    put "${RUNTIME}/color-schemes/${scheme}.colors" "/usr/share/color-schemes/${scheme}.colors"
done
# R39: Novrin Glass. Dark-only wallpapers (contents/images/ alone, 3840x2160) and colour schemes,
# both generated from design/glass-tokens.json.
for wp in NovrinGlassNavy NovrinGlassViolet NovrinGlassEmerald NovrinGlassEmber; do
    W="/usr/share/wallpapers/${wp}"
    put "${ART}/wallpapers/${wp}/metadata.json" "${W}/metadata.json"
    put "${ART}/LICENSE.md" "${W}/LICENSE.md"
    put "${ART}/wallpapers/${wp}/contents/images/3840x2160.png" "${W}/contents/images/3840x2160.png"
    put "${RUNTIME}/color-schemes/${wp}.colors" "/usr/share/color-schemes/${wp}.colors"
done
# Release A: Novrin Lucent light and dark colour schemes (design/lucent-tokens.json, make-lucent-schemes.py).
for scheme in NovrinLucent NovrinLucentDark; do
    put "${RUNTIME}/color-schemes/${scheme}.colors" "/usr/share/color-schemes/${scheme}.colors"
done

# --- Step D/E: layouts and the layout switcher ------------------------------------
for layout in signature classic developer; do
    put "${RUNTIME}/layouts/${layout}.js" "/usr/share/novrin/layouts/${layout}.js"
    novrin_has_echo || sed -i '1i var NOVRIN_EDITION = "server";' "/usr/share/novrin/layouts/${layout}.js"  # Server: no ECHO, CPU and memory on the desktop
done
put_exec "${RUNTIME}/bin/novrin-layout" /usr/bin/novrin-layout
put "${RUNTIME}/applications/org.novrin.layout.desktop" /usr/share/applications/org.novrin.layout.desktop
put "${RUNTIME}/applications/org.novrin.layout-restore.desktop" /usr/share/applications/org.novrin.layout-restore.desktop

# --- App bundles and AI (D5/R17, R69, D7): browser launchers for cloud assistants;
#     local AI apps, engineering kit and code editor installed on request -------------
put_exec "${RUNTIME}/bin/novrin-bundle" /usr/bin/novrin-bundle
put_exec "${RUNTIME}/bin/novrin-open-web" /usr/bin/novrin-open-web
# Gemini, DeepSeek and Microsoft Copilot open as web apps: their own Chromium window.
put_exec "${RUNTIME}/bin/novrin-web-app" /usr/bin/novrin-web-app
for bundle in ai engineering developer vscode; do
    put "${RUNTIME}/bundles/${bundle}.list" "/usr/share/novrin/bundles/${bundle}.list"
done
put_exec "${RUNTIME}/bin/novrin-welcome" /usr/bin/novrin-welcome
# Server: no local AI apps, so the tour skips their step (five lines: the question over three, the call, fi).
novrin_has_desktop_apps || [[ "$(sed -i -e '/^if kdialog .*--yesno "Install AI apps that run on this computer /,/^fi$/{w /dev/stdout' -e 'd}' /usr/bin/novrin-welcome | wc -l)" -eq 5 ]] \
    || { echo "Server edition: novrin-welcome's local AI step not found" >&2; exit 1; }
# Server: the tour's opening line no longer names Install Local AI Apps.
novrin_has_desktop_apps || [[ "$(sed -i 's/ (Desktop Layout, Install Local AI Apps)\./ (Desktop Layout)./w /dev/stdout' /usr/bin/novrin-welcome | wc -l)" -eq 1 ]] \
    || { echo "Server edition: novrin-welcome's opening line not found" >&2; exit 1; }
put "${RUNTIME}/applications/org.novrin.welcome.desktop" /usr/share/applications/org.novrin.welcome.desktop
put "${RUNTIME}/applications/org.novrin.welcome-autostart.desktop" /etc/xdg/autostart/org.novrin.welcome.desktop
if novrin_has_desktop_apps; then
for entry in engineering developer; do
    put "${RUNTIME}/applications/org.novrin.bundle.${entry}.desktop" "/usr/share/applications/org.novrin.bundle.${entry}.desktop"
done
fi  # novrin_has_desktop_apps
# Claude and ChatGPT are the vendors' desktop apps (below), not web launchers.
for app in gemini copilot; do
    put "${RUNTIME}/ai/applications/org.novrin.ai.${app}.desktop" "/usr/share/applications/org.novrin.ai.${app}.desktop"
done
if novrin_has_desktop_apps; then
for app in perplexity deepseek install-local; do
    put "${RUNTIME}/ai/applications/org.novrin.ai.${app}.desktop" "/usr/share/applications/org.novrin.ai.${app}.desktop"
done
fi  # novrin_has_desktop_apps
# R21: Netflix opens through the same helper as a Chrome web app (Chrome's Widevine plays it); it is
# in Start under Media, not in the AI menu.
if novrin_has_desktop_apps; then
put "${RUNTIME}/applications/org.novrin.netflix.desktop" /usr/share/applications/org.novrin.netflix.desktop
fi  # novrin_has_desktop_apps
put "${RUNTIME}/ai/menu/novrin-ai.menu" /etc/xdg/menus/applications-merged/novrin-ai.menu
put "${RUNTIME}/ai/menu/novrin-ai.directory" /usr/share/desktop-directories/novrin-ai.directory

# Novrin Global Themes (light and dark): colours, wallpaper, Signature layout, splash.
# The theme layout is the wallpaper prelude followed by the Signature layout (one source).
require_file "${RUNTIME}/layouts/global-theme-prelude.js"
for lnf in org.novrin.dawn.desktop org.novrin.dusk.desktop org.novrin.coast.desktop org.novrin.sage.desktop org.novrin.ember.desktop org.novrin.graphite.desktop org.novrin.mac.desktop org.novrin.macdusk.desktop org.novrin.eleven.desktop org.novrin.lucent.desktop org.novrin.lucent-dark.desktop org.novrin.glass-navy.desktop org.novrin.glass-violet.desktop org.novrin.glass-emerald.desktop org.novrin.glass-ember.desktop; do
    for f in metadata.json contents/defaults; do
        put "${RUNTIME}/look-and-feel/${lnf}/${f}" "/usr/share/plasma/look-and-feel/${lnf}/${f}"
    done
    install -d "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts"
    # Novrin Eleven has the Windows 11-like taskbar (Classic layout); the rest the Signature one.
    layout=signature.js
    [[ "${lnf}" == org.novrin.eleven.desktop ]] && layout=classic.js
    cat "${RUNTIME}/layouts/global-theme-prelude.js" "${RUNTIME}/layouts/${layout}" \
        > "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
    novrin_has_echo || sed -i '1i var NOVRIN_EDITION = "server";' "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"  # Server: no ECHO, CPU and memory on the desktop
done
# Changes to the layout for desktops that already exist: Plasma runs each script once per user.
PLASMA_UPDATES=/usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates
test -d "${PLASMA_UPDATES}" || { echo "Plasma update scripts folder missing: ${PLASMA_UPDATES}" >&2; exit 1; }
for script in "${RUNTIME}"/plasma-updates/*.js; do
    novrin_has_echo && [[ "${script##*/}" == novrin-2027-01-server-desktop.js ]] && continue  # Server only: moves a Normal desktop over
    novrin_has_echo && [[ "${script##*/}" == novrin-2027-02-server-control.js ]] && continue  # Server only: pins Novrin Server Control (R44-34)
    put "${script}" "${PLASMA_UPDATES}/$(basename "${script}")"
done
SPLASH=/usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/splash
put "${RUNTIME}/splash/Splash.qml" "${SPLASH}/Splash.qml"
put "${ART}/logos/novrin-boot-white-256.png" "${SPLASH}/images/novrin-boot-white.png"

# --- Distributor logo (Aurora logo replaced) -------------------------------------
# The Novrin mark replaces the distributor logo used by About This System and elsewhere;
# the white variant is the symbolic launcher with its fill set to white at build time.
for d in /usr/share/icons/hicolor/scalable/places /usr/share/icons/hicolor/scalable; do
    put "${ART}/logos/novrin-mark.svg" "${d}/distributor-logo.svg"
done
install -m 0644 /usr/share/icons/hicolor/scalable/apps/novrin-launcher-symbolic.svg \
    /usr/share/icons/hicolor/scalable/places/distributor-logo-symbolic.svg
sed 's/fill="currentColor"/fill="#FFFFFF"/g' "${ART}/logos/novrin-launcher-symbolic.svg" \
    > /usr/share/icons/hicolor/scalable/places/distributor-logo-white.svg
gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true
# First-run setup (plasma-setup, H5): the Novrin wallpaper behind the setup screen instead of a
# white window, linked into the setup user's own data folder (see the file for why).
put "${RUNTIME}/setup/novrin-plasma-setup.conf" /usr/lib/tmpfiles.d/novrin-plasma-setup.conf
# R19: Firefox is no longer preinstalled; flatpak preinstall uninstalls it from machines that have it.
# R21: the same for the Chromium Flatpak (Google Chrome, in the image, is the Novrin browser); its
# profile data stays in ~/.var/app/org.chromium.Chromium (docs/NOVRIN-BROWSER.md).
# The Novrin browser (docs/NOVRIN-BROWSER.md): Google Chrome, with Novrin's start page and colour
# as recommended policies the person can change. The files below are the sources Chrome's and
# Brave's policies are built from further down (paths rewritten there).
put "${RUNTIME}/browser/chromium/policies/recommended/novrin.json" /usr/share/novrin/chromium/policies/recommended/novrin.json
put "${RUNTIME}/browser/chromium/start/index.html" /usr/share/novrin/chromium/start/index.html
# The ECHO side panel: a small extension, signed here with a key made for this build and then
# deleted (none is kept anywhere), force-installed from the same folder; the policies naming its
# id are written next to it. Its novrin-echo: links go to "novrin-home ask-url".
if novrin_has_echo; then
ECHO_ID="$(python3 /ctx/pack-echo.py "${RUNTIME}/browser/echo-extension" /usr/share/novrin/chromium)"
put "${RUNTIME}/applications/org.novrin.echo-link.desktop" /usr/share/applications/org.novrin.echo-link.desktop
fi  # novrin_has_echo
# Server: no side panel and no novrin-echo: handler; the same policy file, uBlock Origin Lite alone in it.
novrin_has_echo || python3 /ctx/pack-echo.py --no-echo /usr/share/novrin/chromium
# Browser round two (docs/NOVRIN-BROWSER.md): the privacy defaults are recommended policies (the
# file above); the two Chromium will not take as recommended (promotions, sign-in interception)
# are managed here; uBlock Origin Lite is force-installed from the Web Store (pack-echo.py's list).
put "${RUNTIME}/browser/chromium/policies/managed/novrin-quiet.json" /usr/share/novrin/chromium/policies/managed/novrin-quiet.json
# R19 (docs/NOVRIN-BROWSER.md): intrusive-ad blocking, the Privacy Sandbox ad features and prompt
# off, and Chromium's own DNS-over-HTTPS off so lookups go through Shield's Quad9-over-TLS resolver.
# Managed: none of these can be recommended (no can_be_recommended in their definitions).
put "${RUNTIME}/browser/chromium/policies/managed/novrin-privacy.json" /usr/share/novrin/chromium/policies/managed/novrin-privacy.json
# R20: Chrome's entry is "Novrin Browser"; the login step takes back the per-person Chromium copy
# that earlier releases wrote under that name (people who updated from an older release still have it).
put "${RUNTIME}/icons/Novrin/scalable/apps/org.novrin.browser.svg" /usr/share/icons/hicolor/scalable/apps/org.novrin.browser.svg
put_exec "${RUNTIME}/libexec/novrin-browser-launcher" /usr/libexec/novrin/novrin-browser-launcher
put "${RUNTIME}/systemd/novrin-browser-launcher.service" /usr/lib/systemd/user/novrin-browser-launcher.service
systemctl --global enable novrin-browser-launcher.service
# --- R20 Brave: a second browser, preinstalled (Dele, R20) ------------------------------------
# Brave from Brave's own signed RPM repository, the file Brave publishes at
# https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo written out here: HTTPS, gpgcheck on, so a wrong repository or key fails the build. Nothing already in the
# image may change, and the repository file goes again after the install: Brave updates arrive with
# the image. Brave is an extra choice only: the default browser, the dock and the web-app launchers
# are not touched, and the mimeapps lists must be byte-for-byte the same after the install.
cat > /etc/yum.repos.d/brave-browser.repo <<'EOF_REPO'
[brave-browser]
name=Brave Browser
baseurl=https://brave-browser-rpm-release.s3.brave.com/$basearch
enabled=1
gpgcheck=1
gpgkey=https://brave-browser-rpm-release.s3.brave.com/brave-core.asc
EOF_REPO
brave_mime_state() {
    local f
    for f in /etc/xdg/kde-mimeapps.list /etc/xdg/mimeapps.list /usr/share/applications/mimeapps.list; do
        if [[ -e "${f}" ]]; then sha256sum "${f}"; else echo "absent ${f}"; fi
    done
}
brave_mime_state > /tmp/brave-mime-before
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/brave-rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/brave-nevra-before
BRAVE_EXCLUDE="$(grep -vxF brave-browser /tmp/brave-rpms-before | paste -sd,)"
# Brave installs under /opt/brave.com, which on an image system is /var/opt: the install gets a
# real /opt, Brave then moves to /usr/lib/brave.com and /opt is put back as it was.
BRAVE_OPT_LINK=""
if [[ -L /opt ]]; then BRAVE_OPT_LINK="$(readlink /opt)"; rm /opt; mkdir /opt; fi
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${BRAVE_EXCLUDE}" brave-browser
[[ -d /opt/brave.com ]] || { echo "brave-browser did not install under /opt/brave.com" >&2; exit 1; }
mv /opt/brave.com /usr/lib/brave.com
rmdir /opt || { echo "something besides Brave installed under /opt" >&2; ls -la /opt >&2; exit 1; }
if [[ -n "${BRAVE_OPT_LINK}" ]]; then ln -s "${BRAVE_OPT_LINK}" /opt; else mkdir /opt; fi
# The package's links (/usr/bin/brave-browser and the like) and the paths in its entries
# (brave-browser.desktop) follow it to /usr/lib/brave.com.
while IFS= read -r path; do
    if [[ -L "${path}" ]]; then
        target="$(readlink "${path}")"
        if [[ "${target}" == /opt/brave.com/* ]]; then ln -sfn "/usr/lib/brave.com/${target#/opt/brave.com/}" "${path}"; fi
    elif [[ "${path}" != /opt/* && -f "${path}" ]] && grep -qIF /opt/brave.com "${path}"; then
        sed -i 's#/opt/brave\.com/#/usr/lib/brave.com/#g' "${path}"
    fi
done < <({ rpm -ql brave-browser; find /usr/bin /etc/alternatives -maxdepth 1 -lname '/opt/brave.com/*'; } | sort -u)
# Anything else that still names /opt/brave.com finds Brave through /var/opt at boot.
printf '%s\n' 'd /var/opt 0755 root root -' 'L /var/opt/brave.com - - - - /usr/lib/brave.com' \
    | install -D -m 0644 /dev/stdin /usr/lib/tmpfiles.d/novrin-brave.conf
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/brave-nevra-after
comm -23 /tmp/brave-nevra-before /tmp/brave-nevra-after > /tmp/brave-nevra-lost
if [[ -s /tmp/brave-nevra-lost ]]; then
    echo "installing Brave changed packages that were already in the image:" >&2
    cat /tmp/brave-nevra-lost >&2
    exit 1
fi
brave_mime_state > /tmp/brave-mime-after
if ! diff /tmp/brave-mime-before /tmp/brave-mime-after >&2; then
    echo "installing Brave changed the default applications (diff above)" >&2
    exit 1
fi
# The repository goes, with anything the package adds to bring it back (Chromium's Linux packages
# can carry a daily job that re-adds their repository).
rm -f /etc/yum.repos.d/brave-browser*.repo /etc/cron.daily/brave-browser
rm -rf /tmp/brave-rpms-* /tmp/brave-nevra-* /tmp/brave-mime-* /run/dnf
BRAVE_NEVRA="$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH} (%{LICENSE})\n' brave-browser)"
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/brave.txt <<EOF_NOTE
Brave, from Brave's RPM repository (https://brave-browser-rpm-release.s3.brave.com), unmodified:
${BRAVE_NEVRA}
EOF_NOTE
# Brave reads Chromium-format policies from /etc/brave/policies (brave-core app/brave_main_delegate.cc).
# Managed: Rewards, Wallet, Brave VPN, Leo (AI chat), Brave News and Tor off; Brave's own
# DNS-over-HTTPS off so lookups go through Shield's Quad9-over-TLS resolver. Shields keep their
# defaults (ads and trackers blocked). ECHO is force-installed: the same CRX and id as the Novrin
# browser's (pack-echo.py), from an update manifest naming the CRX by its path outside the Flatpak
# sandbox; its novrin-echo: links open without a prompt from its own origin only.
require_file "${RUNTIME}/browser/brave/policies/managed/novrin-brave.json"
if novrin_has_echo; then
sed "s/@ECHO_ID@/${ECHO_ID}/g" "${RUNTIME}/browser/brave/policies/managed/novrin-brave.json" \
    | install -D -m 0644 /dev/stdin /etc/brave/policies/managed/novrin-brave.json
sed 's#file:///app/chromium/policies/novrin/#file:///usr/share/novrin/chromium/#' /usr/share/novrin/chromium/echo/update.xml \
    | install -D -m 0644 /dev/stdin /usr/share/novrin/brave/echo/update.xml
fi  # novrin_has_echo
# Server: the same policies without ECHO's two (its forcelist entry and its novrin-echo: links).
novrin_has_echo || python3 -I -c 'import json, sys; p = json.load(open(sys.argv[1], encoding="utf-8")); [p.pop(k) for k in ("ExtensionInstallForcelist", "AutoLaunchProtocolsFromOrigins")]; print(json.dumps(p, indent=2))' \
    "${RUNTIME}/browser/brave/policies/managed/novrin-brave.json" | install -D -m 0644 /dev/stdin /etc/brave/policies/managed/novrin-brave.json
# Vertical tabs on for each new profile: no policy sets them, so Brave's own preference
# (brave.tabs.vertical_tabs_enabled, brave-core browser/ui/tabs/brave_tab_prefs.cc) goes in the
# initial_preferences file next to the binary, merged into one the package may already ship.
require_file "${RUNTIME}/browser/brave/initial_preferences"
python3 -I - "${RUNTIME}/browser/brave/initial_preferences" /usr/lib/brave.com/brave <<'PY'
import json, pathlib, sys
ours = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
d = pathlib.Path(sys.argv[2])
shipped = next((d / n for n in ("initial_preferences", "master_preferences") if (d / n).is_file()), None)
prefs = json.loads(shipped.read_text(encoding="utf-8")) if shipped else {}
def merge(base, add):
    for k, v in add.items():
        if isinstance(v, dict) and isinstance(base.get(k), dict):
            merge(base[k], v)
        else:
            base[k] = v
merge(prefs, ours)
(d / "initial_preferences").write_text(json.dumps(prefs, indent=2) + "\n", encoding="utf-8")
PY
chmod 0644 /usr/lib/brave.com/brave/initial_preferences
# --- end R20 Brave ----------------------------------------------------------------------------
# Windows programs (.exe, .msi) open by double-click through Bottles (Wine) in its Flatpak sandbox.
# Bottles comes from Flathub on first start like the browser; novrin-run-exe asks once per program.
if novrin_has_desktop_apps; then
put "${RUNTIME}/flatpak/novrin-bottles.preinstall" /usr/share/flatpak/preinstall.d/novrin-bottles.preinstall
fi  # novrin_has_desktop_apps
# An office suite, so documents, spreadsheets and slides open by double-click (first boot, Flathub).
put "${RUNTIME}/flatpak/novrin-office.preinstall" /usr/share/flatpak/preinstall.d/novrin-office.preinstall
# Dates, numbers and currency follow British conventions unless the user chooses otherwise.
printf '[Formats]\nLANG=en_GB.UTF-8\n' > "${PROFILE}/plasma-localerc"
if novrin_has_desktop_apps; then
put_exec "${RUNTIME}/bin/novrin-run-exe" /usr/bin/novrin-run-exe
put "${RUNTIME}/applications/org.novrin.windows-app.desktop" /usr/share/applications/org.novrin.windows-app.desktop
fi  # novrin_has_desktop_apps
put "${RUNTIME}/kde-mimeapps.list" /etc/xdg/kde-mimeapps.list
# Server: no Bottles, so no Windows-program handler: its five .exe/.msi lines go from each section.
novrin_has_desktop_apps || [[ "$(sed -i -e '/^[^=]*=org\.novrin\.windows-app\.desktop;\?$/{w /dev/stdout' -e 'd}' /etc/xdg/kde-mimeapps.list | wc -l)" -eq 10 ]] \
    || { echo "Server edition: kde-mimeapps.list's ten Windows-program lines not found" >&2; exit 1; }
# Server: no ECHO, so no novrin-echo: handler (one line in Default Applications, one in Added Associations).
novrin_has_echo || [[ "$(sed -i -e '/^x-scheme-handler\/novrin-echo=/{w /dev/stdout' -e 'd}' /etc/xdg/kde-mimeapps.list | wc -l)" -eq 2 ]] \
    || { echo "Server edition: kde-mimeapps.list's two novrin-echo lines not found" >&2; exit 1; }
# Server: no VLC or Elisa, so their video and audio lines go (each type once per section); those types stay unset.
novrin_has_desktop_apps || [[ "$(sed -i -E -e '/^(video\/[^=]*=org\.videolan\.VLC|audio\/[^=]*=org\.kde\.elisa)\.desktop;?$/{w /dev/stdout' -e 'd}' /etc/xdg/kde-mimeapps.list | wc -l)" -eq 50 ]] \
    || { echo "Server edition: kde-mimeapps.list's 24 VLC and 26 Elisa lines not found" >&2; exit 1; }
# First start: the app store arrives from Flathub a few minutes after login. Until then its dock
# icon would be blank; this stand-in shows the icon and says "still installing".
# Flatpak's exports come earlier in XDG_DATA_DIRS (its environment generator), so the real
# entries replace these as soon as they are installed.
test -x /usr/lib/systemd/user-environment-generators/60-flatpak \
    || { echo "flatpak environment generator missing: stand-ins would not be replaced" >&2; exit 1; }
put "${RUNTIME}/applications/first-boot/io.github.kolunmi.Bazaar.desktop" /usr/share/applications/io.github.kolunmi.Bazaar.desktop
# Fingerprint sign-in (login, lock screen, sudo) once a finger is enrolled in Settings > Users.
authselect enable-feature with-fingerprint
authselect apply-changes

# --- Everyday tools (PROJECT_STATE item 10) ------------------------------------------
# rename_app FILE NAME: the app's menu name becomes NAME in every language. Only the main entry
# changes; the app's actions keep their names, and its command follows the package.
rename_app() {
    [[ -f "$1" ]] || { echo "cannot rename $1: not installed" >&2; exit 1; }
    [[ "$2" != *[/\&\\]* ]] || { echo "rename_app: '$2' has a character sed would treat specially" >&2; exit 1; }
    sed -i -e "/^\[Desktop Entry\]\$/,/^\[/{/^Name\[/d;s/^Name=.*/Name=$2/}" "$1"
}
# Task Manager: System Monitor under its familiar name, in the dock (layouts), and on
# Ctrl+Shift+Esc as well as Meta+Esc. The shortcut is the entry's own default, which Plasma
# reads for every user, existing ones included.
SYSMON=/usr/share/applications/org.kde.plasma-systemmonitor.desktop
rename_app "${SYSMON}" "Task Manager"
sed -i -e '/^\[Desktop Entry\]$/,/^\[/s/^X-KDE-Shortcuts=.*/X-KDE-Shortcuts=Meta+Esc,Ctrl+Shift+Esc/' "${SYSMON}"
# The shortcut daemon reads its own copy in /usr/share/kglobalaccel (a hard link in the parent,
# which sed -i breaks). Point it at the edited entry, as the image already does for Konsole.
ln -sf "${SYSMON}" /usr/share/kglobalaccel/org.kde.plasma-systemmonitor.desktop
# Screenshots (Dele, 6 Dec): Print takes the whole screen, Meta+Shift+S draws a box (as on
# Windows), Meta+Print the current window (Spectacle's own default).
SPECTACLE=/usr/share/applications/org.kde.spectacle.desktop
grep -q '^\[Desktop Action RectangularRegionScreenShot\]$' "${SPECTACLE}" \
    || { echo "Spectacle has no region action to give Meta+Shift+S" >&2; exit 1; }
sed -i -e '/^\[Desktop Action RectangularRegionScreenShot\]$/,/^\[/s/^X-KDE-Shortcuts=.*/X-KDE-Shortcuts=Meta+Shift+Print,Meta+Shift+S/' "${SPECTACLE}"
ln -sf "${SPECTACLE}" /usr/share/kglobalaccel/org.kde.spectacle.desktop
printf '[General]\nlaunchAction=TakeFullscreenScreenshot\n' > "${PROFILE}/spectaclerc"
# Dates and times on the login screen and in the system follow British English; a machine whose
# owner chose another language keeps it (/etc changes made on the machine win over the image).
printf 'LANG=en_GB.UTF-8\n' > /etc/locale.conf
# Claude Code – Novrin: Konsole on the Novrin source, continuing the last conversation.
put_exec "${RUNTIME}/bin/novrin-claude-code" /usr/bin/novrin-claude-code
put "${RUNTIME}/applications/novrin-claude-code.desktop" /usr/share/applications/novrin-claude-code.desktop
# This release only: the launcher falls back to the source folder's name before the rename (compat/).
put "${RUNTIME}/compat/claude-code-old-source" /usr/share/novrin/compat/claude-code-old-source
# Containers made before the rename are kept, not set up again (compat/).
put "${RUNTIME}/compat/distrobox-old-prefix" /usr/share/novrin/compat/distrobox-old-prefix
# Claude Code itself (FIXES P3): Anthropic's stable native build, checked against its manifest's
# SHA-256 before it is installed; /usr/bin/claude prefers a self-updating copy in the home folder.
/ctx/fetch-claude-code.sh /usr/lib/novrin/claude-code
put_exec "${RUNTIME}/bin/claude" /usr/bin/claude
# GitHub Copilot: GitHub's Copilot CLI in Konsole, installed with Homebrew on first use if the
# person agrees ("brew install copilot-cli", GitHub's route for Linux).
put_exec "${RUNTIME}/bin/novrin-github-copilot" /usr/bin/novrin-github-copilot
put "${RUNTIME}/applications/org.novrin.github-copilot.desktop" /usr/share/applications/org.novrin.github-copilot.desktop
# VS Code with GitHub Copilot: Flathub's VS Code on first start like the browser (closed source,
# so never in the image); novrin-vscode adds the Copilot extensions the first time it opens it.
if novrin_has_desktop_apps; then
put "${RUNTIME}/flatpak/novrin-vscode.preinstall" /usr/share/flatpak/preinstall.d/novrin-vscode.preinstall
put_exec "${RUNTIME}/bin/novrin-vscode" /usr/bin/novrin-vscode
put "${RUNTIME}/applications/org.novrin.vscode.desktop" /usr/share/applications/org.novrin.vscode.desktop
fi  # novrin_has_desktop_apps
# Media players from Flathub on first start: VLC opens video, Elisa music (kde-mimeapps.list).
if novrin_has_desktop_apps; then
put "${RUNTIME}/flatpak/novrin-media.preinstall" /usr/share/flatpak/preinstall.d/novrin-media.preinstall
fi  # novrin_has_desktop_apps
# Phone link: KDE Connect (in Aurora) is "Novrin Link". Aurora's default zone already opens
# 1025-65535, which covers KDE Connect's 1714-1764; firewalld's kdeconnect service is added so
# the zone names it, and stays open if those wide ranges are ever closed.
rename_app /usr/share/applications/org.kde.kdeconnect.app.desktop "Novrin Link"
FW_ZONE="$(firewall-offline-cmd --get-default-zone)"
firewall-offline-cmd --zone="${FW_ZONE}" --add-service=kdeconnect
# --- R15 Novrin Shield (network): firewall zones, encrypted DNS, USB protection, hardening ---------
# Two Novrin zones: novrin-home (the default; as open as the FedoraWorkstation zone it replaces, so
# existing installs keep what they rely on: SSH, ports 1025-65535 TCP and UDP, KDE Connect, mDNS,
# DHCPv6) and novrin-public (DHCPv6 only, everything else dropped). "novrin-shield-net firewall mode home|public" switches the default
# zone and the zone of the active wired, Wi-Fi and mobile connections; a NetworkManager dispatcher
# puts open Wi-Fi networks in novrin-public (default on). Waydroid's bridge and Tailscale stay in
# the trusted zone in either mode: Fedora's waydroid-net.sh binds waydroid0 there when it starts,
# and the permanent bindings keep both there should that ever be missed.
# The zones, novrin-shield-net, the dispatcher and its polkit files come from the novrin-shield
# RPM (Plan 4); the default zone is set once it is installed (Novrin VPN and Novrin Shield below).
# Changes run as root through pkexec; active local administrators need no password to strengthen
# protection and their password to weaken it, for the listed commands of
# /usr/libexec/novrin-shield-net only.
if novrin_has_desktop_apps; then
firewall-offline-cmd --zone=trusted --add-interface=waydroid0
fi  # novrin_has_desktop_apps
firewall-offline-cmd --zone=trusted --add-interface=tailscale0
# Encrypted DNS: Quad9 over TLS when the network allows it (opportunistic, so captive portals keep
# working), DNSSEC where the resolver supports it. Domains=~. routes lookups without a more
# specific routing domain to Quad9; a VPN's or Tailscale's own domains keep their own DNS.
put "${RUNTIME}/systemd/novrin-dns.resolved.conf" /usr/lib/systemd/resolved.conf.d/60-novrin-dns.conf
# Kernel hardening; ip_forward is left alone (Waydroid and Tailscale forward).
put "${RUNTIME}/systemd/novrin-hardening.sysctl.conf" /usr/lib/sysctl.d/60-novrin-hardening.conf
# USB protection: Fedora's USBGuard, installed like Waydroid (nothing already in the image may
# change) and never enabled here, so a fresh install cannot lock out its keyboard. "novrin-shield-net
# usb on" writes a policy of the devices plugged in at that moment, then enables it.
# App-by-app outbound control (OpenSnitch) is not offered: Fedora 45 does not package it.
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' usbguard | sort -u > /tmp/rpms-wanted
UG_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${UG_EXCLUDE}" usbguard
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing usbguard changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
UG_NEVRA="$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH} (%{LICENSE})' usbguard)"
rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/usbguard.txt <<EOF_NOTE
USBGuard (${UG_NEVRA}), https://usbguard.github.io, Fedora package, unmodified.
EOF_NOTE
UG_CONF=/etc/usbguard/usbguard-daemon.conf
sed -i -e 's/^ImplicitPolicyTarget=.*/ImplicitPolicyTarget=block/' \
       -e 's/^PresentDevicePolicy=.*/PresentDevicePolicy=apply-policy/' "${UG_CONF}"
systemctl disable usbguard.service
# Blocked USB devices in Shield and a notification offering "Allow" (novrin-usb-notify, a user
# unit): members of wheel may list USB devices and watch their events without root, through
# usbguard's IPC access control file (usbguard-daemon.conf(5), IPC ACCESS CONTROL), and change
# nothing; allowing one stays "pkexec novrin-shield-net usb allow <id>" with the password.
# IPCAllowedGroups stays empty: a group listed there gets full IPC access (allow-device,
# set-parameter), which would step around that password.
sed -i -e 's|^IPCAllowedGroups=.*|IPCAllowedGroups=|' \
       -e 's|^IPCAccessControlFiles=.*|IPCAccessControlFiles=/etc/usbguard/IPCAccessControl.d/|' "${UG_CONF}"
grep -q '^IPCAccessControlFiles=' "${UG_CONF}" || echo 'IPCAccessControlFiles=/etc/usbguard/IPCAccessControl.d/' >> "${UG_CONF}"
install -D -m 0600 "${RUNTIME}/usbguard/IPCAccessControl-wheel" /etc/usbguard/IPCAccessControl.d/:wheel
# novrin-usb-notify and its user unit come from the novrin-shield RPM, whose user preset enables it.
{ grep -qx 'DNSOverTLS=opportunistic' /usr/lib/systemd/resolved.conf.d/60-novrin-dns.conf \
    && grep -qx 'Domains=~.' /usr/lib/systemd/resolved.conf.d/60-novrin-dns.conf \
    && grep -qx 'DNSSEC=allow-downgrade' /usr/lib/systemd/resolved.conf.d/60-novrin-dns.conf \
    && grep -q '^DNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net ' /usr/lib/systemd/resolved.conf.d/60-novrin-dns.conf; } \
    || { echo "encrypted DNS drop-in wrong" >&2; exit 1; }
for line in 'kernel.kptr_restrict = 2' 'kernel.kexec_load_disabled = 1' 'net.ipv4.conf.all.rp_filter = 2'; do
    grep -qx "${line}" /usr/lib/sysctl.d/60-novrin-hardening.conf || { echo "hardening lacks ${line}" >&2; exit 1; }
done
! grep -qE '^[[:space:]]*[^#[:space:]].*ip_forward' /usr/lib/sysctl.d/60-novrin-hardening.conf \
    || { echo "hardening must not touch ip_forward" >&2; exit 1; }
[[ -x /usr/bin/usbguard ]] || { echo "usbguard missing" >&2; exit 1; }
{ grep -qx 'ImplicitPolicyTarget=block' "${UG_CONF}" && grep -qx 'PresentDevicePolicy=apply-policy' "${UG_CONF}"; } \
    || { echo "usbguard policy settings wrong" >&2; exit 1; }
[[ "$(systemctl is-enabled usbguard.service 2>/dev/null)" != enabled ]] \
    || { echo "usbguard.service must not be enabled in the image" >&2; exit 1; }
{ ! grep -qE '^IPCAllowedGroups=.*[^[:space:]]' "${UG_CONF}" \
    && grep -qx 'IPCAccessControlFiles=/etc/usbguard/IPCAccessControl.d/' "${UG_CONF}" \
    && [[ "$(cat /etc/usbguard/IPCAccessControl.d/:wheel)" == Devices=list,listen ]] \
    && [[ "$(stat -c %a /etc/usbguard/IPCAccessControl.d/:wheel)" == 600 ]]; } \
    || { echo "usbguard IPC access wrong: wheel may only list and listen to devices" >&2; exit 1; }
# --- end R15 Novrin Shield (network) ---------------------------------------------------------------
# --- R18 resources: battery care, memory, storage -----------------------------------------------
# Battery care: "novrin-power charge-limit 50-100" writes charge_control_end_threshold through
# /usr/libexec/novrin-power-helper (pkexec, polkit action org.novrin.power.manage: no password for
# the active session; the helper writes only a number from 50 to 100). novrin-charge-limit.service
# re-applies the saved limit (/etc/novrin/power/charge-limit) at boot; without a battery threshold
# it does nothing. Power profiles stay with tuned-ppd, which already follows AC and battery
# (battery_detection=true in Fedora's /etc/tuned/ppd.conf); no second daemon.
put_exec "${RUNTIME}/bin/novrin-power" /usr/bin/novrin-power
put_exec "${RUNTIME}/libexec/novrin-power-helper" /usr/libexec/novrin-power-helper
put "${RUNTIME}/polkit/org.novrin.power.policy" /usr/share/polkit-1/actions/org.novrin.power.policy
put "${RUNTIME}/systemd/novrin-charge-limit.service" /usr/lib/systemd/system/novrin-charge-limit.service
systemctl enable novrin-charge-limit.service
# Memory: Fedora's zram swap and systemd-oomd stay as they are; swappiness and page-cluster are
# tuned for swap that lives in RAM (reasons in the file). fstrim.timer is on by Fedora's preset.
put "${RUNTIME}/systemd/novrin-memory.sysctl.conf" /usr/lib/sysctl.d/61-novrin-memory.conf
# R28: systemd-oomd steps in before the desktop freezes: 50% pressure for the user's apps
# (Fedora's default is 80%), 10 s instead of 20 s, and a kill when zram is 90% full. zram itself
# compresses with zstd. Reasons in each file.
put "${RUNTIME}/systemd/novrin-oomd.conf" /usr/lib/systemd/oomd.conf.d/60-novrin.conf
put "${RUNTIME}/systemd/novrin-oomd-user-slice.conf" /usr/lib/systemd/user/slice.d/60-novrin-oomd.conf
put "${RUNTIME}/systemd/novrin-oomd-root-slice.conf" "/usr/lib/systemd/system/-.slice.d/60-novrin-oomd.conf"
put "${RUNTIME}/systemd/novrin-zram.conf" /usr/lib/systemd/zram-generator.conf.d/60-novrin.conf
# R29: the desktop stays responsive under memory pressure. MGLRU keeps the last second's working set
# (the kernel kills instead of thrashing); uresourced reserves 1G for the desktop's session.slice
# (MemoryLow on it and every ancestor). No per-app MemoryHigh ceilings: under R28's oomd (50% for
# 10 s on every user slice) the reclaim stall a ceiling causes would get that whole app killed.
# Reasons in each file.
put "${RUNTIME}/systemd/novrin-mglru.tmpfiles.conf" /usr/lib/tmpfiles.d/novrin-mglru.conf
test -s /etc/uresourced.conf || { echo "Fedora's /etc/uresourced.conf is missing: R29's MemoryLow would have no owner" >&2; exit 1; }
require_file "${RUNTIME}/systemd/novrin-uresourced.conf"
python3 /ctx/merge-ini.py /etc/uresourced.conf "${RUNTIME}/systemd/novrin-uresourced.conf"

# --- Step B: Aurora branding no longer default -----------------------------------
rm -rf /usr/share/plasma/look-and-feel/dev.getaurora.aurora.desktop \
       /usr/share/plasma/look-and-feel/dev.getaurora.auroralight.desktop \
       /usr/share/wallpapers/aurora-wallpaper-* \
       /usr/share/wallpapers/Aurora \
       /usr/share/backgrounds/aurora \
       /usr/share/pixmaps/aurora-banner.svg
# Only the six Novrin themes are offered. Breeze itself stays: Plasma falls back to it for the
# lock screen and for anything a theme does not provide. Its dark and twilight Global Themes and
# the stock colour schemes are removed so the theme pickers list Novrin only.
rm -rf /usr/share/plasma/look-and-feel/org.kde.breezedark.desktop \
       /usr/share/plasma/look-and-feel/org.kde.breezetwilight.desktop
# (The stock colour schemes are removed at the end, after every package that ships some.)

# Server: Aurora's Sunshine (game streaming host, its own RPM; nothing requires it) is removed.
novrin_has_desktop_apps || ! rpm -q Sunshine > /dev/null || rpm -e Sunshine
# Server: the Emoji Selector (plasma-desktop, kept) is hidden from the menu.
novrin_has_desktop_apps || sed -i -e '/^NoDisplay=/d' -e 's/^\[Desktop Entry\]$/[Desktop Entry]\nNoDisplay=true/' /usr/share/applications/org.kde.plasma.emojier.desktop
novrin_has_desktop_apps || grep -qx 'NoDisplay=true' /usr/share/applications/org.kde.plasma.emojier.desktop || { echo "could not hide the Emoji Selector" >&2; exit 1; }
# Aurora's own links (community, documentation, offline guide) are hidden from the menu;
# the system update entry stays, with a neutral description.
for app in dev.getaurora.discussions dev.getaurora.documentation dev.getaurora.offline-docs; do
    f="/usr/share/applications/${app}.desktop"
    if [[ -f "${f}" ]]; then
        sed -i -e '/^NoDisplay=/d' -e 's/^\[Desktop Entry\]$/[Desktop Entry]\nNoDisplay=true/' "${f}"
        grep -qx 'NoDisplay=true' "${f}" || { echo "could not hide ${f}" >&2; exit 1; }
    fi
done
# Aurora's terminal greeting (its name, links and tips) is not shown in Novrin.
rm -f /etc/profile.d/ublue-motd.sh
if [[ -f /usr/share/applications/dev.getaurora.system-update.desktop ]]; then
    sed -i 's/^Comment=.*/Comment=Update the system, Flatpaks and Homebrew./' \
        /usr/share/applications/dev.getaurora.system-update.desktop
fi

# --- Look and feel v1 (desktop-layout-references-v1; Signature after image 05) -------
# Typeface: Inter (SIL OFL) from the Fedora repositories.
dnf -y install --setopt=install_weak_deps=False rsms-inter-fonts
fc-cache -f >/dev/null
# (no early-exit grep in a pipe: with pipefail, SIGPIPE would fail the check)
FONT_FAMILIES="$(fc-list : family | tr ',' '\n')"
grep -x 'Inter' <<< "${FONT_FAMILIES}" >/dev/null || { echo "Inter font missing after install" >&2; exit 1; }

# Boot menu theme (FIXES L9): the validated theme from the artwork tree, plus its fonts made
# here with grub2-mkfont (Inter, and Liberation Mono for the edit screen). A root oneshot at
# boot copies it into /boot/grub2 (see libexec/novrin-grub-theme). Fonts keep Latin, general
# punctuation and arrows only, so they stay small; the checks below read the fonts back.
GRUB_THEME=/usr/share/novrin/grub/themes/novrin
command -v grub2-mkfont >/dev/null || { echo "grub2-mkfont missing: review L9" >&2; exit 1; }
for f in theme.txt background.png logo.png; do put "${ART}/grub/novrin/${f}" "${GRUB_THEME}/${f}"; done
for box in select menu; do
    for part in nw n ne w c e sw s se; do put "${ART}/grub/novrin/${box}_${part}.png" "${GRUB_THEME}/${box}_${part}.png"; done
done
GRUB_RANGE=0x20-0x7E,0xA0-0x17F,0x2010-0x206F,0x2190-0x21FF
INTER_DIR=/usr/share/fonts/rsms-inter-fonts
MONO_TTF=/usr/share/fonts/liberation-mono-fonts/LiberationMono-Regular.ttf
grub2-mkfont -n 'Inter Medium' -s 24 -r "${GRUB_RANGE}" -o "${GRUB_THEME}/inter-medium-24.pf2" "${INTER_DIR}/Inter-Medium.ttf" 2>/dev/null
grub2-mkfont -s 18 -r "${GRUB_RANGE}" -o "${GRUB_THEME}/inter-regular-18.pf2" "${INTER_DIR}/Inter-Regular.ttf" 2>/dev/null
grub2-mkfont -s 16 -r "${GRUB_RANGE}" -o "${GRUB_THEME}/inter-regular-16.pf2" "${INTER_DIR}/Inter-Regular.ttf" 2>/dev/null
grub2-mkfont -s 18 -r "${GRUB_RANGE}" -o "${GRUB_THEME}/mono-18.pf2" "${MONO_TTF}" 2>/dev/null
python3 - "${GRUB_THEME}" <<'PY'
import os, re, struct, sys
d = sys.argv[1]
want = {"inter-medium-24.pf2": "Inter Medium Regular 24", "inter-regular-18.pf2": "Inter Regular 18",
        "inter-regular-16.pf2": "Inter Regular 16", "mono-18.pf2": "Liberation Mono Regular 18"}
for name, font in want.items():
    data = open(os.path.join(d, name), "rb").read()
    pos, sections = 0, {}
    while pos + 8 <= len(data):
        tag, length = data[pos:pos + 4], struct.unpack(">I", data[pos + 4:pos + 8])[0]
        if tag == b"DATA":
            break
        sections[tag] = data[pos + 8:pos + 8 + length]
        pos += 8 + length
    if sections.get(b"FILE") != b"PFF2" or sections.get(b"NAME", b"").rstrip(b"\0").decode() != font:
        sys.exit(f"GRUB font {name}: expected a PFF2 font named {font!r}")
    chix = sections.get(b"CHIX", b"")
    codes = {struct.unpack(">I", chix[i:i + 4])[0] for i in range(0, len(chix), 9)}
    if not {0x41, 0x61, 0xB7, 0x2191, 0x2193} <= codes:
        sys.exit(f"GRUB font {name}: letters, the middle dot or the arrows missing")
theme = open(os.path.join(d, "theme.txt"), encoding="utf-8").read()
used = set(re.findall(r'(?:font|terminal-font)\s*[:=]\s*"([^"]+)"', theme))
if not used or used - set(want.values()):
    sys.exit(f"theme.txt uses fonts that are not made here: {sorted(used - set(want.values()))}")
PY
put_exec "${RUNTIME}/libexec/novrin-grub-theme" /usr/libexec/novrin/novrin-grub-theme
put "${RUNTIME}/systemd/novrin-grub-theme.service" /usr/lib/systemd/system/novrin-grub-theme.service
systemctl enable novrin-grub-theme.service
systemctl is-enabled novrin-grub-theme.service >/dev/null || { echo "novrin-grub-theme.service not enabled" >&2; exit 1; }

# Rounded window corners: KDE-Rounded-Corners (GPL-3.0), built from a pinned release
# commit against this image's own KWin, so it always matches. Build tools are removed again.
RC_URL=https://github.com/matinlotfali/KDE-Rounded-Corners
RC_TAG=v0.11.0
RC_COMMIT=66d7ce91a4f26062bba91bc7274ba85b6211391f
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
KWIN_EVR="$(rpm -q --qf '%{VERSION}-%{RELEASE}' kwin)"
# Every package already in the image is excluded, so the build tools can only be added,
# never upgrade what is there (dnf then picks matching -devel versions from the archive).
RC_TOOLS=(git cmake gcc-c++ extra-cmake-modules kwin-devel kf6-kconfigwidgets-devel
          kf6-ki18n-devel kf6-kcmutils-devel libepoxy-devel libxcb-devel qt6-qtbase-private-devel
          libdrm-devel)
printf '%s\n' "${RC_TOOLS[@]}" | sort -u > /tmp/rpms-wanted
RC_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${RC_EXCLUDE}" \
    git cmake gcc-c++ extra-cmake-modules "kwin-devel-${KWIN_EVR}" kf6-kconfigwidgets-devel \
    kf6-ki18n-devel kf6-kcmutils-devel libepoxy-devel libxcb-devel qt6-qtbase-private-devel \
    libdrm-devel
[[ "$(rpm -q --qf '%{VERSION}-%{RELEASE}' kwin)" == "${KWIN_EVR}" ]] || {
    echo "installing the build tools changed KWin; refusing to continue" >&2; exit 1; }
git clone --quiet --depth 1 --branch "${RC_TAG}" "${RC_URL}" /tmp/rounded-corners
[[ "$(git -C /tmp/rounded-corners rev-parse HEAD)" == "${RC_COMMIT}" ]] || {
    echo "rounded-corners: ${RC_TAG} is not the reviewed commit ${RC_COMMIT}" >&2; exit 1; }
cmake -S /tmp/rounded-corners -B /tmp/rounded-corners/build -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_BUILD_TYPE=Release
cmake --build /tmp/rounded-corners/build -j "$(nproc)"
cmake --install /tmp/rounded-corners/build
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-after
comm -13 /tmp/rpms-before /tmp/rpms-after > /tmp/rpms-added
if [[ -s /tmp/rpms-added ]]; then
    xargs -a /tmp/rpms-added dnf -y remove --noautoremove
fi
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
if ! cmp -s /tmp/nevra-before /tmp/nevra-after; then
    echo "package set differs from before the rounded-corners build:" >&2
    diff /tmp/nevra-before /tmp/nevra-after >&2 || true
    exit 1
fi
rm -rf /tmp/rounded-corners /tmp/rpms-* /tmp/nevra-* /run/dnf
[[ -n "$(find /usr/lib64/qt6/plugins -name 'kwin4_effect_shapecorners.so')" ]] \
    || { echo "rounded-corners effect not installed" >&2; exit 1; }
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/kde-rounded-corners.txt <<EOF_NOTE
KDE-Rounded-Corners ${RC_TAG} (${RC_COMMIT}), GPL-3.0, ${RC_URL}
EOF_NOTE

# Novrin application style (D14, D27): Kvantum draws the Qt widgets using two original Novrin
# themes generated from design/components/application-style (tools/make-kvantum-themes.py).
# Kvantum is the Fedora package (GPL-3.0-or-later). The stock themes in kvantum-data are not
# shipped (D20): only the Novrin themes remain. Dawn uses the "kvantum" style (theme Novrin);
# Dusk names NovrinDark in full (novrin-quick sync-style); every look sets widgetStyle=kvantum
# explicitly, and <Theme>Dark aliases below keep kvantum-dark from ever missing a theme.
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' kvantum kvantum-data | sort -u > /tmp/rpms-wanted
KV_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${KV_EXCLUDE}" kvantum
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing kvantum changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
KV_NEVRA="$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' kvantum)"
rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
# R22: a PDF viewer (Okular) and an image viewer (Gwenview), Fedora's KDE packages; PDFs and
# pictures open in them (kde-mimeapps.list). Nothing already in the image may change.
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' okular gwenview | sort -u > /tmp/rpms-wanted
VIEWER_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${VIEWER_EXCLUDE}" okular gwenview
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing okular and gwenview changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
find /usr/share/Kvantum -mindepth 1 -maxdepth 1 -exec rm -rf {} +
# Every Novrin application-style theme: Novrin (Dawn/Dusk) and one light/dark pair per accent family.
KV_ALIASES=()
KV_THEMES=(Novrin NovrinDark NovrinCoast NovrinCoastDark NovrinEmber NovrinEmberDark
           NovrinGraphite NovrinGraphiteDark NovrinSage NovrinSageDark)
for theme in "${KV_THEMES[@]}"; do
    put "${RUNTIME}/kvantum/${theme}/${theme}.kvconfig" "/usr/share/Kvantum/${theme}/${theme}.kvconfig"
    put "${RUNTIME}/kvantum/${theme}/${theme}.svg" "/usr/share/Kvantum/${theme}/${theme}.svg"
done
put "${RUNTIME}/kvantum/kvantum.kvconfig" /etc/xdg/Kvantum/kvantum.kvconfig
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/kvantum.txt <<EOF_NOTE
Kvantum (${KV_NEVRA}), GPL-3.0-or-later, https://github.com/tsujan/Kvantum, Fedora package, unmodified.
The stock themes of kvantum-data are removed. The Novrin and NovrinDark themes are original
Novrin work generated by desktop/shell/runtime/tools/make-kvantum-themes.py.
EOF_NOTE
[[ -e /usr/lib64/qt6/plugins/styles/libkvantum.so ]] || { echo "Kvantum style plugin missing" >&2; exit 1; }
# --- R5-styles: Novrin's own application, Plasma and pointer styles --------------------------
# Original Novrin work, all generated in desktop/shell/runtime/tools. The looks choose them.
# Application styles (make-kvantum-themes.py): Mac and Eleven shapes, each Dawn and Dusk.
KV_THEMES+=(NovrinMacDawn NovrinMacDusk NovrinElevenDawn NovrinElevenDusk)
for theme in NovrinMacDawn NovrinMacDusk NovrinElevenDawn NovrinElevenDusk; do
    put "${RUNTIME}/kvantum/${theme}/${theme}.kvconfig" "/usr/share/Kvantum/${theme}/${theme}.kvconfig"
    put "${RUNTIME}/kvantum/${theme}/${theme}.svg" "/usr/share/Kvantum/${theme}/${theme}.svg"
done
# Novrin Glass application styles (R39-2): one dark theme per glass colour style; novrin-quick
# writes theme=NovrinGlass<Style>. The alias loop below gives each its <Theme>Dark twin.
GLASS_KV_THEMES=(NovrinGlassNavy NovrinGlassViolet NovrinGlassEmerald NovrinGlassEmber)
KV_THEMES+=("${GLASS_KV_THEMES[@]}")
for theme in "${GLASS_KV_THEMES[@]}"; do
    put "${RUNTIME}/kvantum/${theme}/${theme}.kvconfig" "/usr/share/Kvantum/${theme}/${theme}.kvconfig"
    put "${RUNTIME}/kvantum/${theme}/${theme}.svg" "/usr/share/Kvantum/${theme}/${theme}.svg"
done
# Novrin Lucent application styles (Release A): a real light and dark pair, so the alias loop
# below skips NovrinLucentDark (it is a folder already).
LUCENT_KV_THEMES=(NovrinLucent NovrinLucentDark)
KV_THEMES+=("${LUCENT_KV_THEMES[@]}")
for theme in "${LUCENT_KV_THEMES[@]}"; do
    put "${RUNTIME}/kvantum/${theme}/${theme}.kvconfig" "/usr/share/Kvantum/${theme}/${theme}.kvconfig"
    put "${RUNTIME}/kvantum/${theme}/${theme}.svg" "/usr/share/Kvantum/${theme}/${theme}.svg"
done
# <Theme>Dark aliases (R7-1): kvantum-dark looks for "<theme>Dark" and, when it is missing, draws
# Kvantum's plain default (white, unstyled menus). So every theme whose name doesn't end in Dark
# and has no real dark twin gets one: a folder whose <name>.kvconfig and <name>.svg are links
# (Kvantum reads <folder>/<name>.*, so a link to the folder would not do). A Dawn theme's alias
# points at its Dusk counterpart, any other theme's alias at the theme itself.
for theme in "${KV_THEMES[@]}"; do
    [[ "${theme}" == *Dark ]] && continue
    alias_name="${theme}Dark"
    [[ -d "/usr/share/Kvantum/${alias_name}" ]] && continue
    target="${theme}"
    [[ "${theme}" == *Dawn ]] && target="${theme%Dawn}Dusk"
    for ext in kvconfig svg; do
        [[ -s "/usr/share/Kvantum/${target}/${target}.${ext}" ]] || { echo "no ${target}.${ext} for the ${alias_name} alias" >&2; exit 1; }
    done
    mkdir -p "/usr/share/Kvantum/${alias_name}"
    for ext in kvconfig svg; do
        ln -s "../${target}/${target}.${ext}" "/usr/share/Kvantum/${alias_name}/${alias_name}.${ext}"
    done
    KV_ALIASES+=("${alias_name}:${target}")
done
KV_THEMES+=("${KV_ALIASES[@]%%:*}")
# Plasma styles (make-plasma-theme.py): novrin-mac, novrin-eleven, novrin-glass (R39-2) and
# novrin-lucent (Release A) beside novrin.
for style in novrin-mac novrin-eleven novrin-glass novrin-lucent; do
    while IFS= read -r -d '' src; do
        put "${src}" "/usr/share/plasma/desktoptheme/${style}/${src#"${RUNTIME}/desktoptheme/${style}/"}"
    done < <(find "${RUNTIME}/desktoptheme/${style}" -type f -print0)
done
# Pointer styles (make-cursors.py): the committed SVG cursors are what Plasma 6 draws
# (cursors_scalable); the aliases are made as links here (the sources hold no links); the
# Xcursor files for XWayland and older programs are rendered from the same SVGs by the same
# tool with rsvg-convert (Fedora's librsvg2-tools, installed so that nothing else changes).
CURSOR_THEMES=(NovrinCursors NovrinCursorsDark NovrinMacCursors NovrinElevenCursors)
if ! command -v rsvg-convert >/dev/null; then
    rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
    rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
    printf '%s\n' librsvg2-tools | sort -u > /tmp/rpms-wanted
    RSVG_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
    dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${RSVG_EXCLUDE}" librsvg2-tools
    rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
    comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
    if [[ -s /tmp/nevra-lost ]]; then
        echo "installing librsvg2-tools changed packages that were already in the image:" >&2
        cat /tmp/nevra-lost >&2
        exit 1
    fi
    rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
fi
require_file "${RUNTIME}/tools/make-cursors.py"
require_file "${RUNTIME}/cursors/aliases.list"
for theme in "${CURSOR_THEMES[@]}"; do
    dest="/usr/share/icons/${theme}"
    rm -rf "${dest}"
    while IFS= read -r -d '' src; do
        put "${src}" "${dest}/${src#"${RUNTIME}/cursors/${theme}/"}"
    done < <(find "${RUNTIME}/cursors/${theme}" -type f -print0)
    while read -r alias target; do
        ln -s "${target}" "${dest}/cursors_scalable/${alias}"
    done < "${RUNTIME}/cursors/aliases.list"
    python3 "${RUNTIME}/tools/make-cursors.py" --xcursor "${dest}"
done
for theme in NovrinMacDawn NovrinMacDusk NovrinElevenDawn NovrinElevenDusk; do
    { test -s "/usr/share/Kvantum/${theme}/${theme}.svg" && test -s "/usr/share/Kvantum/${theme}/${theme}.kvconfig"; } \
        || { echo "Kvantum theme ${theme} incomplete" >&2; exit 1; }
done
for style in novrin-mac novrin-eleven novrin-glass novrin-lucent; do
    for f in metadata.json plasmarc widgets/panel-background.svg dialogs/background.svg widgets/tooltip.svg \
             widgets/background.svg widgets/tasks.svg solid/widgets/panel-background.svg \
             solid/dialogs/background.svg translucent/widgets/panel-background.svg translucent/dialogs/background.svg; do
        test -s "/usr/share/plasma/desktoptheme/${style}/${f}" || { echo "Plasma style ${style} missing ${f}" >&2; exit 1; }
    done
    grep -q "\"Id\": \"${style}\"" "/usr/share/plasma/desktoptheme/${style}/metadata.json" \
        || { echo "Plasma style ${style} has the wrong id" >&2; exit 1; }
done
for theme in "${CURSOR_THEMES[@]}"; do
    grep -q '^Name=Novrin' "/usr/share/icons/${theme}/index.theme" || { echo "cursor theme ${theme} unnamed" >&2; exit 1; }
    while read -r alias _; do
        printf '%s\n' "${alias}"
    done < "${RUNTIME}/cursors/aliases.list" > /tmp/cursor-names
    find "${RUNTIME}/cursors/${theme}/cursors_scalable" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' >> /tmp/cursor-names
    [[ "$(wc -l < /tmp/cursor-names)" -eq 115 ]] || { echo "cursor theme ${theme} does not have 115 names" >&2; exit 1; }
    while read -r name; do
        [[ -s "/usr/share/icons/${theme}/cursors/${name}" && -s "/usr/share/icons/${theme}/cursors_scalable/${name}/metadata.json" ]] \
            || { echo "cursor theme ${theme} missing ${name}" >&2; exit 1; }
    done < /tmp/cursor-names
    rm -f /tmp/cursor-names
    [[ "$(head -c 4 "/usr/share/icons/${theme}/cursors/default")" == Xcur ]] \
        || { echo "cursor theme ${theme}: default is not an Xcursor file" >&2; exit 1; }
done
# --- end R5-styles ----------------------------------------------------------------------------
if novrin_has_desktop_apps; then
# Waydroid: Android apps on the desktop. Fedora's package (GPL-3.0-only), installed so that
# nothing already in the image changes. The Android system is not in the image: Waydroid
# downloads it (waydroid init, about 1 GB) when the person sets it up. Fedora's preset enables
# waydroid-container.service. (E15: ECHO no longer runs here; it is the native app below.)
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' waydroid | sort -u > /tmp/rpms-wanted
WD_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${WD_EXCLUDE}" waydroid
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing waydroid changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
WD_NEVRA="$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' waydroid)"
rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/waydroid.txt <<EOF_NOTE
Waydroid (${WD_NEVRA}), GPL-3.0-only, https://github.com/waydroid/waydroid, Fedora package, unmodified.
The Android system images are not part of Novrin: Waydroid downloads them when the person
sets Waydroid up (waydroid init).
EOF_NOTE
put "${RUNTIME}/systemd/novrin-waydroid.tmpfiles.conf" /usr/lib/tmpfiles.d/novrin-waydroid.conf
fi  # novrin_has_desktop_apps
# R7-8: room for every app that watches files (KDE warned at 90 % of 256 instances on the Chuwi).
put "${RUNTIME}/systemd/novrin-inotify.sysctl.conf" /usr/lib/sysctl.d/60-novrin-inotify.conf
if novrin_has_desktop_apps; then
[[ -x /usr/bin/waydroid ]] || { echo "waydroid missing" >&2; exit 1; }
[[ -e /usr/lib/systemd/system/waydroid-container.service ]] \
    || { echo "waydroid-container.service missing" >&2; exit 1; }
fi  # novrin_has_desktop_apps
# R37: NordVPN (R8-9) and Surfshark are gone; Novrin VPN 2.0 connects to the person's own Novrin
# Server over WireGuard. Neither may come back in the image.
# --- R20: Google Chrome, the Novrin browser (docs/NOVRIN-BROWSER.md; the user chose Chrome for
# Google-account sync of bookmarks and passwords, which only Chrome has) --------------------------
# Google's own signed RPM (google-chrome-stable) from Google's dnf repository, installed with
# gpgcheck on, the key fetched over HTTPS by dnf, nothing already in the image may change,
# and the repository file goes again (Chrome updates with the image). /etc/default/google-chrome is
# written first: the package's own script adds Google's repository only when that file is missing
# or says repo_add_once="true". Chrome installs under /opt, a link to /var/opt on an image system,
# so it moves to /usr/lib/google and /opt/google/chrome is linked back at boot
# (the app folder only, so anything else Google puts in /var/opt/google is never replaced).
printf '%s\n' 'repo_add_once="false"' 'repo_reenable_on_distupgrade="false"' > /etc/default/google-chrome
cat > /etc/yum.repos.d/google-chrome.repo <<'EOF_REPO'
[google-chrome]
name=Google Chrome
baseurl=https://dl.google.com/linux/chrome/rpm/stable/x86_64
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://dl.google.com/linux/linux_signing_key.pub
EOF_REPO
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
CHROME_EXCLUDE="$(rpm -qa --qf '%{NAME}\n' | sort -u | grep -vxF google-chrome-stable | paste -sd,)"
OPT_LINK=""
if [[ -L /opt ]]; then OPT_LINK="$(readlink /opt)"; rm /opt; mkdir /opt; fi
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${CHROME_EXCLUDE}" google-chrome-stable
[[ -x /opt/google/chrome/chrome ]] || { echo "Chrome did not install under /opt/google/chrome" >&2; exit 1; }
mkdir -p /usr/lib/google
mv /opt/google/chrome /usr/lib/google/chrome
rmdir /opt/google /opt || { echo "something besides Chrome installed under /opt" >&2; ls -laR /opt >&2; exit 1; }
if [[ -n "${OPT_LINK}" ]]; then ln -s "${OPT_LINK}" /opt; else mkdir /opt; fi
ln -sfn /usr/lib/google/chrome/google-chrome /usr/bin/google-chrome-stable
sed -i 's#/opt/google/chrome#/usr/lib/google/chrome#g' /usr/share/applications/google-chrome*.desktop /usr/share/applications/com.google.Chrome.desktop
# Any other link or text file the package or /etc/alternatives has that names /opt/google/chrome
# follows it too (the same walk as Brave's).
while IFS= read -r path; do
    if [[ -L "${path}" ]]; then
        target="$(readlink "${path}")"
        if [[ "${target}" == /opt/google/chrome/* ]]; then ln -sfn "/usr/lib/google/chrome/${target#/opt/google/chrome/}" "${path}"; fi
    elif [[ "${path}" != /opt/* && -f "${path}" ]] && grep -qIF /opt/google/chrome "${path}"; then
        sed -i 's#/opt/google/chrome#/usr/lib/google/chrome#g' "${path}"
    fi
done < <({ rpm -ql google-chrome-stable; find /usr/bin /etc/alternatives -maxdepth 1 -lname '/opt/google/chrome/*'; } | sort -u)
# The repository-adding cron job and the repository itself stay off on every machine.
rm -f /etc/cron.daily/google-chrome /etc/yum.repos.d/google-chrome.repo
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing Chrome changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
rm -rf /tmp/nevra-* /run/dnf
printf '%s\n' 'd /var/opt 0755 root root -' 'd /var/opt/google 0755 root root -' 'L /var/opt/google/chrome - - - - /usr/lib/google/chrome' \
    > /usr/lib/tmpfiles.d/novrin-chrome.conf
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/google-chrome.txt <<EOF_NOTE
Google Chrome, from Google's RPM repository (https://dl.google.com/linux/chrome/rpm/stable), unmodified
apart from its folder (/usr/lib/google/chrome): $(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' google-chrome-stable).
Google Chrome Terms of Service: https://www.google.com/chrome/terms/
EOF_NOTE
# "Novrin Browser" in the menu, the dock and Home: Chrome's own entries, renamed, with Novrin's tile.
# R21: Chrome's windows belong to com.google.Chrome.desktop, not google-chrome.desktop: Chrome
# reports the class google-chrome, and the base image's KWin rule "chrome-fix" (kde-settings
# kwinrulesrc, asserted below) makes KWin give such windows the desktop file com.google.Chrome,
# which Plasma's task manager matches by name first. So com.google.Chrome.desktop is the browser's
# entry (the web default, Home, and through preferred://browser the dock), shown in Start, and
# google-chrome.desktop is hidden; both are named and drawn alike, so either reads "Novrin Browser".
for entry in google-chrome com.google.Chrome; do
    rename_app "/usr/share/applications/${entry}.desktop" "Novrin Browser"
    sed -i -e '/^\[Desktop Entry\]$/,/^\[/{s/^Icon=.*/Icon=org.novrin.browser/}' "/usr/share/applications/${entry}.desktop"
done
sed -i -e '/^\[Desktop Entry\]$/,/^\[/{/^NoDisplay=/d}' /usr/share/applications/com.google.Chrome.desktop
sed -i -e '/^\[Desktop Entry\]$/,/^\[/{/^NoDisplay=/d;s/^Icon=.*/&\nNoDisplay=true/}' /usr/share/applications/google-chrome.desktop
# Novrin's policies for Chrome: the same files Chromium reads (above), with the folder as the host
# sees it (/usr/share/novrin/chromium, not the sandbox's /app/chromium/policies/novrin). ECHO's
# update manifest names its CRX by path too, so Chrome gets its own copy pointing at the host path.
CHROME_POLICIES=/etc/opt/chrome/policies
SANDBOX_NOVRIN=file:///app/chromium/policies/novrin/
for f in managed/novrin-quiet.json managed/novrin-privacy.json managed/novrin-echo.json recommended/novrin.json; do
    install -d "${CHROME_POLICIES}/${f%/*}"
    sed -e "s#${SANDBOX_NOVRIN}#file:///usr/share/novrin/chromium/#g" -e 's#/echo/update\.xml"#/echo/update-chrome.xml"#' \
        "/usr/share/novrin/chromium/policies/${f}" > "${CHROME_POLICIES}/${f}"
done
if novrin_has_echo; then
sed "s#${SANDBOX_NOVRIN}#file:///usr/share/novrin/chromium/#g" /usr/share/novrin/chromium/echo/update.xml \
    > /usr/share/novrin/chromium/echo/update-chrome.xml
fi  # novrin_has_echo
# R29: Memory Saver on (Chrome only, so not in the shared Chromium tree): background tabs give their
# memory back. HighEfficiencyModeEnabled is Chrome's policy for it (Chrome Enterprise policy list).
put "${RUNTIME}/browser/chrome/policies/managed/novrin-memory.json" "${CHROME_POLICIES}/managed/novrin-memory.json"
# --- R16: Novrin VPN (novrin-vpn, kill switch, open Wi-Fi) -------------------------------------
# R37: Novrin VPN 2.0, a WireGuard client for the person's own Novrin Server (NetworkManager
# WireGuard profiles). A root helper loads an
# nftables table (inet novrin_killswitch) that drops what does not leave through a tunnel, and a
# boot unit puts it back before the network starts. A dispatcher connects the chosen VPN when an
# open Wi-Fi network comes up. Changes run through pkexec (polkit action org.novrin.vpn.manage).
# All of it comes from the novrin-vpn RPM, whose system preset enables the boot unit (installed and
# checked after ClamAV, below).
# R24-1: settings the rename left under the old /etc name (the open Wi-Fi VPN choice, the kill switch flag,
# Shield's open Wi-Fi switch) move to /etc/novrin at boot, before the kill switch unit decides
# whether to run. A rename part: remove it when compat/README says.
put_exec "${RUNTIME}/compat/novrin-etc-rename" /usr/libexec/novrin-etc-rename
put "${RUNTIME}/compat/novrin-etc-rename.service" /usr/lib/systemd/system/novrin-etc-rename.service
systemctl enable novrin-etc-rename.service
[[ -x /usr/libexec/novrin-etc-rename ]] || { echo "novrin-etc-rename missing" >&2; exit 1; }
grep -qx 'Before=novrin-vpn-killswitch.service network-pre.target' /usr/lib/systemd/system/novrin-etc-rename.service \
    || { echo "novrin-etc-rename.service must run before the kill switch" >&2; exit 1; }
systemctl is-enabled novrin-etc-rename.service >/dev/null || { echo "novrin-etc-rename.service not enabled" >&2; exit 1; }
# --- end R16 Novrin VPN --------------------------------------------------------------------------
# --- R15: Novrin Shield antivirus (ClamAV) ----------------------------------------------------
# Fedora's ClamAV: clamav (clamscan, clamdscan), clamav-freshclam (freshclam; Fedora renamed
# clamav-update to it in 2023 and it still provides that name) and clamd. Installed like Waydroid:
# nothing already in the image may change. No signatures are baked in: clamav-data is excluded
# (clamav-freshclam satisfies data(clamav) with an empty set) and freshclam downloads them into
# /var/lib/clamav after boot and then daily (clamav-freshclam-once.timer, plus a boot run).
# clamd stays off: scans use clamscan unless someone starts clamd@scan.
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' clamav clamav-freshclam clamd | sort -u > /tmp/rpms-wanted
CLAM_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${CLAM_EXCLUDE:+${CLAM_EXCLUDE},}clamav-data" \
    clamav clamav-freshclam clamd
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing ClamAV changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
CLAM_NEVRA="$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH} (%{LICENSE})\n' clamav clamav-freshclam clamd)"
rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/clamav.txt <<EOF_NOTE
ClamAV, Fedora packages, unmodified; virus signatures are downloaded by freshclam, not shipped:
${CLAM_NEVRA}
EOF_NOTE
# /var/lib/clamav's tmpfiles line and the timer's boot run (a drop-in with [Timer] only, so this
# enable does not depend on it) come from the novrin-shield RPM.
systemctl enable clamav-freshclam-once.timer
# One updater only: the timer, not freshclam's resident daemon.
systemctl disable clamav-freshclam.service
# The Shield backend, its weekly quick scan (on for everyone, through the RPM's user preset) and
# real-time protection for Downloads (off until "novrin-shield realtime on") come from the
# novrin-shield RPM.
# --- Plan 4: Novrin VPN and Novrin Shield, from their own releases (apps.lock) -------------------
# Each app is an RPM built and released from its own repository (novrin-vpn, novrin-shield). The
# pinned release asset is downloaded, its SHA-256 checked against apps.lock (tools/bump-app.sh
# moves a pin), and both are installed in one transaction that may add nothing else: every
# dependency (ClamAV and usbguard above, firewalld, NetworkManager, nftables, Plasma) is already in
# the image. Their %post scriptlets apply the RPMs' presets (the kill switch boot unit, the weekly
# scan and the USB notifier for everyone).
APPS_LOCK=/ctx/apps.lock
require_file "${APPS_LOCK}"
APPS=()
APP_RPMS=()
declare -A APP_VERSION=()
mkdir -p /tmp/novrin-apps
while read -r name version url sum; do
    [[ -z "${name}" || "${name}" == \#* ]] && continue
    curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "/tmp/novrin-apps/${name}.rpm" "${url}"
    [[ "$(sha256_of "/tmp/novrin-apps/${name}.rpm")" == "${sum}" ]] \
        || { echo "${name}: the downloaded RPM does not match its SHA-256 in apps.lock" >&2; exit 1; }
    APPS+=("${name}")
    APP_RPMS+=("/tmp/novrin-apps/${name}.rpm")
    APP_VERSION["${name}"]="${version}"
done < "${APPS_LOCK}"
[[ " ${APPS[*]} " == *" novrin-vpn "* && " ${APPS[*]} " == *" novrin-shield "* && " ${APPS[*]} " == *" novrin-memory-guard "* ]] \
    || { echo "apps.lock must pin novrin-vpn, novrin-shield and novrin-memory-guard" >&2; exit 1; }
# novrin-shield requires /usr/bin/notify-send (libnotify), also used by Novrin Updates below; the
# app install may add nothing, so libnotify goes in first.
rpm -q libnotify >/dev/null || dnf -y install --setopt=install_weak_deps=False libnotify
# R37: Novrin VPN 2.0 shows a profile as a QR code for the phone app (qrencode, from Fedora).
rpm -q qrencode >/dev/null || dnf -y install --setopt=install_weak_deps=False qrencode
# Every requirement of both RPMs must already be provided by the image (rpmlib() features and
# scriptlet shells aside, and what the two RPMs provide themselves, such as config(NAME)), so a
# missing one is named here rather than as an unexplained extra package. The first field is the
# name: a version operator after it is dropped.
rpm -qp --provides "${APP_RPMS[@]}" | awk '{ print $1 }' | sort -u > /tmp/rpms-apps-provides
for name in "${APPS[@]}"; do
    while read -r req _; do
        [[ -z "${req}" || "${req}" == rpmlib\(* || "${req}" == /bin/sh || "${req}" == /usr/bin/sh ]] && continue
        grep -qxF -- "${req}" /tmp/rpms-apps-provides && continue
        rpm -q --whatprovides "${req}" >/dev/null 2>&1 \
            || { echo "${name} needs ${req}, which is not in the image at this point" >&2; exit 1; }
    done < <(rpm -qp --requires "/tmp/novrin-apps/${name}.rpm")
done
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' "${APPS[@]}" | sort -u > /tmp/rpms-wanted
dnf -y install --setopt=install_weak_deps=False "${APP_RPMS[@]}"
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-after
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
if ! diff <(comm -13 /tmp/rpms-before /tmp/rpms-after) /tmp/rpms-wanted >&2; then
    echo "installing the Novrin apps added packages besides them (diff above): their dependencies must already be in the image" >&2
    exit 1
fi
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing the Novrin apps changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
rm -rf /tmp/novrin-apps /tmp/rpms-* /tmp/nevra-* /run/dnf
# Each package is at its pinned version and owns every path its repository's
# packaging/files-expected.txt lists (copied to apps/<name>.files-expected), with that mode or link,
# and every file of its widget (this replaced comparing the widget with a source tree here).
for name in "${APPS[@]}"; do
    [[ "$(rpm -q --qf '%{VERSION}' "${name}")" == "${APP_VERSION[${name}]}" ]] \
        || { echo "${name} is not at the version apps.lock pins (${APP_VERSION[${name}]})" >&2; exit 1; }
    require_file "/ctx/apps/${name}.files-expected"
    while read -r mode path _ target; do
        [[ "$(rpm -qf --qf '%{NAME}' "${path}")" == "${name}" ]] || { echo "${path} is not owned by ${name}" >&2; exit 1; }
        if [[ "${mode}" == link ]]; then
            [[ -L "${path}" && "$(readlink "${path}")" == "${target}" ]] || { echo "${path} is not a link to ${target}" >&2; exit 1; }
        else
            [[ -f "${path}" && ! -L "${path}" && "$(stat -c %04a "${path}")" == "${mode}" ]] \
                || { echo "${path} is not a ${mode} file" >&2; exit 1; }
        fi
    done < "/ctx/apps/${name}.files-expected"
    # The widget's id: org.novrin.<name without novrin- and without hyphens> (memory-guard: memoryguard).
    widget_id="${name#novrin-}"
    widget="/usr/share/plasma/plasmoids/org.novrin.${widget_id//-/}"
    test -s "${widget}/metadata.json" || { echo "${name}'s widget ${widget} is missing" >&2; exit 1; }
    while IFS= read -r -d '' f; do
        [[ "$(rpm -qf --qf '%{NAME}' "${f}")" == "${name}" ]] || { echo "${f} is not ${name}'s" >&2; exit 1; }
    done < <(find "${widget}" -type f -print0)
done
# OS steps that need the RPMs' files: the default zone is Shield's novrin-home.
firewall-offline-cmd --set-default-zone=novrin-home
# Checks for the Shield (network) pieces.
firewall-offline-cmd --check-config
[[ "$(firewall-offline-cmd --get-default-zone)" == novrin-home ]] || { echo "novrin-home is not the default zone" >&2; exit 1; }
for svc in dhcpv6-client ssh mdns kdeconnect; do
    firewall-offline-cmd --zone=novrin-home --query-service="${svc}" >/dev/null \
        || { echo "novrin-home does not allow ${svc}" >&2; exit 1; }
done
for port in 1025-65535/tcp 1025-65535/udp; do
    firewall-offline-cmd --zone=novrin-home --query-port="${port}" >/dev/null \
        || { echo "novrin-home does not open ${port} (FedoraWorkstation did)" >&2; exit 1; }
done
[[ -z "$(firewall-offline-cmd --zone=novrin-public --list-ports)" ]] \
    || { echo "novrin-public opens ports" >&2; exit 1; }
[[ "$(firewall-offline-cmd --zone=novrin-public --list-services)" == dhcpv6-client ]] \
    || { echo "novrin-public allows more than dhcpv6-client" >&2; exit 1; }
[[ "$(firewall-offline-cmd --zone=novrin-public --get-target)" == DROP ]] || { echo "novrin-public does not drop" >&2; exit 1; }
for ifc in waydroid0 tailscale0; do
    novrin_has_desktop_apps || [[ "${ifc}" != waydroid0 ]] || continue  # Server: no Waydroid, no bridge to trust
    firewall-offline-cmd --zone=trusted --query-interface="${ifc}" >/dev/null \
        || { echo "${ifc} is not in the trusted zone" >&2; exit 1; }
done
[[ -x /usr/libexec/novrin-shield-net && "$(readlink /usr/bin/novrin-shield-net)" == /usr/libexec/novrin-shield-net ]] \
    || { echo "novrin-shield-net missing" >&2; exit 1; }
[[ -x /usr/lib/NetworkManager/dispatcher.d/60-novrin-open-wifi ]] || { echo "open Wi-Fi dispatcher missing" >&2; exit 1; }
grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/novrin-shield-net</annotate>' \
    /usr/share/polkit-1/actions/org.novrin.shield-net.policy || { echo "shield-net polkit action missing" >&2; exit 1; }
grep -q '"org.novrin.shield-net.manage"' /usr/share/polkit-1/rules.d/49-novrin-shield-net.rules \
    || { echo "shield-net polkit rule missing" >&2; exit 1; }
[[ -x /usr/libexec/novrin/novrin-usb-notify ]] || { echo "novrin-usb-notify missing" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-usb-notify.service \
    || { echo "USB blocked notifications not enabled" >&2; exit 1; }
[[ -x /usr/bin/novrin-vpn ]] || { echo "novrin-vpn missing" >&2; exit 1; }
[[ -x /usr/libexec/novrin-vpn-killswitch ]] || { echo "VPN kill switch helper missing" >&2; exit 1; }
[[ -x /usr/lib/NetworkManager/dispatcher.d/61-novrin-vpn-untrusted ]] || { echo "open Wi-Fi VPN dispatcher missing" >&2; exit 1; }
grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/novrin-vpn-killswitch</annotate>' \
    /usr/share/polkit-1/actions/org.novrin.vpn.policy || { echo "VPN polkit action missing" >&2; exit 1; }
grep -q '"org.novrin.vpn.manage"' /usr/share/polkit-1/rules.d/49-novrin-vpn.rules \
    || { echo "VPN polkit rule missing" >&2; exit 1; }
grep -qx 'ExecStart=/usr/libexec/novrin-vpn-killswitch restore' /usr/lib/systemd/system/novrin-vpn-killswitch.service \
    || { echo "VPN kill switch unit wrong" >&2; exit 1; }
systemctl is-enabled novrin-vpn-killswitch.service >/dev/null || { echo "novrin-vpn-killswitch.service not enabled" >&2; exit 1; }
[[ -x /usr/sbin/nft ]] || { echo "nft missing (the VPN kill switch needs it)" >&2; exit 1; }
# --- end Plan 4 -------------------------------------------------------------------------------------
if novrin_has_echo; then
# --- ECHO native, phase 1 (E5, docs/echo-native/ARCHITECTURE.md) ----------------------
# The engine: llama.cpp's llama-server (MIT) built from a pinned release tag, CPU only. Every
# x86-64 CPU variant is built and the best one for the computer is picked at run time (AVX2 on
# the Chuwi). No web UI, no HTTPS, no OpenMP: nothing the build would download or that the
# image would have to keep. Build tools are removed again and the package set must be unchanged.
LLAMA_URL=https://github.com/ggml-org/llama.cpp
LLAMA_TAG=b13032
LLAMA_COMMIT=845648f8a0a74c018feeb2209df046b16cb7522a
LLAMA_DIR=/usr/libexec/novrin/echo-llama
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' git cmake gcc gcc-c++ make | sort -u > /tmp/rpms-wanted
LLAMA_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${LLAMA_EXCLUDE}" git cmake gcc gcc-c++ make
git clone --quiet --depth 1 --branch "${LLAMA_TAG}" "${LLAMA_URL}" /tmp/llama.cpp
[[ "$(git -C /tmp/llama.cpp rev-parse HEAD)" == "${LLAMA_COMMIT}" ]] || {
    echo "llama.cpp: ${LLAMA_TAG} is not the reviewed commit ${LLAMA_COMMIT}" >&2; exit 1; }
grep -q 'LLM_ARCH_GEMMA4, *"gemma4"' /tmp/llama.cpp/src/llama-arch.cpp \
    || { echo "llama.cpp ${LLAMA_TAG} cannot load Gemma 4, ECHO's default model" >&2; exit 1; }
LLAMA_START="$(date +%s)"
cmake -S /tmp/llama.cpp -B /tmp/llama.cpp/build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
    -DGGML_NATIVE=OFF -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON -DGGML_OPENMP=OFF -DGGML_CCACHE=OFF \
    -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=ON -DLLAMA_BUILD_APP=OFF \
    -DLLAMA_BUILD_UI=OFF -DLLAMA_USE_PREBUILT_UI=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_CONNECT=OFF \
    -DCMAKE_INSTALL_RPATH="\$ORIGIN" -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON
cmake --build /tmp/llama.cpp/build -j "$(nproc)" --target llama-server
echo "llama.cpp ${LLAMA_TAG} built in $(( $(date +%s) - LLAMA_START )) s on $(nproc) CPUs"
install -d -m 0755 "${LLAMA_DIR}"
install -m 0755 /tmp/llama.cpp/build/bin/llama-server "${LLAMA_DIR}/llama-server"
find /tmp/llama.cpp/build/bin -maxdepth 1 -name 'lib*.so*' -exec cp -a -t "${LLAMA_DIR}" {} +
ln -sfn echo-llama/llama-server /usr/libexec/novrin/echo-llama-server
install -D -m 0644 /tmp/llama.cpp/LICENSE /usr/share/licenses/novrin/llama.cpp-LICENSE
# whisper.cpp (MIT) for ECHO's voice (E16), built in the same build-tool window so the package-set
# check below covers both. Same ggml build flags as llama.cpp; only whisper-cli is built.
WHISPER_URL=https://github.com/ggml-org/whisper.cpp
WHISPER_TAG=v1.9.6
WHISPER_COMMIT=96ec4d9823e9d0211944172da35f9f29134af990
WHISPER_DIR=/usr/libexec/novrin/echo-whisper
git clone --quiet --depth 1 --branch "${WHISPER_TAG}" "${WHISPER_URL}" /tmp/whisper.cpp
[[ "$(git -C /tmp/whisper.cpp rev-parse HEAD)" == "${WHISPER_COMMIT}" ]] || {
    echo "whisper.cpp: ${WHISPER_TAG} is not the reviewed commit ${WHISPER_COMMIT}" >&2; exit 1; }
WHISPER_START="$(date +%s)"
cmake -S /tmp/whisper.cpp -B /tmp/whisper.cpp/build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
    -DGGML_NATIVE=OFF -DGGML_BACKEND_DL=ON -DGGML_CPU_ALL_VARIANTS=ON -DGGML_OPENMP=OFF -DGGML_CCACHE=OFF \
    -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON -DWHISPER_BUILD_SERVER=OFF \
    -DWHISPER_SDL2=OFF -DWHISPER_CURL=OFF \
    -DCMAKE_INSTALL_RPATH="\$ORIGIN" -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON
cmake --build /tmp/whisper.cpp/build -j "$(nproc)" --target whisper-cli
echo "whisper.cpp ${WHISPER_TAG} built in $(( $(date +%s) - WHISPER_START )) s on $(nproc) CPUs"
install -d -m 0755 "${WHISPER_DIR}"
install -m 0755 /tmp/whisper.cpp/build/bin/whisper-cli "${WHISPER_DIR}/whisper-cli"
find /tmp/whisper.cpp/build/bin -maxdepth 1 -name 'lib*.so*' -exec cp -a -t "${WHISPER_DIR}" {} +
ln -sfn echo-whisper/whisper-cli /usr/libexec/novrin/echo-whisper-cli
install -D -m 0644 /tmp/whisper.cpp/LICENSE /usr/share/licenses/novrin/whisper.cpp-LICENSE
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-after
comm -13 /tmp/rpms-before /tmp/rpms-after > /tmp/rpms-added
if [[ -s /tmp/rpms-added ]]; then
    xargs -a /tmp/rpms-added dnf -y remove --noautoremove
fi
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
if ! cmp -s /tmp/nevra-before /tmp/nevra-after; then
    echo "package set differs from before the llama.cpp and whisper.cpp builds:" >&2
    diff /tmp/nevra-before /tmp/nevra-after >&2 || true
    exit 1
fi
rm -rf /tmp/llama.cpp /tmp/whisper.cpp /tmp/rpms-* /tmp/nevra-* /run/dnf
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/llama.cpp.txt <<EOF_NOTE
llama.cpp ${LLAMA_TAG} (${LLAMA_COMMIT}), MIT, ${LLAMA_URL}: llama-server and its libraries,
built from source for ECHO, CPU only. Licence text: llama.cpp-LICENSE. No model is included.
EOF_NOTE
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/whisper.cpp.txt <<EOF_NOTE
whisper.cpp ${WHISPER_TAG} (${WHISPER_COMMIT}), MIT, ${WHISPER_URL}: whisper-cli and its libraries,
built from source for ECHO's voice, CPU only. Licence text: whisper.cpp-LICENSE. No model is included;
the speech model (ggml-base.bin) is downloaded on demand.
EOF_NOTE
# The engine runs once the build tools are gone: every library resolves, every CPU variant
# that matters is present (x64 baseline, AVX2, AVX-VNNI, AVX-512), and it knows its flags.
if ldd "${LLAMA_DIR}/llama-server" "${LLAMA_DIR}"/lib*.so | grep -q 'not found'; then
    echo "echo-llama-server is missing a library once the build tools are removed" >&2; exit 1
fi
for variant in x64 haswell alderlake icelake zen4; do
    [[ -f "${LLAMA_DIR}/libggml-cpu-${variant}.so" ]] || { echo "llama.cpp CPU variant ${variant} missing" >&2; exit 1; }
done
/usr/libexec/novrin/echo-llama-server --version 2>&1 | grep -q "${LLAMA_COMMIT:0:7}" \
    || { echo "echo-llama-server does not run or is not ${LLAMA_TAG}" >&2; exit 1; }
LLAMA_HELP="$(/usr/libexec/novrin/echo-llama-server --help 2>&1)"
for flag in --api-key-file --no-webui --offline --host --port; do
    grep -q -- "${flag}" <<< "${LLAMA_HELP}" || { echo "echo-llama-server lacks ${flag}: ECHO relies on it" >&2; exit 1; }
done
if ldd "${WHISPER_DIR}/whisper-cli" "${WHISPER_DIR}"/lib*.so | grep -q 'not found'; then
    echo "echo-whisper-cli is missing a library once the build tools are removed" >&2; exit 1
fi
/usr/libexec/novrin/echo-whisper-cli --version 2>&1 | grep -q "${WHISPER_TAG#v}" \
    || { echo "echo-whisper-cli does not run or is not ${WHISPER_TAG}" >&2; exit 1; }
for tool in pw-record spd-say; do
    command -v "${tool}" >/dev/null || { echo "${tool} missing: ECHO's voice needs it" >&2; exit 1; }
done
# The app: Python core and Kirigami window. PySide6 (LGPL-3.0), cryptography (Apache-2.0 or
# BSD-3-Clause, AES-GCM sealing for chats and memory) and secretstorage (BSD-3-Clause, the key in
# KWallet) are Fedora's, added only if the parent lacks them and only so that nothing already in
# the image changes.
ECHO_PY_RPMS=()
for p in python3-pyside6 python3-cryptography python3-secretstorage; do
    rpm -q "${p}" >/dev/null || ECHO_PY_RPMS+=("${p}")
done
if [[ ${#ECHO_PY_RPMS[@]} -gt 0 ]]; then
    rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
    rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
    printf '%s\n' "${ECHO_PY_RPMS[@]}" | sort -u > /tmp/rpms-wanted
    PYSIDE_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
    dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${PYSIDE_EXCLUDE}" "${ECHO_PY_RPMS[@]}"
    rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
    comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
    if [[ -s /tmp/nevra-lost ]]; then
        echo "installing ECHO's Python packages changed packages that were already in the image:" >&2
        cat /tmp/nevra-lost >&2
        exit 1
    fi
    rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
fi
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/pyside6.txt <<EOF_NOTE
PySide6 ($(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' python3-pyside6)), LGPL-3.0-only, Fedora package, unmodified. Used by ECHO's window.
EOF_NOTE
install -D -m 0644 /dev/stdin /usr/share/licenses/novrin/echo-python.txt <<EOF_NOTE
$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' python3-cryptography), Apache-2.0 OR BSD-3-Clause; $(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' python3-secretstorage), BSD-3-Clause. Fedora packages, unmodified. Used by ECHO to seal chats and memory with a key kept in the wallet.
EOF_NOTE
while IFS= read -r -d '' f; do
    put "${f}" "/usr/lib/novrin/echo/${f#"${RUNTIME}/echo/"}"
done < <(find "${RUNTIME}/echo/echo_core" "${RUNTIME}/echo/echo_ui" -type f \( -name '*.py' -o -name '*.qml' \) -print0)
put "${RUNTIME}/echo/catalogue.json" /usr/share/novrin/echo/catalogue.json
put_exec "${RUNTIME}/bin/novrin-echo-native" /usr/bin/novrin-echo-native
# E24: ECHO's companion on the desktop (layer-shell avatar; off until switched on in Settings).
put_exec "${RUNTIME}/bin/novrin-echo-pet" /usr/bin/novrin-echo-pet
# E19: the helper an ECHO reminder's user timer runs (`--fire TOKEN`, text sealed in routines.db).
put_exec "${RUNTIME}/libexec/novrin-echo-daemon" /usr/libexec/novrin/novrin-echo-daemon
# Release seven: the native ECHO is "the" ECHO, under the id the dock and Home already pin
# (org.novrin.echo.desktop) and, since E15, the only ECHO. Its icon is Dele's
# companion avatar (tools/make-echo-icon.py), and the 16 companion characters are installed for
# the window (Dele's own art from the ECHO app's assets, Dele's go-ahead 6 Dec).
put "${RUNTIME}/applications/org.novrin.echo.desktop" /usr/share/applications/org.novrin.echo.desktop
while IFS= read -r -d '' f; do
    put "${f}" "/usr/share/icons/${f#"${RUNTIME}/echo/icons/"}"
done < <(find "${RUNTIME}/echo/icons/hicolor" -type f -name 'org.novrin.echo.png' -print0)
while IFS= read -r -d '' f; do
    put "${f}" "/usr/share/novrin/echo/companions/${f##*/}"
done < <(find "${RUNTIME}/echo/companions" -maxdepth 1 -type f -name '*.png' -print0)
python3 -I -m compileall -q /usr/lib/novrin/echo
for qml in Main ChatPage MessageBubble LibraryPage FirstRunPage MemoryPage SettingsPage GuardianPage ReviewCard CameraPanel \
           PetAvatar PetLayer PetFloating; do
    test -s "/usr/lib/novrin/echo/echo_ui/qml/${qml}.qml" || { echo "ECHO window file ${qml}.qml missing" >&2; exit 1; }
done
for module in org/kde/kirigami org/kde/desktop; do
    test -d "/usr/lib64/qt6/qml/${module}" || { echo "QML module ${module} missing: the ECHO window needs it" >&2; exit 1; }
done
test -d /usr/lib64/qt6/qml/org/kde/layershell \
    || { echo "QML module org/kde/layershell missing: the ECHO companion (E24) needs it" >&2; exit 1; }
test -x /usr/bin/novrin-echo-pet || { echo "the ECHO companion (novrin-echo-pet) is missing" >&2; exit 1; }
python3 -I -c 'import sys; sys.path.insert(0, "/usr/lib/novrin/echo")
import PySide6.QtQml, PySide6.QtQuickControls2, PySide6.QtWidgets, echo_ui.bridge, secretstorage
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from echo_core import backup, keys, memory, seal, vault
from echo_core import catalogue
c = catalogue.load()
assert c.default == "gemma4-e4b" and c.fallback == "gemma4-e2b", "ECHO default model changed"
assert all(m.licence in catalogue.OPEN_LICENCES or (m.requires_acceptance and m.licence_summary) for m in c.models), "a model that is neither Apache-2.0/MIT nor asks for its licence first"
assert c.speech is not None and c.speech.licence == "MIT", "the speech model is missing or not MIT"' \
    || { echo "ECHO native does not import, or its catalogue is wrong" >&2; exit 1; }
test -x /usr/libexec/novrin/novrin-echo-daemon || { echo "ECHO reminder helper missing" >&2; exit 1; }
python3 -I -c 'import sys; sys.path.insert(0, "/usr/lib/novrin/echo")
from echo_core import routines, briefing, ics' || { echo "ECHO reminder helper does not import" >&2; exit 1; }
# E20: the morning briefing (imported above with its .ics reader) runs as the helper's `--briefing`.
grep -qF -- '--briefing' /usr/libexec/novrin/novrin-echo-daemon \
    || { echo "the ECHO helper has no --briefing" >&2; exit 1; }
grep -qxF 'Exec=novrin-echo-native' /usr/share/applications/org.novrin.echo.desktop \
    || { echo "the ECHO launcher (org.novrin.echo.desktop) does not start novrin-echo-native" >&2; exit 1; }
for size in 16 22 24 32 48 64 128 256 512; do
    test -s "/usr/share/icons/hicolor/${size}x${size}/apps/org.novrin.echo.png" \
        || { echo "ECHO icon ${size}x${size} missing" >&2; exit 1; }
done
[[ "$(find /usr/share/novrin/echo/companions -name '*.png' | wc -l)" -eq 19 ]] \
    || { echo "ECHO companion art incomplete (16 characters and 3 pet sheets expected)" >&2; exit 1; }
test -x /usr/bin/pdftotext \
    || { echo "pdftotext missing (poppler-utils, from the base image): ECHO reads PDF attachments with it" >&2; exit 1; }
fi  # novrin_has_echo
# Novrin Plasma theme (glass top bar, dock, pop-ups, tooltips, desktop widgets) and the
# Novrin Workspaces pill switcher. Both are original Novrin work generated or written in
# desktop/shell/runtime (tools/make-plasma-theme.py, plasmoids/org.novrin.workspaces).
while IFS= read -r -d '' src; do
    put "${src}" "/usr/share/plasma/desktoptheme/novrin/${src#"${RUNTIME}/desktoptheme/novrin/"}"
done < <(find "${RUNTIME}/desktoptheme/novrin" -type f -print0)
install_plasmoid org.novrin.workspaces
# Novrin Control Centre (top bar) and the helper that does its system work.
install_plasmoid org.novrin.controlcentre
put_exec "${RUNTIME}/bin/novrin-quick" /usr/bin/novrin-quick
# Novrin Agent: screen control for Claude (MCP server), off by default, switched on per session
# from the Control Centre with a tray indicator while on. Input uses ydotool, which is not
# installed: input waits for the owner's yes (docs/NOVRIN-AGENT.md).
put_exec "${RUNTIME}/bin/novrin-agent-mcp" /usr/bin/novrin-agent-mcp
put_exec "${RUNTIME}/bin/novrin-agent" /usr/bin/novrin-agent
# Novrin Home (top bar, Meta key) and the helper that lists apps, keeps favourites and opens ECHO.
install_plasmoid org.novrin.home
novrin_has_echo || [[ "$(sed -i 's/^    readonly property bool novrinServer: false$/    readonly property bool novrinServer: true/w /dev/stdout' /usr/share/plasma/plasmoids/org.novrin.home/contents/ui/main.qml | wc -l)" -eq 1 ]] \
    || { echo "Server edition: Home's ECHO card switch (novrinServer) not found once" >&2; exit 1; }
put_exec "${RUNTIME}/bin/novrin-home" /usr/bin/novrin-home
# Server: ECHO leaves Home's default favourites (its one line in DEFAULT_FAVOURITES).
novrin_has_echo || [[ "$(sed -i -e '/^DEFAULT_FAVOURITES = \[$/,/^\]$/{/^    "org\.novrin\.echo\.desktop",$/{w /dev/stdout' -e 'd;};}' /usr/bin/novrin-home | wc -l)" -eq 1 ]] \
    || { echo "Server edition: ECHO not found once in novrin-home's DEFAULT_FAVOURITES" >&2; exit 1; }
# Novrin Dock (Release five, Dele 6 Dec): the Signature layout's dock, with macOS-style
# magnification and bounce and the trash built in; `novrin-dock classic|novrin` switches between it
# and Plasma's own dock (the one-time update in plasma-updates/ moves existing docks over).
# Every file of the plasmoid (R8-1: a fixed list here missed release seven's reorder.js, and the
# dock failed to load on the Chuwi); NOVRIN_DOCK_FILES below names the ones the checks assert.
install_plasmoid org.novrin.dock
# Novrin Stack (R21): folder stacks; the dock loads its grid from beside it.
install_plasmoid org.novrin.stack
# Novrin Dock Space (R8-3): the widget in the thin panel that keeps windows clear of the dock.
install_plasmoid org.novrin.dockstrut
# Novrin Start: the Eleven taskbar's Start menu (pinned apps, All apps, search, power), in place of Kickoff.
install_plasmoid org.novrin.start
# Server: ECHO leaves Novrin Start's default favorites (a comma-separated list, ECHO in the middle).
novrin_has_echo || [[ "$(sed -i '/^    <entry name="favorites" type="StringList">$/,/^    <\/entry>$/s/,org\.novrin\.echo\.desktop,/,/w /dev/stdout' /usr/share/plasma/plasmoids/org.novrin.start/contents/config/main.xml | wc -l)" -eq 1 ]] \
    || { echo "Server edition: ECHO not found once in Novrin Start's default favorites" >&2; exit 1; }
# Novrin desktop widgets (Release thirteen): Today, System (ksystemstats sensors) and Ask ECHO
# (novrin-home ask). The Signature and Classic layouts and plasma-updates/aevora-2026-12-widgets.js
# place them on the main desktop.
install_plasmoid org.novrin.today
install_plasmoid org.novrin.sysmon
if novrin_has_echo; then
install_plasmoid org.novrin.askecho
fi  # novrin_has_echo
# Release twenty-one: Weather (Open-Meteo, no key; Lagos until the person sets a city) and Battery and
# Devices (Plasma's powermanagement engine). The layouts place them for new desktops and
# plasma-updates/aevora-2026-12-weather-power.js for existing ones.
install_plasmoid org.novrin.weather
install_plasmoid org.novrin.power-widget
NOVRIN_DOCK_FILES=(metadata.json contents/config/main.xml contents/config/config.qml contents/code/magnify.js
                   contents/code/dock.js contents/code/reorder.js contents/ui/main.qml contents/ui/DockIcon.qml
                   contents/ui/configDock.qml)
put_exec "${RUNTIME}/bin/novrin-dock" /usr/bin/novrin-dock
# R8-4: the dock's settings page sizes its panels through `novrin-dock apply` and this script.
put "${RUNTIME}/lib/novrin/dock-apply.js" /usr/lib/novrin/dock-apply.js
# R19, R22: at most six background-app icons in the tray, the rest behind the arrow. The layouts and
# plasma-updates/aevora-2026-12-tray-cap.js and (Plasma 6.8) -tray-r22.js mark each tray with the limit; this service keeps
# it. `novrin-tray edit` opens the tray's settings, where each icon is set to show or go behind the arrow.
put "${RUNTIME}/lib/novrin/tray-cap.js" /usr/lib/novrin/tray-cap.js
put_exec "${RUNTIME}/libexec/novrin-tray-cap" /usr/libexec/novrin/novrin-tray-cap
put "${RUNTIME}/systemd/novrin-tray-cap.service" /usr/lib/systemd/user/novrin-tray-cap.service
put_exec "${RUNTIME}/bin/novrin-tray" /usr/bin/novrin-tray
systemctl --global enable novrin-tray-cap.service
python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' /usr/libexec/novrin/novrin-tray-cap
{ grep -q 'novrin-tray-cap: ' /usr/lib/novrin/tray-cap.js && test -x /usr/libexec/novrin/novrin-tray-cap \
    && test -s "${PLASMA_UPDATES}/aevora-2026-12-tray-cap.js" \
    && test -s "${PLASMA_UPDATES}/aevora-2026-12-tray-r22.js" && test -x /usr/bin/novrin-tray \
    && test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-tray-cap.service; } \
    || { echo "tray cap (novrin-tray-cap) not installed or not enabled" >&2; exit 1; }
# Claude Desktop (decision 3A) and ChatGPT: each vendor's app runs in its own Ubuntu Distrobox
# that the helper creates on first use, asking first. Nothing of Anthropic's or OpenAI's is in
# the image except OpenAI's public signing key, which the ChatGPT helper checks the .deb with.
[[ -x /usr/bin/distrobox && -x /usr/bin/podman ]] \
    || { echo "distrobox or podman missing: Claude Desktop and ChatGPT rely on them" >&2; exit 1; }
put "${RUNTIME}/lib/novrin/distrobox-app.sh" /usr/lib/novrin/distrobox-app.sh
put "${RUNTIME}/applications/org.novrin.claude-desktop.desktop" /usr/share/applications/org.novrin.claude-desktop.desktop
put_exec "${RUNTIME}/bin/novrin-claude-desktop" /usr/bin/novrin-claude-desktop
[[ -x /usr/bin/novrin-claude-desktop ]] || { echo "novrin-claude-desktop not installed" >&2; exit 1; }
put "${RUNTIME}/keys/openai-codex-linux.asc" /usr/share/novrin/keys/openai-codex-linux.asc
put "${RUNTIME}/applications/org.novrin.chatgpt-desktop.desktop" /usr/share/applications/org.novrin.chatgpt-desktop.desktop
put_exec "${RUNTIME}/bin/novrin-chatgpt-desktop" /usr/bin/novrin-chatgpt-desktop
# Keep the application style (Kvantum) in step with the active theme, however it was chosen.
for unit in novrin-style-sync.service novrin-style-sync.path; do
    put "${RUNTIME}/systemd/${unit}" "/usr/lib/systemd/user/${unit}"
done
systemctl --global enable novrin-style-sync.path novrin-style-sync.service
# Release four: Plasma refreshes its theme and icon caches only when a file's date changes, and
# every file in this image keeps one fixed date, so new artwork was ignored after an update (tiny
# dock icons on the Chuwi, 6 Dec). Each image gets its own build id; at the first login on a new
# one, novrin-theme-cache forgets those caches before the desktop starts.
mkdir -p /usr/share/novrin
printf 'novrin-%s-%s\n' "$(date -u +%Y%m%dT%H%M%SZ)" "$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')" \
    > /usr/share/novrin/build-id
put_exec "${RUNTIME}/libexec/novrin-theme-cache" /usr/libexec/novrin/novrin-theme-cache
put "${RUNTIME}/systemd/novrin-theme-cache.service" /usr/lib/systemd/user/novrin-theme-cache.service
systemctl --global enable novrin-theme-cache.service
[[ -s /usr/share/novrin/build-id && -x /usr/libexec/novrin/novrin-theme-cache ]] \
    || { echo "theme cache refresh not installed" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-theme-cache.service \
    || { echo "theme cache refresh not enabled" >&2; exit 1; }
# R5-looks: once per person, a look that is no longer installed (the stock ones are removed
# below) moves to Novrin Dawn after login instead of Plasma's now-hidden Breeze.
put_exec "${RUNTIME}/libexec/novrin-looks-fallback" /usr/libexec/novrin/novrin-looks-fallback
put "${RUNTIME}/systemd/novrin-looks-fallback.service" /usr/lib/systemd/user/novrin-looks-fallback.service
systemctl --global enable novrin-looks-fallback.service
test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-looks-fallback.service \
    || { echo "looks fallback not enabled" >&2; exit 1; }
# Novrin Updates: switch and "Check now" in the Control Centre, and a restart offer when an
# update has downloaded. Downloading is Aurora's uupd; administrators may start these units
# without a password (polkit rule, three units, "start" only).
[[ -e /usr/lib/systemd/system/uupd.timer && -e /usr/lib/systemd/system/uupd.service ]] \
    || { echo "uupd missing: Novrin Updates relies on it" >&2; exit 1; }
put_exec "${RUNTIME}/bin/novrin-update" /usr/bin/novrin-update
for unit in novrin-update-auto-on.service novrin-update-auto-off.service; do
    put "${RUNTIME}/systemd/${unit}" "/usr/lib/systemd/system/${unit}"
done
for unit in novrin-update-notify.service novrin-update-notify.timer; do
    put "${RUNTIME}/systemd/${unit}" "/usr/lib/systemd/user/${unit}"
done
systemctl --global enable novrin-update-notify.timer
put "${RUNTIME}/polkit/49-novrin-updates.rules" /usr/share/polkit-1/rules.d/49-novrin-updates.rules
# Novrin Files (preview, reference 04): a QML view run in its own window by plasmawindowed,
# and the helper that opens it at a folder and does its file operations (paths passed as
# arguments, never via a shell).
install_plasmoid org.novrin.files
put_exec "${RUNTIME}/bin/novrin-files" /usr/bin/novrin-files
put "${RUNTIME}/applications/org.novrin.files.desktop" /usr/share/applications/org.novrin.files.desktop
# Novrin Storage backend: drives, biggest folders/files, safe cleanups and disk health as JSON
# for the Storage tray plasmoid. Cleans only the user's cache/thumbnails/Trash; never as root.
put_exec "${RUNTIME}/bin/novrin-storage" /usr/bin/novrin-storage
# Novrin Storage: its tray entry (Hardware) and a desktop entry that opens the same view in its
# own window (plasmawindowed), so Storage is in Start under System.
install_plasmoid org.novrin.storage
# Task Manager's "Startup apps" page (R17): the apps and services that start at sign-in, each
# with a switch. novrin-startup lists and toggles the user's own login items (XDG autostart
# overrides with Hidden=true, systemctl --user enable/disable); never as root. The face is a
# KSysguard/SensorFace package; the page is listed after the shipped pages (below Processes).
put_exec "${RUNTIME}/bin/novrin-startup" /usr/bin/novrin-startup
while IFS= read -r -d '' src; do
    put "${src}" "/usr/share/ksysguard/sensorfaces/org.novrin.startupapps/${src#"${RUNTIME}/sensorfaces/org.novrin.startupapps/"}"
done < <(find "${RUNTIME}/sensorfaces/org.novrin.startupapps" -type f -print0)
put "${RUNTIME}/systemmonitor/novrin-startup.page" /usr/share/plasma-systemmonitor/novrin-startup.page
put "${RUNTIME}/applications/org.novrin.storage.desktop" /usr/share/applications/org.novrin.storage.desktop
# Novrin Shield's and Novrin VPN's tray entries and the desktop entries that open them in their own
# windows (in Start under System) come from their RPMs (Plan 4).
# R21: Shield's, VPN's, Storage's and Files' windows (plasmawindowed, class org.kde.plasmawindowed)
# get their own entries in the dock and task switcher through KWin's desktop-file rule, matched by
# exact title.
put "${RUNTIME}/kwinrulesrc" /etc/xdg/kwinrulesrc
# Novrin Snap Layouts (D10, D11): drag a window to the top middle to pick a layout, then fill
# the rest from the open windows. A declarative KWin script, enabled in look/kwinrc.
for f in metadata.json contents/ui/main.qml contents/ui/Picker.qml contents/ui/Assist.qml contents/code/layouts.js; do
    put "${RUNTIME}/kwin-scripts/org.novrin.snaplayouts/${f}" "/usr/share/kwin/scripts/org.novrin.snaplayouts/${f}"
done
# Novrin window frames (KWin Aurorae themes, generated by tools/make-window-frames.py);
# NovrinGlass is the Novrin Glass looks' frame (R39-2).
for theme in NovrinDawn NovrinDusk NovrinGlass; do
    for f in metadata.desktop "${theme}rc" decoration.svg close.svg minimize.svg maximize.svg restore.svg; do
        put "${RUNTIME}/aurorae/${theme}/${f}" "/usr/share/aurorae/themes/${theme}/${f}"
    done
done
# NovrinLucent and NovrinLucentDark are the Novrin Lucent looks' frames (Release A).
for theme in NovrinLucent NovrinLucentDark; do
    for f in metadata.desktop "${theme}rc" decoration.svg close.svg minimize.svg maximize.svg restore.svg; do
        put "${RUNTIME}/aurorae/${theme}/${f}" "/usr/share/aurorae/themes/${theme}/${f}"
    done
done

# Novrin icon themes (original artwork, D28): Novrin for Dawn (falls back to Breeze) and
# NovrinDark for Dusk (falls back to Breeze Dark); NovrinCoast, NovrinSage and NovrinEmber carry
# only the tray icons in their look's accent and inherit Novrin or NovrinDark. Generated by
# tools/make-icons.py.
for theme in Novrin NovrinDark NovrinCoast NovrinSage NovrinEmber; do
    while IFS= read -r -d '' src; do
        put "${src}" "/usr/share/icons/${theme}/${src#"${RUNTIME}/icons/${theme}/"}"
    done < <(find "${RUNTIME}/icons/${theme}" -type f -print0)
    # Server: no icons for the apps it leaves out.
    novrin_has_desktop_apps || rm -f "/usr/share/icons/${theme}"/scalable/apps/org.novrin.ai.{deepseek,perplexity,vscode}.svg \
        "/usr/share/icons/${theme}"/scalable/apps/org.novrin.netflix.svg
    gtk-update-icon-cache -f "/usr/share/icons/${theme}" 2>/dev/null || true
done
# The AI assistants' tiles also go in hicolor, so they show under the other icon sets too.
for icon in chatgpt claude gemini copilot github-copilot; do
    put "${RUNTIME}/icons/Novrin/scalable/apps/org.novrin.ai.${icon}.svg" "/usr/share/icons/hicolor/scalable/apps/org.novrin.ai.${icon}.svg"
done
if novrin_has_desktop_apps; then
for icon in deepseek perplexity vscode; do
    put "${RUNTIME}/icons/Novrin/scalable/apps/org.novrin.ai.${icon}.svg" "/usr/share/icons/hicolor/scalable/apps/org.novrin.ai.${icon}.svg"
done
put "${RUNTIME}/icons/Novrin/scalable/apps/org.novrin.netflix.svg" /usr/share/icons/hicolor/scalable/apps/org.novrin.netflix.svg
fi  # novrin_has_desktop_apps
gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true
# More looks (Dele, 6 Dec: "the feel of macOS, Windows 11 ... more good looking options").
# Open-source themes, each from a reviewed tag checked against its commit, so an update never
# changes the look by surprise: WhiteSur (macOS-like), Fluent (Windows 11-like) and Colloid
# icons (GPL-3.0, vinceliuice) and Papirus (Fedora package); WhiteSur and Fluent window
# decorations. No Apple or Microsoft artwork is involved.
LOOKS_SRC=/tmp/novrin-looks
fetch_pinned() {  # fetch_pinned REPO TAG COMMIT: shallow clone of a tag, checked against COMMIT
    local repo="$1" tag="$2" commit="$3" dest="${LOOKS_SRC}/${1##*/}"
    git clone --quiet --depth 1 --branch "${tag}" "https://github.com/${repo}.git" "${dest}"
    [[ "$(git -C "${dest}" rev-parse HEAD)" == "${commit}" ]] \
        || { echo "${repo}: ${tag} is not the reviewed commit ${commit}" >&2; exit 1; }
}
mkdir -p "${LOOKS_SRC}"
WHITESUR_ICONS_TAG=2026-09-10 WHITESUR_ICONS_COMMIT=73d8040da51a9ed74e47c7366e7e9ff437601a5c  # also Golden Gate's NOTICE
fetch_pinned vinceliuice/WhiteSur-icon-theme "${WHITESUR_ICONS_TAG}" "${WHITESUR_ICONS_COMMIT}"
fetch_pinned vinceliuice/Fluent-icon-theme 2026-07-27 c70c2441bcf2ab8bbc267e55635c76d69f659a8b
fetch_pinned vinceliuice/Colloid-icon-theme 2026-08-10 e3a8f89fac888af715233f8f8ef0a5b1e350f0dd
fetch_pinned vinceliuice/WhiteSur-kde 2024-11-18 efba411e11f8f4d3219bffb393d25afae62eacf2
fetch_pinned vinceliuice/Fluent-kde 2021-11-04 e2ee2e76f94168eb7158c4d873be6484a6c8f867
for set in WhiteSur Fluent Colloid; do
    (cd "${LOOKS_SRC}/${set}-icon-theme" && ./install.sh -d /usr/share/icons >/dev/null)
done
# Fluent inherits only hicolor; fall back to Breeze for any icon it lacks (R22). Whatever
# Inherits= line upstream ships is replaced; a theme without one gets it under [Icon Theme].
fluent_inherits() {  # fluent_inherits INDEX_THEME PARENTS
    if grep -q '^Inherits=' "$1"; then sed -i "s/^Inherits=.*/Inherits=$2/" "$1"
    else sed -i "0,/^\[Icon Theme\]/s//&\nInherits=$2/" "$1"; fi
}
fluent_inherits /usr/share/icons/Fluent/index.theme breeze,hicolor
fluent_inherits /usr/share/icons/Fluent-light/index.theme breeze,hicolor
fluent_inherits /usr/share/icons/Fluent-dark/index.theme breeze-dark,hicolor
rpm -q papirus-icon-theme >/dev/null || dnf -y install --setopt=install_weak_deps=False papirus-icon-theme
AURORAE_DIR=/usr/share/aurorae/themes
for color in "" -dark; do  # WhiteSur's own install_aurorae, round variant at 1x
    theme="${AURORAE_DIR}/WhiteSur${color}"
    rm -rf "${theme}"
    cp -R "${LOOKS_SRC}/WhiteSur-kde/aurorae/main/WhiteSur${color}" "${theme}"
    cp "${LOOKS_SRC}/WhiteSur-kde/aurorae/common/assets${color}/"*.svg "${theme}/"
    cp "${LOOKS_SRC}/WhiteSur-kde/aurorae/"{metadata.desktop,metadata.json} "${theme}/"
    cp "${LOOKS_SRC}/WhiteSur-kde/aurorae/main/WhiteSur${color}rc" "${theme}/WhiteSur${color}rc"
    sed -i "s/WhiteSur/WhiteSur${color}/g" "${theme}/metadata.desktop" "${theme}/metadata.json"
done
for variant in Fluent-round Fluent-round-dark; do
    rm -rf "${AURORAE_DIR:?}/${variant}"
    cp -R "${LOOKS_SRC}/Fluent-kde/aurorae/${variant}" "${AURORAE_DIR}/${variant}"
done
install -D -m 0644 "${LOOKS_SRC}/WhiteSur-icon-theme/COPYING" /tmp/novrin-whitesur-COPYING  # for Golden Gate, below
rm -rf "${LOOKS_SRC}"
# Window manager, decoration and named workspaces (Work, Personal, Studio); launch feedback (klaunchrc);
# Dolphin's defaults (R8-5: compact Places, icon-only toolbar, no selection badges).
for cfg in kwinrc breezerc klaunchrc kcminputrc dolphinrc; do
    require_file "${RUNTIME}/look/${cfg}"
    python3 /ctx/merge-ini.py "${PROFILE}/${cfg}" "${RUNTIME}/look/${cfg}"
    python3 /ctx/merge-ini.py "/etc/xdg/${cfg}" "${RUNTIME}/look/${cfg}"
done

# R5-motion: Meta+Tab opens Overview, once per user (kconf_update; kglobalacceld has no /etc/xdg layer).
put "${RUNTIME}/kconf_update/aevora-motion-shortcuts.upd" /usr/share/kconf_update/aevora-motion-shortcuts.upd
put "${RUNTIME}/kconf_update/aevora-motion-shortcuts.py" /usr/share/kconf_update/aevora-motion-shortcuts.py
if novrin_has_echo; then
# Release seven: drop the Android launcher's old icon copy of org.novrin.echo.desktop, once per
# user, so the dock's ECHO pin opens the native ECHO (kconf_update/aevora-echo-native-launcher.py).
put "${RUNTIME}/kconf_update/aevora-echo-native-launcher.upd" /usr/share/kconf_update/aevora-echo-native-launcher.upd
put "${RUNTIME}/kconf_update/aevora-echo-native-launcher.py" /usr/share/kconf_update/aevora-echo-native-launcher.py
# E15: the Android ECHO is gone; drop its launcher copy and state files, once per user
# (kconf_update/aevora-echo-android-cleanup.py). Native ECHO's own folders are not touched.
put "${RUNTIME}/kconf_update/aevora-echo-android-cleanup.upd" /usr/share/kconf_update/aevora-echo-android-cleanup.upd
put "${RUNTIME}/kconf_update/aevora-echo-android-cleanup.py" /usr/share/kconf_update/aevora-echo-android-cleanup.py
fi  # novrin_has_echo
# R20: launchers for sites in their own window made with Chromium (--app=) open in Google Chrome,
# once per user (kconf_update/aevora-chrome-web-apps.py). Installed web apps (--app-id=) are kept.
put "${RUNTIME}/kconf_update/aevora-chrome-web-apps.upd" /usr/share/kconf_update/aevora-chrome-web-apps.upd
put "${RUNTIME}/kconf_update/aevora-chrome-web-apps.py" /usr/share/kconf_update/aevora-chrome-web-apps.py
{ test -s /usr/share/kconf_update/aevora-chrome-web-apps.upd && test -s /usr/share/kconf_update/aevora-chrome-web-apps.py; } \
    || { echo "one-time Chrome web-app update missing" >&2; exit 1; }
# R22: leftovers of the removed Chromium (flextop launchers, mime entries, empty colour keys) are cleaned
# once per user (kconf_update/aevora-chromium-leftovers.py).
put "${RUNTIME}/kconf_update/aevora-chromium-leftovers.upd" /usr/share/kconf_update/aevora-chromium-leftovers.upd
put "${RUNTIME}/kconf_update/aevora-chromium-leftovers.py" /usr/share/kconf_update/aevora-chromium-leftovers.py
{ test -s /usr/share/kconf_update/aevora-chromium-leftovers.upd && test -s /usr/share/kconf_update/aevora-chromium-leftovers.py; } \
    || { echo "one-time Chromium leftovers cleanup missing" >&2; exit 1; }
# Novrin rename: a person's settings, folders, autostart entries and units carry over from the old
# names, once per user (kconf_update/novrin-rename.py; widgets and pins: plasma-updates/novrin-2027-01-rename.js).
put "${RUNTIME}/kconf_update/novrin-rename.upd" /usr/share/kconf_update/novrin-rename.upd
put "${RUNTIME}/kconf_update/novrin-rename.py" /usr/share/kconf_update/novrin-rename.py
# Its second pass (tray lists, dock pins, Start favourites, also where the first already ran) needs
# novrin-rename.py next to it; novrin-user-updates runs it after novrin-rename.upd.
put "${RUNTIME}/kconf_update/novrin-tray-and-pins.upd" /usr/share/kconf_update/novrin-tray-and-pins.upd
put "${RUNTIME}/kconf_update/novrin-tray-and-pins.py" /usr/share/kconf_update/novrin-tray-and-pins.py
# R8-8: KDE skips .upd files whose mtime is 0, as every file in the image is; run Novrin's at login.
put_exec "${RUNTIME}/libexec/novrin-user-updates" /usr/libexec/novrin/novrin-user-updates
put "${RUNTIME}/systemd/novrin-user-updates.service" /usr/lib/systemd/user/novrin-user-updates.service
# Permanent: the globs of the update files named before the rename, which keep those names for
# good (frozen/, never removed).
put "${RUNTIME}/frozen/user-updates-old-glob" /usr/share/novrin/frozen/user-updates-old-glob
# This release only: the command names and desktop IDs from before the rename keep working, so
# dock pins and habits survive the update (compat/bin, compat/applications; hidden from menus).
for shim in "${RUNTIME}"/compat/bin/*; do put_exec "${shim}" "/usr/bin/${shim##*/}"; done
for alias in "${RUNTIME}"/compat/applications/*.desktop; do put "${alias}" "/usr/share/applications/${alias##*/}"; done
novrin_has_echo || while IFS= read -r f; do rm -f -- "/usr/bin/${f##*/}" "/usr/share/applications/${f##*/}"; done \
    < <(grep -l -E '^(exec novrin-echo-|Icon=org\.novrin\.echo$)' "${RUNTIME}"/compat/bin/* "${RUNTIME}"/compat/applications/*.desktop)  # novrin_has_echo: Server drops the old names of ECHO
novrin_has_desktop_apps || while IFS= read -r f; do rm -f -- "/usr/bin/${f##*/}" "/usr/share/applications/${f##*/}"; done \
    < <(grep -l -E '^(exec novrin-vscode |exec novrin-run-exe |Exec=novrin-vscode$|Exec=novrin-run-exe %f$|Exec=novrin-web-app (deepseek|perplexity|netflix)$|Exec=novrin-bundle --choose (ai|developer|engineering)$)' "${RUNTIME}"/compat/bin/* "${RUNTIME}"/compat/applications/*.desktop)  # Server drops the old names of the apps it leaves out
systemctl --global enable novrin-user-updates.service
test -x /usr/libexec/kf6/kconf_update || { echo "kconf_update missing: Novrin's user updates cannot run" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-user-updates.service \
    || { echo "novrin-user-updates not enabled" >&2; exit 1; }

# Defaults for new users: Novrin Dawn (light) and Novrin Dusk (dark) Global Themes.
# Written to /etc/xdg and to the kde-settings profile so they apply whichever is read.
# Keep the profile's font settings; replace only the groups we own.
put "${RUNTIME}/kdeglobals" /etc/xdg/kdeglobals
python3 - "${PROFILE}/kdeglobals" "${RUNTIME}/kdeglobals" <<'PY'
import configparser, sys
profile, ours = sys.argv[1], sys.argv[2]
def load(path):
    c = configparser.ConfigParser(interpolation=None, strict=False)
    c.optionxform = str
    c.read(path, encoding="utf-8")
    return c
p, o = load(profile), load(ours)
for section in o.sections():
    if p.has_section(section):
        p.remove_section(section)
    p.add_section(section)
    for key, value in o.items(section):
        p.set(section, key, value)
with open(profile, "w", encoding="utf-8") as fh:
    p.write(fh, space_around_delimiters=False)
PY
cat "${PROFILE}/kdeglobals"
printf '[KSplash]\nTheme=org.novrin.dawn.desktop\n' > "${PROFILE}/ksplashrc"
sed -i -e 's/;dev\.getaurora\.aurora-docs\.desktop//' "${PROFILE}/kicker-extra-favoritesrc"
# Lock screen and login screen (Plasma Login Manager) use the Novrin wallpaper.
sed -i -e 's#file:///usr/share/wallpapers/Aurora/#file:///usr/share/wallpapers/Novrin/#g' \
    "${PROFILE}/kscreenlockerrc" /usr/lib/plasmalogin/defaults.conf
# Plasma Login reads WallpaperPluginId (the lock screen's key, WallpaperPlugin, is ignored there).
if ! grep -q '^WallpaperPluginId=' /usr/lib/plasmalogin/defaults.conf; then
    sed -i -e '/^\[Greeter\]$/a WallpaperPluginId=org.kde.image' /usr/lib/plasmalogin/defaults.conf
fi
# The login screen runs as its own user and showed plain white with the wallpaper folder
# (seen on the Chuwi, 6 Dec): it gets the picture file itself, as the setup screen does.
LOGIN_PICTURE=file:///usr/share/wallpapers/Novrin/contents/images/3840x2160.png
sed -i -e "s#^\(Image\|PreviewImage\)=file:///usr/share/wallpapers/Novrin/\$#\1=${LOGIN_PICTURE}#" \
    /usr/lib/plasmalogin/defaults.conf
printf '[Theme]\nname=novrin\n\n[Wallpapers]\ndefaultWallpaperTheme=Novrin\ndefaultFileSuffix=.png\ndefaultWidth=3840\ndefaultHeight=2160\n' > "${PROFILE}/plasmarc"
if [[ -e /usr/share/wallpapers/Default || -L /usr/share/wallpapers/Default ]]; then
    ls -ld /usr/share/wallpapers/Default
    rm -rf /usr/share/wallpapers/Default
fi
ln -s Novrin /usr/share/wallpapers/Default

# Nothing may still name the removed Aurora look-and-feel as a default.
if grep -rIl 'dev\.getaurora\.aurora' "${PROFILE}" /etc/xdg 2>/dev/null; then
    echo "Aurora look-and-feel still referenced as a default" >&2
    exit 1
fi
if grep -rIl 'wallpapers/Aurora' "${PROFILE}" /etc/xdg /usr/lib/plasmalogin 2>/dev/null; then
    echo "removed Aurora wallpaper still referenced" >&2
    exit 1
fi
grep -q 'Theme=org.novrin.dawn.desktop' "${PROFILE}/ksplashrc" || { echo "splash default missing" >&2; exit 1; }
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    grep -qx 'LookAndFeelPackage=org.novrin.dawn.desktop' "${f}" || { echo "Novrin default missing in ${f}" >&2; exit 1; }
    grep -qx 'ColorScheme=NovrinDawn' "${f}" || { echo "Novrin colour default missing in ${f}" >&2; exit 1; }
done

# --- Positive checks on the result (039 P2): every intended default must be present ------
assert_line() {  # file, exact line
    grep -qxF -- "$2" "$1" || { echo "expected '$2' in $1" >&2; exit 1; }
}
# R38-1: Novrin Server, the desktop plus the self-hosting stack (after Shield's zones, before the checks).
# shellcheck source=/dev/null # server.sh is linted on its own (premerge Shell lint lists it)
[[ "${NOVRIN_EDITION:-personal}" != server ]] || source /ctx/server.sh
if [[ "${NOVRIN_EDITION:-personal}" != server ]]; then  # R43-1: Server's CA trust units are not in Normal
    for unit in novrin-ca-trust.path novrin-ca-trust.service; do
        [[ ! -e "/usr/lib/systemd/system/${unit}" ]] || { echo "Normal edition: Server's ${unit} is installed" >&2; exit 1; }
    done
    for unit in novrin-cockpit-cert.service novrin-cockpit-cert.timer; do  # R44-40
        [[ ! -e "/usr/lib/systemd/system/${unit}" ]] || { echo "Normal edition: Server's ${unit} is installed" >&2; exit 1; }
    done
    for unit in novrin-ca-trust-user.path novrin-ca-trust-user.service; do  # R43-2: nor its user units and helper
        [[ ! -e "/usr/lib/systemd/user/${unit}" && ! -e "/etc/systemd/user/default.target.wants/${unit}" ]] \
            || { echo "Normal edition: Server's ${unit} is installed" >&2; exit 1; }
    done
    [[ ! -e /usr/libexec/novrin-server/novrin-ca-trust-user ]] \
        || { echo "Normal edition: Server's novrin-ca-trust-user is installed" >&2; exit 1; }
    [[ ! -e /usr/share/cockpit/novrin-server ]] \
        || { echo "Normal edition: Server's Cockpit page is installed" >&2; exit 1; }  # R44-23
    [[ ! -e /usr/share/cockpit/branding/aurora ]] \
        || { echo "Normal edition: Server's Cockpit branding is installed" >&2; exit 1; }  # R45-13
    [[ ! -e /usr/share/applications/org.novrin.server-control.desktop ]] \
        || { echo "Normal edition: Server's Novrin Server Control launcher is installed" >&2; exit 1; }  # R44-31
    ! semodule -l | grep -qx novrin-tailscale \
        || { echo "Normal edition: Server's novrin-tailscale SELinux module is installed" >&2; exit 1; }  # R44-50
    ! semodule -l | grep -qx novrin-ports \
        || { echo "Normal edition: Server's novrin-ports SELinux module is installed" >&2; exit 1; }  # R45-15
fi
for f in /usr/lib/os-release /etc/os-release; do
    assert_line "${f}" 'NAME="Novrin"'
    assert_line "${f}" "PRETTY_NAME=\"Novrin$([[ "${NOVRIN_EDITION:-personal}" != server ]] || echo ' Server')\""
    assert_line "${f}" 'LOGO=novrin'
    assert_line "${f}" 'DEFAULT_HOSTNAME="novrin"'
    assert_line "${f}" 'VARIANT="Development build"'
    assert_line "${f}" 'ID=aurora'  # kept pending the dependency audit
    if grep -qE '^(HOME|DOCUMENTATION|SUPPORT|BUG_REPORT)_URL=' "${f}"; then
        echo "product URLs must stay unset (R61): ${f}" >&2
        exit 1
    fi
done
assert_line /etc/xdg/kcm-about-distrorc 'LogoPath=/usr/share/pixmaps/novrin-logo.png'
assert_line /etc/xdg/kcm-about-distrorc 'Variant=Novrin OS, by BJTM Technologies'
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    assert_line "${f}" 'DefaultLightLookAndFeel=org.novrin.dawn.desktop'
    assert_line "${f}" 'DefaultDarkLookAndFeel=org.novrin.dusk.desktop'
done
grep -q 'file:///usr/share/wallpapers/Novrin/' "${PROFILE}/kscreenlockerrc" || { echo "lock wallpaper not Novrin" >&2; exit 1; }
assert_line /usr/lib/plasmalogin/defaults.conf "Image=${LOGIN_PICTURE}"
test -s /usr/share/wallpapers/Novrin/contents/images/3840x2160.png || { echo "login picture missing" >&2; exit 1; }
assert_line /usr/lib/plasmalogin/defaults.conf 'WallpaperPluginId=org.kde.image'
[[ "$(readlink /usr/share/wallpapers/Default)" == Novrin ]] || { echo "default wallpaper link wrong" >&2; exit 1; }
for lnf in org.novrin.dawn.desktop org.novrin.dusk.desktop org.novrin.coast.desktop org.novrin.sage.desktop org.novrin.ember.desktop org.novrin.graphite.desktop; do
    test -s "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
done
test -s /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/splash/Splash.qml
if grep -rIl -i 'aurora' /usr/share/icons/hicolor/scalable/places/distributor-logo*.svg; then
    echo "Aurora branding still in the distributor logo" >&2
    exit 1
fi
# First-run setup background (H5): the link, its target, the setup user's home, and the names
# the installed plasma-setup looks for (its QML is compressed inside the binary). If any of
# these change upstream, the screen would go back to white, so the build stops instead.
assert_line /usr/lib/tmpfiles.d/novrin-plasma-setup.conf 'L /run/plasma-setup/.local/share/wallpapers/Aurora/contents/images/3840x2160.jxl - - - - /usr/share/wallpapers/Novrin/contents/images_dark/3840x2160.png'
assert_line /usr/lib/sysctl.d/60-novrin-inotify.conf 'fs.inotify.max_user_instances = 1024'
assert_line /usr/lib/tmpfiles.d/novrin-plasma-setup.conf 'L /run/plasma-setup/.local/share/wallpapers/Aurora/contents/images/1440x2960.png - - - - /usr/share/wallpapers/Novrin/contents/images_dark/3840x2160.png'
test -s /usr/share/wallpapers/Novrin/contents/images_dark/3840x2160.png || { echo "setup screen wallpaper missing" >&2; exit 1; }
grep -qE '^u plasma-setup .* /run/plasma-setup ' /usr/lib/sysusers.d/plasma-setup-sysuser.conf || { echo "plasma-setup user home changed" >&2; exit 1; }
# Nothing system-wide may provide the names it looks for instead of the links.
# Tested by path, not find: Aurora ships wallpapers/Aurora as a symbolic link, which find skips.
for d in /usr/share /usr/local/share; do
    [[ ! -e "${d}/wallpapers/Aurora/contents/images/3840x2160.jxl" ]] || { echo "an Aurora setup wallpaper would hide Novrin's (${d})" >&2; exit 1; }
done
python3 - /usr/libexec/plasma-setup <<'PY'
import re, sys
from compression import zstd
data = open(sys.argv[1], "rb").read()
qml = []
for m in re.finditer(rb"\x28\xb5\x2f\xfd", data):
    try:
        qml.append(zstd.ZstdDecompressor().decompress(data[m.start():]).decode("utf-8", "replace"))
    except zstd.ZstdError:
        pass
landing = [q for q in qml if "backgroundImage" in q]
ok = len(landing) == 1 and all(re.search(p, landing[0]) for p in (
    r'landscapeFile\s*=\s*"3840x2160\.jxl"',
    r'portraitFile\s*=\s*"1440x2960\.png"',
    r'lightFolder\s*=\s*"wallpapers/Aurora/contents/images/"',
    r'StandardPaths\.locate\(StandardPaths\.GenericDataLocation',
    r'locate\(primary\)\s*\|\|\s*locate\(secondary\)',
))
if not ok:
    sys.exit(f"plasma-setup no longer looks for wallpapers/Aurora/contents/images/3840x2160.jxl and "
             f"1440x2960.png (H5): {len(qml)} zstd streams decoded, {len(landing)} landing QML matched")
PY
assert_line "${PROFILE}/kwinrc" 'kwin4_effect_shapecornersEnabled=true'
assert_line "${PROFILE}/kwinrc" 'Name_1=Work'
assert_line "${PROFILE}/kwinrc" 'BottomRight=ShowDesktop'
assert_line "${PROFILE}/kwinrc" 'LayoutName=thumbnail_grid'
assert_line "${PROFILE}/kwinrc" 'org.novrin.snaplayoutsEnabled=true'
# R5-motion: macOS-like motion (Magic Lamp, Scale, Overview, Slide, popups, launch feedback).
for line in magiclampEnabled=true squashEnabled=false scaleEnabled=true fadeEnabled=false overviewEnabled=true \
    slideEnabled=true slidingpopupsEnabled=true fadingpopupsEnabled=true startupfeedbackEnabled=true; do
    assert_line "${PROFILE}/kwinrc" "${line}"
    assert_line /etc/xdg/kwinrc "${line}"
done
assert_line "${PROFILE}/kwinrc" 'BorderActivate=7'
for f in "${PROFILE}/klaunchrc" /etc/xdg/klaunchrc; do
    for line in Bouncing=true BusyCursor=true TaskbarButton=true; do assert_line "${f}" "${line}"; done
done
assert_line /usr/share/kconf_update/aevora-motion-shortcuts.upd 'Script=aevora-motion-shortcuts.py,python3'
[[ -f /usr/share/kconf_update/aevora-motion-shortcuts.py ]] || { echo "Meta+Tab update script missing" >&2; exit 1; }
assert_line /etc/xdg/kwinrc 'org.novrin.snaplayoutsEnabled=true'
[[ -f /usr/share/kwin/scripts/org.novrin.snaplayouts/metadata.json ]] || { echo "Snap Layouts script missing" >&2; exit 1; }
assert_line "${PROFILE}/kdeglobals" 'font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    assert_line "${f}" 'widgetStyle=kvantum'
done
assert_line /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/defaults 'widgetStyle=kvantum'
for lnf in dusk ember graphite macdusk; do
    assert_line "/usr/share/plasma/look-and-feel/org.novrin.${lnf}.desktop/contents/defaults" 'widgetStyle=kvantum'
done
# R39: the Novrin Glass looks, their colour schemes and wallpapers (Signature layout like the others).
for style in Navy Violet Emerald Ember; do
    lnf="/usr/share/plasma/look-and-feel/org.novrin.glass-${style,,}.desktop"
    test -s "${lnf}/metadata.json" || { echo "Novrin Glass ${style} Global Theme missing" >&2; exit 1; }
    test -s "${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js" || { echo "Novrin Glass ${style} layout missing" >&2; exit 1; }
    assert_line "${lnf}/contents/defaults" 'widgetStyle=kvantum'
    assert_line "${lnf}/contents/defaults" "ColorScheme=NovrinGlass${style}"
    assert_line "${lnf}/contents/defaults" "Image=NovrinGlass${style}"
    assert_line "${lnf}/contents/defaults" 'name=novrin-glass'
    assert_line "${lnf}/contents/defaults" 'theme=__aurorae__svg__NovrinGlass'
    test -s "/usr/share/color-schemes/NovrinGlass${style}.colors" || { echo "colour scheme NovrinGlass${style} missing" >&2; exit 1; }
    test -s "/usr/share/wallpapers/NovrinGlass${style}/contents/images/3840x2160.png" || { echo "wallpaper NovrinGlass${style} missing" >&2; exit 1; }
    kv="/usr/share/Kvantum/NovrinGlass${style}"
    { test -s "${kv}/NovrinGlass${style}.kvconfig" && test -s "${kv}/NovrinGlass${style}.svg"; } \
        || { echo "Kvantum theme NovrinGlass${style} incomplete" >&2; exit 1; }
    [[ "$(readlink -f "${kv}Dark/NovrinGlass${style}Dark.svg")" == "${kv}/NovrinGlass${style}.svg" ]] \
        || { echo "Kvantum alias NovrinGlass${style}Dark missing" >&2; exit 1; }
done
# R39-2: the glass looks' Plasma style (asserted with novrin-mac above) and window frame.
for f in metadata.desktop NovrinGlassrc decoration.svg close.svg minimize.svg maximize.svg restore.svg; do
    test -s "/usr/share/aurorae/themes/NovrinGlass/${f}" || { echo "window frame NovrinGlass missing ${f}" >&2; exit 1; }
done
test -s /usr/share/plasma/desktoptheme/novrin-glass/translucent/dialogs/background.svg \
    || { echo "Plasma style novrin-glass missing" >&2; exit 1; }
# Release A: the Novrin Lucent looks (light and dark), their colour schemes, window frames and
# application styles; the Plasma style novrin-lucent is asserted with novrin-mac above.
for theme in NovrinLucent NovrinLucentDark; do
    lnf="/usr/share/plasma/look-and-feel/org.novrin.lucent.desktop"
    [[ "${theme}" == *Dark ]] && lnf="/usr/share/plasma/look-and-feel/org.novrin.lucent-dark.desktop"
    test -s "${lnf}/metadata.json" || { echo "Novrin Lucent Global Theme ${lnf##*/} missing" >&2; exit 1; }
    assert_line "${lnf}/contents/defaults" 'widgetStyle=kvantum'
    assert_line "${lnf}/contents/defaults" "ColorScheme=${theme}"
    assert_line "${lnf}/contents/defaults" 'name=novrin-lucent'
    assert_line "${lnf}/contents/defaults" "theme=__aurorae__svg__${theme}"
    test -s "/usr/share/color-schemes/${theme}.colors" || { echo "colour scheme ${theme} missing" >&2; exit 1; }
    for f in metadata.desktop "${theme}rc" decoration.svg close.svg minimize.svg maximize.svg restore.svg; do
        test -s "/usr/share/aurorae/themes/${theme}/${f}" || { echo "window frame ${theme} missing ${f}" >&2; exit 1; }
    done
    { test -s "/usr/share/Kvantum/${theme}/${theme}.kvconfig" && test -s "/usr/share/Kvantum/${theme}/${theme}.svg"; } \
        || { echo "Kvantum theme ${theme} incomplete" >&2; exit 1; }
done
for pair in "${KV_ALIASES[@]}"; do   # every <Theme>Dark alias resolves to a non-empty theme
    { test -s "/usr/share/Kvantum/${pair%%:*}/${pair%%:*}.kvconfig" && test -s "/usr/share/Kvantum/${pair%%:*}/${pair%%:*}.svg" \
        && [[ "$(readlink -f "/usr/share/Kvantum/${pair%%:*}/${pair%%:*}.svg")" == "/usr/share/Kvantum/${pair#*:}/${pair#*:}.svg" ]]; } \
        || { echo "Kvantum alias ${pair} is broken" >&2; exit 1; }
done
[[ "${KV_ALIASES[*]}" == *NovrinMacDuskDark:NovrinMacDusk* && "${KV_ALIASES[*]}" == *NovrinMacDawnDark:NovrinMacDusk* ]] \
    || { echo "Kvantum Mac aliases missing" >&2; exit 1; }
assert_line /etc/xdg/Kvantum/kvantum.kvconfig 'theme=Novrin'
[[ "$(find /usr/share/Kvantum -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | paste -sd,)" == "$(printf '%s\n' "${KV_THEMES[@]}" | sort | paste -sd,)" ]] || { echo "unexpected Kvantum themes installed" >&2; exit 1; }
for theme in "${KV_THEMES[@]}"; do
    test -s "/usr/share/Kvantum/${theme}/${theme}.svg" && test -s "/usr/share/Kvantum/${theme}/${theme}.kvconfig"
done
assert_line "${PROFILE}/plasmarc" 'name=novrin'
for f in /etc/xdg/dolphinrc "${PROFILE}/dolphinrc"; do
    assert_line "${f}" 'ShowSelectionToggle=false'
    assert_line "${f}" 'IconSize=16'
    assert_line "${f}" 'ToolButtonStyle=IconOnly'
    grep -qxF '[MainWindow][Toolbar mainToolBar]' "${f}" || { echo "${f}: Dolphin toolbar group missing" >&2; exit 1; }
done
for f in /etc/xdg/kcminputrc "${PROFILE}/kcminputrc"; do
    assert_line "${f}" 'cursorTheme=NovrinCursors'
    assert_line "${f}" 'NumLock=0'
done
for lnf in org.novrin.dawn.desktop org.novrin.dusk.desktop org.novrin.coast.desktop org.novrin.sage.desktop org.novrin.ember.desktop org.novrin.graphite.desktop; do
    assert_line "/usr/share/plasma/look-and-feel/${lnf}/contents/defaults" 'name=novrin'
    if grep -q 'org.kde.plasma.pager' "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"; then
        echo "${lnf} layout still uses the stock pager" >&2; exit 1
    fi
done
for f in metadata.json plasmarc widgets/panel-background.svg dialogs/background.svg widgets/tooltip.svg \
         widgets/background.svg solid/widgets/panel-background.svg solid/dialogs/background.svg \
         translucent/widgets/panel-background.svg translucent/dialogs/background.svg; do
    test -s "/usr/share/plasma/desktoptheme/novrin/${f}" || { echo "Novrin Plasma theme missing ${f}" >&2; exit 1; }
done
test -s /usr/share/plasma/plasmoids/org.novrin.workspaces/contents/ui/main.qml
assert_line "${PROFILE}/kwinrc" 'theme=__aurorae__svg__NovrinDawn'
assert_line /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/defaults 'theme=__aurorae__svg__NovrinDawn'
assert_line /usr/share/plasma/look-and-feel/org.novrin.dusk.desktop/contents/defaults 'theme=__aurorae__svg__NovrinDusk'
grep -q 'org.novrin.controlcentre' /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js
test -x /usr/bin/novrin-quick
grep -q '^ *motion)' /usr/bin/novrin-quick || { echo "novrin-quick has no motion styles" >&2; exit 1; }
if novrin_has_echo; then
test -s /usr/share/applications/org.novrin.echo.desktop
[[ ! -e /usr/share/applications/org.novrin.echo-native.desktop ]] || { echo "a second native ECHO launcher" >&2; exit 1; }
[[ ! -e /usr/share/applications/org.novrin.echo-android.desktop && ! -e /usr/bin/novrin-echo ]] \
    || { echo "the Android ECHO (E15: removed) is still installed" >&2; exit 1; }
for f in aevora-echo-native-launcher aevora-echo-android-cleanup; do
    { test -s "/usr/share/kconf_update/${f}.upd" && test -s "/usr/share/kconf_update/${f}.py"; } \
        || { echo "one-time ECHO update ${f} missing" >&2; exit 1; }
done
fi  # novrin_has_echo
# >>> novrin_has_echo: ECHO per edition. Normal has the app; Server has none of it (test-echo-edition.sh).
if novrin_has_echo; then
    for p in /usr/bin/novrin-echo-native /usr/share/applications/org.novrin.echo.desktop /usr/share/plasma/plasmoids/org.novrin.askecho; do
        [[ -e "${p}" ]] || { echo "Normal edition: ECHO's ${p} is missing" >&2; exit 1; }
    done
else
    for p in /usr/bin/novrin-echo-native /usr/bin/novrin-echo-pet /usr/libexec/novrin/novrin-echo-daemon \
             /usr/share/applications/org.novrin.echo.desktop /usr/share/plasma/plasmoids/org.novrin.askecho \
             /usr/share/novrin/echo /usr/lib/novrin/echo /usr/libexec/novrin/echo-llama /usr/libexec/novrin/echo-llama-server \
             /usr/libexec/novrin/echo-whisper /usr/libexec/novrin/echo-whisper-cli \
             /usr/share/kconf_update/aevora-echo-native-launcher.upd /usr/share/kconf_update/aevora-echo-android-cleanup.upd; do
        [[ ! -e "${p}" && ! -L "${p}" ]] || { echo "Server edition: ECHO's ${p} is installed" >&2; exit 1; }
    done
    for f in "${RUNTIME}"/compat/bin/* "${RUNTIME}"/compat/applications/*.desktop; do  # ECHO's old names (compat)
        grep -q -E '^(exec novrin-echo-|Icon=org\.novrin\.echo$)' "${f}" || continue
        [[ ! -e "/usr/bin/${f##*/}" && ! -e "/usr/share/applications/${f##*/}" ]] \
            || { echo "Server edition: ECHO's old name ${f##*/} is installed" >&2; exit 1; }
    done
    ECHO_LEFT="$(find /usr/share/icons/hicolor -name 'org.novrin.echo.png')"
    [[ -z "${ECHO_LEFT}" ]] || { echo "Server edition: ECHO's icons are installed: ${ECHO_LEFT}" >&2; exit 1; }
    # The browser: no ECHO side panel (no CRX, no update manifest), no novrin-echo: handler, nothing
    # calling "novrin-home ask-url", and the one forcelist naming uBlock Origin Lite alone (pack-echo.py --no-echo).
    for p in /usr/share/novrin/chromium/echo /usr/share/novrin/brave/echo \
             /usr/share/applications/org.novrin.echo-link.desktop /usr/share/applications/org.*.echo-link.desktop; do  # old name too
        [[ ! -e "${p}" && ! -L "${p}" ]] || { echo "Server edition: ECHO's ${p} is installed" >&2; exit 1; }
    done
    ECHO_LEFT="$(find /usr/share/novrin -name '*.crx')"
    [[ -z "${ECHO_LEFT}" ]] || { echo "Server edition: an ECHO extension is installed: ${ECHO_LEFT}" >&2; exit 1; }
    ! grep -q 'novrin-echo' /etc/xdg/kde-mimeapps.list || { echo "Server edition: kde-mimeapps.list names the novrin-echo: handler" >&2; exit 1; }
    ! grep -rqsF 'novrin-home ask-url' /usr/share/applications /etc/xdg || { echo "Server edition: something still runs novrin-home ask-url" >&2; exit 1; }
    python3 -I - <<'PY'
import json, pathlib, sys
UBLOCK = "ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"
for f in ("/usr/share/novrin/chromium/policies/managed/novrin-echo.json", "/etc/opt/chrome/policies/managed/novrin-echo.json"):
    if json.loads(pathlib.Path(f).read_text(encoding="utf-8")) != {"ExtensionInstallForcelist": [UBLOCK]}:
        sys.exit(f"Server edition: {f} is not uBlock Origin Lite's forcelist alone")
for d in ("/usr/share/novrin/chromium/policies", "/etc/opt/chrome/policies", "/etc/brave/policies"):
    for f in pathlib.Path(d).rglob("*.json"):
        if any(w in f.read_text(encoding="utf-8") for w in ("novrin-echo", "chrome-extension://", "/echo/")):
            sys.exit(f"Server edition: {f} names ECHO")
PY
fi  # novrin_has_echo
# <<< novrin_has_echo
# >>> novrin_has_desktop_apps: R42, the desktop apps Server leaves out; Normal keeps them all (test-server-apps.sh).
if novrin_has_desktop_apps; then
    for p in /usr/share/applications/org.novrin.ai.deepseek.desktop /usr/share/applications/org.novrin.ai.perplexity.desktop \
             /usr/share/applications/org.novrin.ai.install-local.desktop /usr/share/applications/org.novrin.bundle.developer.desktop \
             /usr/share/applications/org.novrin.bundle.engineering.desktop /usr/share/applications/org.novrin.vscode.desktop \
             /usr/bin/novrin-vscode /usr/share/flatpak/preinstall.d/novrin-vscode.preinstall \
             /usr/share/icons/hicolor/scalable/apps/org.novrin.ai.deepseek.svg /usr/share/icons/hicolor/scalable/apps/org.novrin.ai.perplexity.svg \
             /usr/share/icons/hicolor/scalable/apps/org.novrin.ai.vscode.svg /usr/bin/waydroid /usr/lib/systemd/system/waydroid-container.service \
             /usr/lib/tmpfiles.d/novrin-waydroid.conf /usr/share/licenses/novrin/waydroid.txt \
             /usr/share/flatpak/preinstall.d/novrin-media.preinstall /usr/share/flatpak/preinstall.d/novrin-bottles.preinstall \
             /usr/share/applications/org.novrin.netflix.desktop /usr/share/icons/hicolor/scalable/apps/org.novrin.netflix.svg; do
        [[ -e "${p}" ]] || { echo "Normal edition: ${p} is missing" >&2; exit 1; }
    done
    grep -qF 'novrin-bundle --choose ai' /usr/bin/novrin-welcome || { echo "Normal edition: the tour has no local AI step" >&2; exit 1; }
    [[ "$(grep -c -E '^(video/[^=]*=org\.videolan\.VLC|audio/[^=]*=org\.kde\.elisa)\.desktop;?$' /etc/xdg/kde-mimeapps.list)" -eq 50 ]] \
        || { echo "Normal edition: kde-mimeapps.list lacks its VLC and Elisa lines" >&2; exit 1; }
    firewall-offline-cmd --zone=trusted --query-interface=waydroid0 >/dev/null || { echo "Normal edition: waydroid0 is not trusted" >&2; exit 1; }
    ! grep -qx 'NoDisplay=true' /usr/share/applications/org.kde.plasma.emojier.desktop || { echo "Normal edition: the Emoji Selector is hidden" >&2; exit 1; }
else
    for p in /usr/share/applications/org.novrin.ai.deepseek.desktop /usr/share/applications/org.novrin.ai.perplexity.desktop \
             /usr/share/applications/org.novrin.ai.install-local.desktop /usr/share/applications/org.novrin.bundle.developer.desktop \
             /usr/share/applications/org.novrin.bundle.engineering.desktop /usr/share/applications/org.novrin.vscode.desktop \
             /usr/bin/novrin-vscode /usr/share/flatpak/preinstall.d/novrin-vscode.preinstall \
             /usr/share/icons/hicolor/scalable/apps/org.novrin.ai.deepseek.svg /usr/share/icons/hicolor/scalable/apps/org.novrin.ai.perplexity.svg \
             /usr/share/icons/hicolor/scalable/apps/org.novrin.ai.vscode.svg /usr/bin/waydroid /usr/lib/systemd/system/waydroid-container.service \
             /usr/lib/tmpfiles.d/novrin-waydroid.conf /usr/share/licenses/novrin/waydroid.txt \
             /usr/share/flatpak/preinstall.d/novrin-media.preinstall /usr/share/flatpak/preinstall.d/novrin-bottles.preinstall \
             /usr/share/applications/org.novrin.netflix.desktop /usr/share/icons/hicolor/scalable/apps/org.novrin.netflix.svg; do
        [[ ! -e "${p}" && ! -L "${p}" ]] || { echo "Server edition: ${p} is installed" >&2; exit 1; }
    done
    ! rpm -q waydroid >/dev/null 2>&1 || { echo "Server edition: waydroid is installed" >&2; exit 1; }
    ! firewall-offline-cmd --zone=trusted --query-interface=waydroid0 >/dev/null 2>&1 || { echo "Server edition: waydroid0 is trusted" >&2; exit 1; }
    ! grep -qiE 'vlc|elisa' /etc/xdg/kde-mimeapps.list || { echo "Server edition: kde-mimeapps.list names VLC or Elisa" >&2; exit 1; }
    ! grep -rqsE 'com\.usebottles\.bottles|org\.videolan\.VLC|org\.kde\.elisa|com\.visualstudio\.code' /usr/share/flatpak/preinstall.d \
        || { echo "Server edition: a preinstall names Bottles, VLC, Elisa or VS Code" >&2; exit 1; }
    if grep -qF 'novrin-bundle' /usr/bin/novrin-welcome || ! bash -n /usr/bin/novrin-welcome; then echo "Server edition: the tour still offers local AI apps" >&2; exit 1; fi
    ! grep -rlsE '^Exec=novrin-bundle|^Exec=novrin-web-app (deepseek|perplexity|netflix)$' /usr/share/applications /etc/xdg/autostart \
        || { echo "Server edition: an entry above still offers a removed app" >&2; exit 1; }
    for f in "${RUNTIME}"/compat/bin/* "${RUNTIME}"/compat/applications/*.desktop; do  # their old names (compat)
        grep -q -E '^(exec novrin-vscode |exec novrin-run-exe |Exec=novrin-vscode$|Exec=novrin-run-exe %f$|Exec=novrin-web-app (deepseek|perplexity|netflix)$|Exec=novrin-bundle --choose (ai|developer|engineering)$)' "${f}" || continue
        [[ ! -e "/usr/bin/${f##*/}" && ! -e "/usr/share/applications/${f##*/}" ]] || { echo "Server edition: old name ${f##*/} is installed" >&2; exit 1; }
    done
    assert_line /usr/share/applications/org.kde.plasma.emojier.desktop 'NoDisplay=true'
    if rpm -q Sunshine > /dev/null || [[ -e /usr/lib/systemd/user/app-dev.lizardbyte.app.Sunshine.service ]] \
        || compgen -G '/usr/share/applications/dev.lizardbyte.app.Sunshine*.desktop' > /dev/null; then
        echo "Server edition: Sunshine is installed" >&2; exit 1
    fi
    ! grep -qF 'Install Local AI Apps' /usr/bin/novrin-welcome || { echo "Server edition: the tour names Install Local AI Apps" >&2; exit 1; }
    ICONS_LEFT="$(find /usr/share/icons -name 'org.novrin.ai.deepseek.svg' -o -name 'org.novrin.ai.perplexity.svg' -o -name 'org.novrin.ai.vscode.svg' -o -name 'org.novrin.netflix.svg')"
    [[ -z "${ICONS_LEFT}" ]] || { echo "Server edition: icons of removed apps: ${ICONS_LEFT}" >&2; exit 1; }
fi  # novrin_has_desktop_apps
# <<< novrin_has_desktop_apps
if novrin_has_desktop_apps; then
# Every Waydroid/LXC folder in /var is also created at boot (machines that update into this image).
for d in /var/lib/lxc /var/lib/lxcfs /var/lib/waydroid; do
    grep -qE "^d ${d} " /usr/lib/tmpfiles.d/novrin-waydroid.conf || { echo "no tmpfiles entry for ${d}" >&2; exit 1; }
done
[[ "$(systemctl is-enabled waydroid-container.service)" == enabled ]] \
    || { echo "waydroid-container.service is not enabled" >&2; exit 1; }
fi  # novrin_has_desktop_apps
for tool in kdialog pkexec python3 git; do
    command -v "${tool}" >/dev/null || { echo "${tool} missing: Novrin's helpers need it" >&2; exit 1; }
done
# Kvantum and other packages installed above bring colour schemes too: remove all but Novrin's.
find /usr/share/color-schemes -maxdepth 1 -type f -name '*.colors' ! -name 'Novrin*.colors' -delete
[[ -z "$(find /usr/share/color-schemes -maxdepth 1 -name '*.colors' ! -name 'Novrin*.colors')" ]] || { echo "stock colour schemes still installed" >&2; exit 1; }
# Release B: Novrin Golden Gate, Novrin Lucent's icons: WhiteSur's app icons (GPL-3.0) with a glass
# polish baked into PNGs (QtSvg cannot draw SVG filters), for every app installed above plus the
# dock's. Four themes: light, dark (a few pale icons inverted, hue kept), tinted and clear; each
# carries WhiteSur's COPYING and a NOTICE. Runs before prune-looks.py, which keeps Novrin* themes
# and checks the Lucent looks name an installed icon theme. Image cost: sizes x icons x 4 PNGs;
# measured on a Novrin host: 8 sizes (16 to 256) x about 60 icons x 4 themes, about 7 MB.
require_file "${RUNTIME}/tools/make-goldengate-icons.py"
python3 -I "${RUNTIME}/tools/make-goldengate-icons.py" --src /usr/share/icons/WhiteSur --out /usr/share/icons \
    --applications /usr/share/applications --license /tmp/novrin-whitesur-COPYING \
    --status-from /usr/share/icons/Novrin/scalable/status /usr/share/icons/NovrinDark/scalable/status \
    --source-note "vinceliuice/WhiteSur-icon-theme ${WHITESUR_ICONS_TAG} (${WHITESUR_ICONS_COMMIT})" \
    --extra org.kde.dolphin system-file-manager org.kde.konsole utilities-terminal systemsettings preferences-system \
            plasmadiscover org.kde.discover brave-browser libreoffice-writer libreoffice-calc org.kde.kate org.kde.elisa \
    --dark-invert brave-browser com.brave.Browser
rm -f /tmp/novrin-whitesur-COPYING
for gg in NovrinGoldenGate:WhiteSur NovrinGoldenGate-Dark:WhiteSur-dark NovrinGoldenGate-Tinted:WhiteSur-dark NovrinGoldenGate-Clear:WhiteSur-dark; do
    theme="/usr/share/icons/${gg%%:*}"
    gtk-update-icon-cache -f "${theme}" 2>/dev/null || true
    assert_line "${theme}/index.theme" "Inherits=${gg#*:}"
    { test -s "${theme}/COPYING" && grep -q 'vinceliuice' "${theme}/NOTICE"; } || { echo "Golden Gate ${theme}: COPYING or NOTICE missing" >&2; exit 1; }
    test -s "${theme}/status/battery-050.svg" || { echo "Golden Gate ${theme}: Novrin's status icons not linked" >&2; exit 1; }
    for icon in org.kde.dolphin org.kde.konsole systemsettings; do
        test -s "${theme}/apps/64/${icon}.png" || { echo "Golden Gate ${theme}: ${icon} not rendered" >&2; exit 1; }
    done
    [[ -z "$(find "${theme}/apps" -iname 'org.novrin.*' -o -iname 'novrin*')" ]] || { echo "Golden Gate ${theme}: draws a Novrin app" >&2; exit 1; }
done
# R5-looks (Dele, 6 Dec: "remove all the old themes from fedora era"): every theme list offers
# Novrin's looks only. Allow-lists, logged removals and reference checks in prune-looks.py;
# Plasma's own fallbacks (Breeze Global Theme, "default" Plasma style, Breeze icons, Breeze
# cursors) stay, hidden where Plasma allows it. Runs after every package that ships looks.
python3 /ctx/prune-looks.py /
for lnf in org.novrin.dawn.desktop org.novrin.dusk.desktop org.novrin.coast.desktop org.novrin.sage.desktop org.novrin.ember.desktop org.novrin.graphite.desktop org.novrin.mac.desktop org.novrin.macdusk.desktop org.novrin.eleven.desktop; do
    { test -s "/usr/share/plasma/look-and-feel/${lnf}/metadata.json" && test -s "/usr/share/plasma/look-and-feel/${lnf}/contents/defaults"; } \
        || { echo "Novrin Global Theme ${lnf} missing after pruning" >&2; exit 1; }
done
for lnf in org.novrin.glass-navy.desktop org.novrin.glass-violet.desktop org.novrin.glass-emerald.desktop org.novrin.glass-ember.desktop org.novrin.lucent.desktop org.novrin.lucent-dark.desktop; do   # R39, Release A
    test -s "/usr/share/plasma/look-and-feel/${lnf}/contents/defaults" || { echo "Novrin Global Theme ${lnf} missing after pruning" >&2; exit 1; }
done
test -s /usr/share/plasma/look-and-feel/org.kde.breeze.desktop/metadata.json || { echo "Breeze fallback Global Theme removed" >&2; exit 1; }
test -d /usr/share/plasma/desktoptheme/default || { echo "fallback Plasma style removed" >&2; exit 1; }
for theme in breeze breeze-dark; do
    assert_line "/usr/share/icons/${theme}/index.theme" 'Hidden=true'
done
test -d /usr/share/icons/breeze_cursors/cursors || { echo "Breeze cursors removed" >&2; exit 1; }
test -s /usr/share/wallpapers/Novrin/contents/images/3840x2160.png || { echo "Novrin wallpaper removed" >&2; exit 1; }
[[ "$(readlink /usr/share/wallpapers/Next)" == Novrin ]] || { echo "Next wallpaper is not the Novrin link" >&2; exit 1; }
assert_line /usr/share/plasma/look-and-feel/org.novrin.mac.desktop/contents/defaults 'theme=__aurorae__svg__WhiteSur'
assert_line /usr/share/plasma/look-and-feel/org.novrin.macdusk.desktop/contents/defaults 'theme=__aurorae__svg__WhiteSur-dark'
assert_line /usr/share/plasma/look-and-feel/org.novrin.macdusk.desktop/contents/defaults 'Theme=WhiteSur-dark'
assert_line /usr/share/plasma/look-and-feel/org.novrin.macdusk.desktop/contents/defaults 'ColorScheme=NovrinDusk'
test -s /usr/share/icons/WhiteSur-dark/index.theme || { echo "WhiteSur-dark icons missing" >&2; exit 1; }
test -x /usr/bin/novrin-home && test -s /usr/share/plasma/plasmoids/org.novrin.home/contents/ui/main.qml
grep -q '"org.kde.plasma.launchermenu"' /usr/share/plasma/plasmoids/org.novrin.home/metadata.json
for lnf in org.novrin.dawn.desktop org.novrin.dusk.desktop; do
    layout="/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
    if ! grep -q 'org.novrin.home' "${layout}" || grep -q 'org.kde.plasma.kickoff' "${layout}"; then
        echo "${lnf} layout does not use Novrin Home" >&2; exit 1
    fi
done
# Novrin Dock: every file of the plasmoid, its helper and one-time update, and the Signature
# layouts (Dawn, Dusk) use it rather than Plasma's Icons-only Task Manager.
# Every script main.qml imports must be installed (R8-1), and the installed tree must be the source tree.
grep -o 'import "\.\./code/[^"]*"' /usr/share/plasma/plasmoids/org.novrin.dock/contents/ui/main.qml | sed 's/import "\.\.\///; s/"$//' | while read -r js; do
    test -s "/usr/share/plasma/plasmoids/org.novrin.dock/contents/${js}" || { echo "dock main.qml imports ${js}, not installed" >&2; exit 1; }
done
# R21: the dock imports the stacks' script from the sibling org.novrin.stack package; a missing
# import is a compile error that takes the whole dock away, so each one must resolve.
grep -o 'import "\.\./\.\./\.\./[^"]*"' /usr/share/plasma/plasmoids/org.novrin.dock/contents/ui/main.qml | sed 's/^import "//; s/"$//' | while read -r rel; do
    test -s "/usr/share/plasma/plasmoids/org.novrin.dock/contents/ui/${rel}" || { echo "dock main.qml imports ${rel}, not installed" >&2; exit 1; }
done
for plasmoid in org.novrin.dock org.novrin.dockstrut org.novrin.home org.novrin.workspaces org.novrin.controlcentre org.novrin.files org.novrin.start \
                org.novrin.storage org.novrin.today org.novrin.sysmon org.novrin.askecho org.novrin.weather org.novrin.power-widget \
                org.novrin.stack; do
    novrin_has_echo || [[ "${plasmoid}" != org.novrin.askecho ]] || continue
    [[ "$(cd "${RUNTIME}/plasmoids/${plasmoid}" && find . -type f | sort)" == "$(cd "/usr/share/plasma/plasmoids/${plasmoid}" && find . -type f | sort)" ]] \
        || { echo "installed ${plasmoid} differs from its source tree" >&2; exit 1; }
done
for f in "${NOVRIN_DOCK_FILES[@]}"; do
    test -s "/usr/share/plasma/plasmoids/org.novrin.dock/${f}" || { echo "Novrin Dock missing ${f}" >&2; exit 1; }
done
grep -q '"Id": "org.novrin.dock"' /usr/share/plasma/plasmoids/org.novrin.dock/metadata.json \
    || { echo "Novrin Dock metadata has the wrong id" >&2; exit 1; }
# Novrin desktop widgets: right ids, and the layouts and the one-time update place them.
for plasmoid in org.novrin.today org.novrin.sysmon org.novrin.askecho org.novrin.weather org.novrin.power-widget; do
    novrin_has_echo || [[ "${plasmoid}" != org.novrin.askecho ]] || continue
    { test -s "/usr/share/plasma/plasmoids/${plasmoid}/contents/ui/main.qml" \
        && grep -q "\"Id\": \"${plasmoid}\"" "/usr/share/plasma/plasmoids/${plasmoid}/metadata.json"; } \
        || { echo "${plasmoid} missing or has the wrong id" >&2; exit 1; }
done
for lnf in org.novrin.dawn.desktop org.novrin.eleven.desktop; do
    { grep -q '\["org.novrin.sysmon", 230, 13\]' "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js" \
        && grep -q '\["org.novrin.weather", 190, 21\]' "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"; } \
        || { echo "${lnf} layout does not place the Novrin desktop widgets" >&2; exit 1; }
done
grep -q '^print("novrin-widgets: " + novrinAddDesktopWidgets());' "${PLASMA_UPDATES}/aevora-2026-12-widgets.js" \
    || { echo "Novrin desktop widgets update script missing" >&2; exit 1; }
grep -q '^print("novrin-weather-power: " + novrinAddDesktopWidgets(21));' "${PLASMA_UPDATES}/aevora-2026-12-weather-power.js" \
    || { echo "Novrin Weather and Battery update script missing" >&2; exit 1; }
# Novrin Weather's "Use my location" (Release twenty-two): QtPositioning's QML module and its GeoClue
# backend (qt6-qtpositioning, in the base image) and GeoClue itself (geoclue2).
{ test -s /usr/lib64/qt6/plugins/position/libqtposition_geoclue2.so && test -s /usr/lib64/qt6/qml/QtPositioning/qmldir \
    && rpm -q geoclue2 >/dev/null; } \
    || { echo "Novrin Weather: QtPositioning's GeoClue backend or GeoClue missing" >&2; exit 1; }
{ test -s /usr/lib/novrin/dock-apply.js && grep -q 'novrin-dock: apply' /usr/lib/novrin/dock-apply.js; } \
    || { echo "novrin-dock apply script missing" >&2; exit 1; }
{ test -x /usr/bin/novrin-dock && test -s "${PLASMA_UPDATES}/aevora-2026-12-dock.js"; } \
    || { echo "novrin-dock or its update script missing" >&2; exit 1; }
for lnf in org.novrin.dawn.desktop org.novrin.dusk.desktop; do
    layout="/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
    # The layout may read pins from an old Icons-only Task Manager (R7-4); it must not add one.
    if ! grep -q 'addWidget("org.novrin.dock")' "${layout}" || ! grep -q 'addWidget("org.novrin.dockstrut")' "${layout}" \
        || grep -q 'addWidget("org.kde.plasma.icontasks")' "${layout}"; then
        echo "${lnf} layout does not use the Novrin Dock" >&2; exit 1
    fi
done
test -x /usr/bin/novrin-files && test -s /usr/share/plasma/plasmoids/org.novrin.files/contents/ui/FilesView.qml
# Novrin Files opens the folder it is given: the entry runs `novrin-files open %u`, which hands the
# folder to the plasmoid as plasmawindowed arguments (FIXES D6).
assert_line /usr/share/applications/org.novrin.files.desktop 'Exec=novrin-files open %u'
{ grep -q '^def open_args' /usr/bin/novrin-files \
    && grep -q 'onExternalData:' /usr/share/plasma/plasmoids/org.novrin.files/contents/ui/main.qml; } \
    || { echo "Novrin Files cannot be opened at a folder" >&2; exit 1; }
test -x /usr/bin/novrin-storage
head -n 1 /usr/bin/novrin-storage | grep -qx '#!/usr/bin/python3'
python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' /usr/bin/novrin-storage
grep -q '"Id": "org.novrin.storage"' /usr/share/plasma/plasmoids/org.novrin.storage/metadata.json \
    || { echo "Novrin Storage metadata has the wrong id" >&2; exit 1; }
grep -q '"X-Plasma-NotificationArea": "true"' /usr/share/plasma/plasmoids/org.novrin.storage/metadata.json \
    || { echo "Novrin Storage (org.novrin.storage) is not a system tray entry" >&2; exit 1; }
assert_line /usr/share/applications/org.novrin.storage.desktop 'Exec=plasmawindowed org.novrin.storage'
grep -q '"Id": "org.novrin.shield"' /usr/share/plasma/plasmoids/org.novrin.shield/metadata.json \
    || { echo "Novrin Shield metadata has the wrong id" >&2; exit 1; }
grep -q '"X-Plasma-NotificationArea": "true"' /usr/share/plasma/plasmoids/org.novrin.shield/metadata.json \
    || { echo "Novrin Shield (org.novrin.shield) is not a system tray entry" >&2; exit 1; }
assert_line /usr/share/applications/org.novrin.shield.desktop 'Exec=plasmawindowed org.novrin.shield'
# Shield's app kit: FullView imports "kit". Since Shield 1.2.0 and VPN 1.3.0 each app keeps its own
# version of the kit (its hero card, its tokens; Shield adds ScoreRing), so the two are not compared.
for f in Fill GlassTile HeroCard NovrinBackdrop NovrinSwitch RoundAction StatusDot Tokens; do
    test -s "/usr/share/plasma/plasmoids/org.novrin.shield/contents/ui/kit/${f}.qml" \
        || { echo "Novrin Shield kit ${f}.qml is not installed" >&2; exit 1; }
done
grep -q '"Id": "org.novrin.vpn"' /usr/share/plasma/plasmoids/org.novrin.vpn/metadata.json \
    || { echo "Novrin VPN metadata has the wrong id" >&2; exit 1; }
grep -q '"X-Plasma-NotificationArea": "true"' /usr/share/plasma/plasmoids/org.novrin.vpn/metadata.json \
    || { echo "Novrin VPN (org.novrin.vpn) is not a system tray entry" >&2; exit 1; }
assert_line /usr/share/applications/org.novrin.vpn.desktop 'Exec=plasmawindowed org.novrin.vpn'
# R32: Novrin Memory Guard: a tray entry with its own window, and its watchdog started for every
# user by the RPM's user preset (%systemd_user_post at install).
grep -q '"Id": "org.novrin.memoryguard"' /usr/share/plasma/plasmoids/org.novrin.memoryguard/metadata.json \
    || { echo "Novrin Memory Guard metadata has the wrong id" >&2; exit 1; }
grep -q '"X-Plasma-NotificationArea": "true"' /usr/share/plasma/plasmoids/org.novrin.memoryguard/metadata.json \
    || { echo "Novrin Memory Guard (org.novrin.memoryguard) is not a system tray entry" >&2; exit 1; }
assert_line /usr/share/applications/org.novrin.memoryguard.desktop 'Exec=plasmawindowed org.novrin.memoryguard'
test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-memory-guard.service \
    || { echo "the Memory Guard watchdog is not enabled for every user" >&2; exit 1; }
! grep -qE '^Memory(High|Max)=' /usr/lib/systemd/user/novrin-memory-guard.service \
    || { echo "the Memory Guard unit has a memory ceiling: under R28's oomd it would be the one killed" >&2; exit 1; }
# R21: each window's rule names the class exactly, the title the plasmoid's name exactly, and the
# entry the window opens from, which is installed.
python3 - /etc/xdg/kwinrulesrc <<'PY_RULES' || { echo "Shield's, VPN's, Storage's, Files' or Memory Guard's window would show as Plasma Windowed in the dock" >&2; exit 1; }
import configparser, json, pathlib, sys
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
c.read(sys.argv[1])
for app in ("shield", "vpn", "storage", "files", "memoryguard"):
    name = json.loads(pathlib.Path(f"/usr/share/plasma/plasmoids/org.novrin.{app}/metadata.json").read_text())["KPlugin"]["Name"]
    want = {"wmclass": "org.kde.plasmawindowed", "wmclassmatch": "1", "title": name, "titlematch": "1",
            "desktopfile": f"org.novrin.{app}", "desktopfilerule": "2"}
    if not any(all(c[g].get(k) == v for k, v in want.items()) for g in c.sections()):
        sys.exit(f"no window rule for org.novrin.{app}")
    if not pathlib.Path(f"/usr/share/applications/org.novrin.{app}.desktop").is_file():
        sys.exit(f"org.novrin.{app}.desktop missing")
PY_RULES
# The VPN app's kit: its FullView imports "kit".
for f in Fill GlassTile HeroCard NovrinBackdrop NovrinSwitch RoundAction StatusDot Tokens; do
    test -s "/usr/share/plasma/plasmoids/org.novrin.vpn/contents/ui/kit/${f}.qml" \
        || { echo "Novrin VPN kit ${f}.qml is not installed" >&2; exit 1; }
done
if ! command -v plasmawindowed >/dev/null || ! command -v gio >/dev/null; then
    echo "Novrin Files needs plasmawindowed and gio" >&2
    exit 1
fi
test -s /usr/share/aurorae/themes/NovrinDawn/decoration.svg && test -s /usr/share/aurorae/themes/NovrinDusk/close.svg
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    assert_line "${f}" 'Theme=Novrin'
done
assert_line /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/defaults 'Theme=Novrin'
assert_line /usr/share/plasma/look-and-feel/org.novrin.dusk.desktop/contents/defaults 'Theme=NovrinDark'
assert_line /usr/share/plasma/look-and-feel/org.novrin.graphite.desktop/contents/defaults 'Theme=NovrinDark'
# Per-look tray themes: the look names it, it inherits its base, and it carries the status icons.
for pair in coast:NovrinCoast:Novrin sage:NovrinSage:Novrin ember:NovrinEmber:NovrinDark; do
    IFS=: read -r look theme parent <<< "${pair}"
    assert_line "/usr/share/plasma/look-and-feel/org.novrin.${look}.desktop/contents/defaults" "Theme=${theme}"
    assert_line "/usr/share/icons/${theme}/index.theme" "Inherits=${parent}"
    test -s "/usr/share/icons/${theme}/scalable/status/network-wireless-100-symbolic.svg" \
        || { echo "icon theme ${theme} lacks its tray icons" >&2; exit 1; }
done
for theme in Novrin NovrinDark; do
    for f in index.theme scalable/places/folder.svg scalable/apps/org.novrin.files.svg; do
        test -s "/usr/share/icons/${theme}/${f}" || { echo "icon theme ${theme} incomplete: ${f}" >&2; exit 1; }
    done
done
if novrin_has_desktop_apps; then
test -x /usr/bin/novrin-run-exe
test -s /usr/share/flatpak/preinstall.d/novrin-bottles.preinstall
fi  # novrin_has_desktop_apps
# The Novrin browser is Chrome, the default for web pages, its policies valid. R21: the Chromium
# Flatpak is not preinstalled (flatpak preinstall removes it from machines that have it), and no
# Chromium policy extension is linked into Flatpak.
[[ ! -e /usr/share/flatpak/preinstall.d/novrin-browser.preinstall ]] \
    || { echo "novrin-browser.preinstall is shipped: R21 removed the Chromium preinstall" >&2; exit 1; }
! grep -rqF 'org.chromium.Chromium' /usr/share/flatpak/preinstall.d /etc/flatpak/preinstall.d 2>/dev/null \
    || { echo "org.chromium.Chromium is still preinstalled: R21 removed it" >&2; exit 1; }
[[ ! -e /usr/lib/tmpfiles.d/novrin-chromium-policy.conf ]] \
    || { echo "the Chromium Flatpak policy extension rule is shipped: R21 removed it" >&2; exit 1; }
! grep -rqF 'org.chromium.Chromium' /usr/lib/tmpfiles.d /etc/tmpfiles.d 2>/dev/null \
    || { echo "a tmpfiles rule names org.chromium.Chromium: no Chromium policy extension may be installed" >&2; exit 1; }
[[ ! -e /usr/share/novrin/bundles/browser.list ]] || { echo "the Chromium fallback bundle is shipped: R21 removed it" >&2; exit 1; }
assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/https=com.google.Chrome.desktop;'
assert_line /etc/xdg/kde-mimeapps.list 'text/html=com.google.Chrome.desktop;'
# R19: the removed apps are gone and stay gone; Firefox is not preinstalled, and nothing keeps it
# on machines that already have it.
for p in "${R19_REMOVE[@]}" firefox; do
    ! rpm -q "${p}" >/dev/null || { echo "${p} is installed: R19 removed it" >&2; exit 1; }
done
[[ ! -e /etc/xdg/autostart/input-remapper-autoload.desktop ]] || { echo "input-remapper autostart still shipped" >&2; exit 1; }
[[ -z "$(find /etc/systemd /usr/lib/systemd -name 'input-remapper*' -print -quit)" ]] \
    || { echo "an input-remapper unit or link is still in the image" >&2; exit 1; }
! grep -rqxF '[Flatpak Preinstall org.mozilla.firefox]' /usr/share/flatpak/preinstall.d /etc/flatpak/preinstall.d 2>/dev/null \
    || { echo "org.mozilla.firefox is still preinstalled: R19 removed it" >&2; exit 1; }
[[ ! -e /var/lib/flatpak/app/org.mozilla.firefox ]] || { echo "org.mozilla.firefox is in the image" >&2; exit 1; }
! grep -rqE 'org\.mozilla\.firefox' /etc/xdg/kde-mimeapps.list \
    || { echo "kde-mimeapps.list still names Firefox" >&2; exit 1; }
# R20: the upstream menu favourites reach the browser through preferred://browser (Chrome); none may
# name Chromium or Firefox by id.
! grep -qiE 'chromium|firefox' "${PROFILE}/kicker-extra-favoritesrc" \
    || { echo "kicker-extra-favoritesrc names Chromium or Firefox: use preferred://browser or com.google.Chrome.desktop" >&2; exit 1; }
[[ ! -e /usr/libexec/novrin/novrin-keep-flatpaks && ! -e /etc/flatpak/preinstall.d/novrin-kept.preinstall ]] \
    || { echo "Firefox keep step shipped: it must be removed from existing machines" >&2; exit 1; }
test -s /usr/share/novrin/chromium/start/index.html || { echo "browser start page missing" >&2; exit 1; }
python3 - /usr/share/novrin/chromium/policies/recommended/novrin.json <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
start = "file:///app/chromium/policies/novrin/start/index.html"
if p.get("HomepageLocation") != start or p.get("NewTabPageLocation") != start or p.get("BrowserThemeColor") != "#2F6FEB":
    sys.exit("browser policies do not point at the Novrin start page and colour")
PY
if novrin_has_echo; then
# The ECHO side panel: packed and signed, installed by policy from its own update manifest, its
# links allowed from its own origin only, and the desktop handler for those links registered.
# One check that can fail: the id the generator printed, the one in the policies and the one in
# the update manifest all equal the id the CRX carries (read back from its own header here).
python3 - /usr/share/novrin/chromium "${ECHO_ID}" <<'PY'
import json, struct, sys
root, printed = sys.argv[1:]
crx = open(f"{root}/echo/echo.crx", "rb").read()
if crx[:4] != b"Cr24" or struct.unpack("<II", crx[4:12])[0] != 3:
    sys.exit("ECHO extension is not a CRX3 file")
def varint(buf, i):
    v = shift = 0
    while True:
        b = buf[i]; i += 1; v |= (b & 0x7F) << shift; shift += 7
        if not b & 0x80: return v, i
def field(buf, number):  # the bytes of a length-delimited protobuf field
    i = 0
    while i < len(buf):
        key, i = varint(buf, i); n, i = varint(buf, i)
        if key >> 3 == number: return buf[i:i + n]
        i += n
    sys.exit("ECHO extension header incomplete")
header = crx[12:12 + struct.unpack("<I", crx[8:12])[0]]
ext = field(field(header, 10000), 1).hex().translate(str.maketrans("0123456789abcdef", "abcdefghijklmnop"))
p = json.load(open(f"{root}/policies/managed/novrin-echo.json", encoding="utf-8"))
if printed != ext \
        or p["ExtensionInstallForcelist"] != [f"{ext};file:///app/chromium/policies/novrin/echo/update.xml",
                                              "ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"] \
        or p["AutoLaunchProtocolsFromOrigins"][0]["allowed_origins"] != [f"chrome-extension://{ext}"] \
        or f"<app appid='{ext}'>" not in open(f"{root}/echo/update.xml", encoding="utf-8").read():
    sys.exit("ECHO id differs between the CRX, the policies and the update manifest")
PY
assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/novrin-echo=org.novrin.echo-link.desktop'
assert_line /usr/share/applications/org.novrin.echo-link.desktop 'Exec=novrin-home ask-url %u'
fi  # novrin_has_echo
# Browser round two: privacy defaults recommended, the quiet pair managed, Novrin Browser's entry,
# icon and the login step that copies the entry in.
python3 - /usr/share/novrin/chromium/policies <<'PY'
import json, sys
rec = json.load(open(f"{sys.argv[1]}/recommended/novrin.json", encoding="utf-8"))
quiet = json.load(open(f"{sys.argv[1]}/managed/novrin-quiet.json", encoding="utf-8"))
if rec.get("BlockThirdPartyCookies") is not True or rec.get("HttpsOnlyMode") != "force_balanced_enabled" \
        or rec.get("MetricsReportingEnabled") is not False or rec.get("SearchSuggestEnabled") is not False \
        or rec.get("SafeBrowsingProtectionLevel") != 1 \
        or quiet != {"PromotionsEnabled": False, "SigninInterceptionEnabled": False}:
    sys.exit("browser privacy policies missing or changed")
PY
# R19: the managed privacy policies, and one file only naming the forcelist (Chromium takes each
# policy from one file, so a second forcelist would drop ECHO or uBlock Origin Lite).
python3 - /usr/share/novrin/chromium/policies/managed <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
p = json.load(open(d / "novrin-privacy.json", encoding="utf-8"))
lists = [f.name for f in d.glob("*.json") if "ExtensionInstallForcelist" in json.load(open(f, encoding="utf-8"))]
if p != {"AdsSettingForIntrusiveAdsSites": 2, "PrivacySandboxAdTopicsEnabled": False,
         "PrivacySandboxSiteEnabledAdsEnabled": False, "PrivacySandboxAdMeasurementEnabled": False,
         "PrivacySandboxPromptEnabled": False, "DnsOverHttpsMode": "off"} or lists != ["novrin-echo.json"]:
    sys.exit("browser R19 privacy policies missing or changed")
PY
# R20: Chrome is the Novrin browser: its program under /usr/lib/google/chrome (not /opt, which is
# machine state), the command and entry pointing there, Google's repository and its cron job off,
# Novrin's policies where Chrome reads them, none of them blocking Google sign-in, sync or the
# password manager, and Chrome the default for web pages.
[[ -x /usr/lib/google/chrome/chrome && "$(readlink -f /usr/bin/google-chrome-stable)" == /usr/lib/google/chrome/* ]] \
    || { echo "Chrome is not installed under /usr/lib/google/chrome" >&2; exit 1; }
! grep -q '/opt/google' /usr/share/applications/google-chrome.desktop /usr/share/applications/com.google.Chrome.desktop || { echo "Chrome's entry still names /opt" >&2; exit 1; }
for entry in google-chrome com.google.Chrome; do
    assert_line "/usr/share/applications/${entry}.desktop" 'Name=Novrin Browser'
    assert_line "/usr/share/applications/${entry}.desktop" 'Icon=org.novrin.browser'
done
# R21: one browser entry in Start, the one Chrome's windows resolve to (com.google.Chrome, through
# the base image's KWin rule), so the dock shows one "Novrin Browser" icon for the pin and windows.
assert_line /usr/share/applications/google-chrome.desktop 'NoDisplay=true'
! sed -n '/^\[Desktop Entry\]$/,/^\[Desktop Action/p' /usr/share/applications/com.google.Chrome.desktop | grep -q '^NoDisplay=' \
    || { echo "com.google.Chrome.desktop, the browser's entry, is hidden from Start" >&2; exit 1; }
python3 - "${PROFILE}/kwinrulesrc" <<'PY_RULE' || { echo "the base image's KWin rule giving Chrome's windows com.google.Chrome is gone: the dock would show Chrome apart from its pin" >&2; exit 1; }
import configparser, sys
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
c.read(sys.argv[1])
sys.exit(0 if any(c[g].get("wmclass") == "google-chrome" and c[g].get("wmclassmatch") == "1"
                  and c[g].get("desktopfile") == "com.google.Chrome" and c[g].get("desktopfilerule") in ("2", "3")
                  for g in c.sections()) else 1)
PY_RULE
assert_line /usr/lib/tmpfiles.d/novrin-chrome.conf 'd /var/opt/google 0755 root root -'
assert_line /usr/lib/tmpfiles.d/novrin-chrome.conf 'L /var/opt/google/chrome - - - - /usr/lib/google/chrome'
[[ ! -e /etc/yum.repos.d/google-chrome.repo && ! -e /etc/cron.daily/google-chrome ]] \
    || { echo "Google's Chrome repository or its cron job left enabled" >&2; exit 1; }
assert_line /etc/default/google-chrome 'repo_add_once="false"'
rpm -q gpg-pubkey --qf '%{SUMMARY}\n' | grep -qi google || { echo "Google's signing key not imported" >&2; exit 1; }
if novrin_has_echo; then
python3 - /etc/opt/chrome/policies <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
want = {"managed/novrin-quiet.json", "managed/novrin-privacy.json", "managed/novrin-echo.json", "recommended/novrin.json",
        "managed/novrin-memory.json"}
have = {f.relative_to(d).as_posix() for f in d.rglob("*.json")}
if have != want:
    sys.exit(f"Chrome policies: {sorted(have)}")
p = {f: json.load(open(d / f, encoding="utf-8")) for f in want}
text = "".join(json.dumps(v) for v in p.values())
start = "file:///usr/share/novrin/chromium/start/index.html"
if "/app/chromium" in text or p["recommended/novrin.json"].get("HomepageLocation") != start \
        or p["managed/novrin-privacy.json"].get("DnsOverHttpsMode") != "off" \
        or p["managed/novrin-memory.json"] != {"HighEfficiencyModeEnabled": True} \
        or not p["managed/novrin-echo.json"]["ExtensionInstallForcelist"][0].endswith(";file:///usr/share/novrin/chromium/echo/update-chrome.xml"):
    sys.exit("Chrome policies do not point at the host's Novrin folder")
BLOCKING = {"BrowserSignin", "SyncDisabled", "SyncTypesListDisabled", "PasswordManagerEnabled", "RestrictSigninToPattern"}
found = sorted(k for v in p.values() for k in v if k in BLOCKING)
if found:
    sys.exit(f"Chrome policies block Google sign-in, sync or passwords: {found}")
PY
grep -qF "codebase='file:///usr/share/novrin/chromium/echo/echo.crx'" /usr/share/novrin/chromium/echo/update-chrome.xml \
    || { echo "Chrome's ECHO update manifest does not name the CRX on the host" >&2; exit 1; }
fi  # novrin_has_echo
if ! novrin_has_echo; then  # Server: the same Chrome checks; its forcelist is uBlock Origin Lite's alone
python3 -I - /etc/opt/chrome/policies <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
want = {"managed/novrin-quiet.json", "managed/novrin-privacy.json", "managed/novrin-echo.json", "recommended/novrin.json",
        "managed/novrin-memory.json"}
have = {f.relative_to(d).as_posix() for f in d.rglob("*.json")}
if have != want:
    sys.exit(f"Chrome policies: {sorted(have)}")
p = {f: json.load(open(d / f, encoding="utf-8")) for f in want}
text = "".join(json.dumps(v) for v in p.values())
start = "file:///usr/share/novrin/chromium/start/index.html"
if "/app/chromium" in text or p["recommended/novrin.json"].get("HomepageLocation") != start \
        or p["managed/novrin-privacy.json"].get("DnsOverHttpsMode") != "off" \
        or p["managed/novrin-memory.json"] != {"HighEfficiencyModeEnabled": True}:
    sys.exit("Chrome policies do not point at the host's Novrin folder")
BLOCKING = {"BrowserSignin", "SyncDisabled", "SyncTypesListDisabled", "PasswordManagerEnabled", "RestrictSigninToPattern"}
found = sorted(k for v in p.values() for k in v if k in BLOCKING)
if found:
    sys.exit(f"Chrome policies block Google sign-in, sync or passwords: {found}")
PY
fi  # ! novrin_has_echo
test -s /usr/share/icons/hicolor/scalable/apps/org.novrin.browser.svg || { echo "Novrin Browser icon missing" >&2; exit 1; }
test -x /usr/libexec/novrin/novrin-browser-launcher || { echo "novrin-browser-launcher not installed" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-browser-launcher.service \
    || { echo "novrin-browser-launcher not enabled" >&2; exit 1; }
# --- R20 Brave asserts: installed in /usr/lib/brave.com, its policies and ECHO in place, vertical
# tabs preset, no Brave repository left, and Brave not the default for anything.
test -x /usr/lib/brave.com/brave/brave || { echo "Brave binary missing from /usr/lib/brave.com" >&2; exit 1; }
[[ "$(readlink -f /usr/bin/brave-browser)" == /usr/lib/brave.com/brave/* && -x /usr/bin/brave-browser ]] \
    || { echo "/usr/bin/brave-browser does not reach Brave in /usr/lib/brave.com" >&2; exit 1; }
test -s /usr/share/applications/brave-browser.desktop || { echo "Brave's Start menu entry missing" >&2; exit 1; }
! grep -qF /opt/brave.com /usr/share/applications/brave-browser.desktop \
    || { echo "brave-browser.desktop still names /opt/brave.com" >&2; exit 1; }
assert_line /usr/lib/tmpfiles.d/novrin-brave.conf 'L /var/opt/brave.com - - - - /usr/lib/brave.com'
if novrin_has_echo; then
python3 -I - /etc/brave/policies/managed /usr/share/novrin/brave/echo/update.xml /usr/lib/brave.com/brave/initial_preferences "${ECHO_ID}" <<'PY'
import json, pathlib, sys
managed, update, prefs, ext = sys.argv[1:]
files = sorted(f.name for f in pathlib.Path(managed).iterdir())
p = json.loads(pathlib.Path(managed, "novrin-brave.json").read_text(encoding="utf-8"))
want = {"BraveRewardsDisabled": True, "BraveWalletDisabled": True, "BraveVPNDisabled": True,
        "BraveAIChatEnabled": False, "BraveNewsDisabled": True, "TorDisabled": True, "DnsOverHttpsMode": "off",
        "ExtensionInstallForcelist": [f"{ext};file:///usr/share/novrin/brave/echo/update.xml"],
        "AutoLaunchProtocolsFromOrigins": [{"protocol": "novrin-echo", "allowed_origins": [f"chrome-extension://{ext}"]}]}
if files != ["novrin-brave.json"] or p != want:
    sys.exit("Brave policies missing or changed")
xml = pathlib.Path(update).read_text(encoding="utf-8")
if f"<app appid='{ext}'>" not in xml or "codebase='file:///usr/share/novrin/chromium/echo/echo.crx'" not in xml:
    sys.exit("Brave's ECHO update manifest does not name the image's ECHO")
if json.loads(pathlib.Path(prefs).read_text(encoding="utf-8")).get("brave", {}).get("tabs", {}).get("vertical_tabs_enabled") is not True:
    sys.exit("Brave's vertical tabs are not preset")
PY
fi  # novrin_has_echo
if ! novrin_has_echo; then  # Server: the same Brave checks without ECHO (test-echo-edition.sh)
python3 -I - /etc/brave/policies/managed /usr/lib/brave.com/brave/initial_preferences <<'PY'
import json, pathlib, sys
managed, prefs = sys.argv[1:]
files = sorted(f.name for f in pathlib.Path(managed).iterdir())
p = json.loads(pathlib.Path(managed, "novrin-brave.json").read_text(encoding="utf-8"))
want = {"BraveRewardsDisabled": True, "BraveWalletDisabled": True, "BraveVPNDisabled": True,
        "BraveAIChatEnabled": False, "BraveNewsDisabled": True, "TorDisabled": True, "DnsOverHttpsMode": "off"}
if files != ["novrin-brave.json"] or p != want:
    sys.exit("Server edition: Brave policies missing or changed")
if json.loads(pathlib.Path(prefs).read_text(encoding="utf-8")).get("brave", {}).get("tabs", {}).get("vertical_tabs_enabled") is not True:
    sys.exit("Brave's vertical tabs are not preset")
PY
fi  # ! novrin_has_echo
! grep -rlis 'brave' /etc/yum.repos.d || { echo "a Brave repository is left in /etc/yum.repos.d" >&2; exit 1; }
[[ ! -e /etc/cron.daily/brave-browser ]] || { echo "Brave's repository job left in cron.daily" >&2; exit 1; }
BRAVE_KEYS="$(rpm -q gpg-pubkey --qf '%{SUMMARY}\n')"
grep -qi brave <<<"${BRAVE_KEYS}" || { echo "Brave signing key not imported" >&2; exit 1; }
! grep -qi brave /etc/xdg/kde-mimeapps.list || { echo "Brave is named in kde-mimeapps.list: it must not be a default" >&2; exit 1; }
# --- end R20 Brave asserts
test -s /usr/share/flatpak/preinstall.d/novrin-office.preinstall
[[ ! -e /etc/profile.d/ublue-motd.sh ]] || { echo "Aurora terminal greeting still installed" >&2; exit 1; }
assert_line "${PROFILE}/plasma-localerc" 'LANG=en_GB.UTF-8'
# Captured first: "locale -a | grep -q" can fail under pipefail when grep exits early.
LOCALES="$(locale -a)"
grep -qix 'en_GB.utf8' <<<"${LOCALES}" || { echo "en_GB locale missing from the image" >&2; exit 1; }
novrin_has_desktop_apps && assert_line /etc/xdg/kde-mimeapps.list 'application/x-ms-dos-executable=org.novrin.windows-app.desktop'
novrin_has_desktop_apps || { [[ ! -e /usr/bin/novrin-run-exe && ! -e /usr/share/applications/org.novrin.windows-app.desktop ]] \
    && ! grep -q 'windows-app' /etc/xdg/kde-mimeapps.list; } || { echo "Server edition: the Windows-program handler is installed" >&2; exit 1; }
for scheme in NovrinDawn NovrinDusk NovrinCoast NovrinSage NovrinEmber NovrinGraphite; do
    test -s "/usr/share/color-schemes/${scheme}.colors" || { echo "colour scheme ${scheme} missing" >&2; exit 1; }
done
for lnf in coast sage ember graphite; do
    assert_line "/usr/share/plasma/look-and-feel/org.novrin.${lnf}.desktop/contents/defaults" "ColorScheme=Novrin${lnf^}"
done
test -L /etc/systemd/user/default.target.wants/novrin-style-sync.path
test -L /etc/systemd/user/timers.target.wants/novrin-update-notify.timer
test -x /usr/bin/novrin-update
test -s /usr/share/polkit-1/rules.d/49-novrin-updates.rules
test -x /usr/bin/novrin-startup
head -n 1 /usr/bin/novrin-startup | grep -qx '#!/usr/bin/env bash'
bash -n /usr/bin/novrin-startup
[[ "$(cd "${RUNTIME}/sensorfaces/org.novrin.startupapps" && find . -type f | sort)" \
    == "$(cd /usr/share/ksysguard/sensorfaces/org.novrin.startupapps && find . -type f | sort)" ]] \
    || { echo "Startup apps face not installed in full" >&2; exit 1; }
{ grep -q '"KPackageStructure": "KSysguard/SensorFace"' /usr/share/ksysguard/sensorfaces/org.novrin.startupapps/metadata.json \
    && grep -q '"Id": "org.novrin.startupapps"' /usr/share/ksysguard/sensorfaces/org.novrin.startupapps/metadata.json; } \
    || { echo "Startup apps face metadata is wrong" >&2; exit 1; }
grep -q 'novrin-startup ' /usr/share/ksysguard/sensorfaces/org.novrin.startupapps/contents/ui/FullRepresentation.qml \
    || { echo "Startup apps face does not run novrin-startup" >&2; exit 1; }
assert_line /usr/share/plasma-systemmonitor/novrin-startup.page 'Title=Startup apps'
assert_line /usr/share/plasma-systemmonitor/novrin-startup.page 'chartFace=org.novrin.startupapps'
test -s /usr/share/plasma-systemmonitor/processes.page || { echo "Task Manager pages moved: check the Startup apps page" >&2; exit 1; }
command -v notify-send >/dev/null || { echo "notify-send missing" >&2; exit 1; }
grep -qx -- '- with-fingerprint' <<< "$(authselect current)" || { echo "fingerprint sign-in not enabled" >&2; exit 1; }
grep -q pam_fprintd /etc/pam.d/fingerprint-auth || { echo "fingerprint PAM missing" >&2; exit 1; }
test -s /usr/share/applications/io.github.kolunmi.Bazaar.desktop || { echo "first-boot stand-in Bazaar missing" >&2; exit 1; }
# Everyday tools (item 10). Task Manager: renamed in every language, actions untouched, the
# shortcut its own, and pinned in the default dock.
assert_line "${SYSMON}" 'Name=Task Manager'
assert_line "${SYSMON}" 'Exec=plasma-systemmonitor'
assert_line "${SYSMON}" 'Name=Open Processes Page'
assert_line "${SYSMON}" 'X-KDE-Shortcuts=Meta+Esc,Ctrl+Shift+Esc'
[[ -z "$(sed -n '/^\[Desktop Entry\]$/,/^\[/{/^Name\[/p}' "${SYSMON}")" ]] || { echo "Task Manager keeps translated names" >&2; exit 1; }
[[ "$(readlink -f /usr/share/kglobalaccel/org.kde.plasma-systemmonitor.desktop)" == "${SYSMON}" ]] \
    || { echo "the shortcut daemon does not read the Task Manager entry" >&2; exit 1; }
SHORTCUT_OWNERS="$(readlink -f /usr/share/applications/*.desktop /usr/share/kglobalaccel/*.desktop | sort -u | xargs grep -lE '^X-KDE-Shortcuts=.*Ctrl\+Shift\+Esc' 2>/dev/null || true)"
[[ "${SHORTCUT_OWNERS}" == "${SYSMON}" ]] || { echo "Ctrl+Shift+Esc claimed by: ${SHORTCUT_OWNERS}" >&2; exit 1; }
grep -q '"applications:org.kde.plasma-systemmonitor.desktop"' /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "Task Manager not pinned in the dock" >&2; exit 1; }
# Claude Code – Novrin.
test -x /usr/bin/novrin-claude-code || { echo "Claude Code launcher missing" >&2; exit 1; }
{ test -x /usr/lib/novrin/claude-code/claude && test -s /usr/lib/novrin/claude-code/VERSION && test -x /usr/bin/claude; } \
    || { echo "Claude Code is not preinstalled" >&2; exit 1; }
DISABLE_AUTOUPDATER=1 HOME=/tmp /usr/lib/novrin/claude-code/claude --version | grep -qF "$(cat /usr/lib/novrin/claude-code/VERSION)" \
    || { echo "the preinstalled Claude Code does not run" >&2; exit 1; }
command -v konsole >/dev/null || { echo "Konsole missing: the Claude Code launcher opens in it" >&2; exit 1; }
assert_line /usr/share/applications/novrin-claude-code.desktop 'Exec=konsole -e bash -l /usr/bin/novrin-claude-code'
# Claude Desktop and ChatGPT: helpers, their shared library, launchers in the AI menu, the
# web launchers they replace gone, and OpenAI's key as pinned in the ChatGPT helper.
test -s /usr/lib/novrin/distrobox-app.sh || { echo "distrobox-app.sh missing" >&2; exit 1; }
for app in claude chatgpt; do
    test -x "/usr/bin/novrin-${app}-desktop" || { echo "novrin-${app}-desktop missing" >&2; exit 1; }
    assert_line "/usr/share/applications/org.novrin.${app}-desktop.desktop" "Exec=novrin-${app}-desktop %U"
    assert_line "/usr/share/applications/org.novrin.${app}-desktop.desktop" 'Categories=Utility;X-Novrin-AI;'
    [[ ! -e "/usr/share/applications/org.novrin.ai.${app}.desktop" ]] || { echo "web launcher org.novrin.ai.${app} still installed" >&2; exit 1; }
done
assert_line /usr/share/applications/org.novrin.chatgpt-desktop.desktop 'Icon=org.novrin.ai.chatgpt'
assert_line /usr/share/applications/org.novrin.claude-desktop.desktop 'Icon=org.novrin.ai.claude'
assert_line /usr/share/applications/org.novrin.chatgpt-desktop.desktop 'StartupWMClass=ChatGPT'
# The key in the image is one primary key, with the fingerprint the helper pins.
CHATGPT_FPR="$(sed -n 's/^KEY_FINGERPRINT=\([0-9A-F]\{40\}\)$/\1/p' /usr/bin/novrin-chatgpt-desktop)"
command -v gpg >/dev/null || { echo "gpg is needed to check OpenAI's key in the image" >&2; exit 1; }
CHATGPT_GNUPG="$(mktemp -d)"
CHATGPT_KEY_FPRS="$(gpg --homedir "${CHATGPT_GNUPG}" --batch --with-colons --show-keys /usr/share/novrin/keys/openai-codex-linux.asc \
    | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')"
gpgconf --homedir "${CHATGPT_GNUPG}" --kill all >/dev/null 2>&1 || true
rm -rf "${CHATGPT_GNUPG}"
[[ -n "${CHATGPT_FPR}" && "${CHATGPT_KEY_FPRS}" == "${CHATGPT_FPR}" ]] \
    || { echo "OpenAI's signing key in the image (${CHATGPT_KEY_FPRS:-none}) isn't the one novrin-chatgpt-desktop pins (${CHATGPT_FPR:-none})" >&2; exit 1; }
# Every app pinned by a layout (dock, task bar) or by Home's default favourites is installed:
# a missing entry shows as a placeholder icon. (tools/tests/test-pinned-apps.sh checks the
# same against the repository.) In Server the layouts drop the apps NOVRIN_SERVER_DROPS names (its
# one line in the installed Signature layout); only the layouts' pins skip them, as novrin-home is
# the installed copy Server has already taken them out of.
SERVER_DROPS=""
if ! novrin_has_echo; then
    SERVER_DROPS="$(sed -n 's/^var NOVRIN_SERVER_DROPS = \[\(.*\)\];$/\1/p' /usr/share/novrin/layouts/signature.js | tr -d '" ' | tr , ' ')"
    [[ -n "${SERVER_DROPS}" ]] || { echo "Server edition: NOVRIN_SERVER_DROPS not found in the installed Signature layout" >&2; exit 1; }
fi
PINNED_APPS="$( { grep -ho '"applications:[^"]*\.desktop"' "${RUNTIME}"/layouts/*.js | sed 's/^"applications:\(.*\)"$/\1/' \
        | awk -v drops="${SERVER_DROPS}" 'BEGIN { n = split(drops, d, " "); for (i = 1; i <= n; i++) skip[d[i]] = 1 } !($0 in skip)'
    sed -n '/^DEFAULT_FAVOURITES = \[/,/^\]/s/^ *"\([^"]*\.desktop\)",$/\1/p' /usr/bin/novrin-home; } | sort -u)"
[[ -n "${PINNED_APPS}" ]] || { echo "no pinned apps found in the layouts and novrin-home" >&2; exit 1; }
while IFS= read -r app; do
    # R44-31: Home's favourites name Server's launcher in both editions; Normal has none and skips it.
    [[ "${app}" == org.novrin.server-control.desktop && "${NOVRIN_EDITION:-personal}" != server ]] && continue
    test -s "/usr/share/applications/${app}" \
        || grep -qxF "[Flatpak Preinstall ${app%.desktop}]" /usr/share/flatpak/preinstall.d/*.preinstall \
        || { echo "pinned app ${app} isn't installed" >&2; exit 1; }
done <<< "${PINNED_APPS}"
# AI web apps, GitHub Copilot and VS Code: helpers, entries, and their icons under every icon set.
test -x /usr/bin/novrin-web-app || { echo "AI web app helper missing" >&2; exit 1; }
test -x /usr/bin/novrin-github-copilot || { echo "GitHub Copilot launcher missing" >&2; exit 1; }
assert_line /usr/share/applications/org.novrin.ai.gemini.desktop 'Exec=novrin-web-app gemini'
if novrin_has_desktop_apps; then
assert_line /usr/share/applications/org.novrin.ai.deepseek.desktop 'Exec=novrin-web-app deepseek'
fi  # novrin_has_desktop_apps
assert_line /usr/share/applications/org.novrin.ai.copilot.desktop 'Exec=novrin-web-app copilot'
if novrin_has_desktop_apps; then
assert_line /usr/share/applications/org.novrin.ai.perplexity.desktop 'Exec=novrin-web-app perplexity'
assert_line /usr/share/applications/org.novrin.netflix.desktop 'Exec=novrin-web-app netflix'
assert_line /usr/share/applications/org.novrin.netflix.desktop 'StartupWMClass=chrome-www.netflix.com__-Default'
assert_line /usr/share/applications/org.novrin.netflix.desktop 'Categories=AudioVideo;Video;'
grep -qxF '    netflix) url=https://www.netflix.com/ ;;' /usr/bin/novrin-web-app || { echo "novrin-web-app doesn't open Netflix" >&2; exit 1; }
for theme in hicolor Novrin NovrinDark; do
    test -s "/usr/share/icons/${theme}/scalable/apps/org.novrin.netflix.svg" \
        || { echo "icon org.novrin.netflix missing in ${theme}" >&2; exit 1; }
done
fi  # novrin_has_desktop_apps
assert_line /usr/share/applications/org.novrin.github-copilot.desktop 'Exec=novrin-github-copilot'
if novrin_has_desktop_apps; then
# VS Code with GitHub Copilot: preinstalled from Flathub on first start, never in the image.
test -x /usr/bin/novrin-vscode || { echo "VS Code launcher missing" >&2; exit 1; }
assert_line /usr/share/applications/org.novrin.vscode.desktop 'Exec=novrin-vscode'
assert_line /usr/share/flatpak/preinstall.d/novrin-vscode.preinstall '[Flatpak Preinstall com.visualstudio.code]'
assert_line /usr/share/novrin/bundles/vscode.list "com.visualstudio.code|VS Code: Microsoft's code editor, with GitHub Copilot"
[[ ! -e /var/lib/flatpak/app/com.visualstudio.code ]] || { echo "VS Code is in the image; it must come from Flathub on first start" >&2; exit 1; }
fi  # novrin_has_desktop_apps
for icon in chatgpt claude gemini copilot github-copilot $(novrin_has_desktop_apps && echo deepseek perplexity vscode); do
    for theme in hicolor Novrin NovrinDark; do
        test -s "/usr/share/icons/${theme}/scalable/apps/org.novrin.ai.${icon}.svg" \
            || { echo "icon org.novrin.ai.${icon} missing in ${theme}" >&2; exit 1; }
    done
done
# Media players: preinstalled, defaults set, every type a name shared-mime-info knows.
# R37: no third-party VPN in the image (Novrin VPN 2.0 replaces NordVPN and Surfshark).
for gone in /usr/bin/nordvpn /usr/lib/nordvpn-gui /usr/share/flatpak/preinstall.d/novrin-surfshark.preinstall \
    /usr/lib/systemd/system/novrin-nordvpn-group.service /usr/lib/sysusers.d/novrin-nordvpn.conf \
    /usr/lib/tmpfiles.d/novrin-nordvpn.conf /var/lib/flatpak/app/com.surfshark.Surfshark; do
    [[ ! -e "${gone}" ]] || { echo "${gone}: NordVPN and Surfshark are no longer part of Novrin" >&2; exit 1; }
done
! rpm -q nordvpn nordvpn-gui >/dev/null 2>&1 || { echo "a NordVPN package is still installed" >&2; exit 1; }
if novrin_has_desktop_apps; then
assert_line /usr/share/flatpak/preinstall.d/novrin-media.preinstall '[Flatpak Preinstall org.videolan.VLC]'
assert_line /etc/xdg/kde-mimeapps.list 'video/mp4=org.videolan.VLC.desktop'
assert_line /usr/share/flatpak/preinstall.d/novrin-media.preinstall '[Flatpak Preinstall org.kde.elisa]'
assert_line /etc/xdg/kde-mimeapps.list 'audio/mpeg=org.kde.elisa.desktop'
fi  # novrin_has_desktop_apps
MIME_TYPES="$(cat /usr/share/mime/types)"
while IFS='=' read -r type _; do
    grep -qxF -- "${type}" <<<"${MIME_TYPES}" || { echo "kde-mimeapps.list: ${type} is not a known MIME type" >&2; exit 1; }
done < <(grep -E '^((audio|video|image)/|application/pdf=)' /etc/xdg/kde-mimeapps.list)
# R22: every default application names an entry in the image (or one Flathub brings on first
# start): a missing one sends files to a removed or uninstalled app. (test-default-apps.sh.)
MIME_DEFAULTS="$(sed -n '/^\[Default Applications\]$/,/^\[/{/^[^[#][^=]*=/{s/^[^=]*=//;s/;/\n/g;p}}' /etc/xdg/kde-mimeapps.list | sed '/^$/d' | sort -u)"
[[ -n "${MIME_DEFAULTS}" ]] || { echo "kde-mimeapps.list has no default applications" >&2; exit 1; }
while IFS= read -r app; do
    test -s "/usr/share/applications/${app}" \
        || grep -qxF "[Flatpak Preinstall ${app%.desktop}]" /usr/share/flatpak/preinstall.d/*.preinstall \
        || { echo "kde-mimeapps.list default ${app} isn't installed" >&2; exit 1; }
done <<< "${MIME_DEFAULTS}"
assert_line /etc/xdg/kde-mimeapps.list 'application/pdf=org.kde.okular.desktop'
assert_line /etc/xdg/kde-mimeapps.list 'image/png=org.kde.gwenview.desktop'
# Phone link: KDE Connect daemon, app and tray widget present; Novrin Link; firewall open.
for tool in kdeconnectd kdeconnect-app; do
    command -v "${tool}" >/dev/null || { echo "KDE Connect missing (${tool})" >&2; exit 1; }
done
test -s /etc/xdg/autostart/org.kde.kdeconnect.daemon.desktop || { echo "KDE Connect does not start at login" >&2; exit 1; }
python3 - /usr/share/plasma/plasmoids/org.kde.kdeconnect/metadata.json <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
if not (m.get("X-Plasma-NotificationArea") == "true" and m["KPlugin"].get("EnabledByDefault") is True):
    sys.exit("KDE Connect is no longer a default system tray entry")
PY
assert_line /usr/share/applications/org.kde.kdeconnect.app.desktop 'Name=Novrin Link'
[[ "$(firewall-offline-cmd --get-default-zone)" == novrin-home ]] || { echo "firewall default zone is not novrin-home" >&2; exit 1; }
grep -qx yes <<<"$(firewall-offline-cmd --zone=novrin-home --query-service=kdeconnect)" || { echo "kdeconnect not open in novrin-home" >&2; exit 1; }
grep -q 'ports: 1714-1764/tcp 1714-1764/udp' <<<"$(firewall-offline-cmd --info-service=kdeconnect)" || { echo "kdeconnect firewall service changed" >&2; exit 1; }
grep -q 'novrin-quick phone' /usr/share/plasma/plasmoids/org.novrin.controlcentre/contents/ui/main.qml || { echo "Phone tile missing" >&2; exit 1; }
# Novrin Agent: server and switch installed, the Control Centre tile present, the Python modules
# they use in the image, and no device rule of Novrin's (input waits for the owner's yes).
{ test -x /usr/bin/novrin-agent-mcp && test -x /usr/bin/novrin-agent; } || { echo "Novrin Agent missing" >&2; exit 1; }
grep -q 'novrin-agent status' /usr/share/plasma/plasmoids/org.novrin.controlcentre/contents/ui/main.qml || { echo "Novrin Agent tile missing" >&2; exit 1; }
python3 -I -c 'import dbus, dbus.service, dbus.mainloop.glib; from gi.repository import GLib' \
    || { echo "python3-dbus or python3-gobject missing: Novrin Agent needs them" >&2; exit 1; }
python3 -I -c 'import ast, sys; [ast.parse(open(f).read(), f) for f in sys.argv[1:]]' /usr/bin/novrin-agent-mcp /usr/bin/novrin-agent \
    || { echo "Novrin Agent is not valid Python" >&2; exit 1; }
if grep -qs novrin-agent /etc/udev/rules.d/* /usr/lib/udev/rules.d/*; then
    echo "a Novrin Agent device rule is installed without the owner's yes" >&2; exit 1
fi
# Boot splash (H4): the Novrin mark in the image; initramfs.sh checks the rebuilt initramfs.
assert_plymouth_theme
WATERMARK_SUM="$(sha256_of /usr/share/plymouth/themes/spinner/watermark.png)"
[[ "$(sha256_of "${BOOT_LOGO}")" == "$(sha256_of "${ART}/logos/novrin-boot-white-256.png")" ]] \
    || { echo "${BOOT_LOGO} is not the Novrin boot mark" >&2; exit 1; }
for f in "${BOOT_WATERMARKS[@]}"; do
    [[ "$(sha256_of "${f}")" == "${WATERMARK_SUM}" ]] || { echo "${f} is not the Novrin watermark" >&2; exit 1; }
done
test -s /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-topbar.js
test -s /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-focus-outline.js
test -s /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-tray.js
grep -q 'showPercentage' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-battery.js
grep -q 'org.novrin.storage' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-storage.js
grep -q '"EnabledByDefault": true' /usr/share/plasma/plasmoids/org.novrin.storage/metadata.json
grep -q 'org.novrin.shield' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-shield.js
grep -q '"EnabledByDefault": true' /usr/share/plasma/plasmoids/org.novrin.shield/metadata.json
grep -q 'org.novrin.vpn' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-vpn.js
grep -q '"EnabledByDefault": true' /usr/share/plasma/plasmoids/org.novrin.vpn/metadata.json
grep -q '"use24hFormat": 0' /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "top bar clock not 12-hour in the layout (R22)" >&2; exit 1; }
# Removed Plasma updates (the 24-hour clock) never come back (frozen/removed-plasma-updates).
grep -v -e '^#' -e '^$' "${RUNTIME}/frozen/removed-plasma-updates" | grep -q . \
    || { echo "frozen/removed-plasma-updates lists nothing" >&2; exit 1; }
while IFS= read -r removed; do
    [[ -z "${removed}" || "${removed}" == '#'* ]] && continue
    test ! -e "/usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/${removed}" \
        || { echo "removed Plasma update ${removed} is back" >&2; exit 1; }
done < "${RUNTIME}/frozen/removed-plasma-updates"
test -s /usr/share/icons/Novrin/scalable/status/battery-060-symbolic.svg \
    || { echo "Novrin status icons missing" >&2; exit 1; }
grep -q 'autoFontAndSize": false' /usr/share/plasma/look-and-feel/org.novrin.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "clock still auto-sized in the layout" >&2; exit 1; }
# More looks: icon sets, window decorations, Novrin Mac and Novrin Eleven.
for set in WhiteSur Fluent Colloid Papirus; do
    test -s "/usr/share/icons/${set}/index.theme" || { echo "icon set ${set} missing" >&2; exit 1; }
done
# R22: Fluent's icons live in hidden shared bases (.Fluent-base); pruning them once left every
# Fluent icon a dangling link. No link may dangle, and a tray battery and network icon resolve.
# Upstream ships some single aliases that point nowhere (microphone, search glyphs); they are
# dropped so the theme falls back through Inherits. The check is on the structure: every size
# folder of Fluent, Fluent-dark and Fluent-light must resolve into its hidden base.
find /usr/share/icons/.Fluent* -mindepth 2 -xtype l -delete 2>/dev/null || true
FLUENT_DANGLING="$(find /usr/share/icons/Fluent /usr/share/icons/Fluent-dark /usr/share/icons/Fluent-light -maxdepth 1 -xtype l 2>/dev/null | head -5)"
[[ -z "${FLUENT_DANGLING}" ]] || { echo "Fluent icons are dangling links: ${FLUENT_DANGLING}" >&2; exit 1; }
for icon in 22/panel/battery-060.svg 22/panel/network-wireless-100.svg; do
    test -s "/usr/share/icons/Fluent/${icon}" || { echo "Fluent icon ${icon} does not resolve" >&2; exit 1; }
done
assert_line /usr/share/icons/Fluent/index.theme 'Inherits=breeze,hicolor'
assert_line /usr/share/icons/Fluent-light/index.theme 'Inherits=breeze,hicolor'
assert_line /usr/share/icons/Fluent-dark/index.theme 'Inherits=breeze-dark,hicolor'
for deco in WhiteSur WhiteSur-dark Fluent-round Fluent-round-dark; do
    test -s "/usr/share/aurorae/themes/${deco}/decoration.svg" || { echo "window style ${deco} missing" >&2; exit 1; }
done
grep -qx 'X-KDE-PluginInfo-Name=WhiteSur-dark' /usr/share/aurorae/themes/WhiteSur-dark/metadata.desktop \
    || { echo "WhiteSur-dark window style misnamed" >&2; exit 1; }
grep -q 'org.novrin.start' /usr/share/plasma/look-and-feel/org.novrin.eleven.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "Novrin Eleven has no taskbar layout" >&2; exit 1; }
ELEVEN_LAYOUT=/usr/share/plasma/look-and-feel/org.novrin.eleven.desktop/contents/layouts/org.kde.plasma.desktop-layout.js
if ! grep -q 'addWidget("org.novrin.start")' "${ELEVEN_LAYOUT}" || grep -q 'addWidget("org.kde.plasma.kickoff")' "${ELEVEN_LAYOUT}"; then
    echo "Novrin Eleven's taskbar does not use Novrin Start" >&2; exit 1
fi
{ test -s /usr/share/plasma/plasmoids/org.novrin.start/contents/ui/main.qml \
    && grep -q '"Id": "org.novrin.start"' /usr/share/plasma/plasmoids/org.novrin.start/metadata.json \
    && grep -q '"org.kde.plasma.launchermenu"' /usr/share/plasma/plasmoids/org.novrin.start/metadata.json; } \
    || { echo "Novrin Start missing or not a launcher menu" >&2; exit 1; }
# Start's All apps browses by category (the AI menu first); Recommended lists recent apps and files.
grep -q 'id: categoryList' /usr/share/plasma/plasmoids/org.novrin.start/contents/ui/main.qml \
    || { echo "Novrin Start has no category list in All apps" >&2; exit 1; }
grep -q 'Kicker.RecentUsageModel' /usr/share/plasma/plasmoids/org.novrin.start/contents/ui/main.qml \
    || { echo "Novrin Start's Recommended has no recent-usage model" >&2; exit 1; }
# Every AI app in the AI menu: Novrin's launchers by category, the AI bundle's Flatpaks by name.
grep -qF '<Category>X-Novrin-AI</Category>' /etc/xdg/menus/applications-merged/novrin-ai.menu \
    || { echo "the AI menu does not take the X-Novrin-AI category" >&2; exit 1; }
assert_line /usr/share/applications/novrin-claude-code.desktop 'Categories=Development;X-Novrin-AI;'
while IFS='|' read -r id _; do
    [[ -z "${id}" || "${id}" == \#* ]] && continue
    grep -qF "<Filename>${id}.desktop</Filename>" /etc/xdg/menus/applications-merged/novrin-ai.menu \
        || { echo "${id} (AI bundle) is not in the AI menu" >&2; exit 1; }
done < /usr/share/novrin/bundles/ai.list
# Screenshots and system language.
REGION_SECTION="$(sed -n '/^\[Desktop Action RectangularRegionScreenShot\]$/,/^\[/p' "${SPECTACLE}")"
grep -qx 'X-KDE-Shortcuts=Meta+Shift+Print,Meta+Shift+S' <<< "${REGION_SECTION}" \
    || { echo "Meta+Shift+S not on the region screenshot" >&2; exit 1; }
REGION_OWNERS="$(readlink -f /usr/share/applications/*.desktop /usr/share/kglobalaccel/*.desktop | sort -u | xargs grep -lE '^X-KDE-Shortcuts=.*Meta\+Shift\+S(,|$)' 2>/dev/null || true)"
[[ "${REGION_OWNERS}" == "${SPECTACLE}" ]] || { echo "Meta+Shift+S claimed by: ${REGION_OWNERS}" >&2; exit 1; }
assert_line "${PROFILE}/spectaclerc" 'launchAction=TakeFullscreenScreenshot'
assert_line /etc/locale.conf 'LANG=en_GB.UTF-8'
# R15: Novrin Shield antivirus.
for p in clamav clamav-freshclam clamd; do rpm -q "${p}" >/dev/null || { echo "${p} missing" >&2; exit 1; }; done
! rpm -q clamav-data >/dev/null || { echo "clamav-data installed: signatures must not be baked into the image" >&2; exit 1; }
for b in clamscan clamdscan freshclam; do command -v "${b}" >/dev/null || { echo "${b} missing" >&2; exit 1; }; done
systemctl is-enabled clamav-freshclam-once.timer >/dev/null || { echo "freshclam timer not enabled" >&2; exit 1; }
grep -qx 'OnBootSec=5min' /usr/lib/systemd/system/clamav-freshclam-once.timer.d/novrin.conf \
    || { echo "freshclam does not run after boot" >&2; exit 1; }
for unit in clamav-freshclam.service clamd@scan.service clamav-clamonacc.service; do
    ! systemctl is-enabled "${unit}" >/dev/null 2>&1 || { echo "${unit} enabled: ClamAV must not stay resident" >&2; exit 1; }
done
grep -qx 'd /var/lib/clamav 0755 clamupdate clamupdate -' /usr/lib/tmpfiles.d/novrin-clamav.conf \
    || { echo "/var/lib/clamav not made at boot" >&2; exit 1; }
test -x /usr/bin/novrin-shield || { echo "novrin-shield not installed" >&2; exit 1; }
bash -n /usr/bin/novrin-shield
for unit in novrin-shield-scan.service novrin-shield-scan.timer novrin-shield-realtime.service novrin-shield-realtime.path; do
    test -s "/usr/lib/systemd/user/${unit}" || { echo "${unit} missing" >&2; exit 1; }
done
test -L /etc/systemd/user/timers.target.wants/novrin-shield-scan.timer || { echo "weekly Shield scan not enabled" >&2; exit 1; }
test ! -e /etc/systemd/user/default.target.wants/novrin-shield-realtime.path \
    || { echo "Shield real-time protection must start off" >&2; exit 1; }
# Shield's scans use the per-user novrin folders, so they wait for the login updates (a oneshot).
for unit in novrin-shield-scan.service novrin-shield-realtime.service; do
    grep -qE '^After=(.* )?novrin-user-updates\.service( |$)' "/usr/lib/systemd/user/${unit}" \
        || { echo "${unit} does not start after novrin-user-updates.service" >&2; exit 1; }
done
# The old app entries (compat/applications) open what the RPMs' entries open, under the same name and icon.
for app in shield vpn; do
    alias="$(grep -lx "Exec=plasmawindowed org.novrin.${app}" "${RUNTIME}"/compat/applications/*.desktop)" \
        || { echo "no old app entry in compat/applications opens org.novrin.${app}" >&2; exit 1; }
    alias="/usr/share/applications/${alias##*/}"
    for key in Exec Icon Name; do
        [[ "$(sed -n "s/^${key}=//p" "${alias}" | head -n 1)" \
            == "$(sed -n "s/^${key}=//p" "/usr/share/applications/org.novrin.${app}.desktop" | head -n 1)" ]] \
            || { echo "${alias}: ${key} differs from org.novrin.${app}.desktop" >&2; exit 1; }
    done
done
# R18: resources.
{ test -x /usr/bin/novrin-power && test -x /usr/libexec/novrin-power-helper; } || { echo "novrin-power missing" >&2; exit 1; }
bash -n /usr/bin/novrin-power && bash -n /usr/libexec/novrin-power-helper
grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/novrin-power-helper</annotate>' \
    /usr/share/polkit-1/actions/org.novrin.power.policy || { echo "power polkit action missing" >&2; exit 1; }
assert_line /usr/share/polkit-1/actions/org.novrin.power.policy '      <allow_active>yes</allow_active>'
assert_line /usr/lib/systemd/system/novrin-charge-limit.service 'ExecStart=/usr/libexec/novrin-power-helper apply'
systemctl is-enabled novrin-charge-limit.service >/dev/null || { echo "novrin-charge-limit.service not enabled" >&2; exit 1; }
assert_line /usr/lib/sysctl.d/61-novrin-memory.conf 'vm.swappiness = 180'
assert_line /usr/lib/sysctl.d/61-novrin-memory.conf 'vm.page-cluster = 0'
! grep -qE '^[[:space:]]*vm\.vfs_cache_pressure' /usr/lib/sysctl.d/61-novrin-memory.conf \
    || { echo "vfs_cache_pressure must stay at the kernel default" >&2; exit 1; }
# The Fedora defaults R18 relies on: swappiness 180 is only right with zram as the swap.
test -s /usr/lib/systemd/zram-generator.conf || { echo "zram-generator defaults missing" >&2; exit 1; }
# R28: oomd acts before a freeze, and zram uses zstd. The Fedora drop-in this overrides must still
# sort before ours, or ours would lose.
assert_line /usr/lib/systemd/oomd.conf.d/60-novrin.conf 'DefaultMemoryPressureDurationSec=10s'
assert_line /usr/lib/systemd/user/slice.d/60-novrin-oomd.conf 'ManagedOOMMemoryPressure=kill'
assert_line /usr/lib/systemd/user/slice.d/60-novrin-oomd.conf 'ManagedOOMMemoryPressureLimit=50%'
assert_line "/usr/lib/systemd/system/-.slice.d/60-novrin-oomd.conf" 'ManagedOOMSwap=kill'
assert_line /usr/lib/systemd/zram-generator.conf.d/60-novrin.conf 'compression-algorithm = zstd'
for f in /usr/lib/systemd/user/slice.d/*.conf; do
    case "$f" in */60-novrin-oomd.conf) continue ;; esac
    if grep -q '^ManagedOOMMemoryPressureLimit=' "$f" && [[ "$(basename "$f")" > 60-novrin-oomd.conf ]]; then
        echo "$f sorts after 60-novrin-oomd.conf and would override the 50% oomd limit" >&2; exit 1
    fi
done
# R29: MGLRU working-set protection and the desktop's reserve. No app ceilings (see the install step).
assert_line /usr/lib/tmpfiles.d/novrin-mglru.conf 'w /sys/kernel/mm/lru_gen/min_ttl_ms - - - - 1000'
! ls -d /usr/lib/systemd/user/*.d/60-novrin-memory.conf >/dev/null 2>&1 \
    || { echo "an app memory ceiling is installed: under R28's oomd it would get that app killed" >&2; exit 1; }
assert_line /etc/uresourced.conf 'MaxMemoryLow=1G'
assert_line /etc/uresourced.conf 'MemoryLow=1G'
assert_line /etc/uresourced.conf 'MemoryMin=250M'
python3 - /etc/uresourced.conf <<'PY_URES' || { echo "uresourced does not reserve 1G for the desktop (MemoryLow on [ActiveUser] and [SessionSlice], MaxMemoryLow)" >&2; exit 1; }
import configparser, sys
c = configparser.ConfigParser(interpolation=None, strict=False, delimiters=("=",))
c.optionxform = str
c.read(sys.argv[1], encoding="utf-8")
sys.exit(0 if c.get("Global", "MaxMemoryLow", fallback="") == "1G" and c.get("ActiveUser", "MemoryLow", fallback="") == "1G"
         and c.get("SessionSlice", "MemoryLow", fallback="") == "1G" else 1)
PY_URES
systemctl is-enabled uresourced.service >/dev/null || { echo "uresourced.service not enabled: R29's MemoryLow would not be applied" >&2; exit 1; }
for unit in systemd-oomd.service fstrim.timer tuned-ppd.service; do
    systemctl is-enabled "${unit}" >/dev/null || { echo "${unit} not enabled" >&2; exit 1; }
done
assert_line /etc/tuned/ppd.conf 'battery_detection=true'
# R22: boot never waits for the Flatpak preinstall (no implicit Before=multi-user.target), and it still runs.
FP_DROPIN=/usr/lib/systemd/system/flatpak-preinstall.service.d/50-novrin.conf
test -s /usr/lib/systemd/system/flatpak-preinstall.service || { echo "flatpak-preinstall.service missing" >&2; exit 1; }
for line in 'DefaultDependencies=no' 'Requires=sysinit.target' 'After=sysinit.target basic.target' 'Conflicts=shutdown.target' 'Before=shutdown.target'; do
    assert_line "${FP_DROPIN}" "${line}"
done
! grep -qE '^Before=.*(multi-user|graphical)\.target' "${FP_DROPIN}" /usr/lib/systemd/system/flatpak-preinstall.service \
    || { echo "flatpak-preinstall is ordered before a boot target: boot would wait for it" >&2; exit 1; }
systemctl is-enabled flatpak-preinstall.service >/dev/null || { echo "flatpak-preinstall.service no longer runs at boot" >&2; exit 1; }
# R22: plugdev, which the u2f, zsa and Logitech udev rules name, is declared (sysusers.d).
assert_line /usr/lib/sysusers.d/novrin-plugdev.conf 'g plugdev -'
grep -rqE 'GROUP[[:space:]]*:?=[[:space:]]*"plugdev"' /usr/lib/udev/rules.d \
    || echo "note: no udev rule names plugdev any more; novrin-plugdev.conf may go" >&2
# R22: systemd-remount-fs (anaconda's fstab root options on composefs) and grub-boot-success
# (/boot is read-only) no longer fail every boot; /etc/fstab is never edited.
assert_line /usr/lib/systemd/system/systemd-remount-fs.service.d/50-novrin.conf 'ConditionPathExists=!/run/ostree-booted'
test -s /usr/lib/systemd/user/grub-boot-success.service || { echo "grub-boot-success.service moved: check its drop-in" >&2; exit 1; }
assert_line /usr/lib/systemd/user/grub-boot-success.service.d/50-novrin.conf 'ConditionPathIsReadWrite=/boot'
echo "Novrin defaults verified"
