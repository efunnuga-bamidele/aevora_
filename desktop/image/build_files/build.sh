#!/bin/bash
# Aevora desktop image build steps (ADR-0001 v0.3, section 1; desktop/shell/README.md).
set -ouex pipefail

ART=/ctx/shell/artwork
RUNTIME=/ctx/shell/runtime
PROFILE=/usr/share/kde-settings/kde-profile/default/xdg

# --- Aevora system files and edition -----------------------------------------
cp -avf "/ctx/system_files"/. /
echo "${AEVORA_EDITION:-personal}" > /usr/share/aevora/edition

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
install_plasmoid() {  # every file of an Aevora plasmoid's source tree (R8-1: fixed lists missed new files)
    local src
    while IFS= read -r -d '' src; do
        put "${src}" "/usr/share/plasma/plasmoids/$1/${src#"${RUNTIME}/plasmoids/$1/"}"
    done < <(find "${RUNTIME}/plasmoids/$1" -type f -print0)
}
put_exec() {
    require_file "$1"
    install -D -m 0755 "$1" "$2"
}

# --- R19: Fedora apps Aevora does not ship (Dele, R19) -------------------------------------
# Kate is the text editor (KWrite goes), Dolphin's search replaces KFind, Task Manager and
# Aevora Storage cover the journal viewer, disk-usage and partition tools, Aevora Welcome replaces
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
# Aurora's URLs are removed; no Aevora URLs until clearance (R61).
sed -i \
    -e 's/^NAME=.*/NAME="Aevora"/' \
    -e 's/^PRETTY_NAME=.*/PRETTY_NAME="Aevora"/' \
    -e 's/^DEFAULT_HOSTNAME=.*/DEFAULT_HOSTNAME="aevora"/' \
    -e 's/^LOGO=.*/LOGO=aevora/' \
    -e 's/^VARIANT=.*/VARIANT="Development build"/' \
    -e 's/^ANSI_COLOR=.*/ANSI_COLOR="0;38;2;47;111;235"/' \
    -e '/^HOME_URL=/d' -e '/^DOCUMENTATION_URL=/d' -e '/^SUPPORT_URL=/d' -e '/^BUG_REPORT_URL=/d' \
    /usr/lib/os-release
# Keys the parent may not set are added, so the edits above cannot silently do nothing.
grep -q '^DEFAULT_HOSTNAME=' /usr/lib/os-release || echo 'DEFAULT_HOSTNAME="aevora"' >> /usr/lib/os-release
grep -q '^VARIANT=' /usr/lib/os-release || echo 'VARIANT="Development build"' >> /usr/lib/os-release

put "${ART}/logos/aevora-logo-256.png" /usr/share/pixmaps/aevora-logo.png
put "${ART}/logos/aevora-boot-white-256.png" /usr/share/pixmaps/aevora-boot-white.png
put "${ART}/logos/aevora-mark.svg" /usr/share/icons/hicolor/scalable/apps/aevora.svg
# Boot splash (H4). Plymouth's default theme, bgrt, draws the firmware logo, a spinner and the
# spinner theme's watermark.png, which Aurora sets to its wordmark (kinoite-watermark.png is a
# copy). dracut also copies system-logo-white.png, Aurora's mark, into the initramfs. All of
# them become the Aevora mark; initramfs.sh rebuilds the initramfs in the next build step.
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
require_file "${ART}/logos/aevora-boot-white-256.png"
python3 - "${ART}/logos/aevora-boot-white-256.png" /tmp/aevora-watermark.png <<'PY'
import sys
from PIL import Image
im = Image.open(sys.argv[1])
im.load()
if im.size != (256, 256) or im.mode != "RGBA":
    sys.exit("boot logo: expected a 256x256 RGBA image")
im.resize((64, 64), Image.Resampling.LANCZOS).save(sys.argv[2], format="PNG")
PY
for f in "${BOOT_WATERMARKS[@]}"; do
    install -m 0644 /tmp/aevora-watermark.png "${f}"
done
rm -f /tmp/aevora-watermark.png
put "${ART}/logos/aevora-boot-white-256.png" "${BOOT_LOGO}"
# The panel launcher must follow the colour scheme (dark on Dawn, light on Dusk). Plasma
# recolours symbolic icons through the "current-color-scheme" stylesheet, so the validated
# source is rewritten here by fixed code: one fixed <style> element, one fixed class.
require_file "${ART}/logos/aevora-launcher-symbolic.svg"
python3 - "${ART}/logos/aevora-launcher-symbolic.svg" /tmp/aevora-launcher-symbolic.svg <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
style = '<style id="current-color-scheme" type="text/css">.ColorScheme-Text { color:#1d1d1f; }</style>'
out, n = re.subn(r'(<svg\b[^>]*>)', lambda m: m.group(1) + "\n  " + style, src, count=1)
out, k = re.subn(r'fill="currentColor"', 'fill="currentColor" class="ColorScheme-Text"', out)
if n != 1 or k < 1:
    sys.exit("launcher icon: expected one <svg> and at least one currentColor fill")
open(sys.argv[2], "w", encoding="utf-8").write(out)
PY
install -D -m 0644 /tmp/aevora-launcher-symbolic.svg /usr/share/icons/hicolor/symbolic/apps/aevora-launcher-symbolic.svg
install -D -m 0644 /tmp/aevora-launcher-symbolic.svg /usr/share/icons/hicolor/scalable/apps/aevora-launcher-symbolic.svg
rm -f /tmp/aevora-launcher-symbolic.svg
for about in /etc/xdg/kcm-about-distrorc "${PROFILE}/kcm-about-distrorc"; do
    printf '[General]\nLogoPath=/usr/share/pixmaps/aevora-logo.png\n' > "${about}"
done

# --- Step C (first part): wallpapers and colour schemes -------------------------
# L7: Coast, Sage, Ember and Graphite have their own recoloured Aevora wallpaper.
for wp in Aevora AevoraCoast AevoraSage AevoraEmber AevoraGraphite; do
    W="/usr/share/wallpapers/${wp}"
    put "${ART}/wallpapers/${wp}/metadata.json" "${W}/metadata.json"
    # D28: carry the wallpaper credit and licence with the installed package.
    put "${ART}/LICENSE.md" "${W}/LICENSE.md"
    for size in 3840x2160 5120x2880; do
        put "${ART}/wallpapers/${wp}/contents/images/${size}.png" "${W}/contents/images/${size}.png"
        put "${ART}/wallpapers/${wp}/contents/images_dark/${size}.png" "${W}/contents/images_dark/${size}.png"
    done
done
put "${RUNTIME}/color-schemes/AevoraDawn.colors" /usr/share/color-schemes/AevoraDawn.colors
put "${RUNTIME}/color-schemes/AevoraDusk.colors" /usr/share/color-schemes/AevoraDusk.colors
for scheme in AevoraCoast AevoraSage AevoraEmber AevoraGraphite; do
    put "${RUNTIME}/color-schemes/${scheme}.colors" "/usr/share/color-schemes/${scheme}.colors"
done

# --- Step D/E: layouts and the layout switcher ------------------------------------
for layout in signature classic developer; do
    put "${RUNTIME}/layouts/${layout}.js" "/usr/share/aevora/layouts/${layout}.js"
done
put_exec "${RUNTIME}/bin/aevora-layout" /usr/bin/aevora-layout
put "${RUNTIME}/applications/org.aevora.layout.desktop" /usr/share/applications/org.aevora.layout.desktop
put "${RUNTIME}/applications/org.aevora.layout-restore.desktop" /usr/share/applications/org.aevora.layout-restore.desktop

# --- App bundles and AI (D5/R17, R69, D7): browser launchers for cloud assistants;
#     local AI apps, engineering kit and code editor installed on request -------------
put_exec "${RUNTIME}/bin/aevora-bundle" /usr/bin/aevora-bundle
put_exec "${RUNTIME}/bin/aevora-open-web" /usr/bin/aevora-open-web
# Gemini, DeepSeek and Microsoft Copilot open as web apps: their own Chromium window.
put_exec "${RUNTIME}/bin/aevora-web-app" /usr/bin/aevora-web-app
for bundle in ai engineering developer vscode; do
    put "${RUNTIME}/bundles/${bundle}.list" "/usr/share/aevora/bundles/${bundle}.list"
done
put_exec "${RUNTIME}/bin/aevora-welcome" /usr/bin/aevora-welcome
put "${RUNTIME}/applications/org.aevora.welcome.desktop" /usr/share/applications/org.aevora.welcome.desktop
put "${RUNTIME}/applications/org.aevora.welcome-autostart.desktop" /etc/xdg/autostart/org.aevora.welcome.desktop
for entry in engineering developer; do
    put "${RUNTIME}/applications/org.aevora.bundle.${entry}.desktop" "/usr/share/applications/org.aevora.bundle.${entry}.desktop"
done
# Claude and ChatGPT are the vendors' desktop apps (below), not web launchers.
for app in gemini perplexity deepseek copilot install-local; do
    put "${RUNTIME}/ai/applications/org.aevora.ai.${app}.desktop" "/usr/share/applications/org.aevora.ai.${app}.desktop"
done
# R21: Netflix opens through the same helper as a Chrome web app (Chrome's Widevine plays it); it is
# in Start under Media, not in the AI menu.
put "${RUNTIME}/applications/org.aevora.netflix.desktop" /usr/share/applications/org.aevora.netflix.desktop
put "${RUNTIME}/ai/menu/aevora-ai.menu" /etc/xdg/menus/applications-merged/aevora-ai.menu
put "${RUNTIME}/ai/menu/aevora-ai.directory" /usr/share/desktop-directories/aevora-ai.directory

# Aevora Global Themes (light and dark): colours, wallpaper, Signature layout, splash.
# The theme layout is the wallpaper prelude followed by the Signature layout (one source).
require_file "${RUNTIME}/layouts/global-theme-prelude.js"
for lnf in org.aevora.dawn.desktop org.aevora.dusk.desktop org.aevora.coast.desktop org.aevora.sage.desktop org.aevora.ember.desktop org.aevora.graphite.desktop org.aevora.mac.desktop org.aevora.macdusk.desktop org.aevora.eleven.desktop; do
    for f in metadata.json contents/defaults; do
        put "${RUNTIME}/look-and-feel/${lnf}/${f}" "/usr/share/plasma/look-and-feel/${lnf}/${f}"
    done
    install -d "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts"
    # Aevora Eleven has the Windows 11-like taskbar (Classic layout); the rest the Signature one.
    layout=signature.js
    [[ "${lnf}" == org.aevora.eleven.desktop ]] && layout=classic.js
    cat "${RUNTIME}/layouts/global-theme-prelude.js" "${RUNTIME}/layouts/${layout}" \
        > "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
done
# Changes to the layout for desktops that already exist: Plasma runs each script once per user.
PLASMA_UPDATES=/usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates
test -d "${PLASMA_UPDATES}" || { echo "Plasma update scripts folder missing: ${PLASMA_UPDATES}" >&2; exit 1; }
for script in "${RUNTIME}"/plasma-updates/*.js; do
    put "${script}" "${PLASMA_UPDATES}/$(basename "${script}")"
done
SPLASH=/usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/splash
put "${RUNTIME}/splash/Splash.qml" "${SPLASH}/Splash.qml"
put "${ART}/logos/aevora-boot-white-256.png" "${SPLASH}/images/aevora-boot-white.png"

# --- Distributor logo (Aurora logo replaced) -------------------------------------
# The Aevora mark replaces the distributor logo used by About This System and elsewhere;
# the white variant is the symbolic launcher with its fill set to white at build time.
for d in /usr/share/icons/hicolor/scalable/places /usr/share/icons/hicolor/scalable; do
    put "${ART}/logos/aevora-mark.svg" "${d}/distributor-logo.svg"
done
install -m 0644 /usr/share/icons/hicolor/scalable/apps/aevora-launcher-symbolic.svg \
    /usr/share/icons/hicolor/scalable/places/distributor-logo-symbolic.svg
sed 's/fill="currentColor"/fill="#FFFFFF"/g' "${ART}/logos/aevora-launcher-symbolic.svg" \
    > /usr/share/icons/hicolor/scalable/places/distributor-logo-white.svg
gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true
# First-run setup (plasma-setup, H5): the Aevora wallpaper behind the setup screen instead of a
# white window, linked into the setup user's own data folder (see the file for why).
put "${RUNTIME}/setup/aevora-plasma-setup.conf" /usr/lib/tmpfiles.d/aevora-plasma-setup.conf
# R19: Firefox is no longer preinstalled; flatpak preinstall uninstalls it from machines that have it.
# R21: the same for the Chromium Flatpak (Google Chrome, in the image, is the Aevora browser); its
# profile data stays in ~/.var/app/org.chromium.Chromium (docs/AEVORA-BROWSER.md).
# The Aevora browser (docs/AEVORA-BROWSER.md): Google Chrome, with Aevora's start page and colour
# as recommended policies the person can change. The files below are the sources Chrome's and
# Brave's policies are built from further down (paths rewritten there).
put "${RUNTIME}/browser/chromium/policies/recommended/aevora.json" /usr/share/aevora/chromium/policies/recommended/aevora.json
put "${RUNTIME}/browser/chromium/start/index.html" /usr/share/aevora/chromium/start/index.html
# The ECHO side panel: a small extension, signed here with a key made for this build and then
# deleted (none is kept anywhere), force-installed from the same folder; the policies naming its
# id are written next to it. Its aevora-echo: links go to "aevora-home ask-url".
ECHO_ID="$(python3 /ctx/pack-echo.py "${RUNTIME}/browser/echo-extension" /usr/share/aevora/chromium)"
put "${RUNTIME}/applications/org.aevora.echo-link.desktop" /usr/share/applications/org.aevora.echo-link.desktop
# Browser round two (docs/AEVORA-BROWSER.md): the privacy defaults are recommended policies (the
# file above); the two Chromium will not take as recommended (promotions, sign-in interception)
# are managed here; uBlock Origin Lite is force-installed from the Web Store (pack-echo.py's list).
put "${RUNTIME}/browser/chromium/policies/managed/aevora-quiet.json" /usr/share/aevora/chromium/policies/managed/aevora-quiet.json
# R19 (docs/AEVORA-BROWSER.md): intrusive-ad blocking, the Privacy Sandbox ad features and prompt
# off, and Chromium's own DNS-over-HTTPS off so lookups go through Shield's Quad9-over-TLS resolver.
# Managed: none of these can be recommended (no can_be_recommended in their definitions).
put "${RUNTIME}/browser/chromium/policies/managed/aevora-privacy.json" /usr/share/aevora/chromium/policies/managed/aevora-privacy.json
# R20: Chrome's entry is "Aevora Browser"; the login step takes back the per-person Chromium copy
# that earlier releases wrote under that name (people who updated from an older release still have it).
put "${RUNTIME}/icons/Aevora/scalable/apps/org.aevora.browser.svg" /usr/share/icons/hicolor/scalable/apps/org.aevora.browser.svg
put_exec "${RUNTIME}/libexec/aevora-browser-launcher" /usr/libexec/aevora/aevora-browser-launcher
put "${RUNTIME}/systemd/aevora-browser-launcher.service" /usr/lib/systemd/user/aevora-browser-launcher.service
systemctl --global enable aevora-browser-launcher.service
# --- R20 Brave: a second browser, preinstalled (Dele, R20) ------------------------------------
# Brave from Brave's own signed RPM repository, the file Brave publishes at
# https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo written out here as the NordVPN
# one is: HTTPS, gpgcheck on, so a wrong repository or key fails the build. Nothing already in the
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
    | install -D -m 0644 /dev/stdin /usr/lib/tmpfiles.d/aevora-brave.conf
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
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/brave.txt <<EOF_NOTE
Brave, from Brave's RPM repository (https://brave-browser-rpm-release.s3.brave.com), unmodified:
${BRAVE_NEVRA}
EOF_NOTE
# Brave reads Chromium-format policies from /etc/brave/policies (brave-core app/brave_main_delegate.cc).
# Managed: Rewards, Wallet, Brave VPN, Leo (AI chat), Brave News and Tor off; Brave's own
# DNS-over-HTTPS off so lookups go through Shield's Quad9-over-TLS resolver. Shields keep their
# defaults (ads and trackers blocked). ECHO is force-installed: the same CRX and id as the Aevora
# browser's (pack-echo.py), from an update manifest naming the CRX by its path outside the Flatpak
# sandbox; its aevora-echo: links open without a prompt from its own origin only.
require_file "${RUNTIME}/browser/brave/policies/managed/aevora-brave.json"
sed "s/@ECHO_ID@/${ECHO_ID}/g" "${RUNTIME}/browser/brave/policies/managed/aevora-brave.json" \
    | install -D -m 0644 /dev/stdin /etc/brave/policies/managed/aevora-brave.json
sed 's#file:///app/chromium/policies/aevora/#file:///usr/share/aevora/chromium/#' /usr/share/aevora/chromium/echo/update.xml \
    | install -D -m 0644 /dev/stdin /usr/share/aevora/brave/echo/update.xml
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
# Bottles comes from Flathub on first start like the browser; aevora-run-exe asks once per program.
put "${RUNTIME}/flatpak/aevora-bottles.preinstall" /usr/share/flatpak/preinstall.d/aevora-bottles.preinstall
# An office suite, so documents, spreadsheets and slides open by double-click (first boot, Flathub).
put "${RUNTIME}/flatpak/aevora-office.preinstall" /usr/share/flatpak/preinstall.d/aevora-office.preinstall
# Dates, numbers and currency follow British conventions unless the user chooses otherwise.
printf '[Formats]\nLANG=en_GB.UTF-8\n' > "${PROFILE}/plasma-localerc"
put_exec "${RUNTIME}/bin/aevora-run-exe" /usr/bin/aevora-run-exe
put "${RUNTIME}/applications/org.aevora.windows-app.desktop" /usr/share/applications/org.aevora.windows-app.desktop
put "${RUNTIME}/kde-mimeapps.list" /etc/xdg/kde-mimeapps.list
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
# Claude Code – Aevora: Konsole on the Aevora source, continuing the last conversation.
put_exec "${RUNTIME}/bin/aevora-claude-code" /usr/bin/aevora-claude-code
put "${RUNTIME}/applications/aevora-claude-code.desktop" /usr/share/applications/aevora-claude-code.desktop
# Claude Code itself (FIXES P3): Anthropic's stable native build, checked against its manifest's
# SHA-256 before it is installed; /usr/bin/claude prefers a self-updating copy in the home folder.
/ctx/fetch-claude-code.sh /usr/lib/aevora/claude-code
put_exec "${RUNTIME}/bin/claude" /usr/bin/claude
# GitHub Copilot: GitHub's Copilot CLI in Konsole, installed with Homebrew on first use if the
# person agrees ("brew install copilot-cli", GitHub's route for Linux).
put_exec "${RUNTIME}/bin/aevora-github-copilot" /usr/bin/aevora-github-copilot
put "${RUNTIME}/applications/org.aevora.github-copilot.desktop" /usr/share/applications/org.aevora.github-copilot.desktop
# VS Code with GitHub Copilot: Flathub's VS Code on first start like the browser (closed source,
# so never in the image); aevora-vscode adds the Copilot extensions the first time it opens it.
put "${RUNTIME}/flatpak/aevora-vscode.preinstall" /usr/share/flatpak/preinstall.d/aevora-vscode.preinstall
put_exec "${RUNTIME}/bin/aevora-vscode" /usr/bin/aevora-vscode
put "${RUNTIME}/applications/org.aevora.vscode.desktop" /usr/share/applications/org.aevora.vscode.desktop
# Media players from Flathub on first start: VLC opens video, Elisa music (kde-mimeapps.list).
put "${RUNTIME}/flatpak/aevora-media.preinstall" /usr/share/flatpak/preinstall.d/aevora-media.preinstall
# Surfshark (R8-9): Surfshark's verified Flathub app on first start, like the media players.
put "${RUNTIME}/flatpak/aevora-surfshark.preinstall" /usr/share/flatpak/preinstall.d/aevora-surfshark.preinstall
# Phone link: KDE Connect (in Aurora) is "Aevora Link". Aurora's default zone already opens
# 1025-65535, which covers KDE Connect's 1714-1764; firewalld's kdeconnect service is added so
# the zone names it, and stays open if those wide ranges are ever closed.
rename_app /usr/share/applications/org.kde.kdeconnect.app.desktop "Aevora Link"
FW_ZONE="$(firewall-offline-cmd --get-default-zone)"
firewall-offline-cmd --zone="${FW_ZONE}" --add-service=kdeconnect
# --- R15 Aevora Shield (network): firewall zones, encrypted DNS, USB protection, hardening ---------
# Two Aevora zones: aevora-home (the default; as open as the FedoraWorkstation zone it replaces, so
# existing installs keep what they rely on: SSH, ports 1025-65535 TCP and UDP, KDE Connect, mDNS,
# DHCPv6) and aevora-public (DHCPv6 only, everything else dropped). "aevora-shield-net firewall mode home|public" switches the default
# zone and the zone of the active wired, Wi-Fi and mobile connections; a NetworkManager dispatcher
# puts open Wi-Fi networks in aevora-public (default on). Waydroid's bridge and Tailscale stay in
# the trusted zone in either mode: Fedora's waydroid-net.sh binds waydroid0 there when it starts,
# and the permanent bindings keep both there should that ever be missed.
for zone in aevora-home aevora-public; do
    put "${RUNTIME}/firewalld/${zone}.xml" "/usr/lib/firewalld/zones/${zone}.xml"
done
firewall-offline-cmd --set-default-zone=aevora-home
firewall-offline-cmd --zone=trusted --add-interface=waydroid0
firewall-offline-cmd --zone=trusted --add-interface=tailscale0
put_exec "${RUNTIME}/libexec/aevora-shield-net" /usr/libexec/aevora-shield-net
ln -sf /usr/libexec/aevora-shield-net /usr/bin/aevora-shield-net
put_exec "${RUNTIME}/networkmanager/60-aevora-open-wifi" /usr/lib/NetworkManager/dispatcher.d/60-aevora-open-wifi
# Changes run as root through pkexec; active local administrators need no password to strengthen
# protection and their password to weaken it, for the listed commands of
# /usr/libexec/aevora-shield-net only.
put "${RUNTIME}/polkit/org.aevora.shield-net.policy" /usr/share/polkit-1/actions/org.aevora.shield-net.policy
put "${RUNTIME}/polkit/49-aevora-shield-net.rules" /usr/share/polkit-1/rules.d/49-aevora-shield-net.rules
# Encrypted DNS: Quad9 over TLS when the network allows it (opportunistic, so captive portals keep
# working), DNSSEC where the resolver supports it. Domains=~. routes lookups without a more
# specific routing domain to Quad9; a VPN's or Tailscale's own domains keep their own DNS.
put "${RUNTIME}/systemd/aevora-dns.resolved.conf" /usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf
# Kernel hardening; ip_forward is left alone (Waydroid and Tailscale forward).
put "${RUNTIME}/systemd/aevora-hardening.sysctl.conf" /usr/lib/sysctl.d/60-aevora-hardening.conf
# USB protection: Fedora's USBGuard, installed like Waydroid (nothing already in the image may
# change) and never enabled here, so a fresh install cannot lock out its keyboard. "aevora-shield-net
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
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/usbguard.txt <<EOF_NOTE
USBGuard (${UG_NEVRA}), https://usbguard.github.io, Fedora package, unmodified.
EOF_NOTE
UG_CONF=/etc/usbguard/usbguard-daemon.conf
sed -i -e 's/^ImplicitPolicyTarget=.*/ImplicitPolicyTarget=block/' \
       -e 's/^PresentDevicePolicy=.*/PresentDevicePolicy=apply-policy/' "${UG_CONF}"
systemctl disable usbguard.service
# Blocked USB devices in Shield and a notification offering "Allow" (aevora-usb-notify, a user
# unit): members of wheel may list USB devices and watch their events without root, through
# usbguard's IPC access control file (usbguard-daemon.conf(5), IPC ACCESS CONTROL), and change
# nothing; allowing one stays "pkexec aevora-shield-net usb allow <id>" with the password.
# IPCAllowedGroups stays empty: a group listed there gets full IPC access (allow-device,
# set-parameter), which would step around that password.
sed -i -e 's|^IPCAllowedGroups=.*|IPCAllowedGroups=|' \
       -e 's|^IPCAccessControlFiles=.*|IPCAccessControlFiles=/etc/usbguard/IPCAccessControl.d/|' "${UG_CONF}"
grep -q '^IPCAccessControlFiles=' "${UG_CONF}" || echo 'IPCAccessControlFiles=/etc/usbguard/IPCAccessControl.d/' >> "${UG_CONF}"
install -D -m 0600 "${RUNTIME}/usbguard/IPCAccessControl-wheel" /etc/usbguard/IPCAccessControl.d/:wheel
put_exec "${RUNTIME}/libexec/aevora-usb-notify" /usr/libexec/aevora/aevora-usb-notify
put "${RUNTIME}/systemd/aevora-usb-notify.service" /usr/lib/systemd/user/aevora-usb-notify.service
systemctl --global enable aevora-usb-notify.service
# Checks for the Shield (network) pieces.
firewall-offline-cmd --check-config
[[ "$(firewall-offline-cmd --get-default-zone)" == aevora-home ]] || { echo "aevora-home is not the default zone" >&2; exit 1; }
for svc in dhcpv6-client ssh mdns kdeconnect; do
    firewall-offline-cmd --zone=aevora-home --query-service="${svc}" >/dev/null \
        || { echo "aevora-home does not allow ${svc}" >&2; exit 1; }
done
for port in 1025-65535/tcp 1025-65535/udp; do
    firewall-offline-cmd --zone=aevora-home --query-port="${port}" >/dev/null \
        || { echo "aevora-home does not open ${port} (FedoraWorkstation did)" >&2; exit 1; }
done
[[ -z "$(firewall-offline-cmd --zone=aevora-public --list-ports)" ]] \
    || { echo "aevora-public opens ports" >&2; exit 1; }
[[ "$(firewall-offline-cmd --zone=aevora-public --list-services)" == dhcpv6-client ]] \
    || { echo "aevora-public allows more than dhcpv6-client" >&2; exit 1; }
[[ "$(firewall-offline-cmd --zone=aevora-public --get-target)" == DROP ]] || { echo "aevora-public does not drop" >&2; exit 1; }
for ifc in waydroid0 tailscale0; do
    firewall-offline-cmd --zone=trusted --query-interface="${ifc}" >/dev/null \
        || { echo "${ifc} is not in the trusted zone" >&2; exit 1; }
done
[[ -x /usr/libexec/aevora-shield-net && "$(readlink /usr/bin/aevora-shield-net)" == /usr/libexec/aevora-shield-net ]] \
    || { echo "aevora-shield-net missing" >&2; exit 1; }
[[ -x /usr/lib/NetworkManager/dispatcher.d/60-aevora-open-wifi ]] || { echo "open Wi-Fi dispatcher missing" >&2; exit 1; }
grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/aevora-shield-net</annotate>' \
    /usr/share/polkit-1/actions/org.aevora.shield-net.policy || { echo "shield-net polkit action missing" >&2; exit 1; }
grep -q '"org.aevora.shield-net.manage"' /usr/share/polkit-1/rules.d/49-aevora-shield-net.rules \
    || { echo "shield-net polkit rule missing" >&2; exit 1; }
{ grep -qx 'DNSOverTLS=opportunistic' /usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf \
    && grep -qx 'Domains=~.' /usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf \
    && grep -qx 'DNSSEC=allow-downgrade' /usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf \
    && grep -q '^DNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net ' /usr/lib/systemd/resolved.conf.d/60-aevora-dns.conf; } \
    || { echo "encrypted DNS drop-in wrong" >&2; exit 1; }
for line in 'kernel.kptr_restrict = 2' 'kernel.kexec_load_disabled = 1' 'net.ipv4.conf.all.rp_filter = 2'; do
    grep -qx "${line}" /usr/lib/sysctl.d/60-aevora-hardening.conf || { echo "hardening lacks ${line}" >&2; exit 1; }
done
! grep -qE '^[[:space:]]*[^#[:space:]].*ip_forward' /usr/lib/sysctl.d/60-aevora-hardening.conf \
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
[[ -x /usr/libexec/aevora/aevora-usb-notify ]] || { echo "aevora-usb-notify missing" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/aevora-usb-notify.service \
    || { echo "USB blocked notifications not enabled" >&2; exit 1; }
# --- end R15 Aevora Shield (network) ---------------------------------------------------------------
# --- R18 resources: battery care, memory, storage -----------------------------------------------
# Battery care: "aevora-power charge-limit 50-100" writes charge_control_end_threshold through
# /usr/libexec/aevora-power-helper (pkexec, polkit action org.aevora.power.manage: no password for
# the active session; the helper writes only a number from 50 to 100). aevora-charge-limit.service
# re-applies the saved limit (/etc/aevora/power/charge-limit) at boot; without a battery threshold
# it does nothing. Power profiles stay with tuned-ppd, which already follows AC and battery
# (battery_detection=true in Fedora's /etc/tuned/ppd.conf); no second daemon.
put_exec "${RUNTIME}/bin/aevora-power" /usr/bin/aevora-power
put_exec "${RUNTIME}/libexec/aevora-power-helper" /usr/libexec/aevora-power-helper
put "${RUNTIME}/polkit/org.aevora.power.policy" /usr/share/polkit-1/actions/org.aevora.power.policy
put "${RUNTIME}/systemd/aevora-charge-limit.service" /usr/lib/systemd/system/aevora-charge-limit.service
systemctl enable aevora-charge-limit.service
# Memory: Fedora's zram swap and systemd-oomd stay as they are; swappiness and page-cluster are
# tuned for swap that lives in RAM (reasons in the file). fstrim.timer is on by Fedora's preset.
put "${RUNTIME}/systemd/aevora-memory.sysctl.conf" /usr/lib/sysctl.d/61-aevora-memory.conf

# --- Step B: Aurora branding no longer default -----------------------------------
rm -rf /usr/share/plasma/look-and-feel/dev.getaurora.aurora.desktop \
       /usr/share/plasma/look-and-feel/dev.getaurora.auroralight.desktop \
       /usr/share/wallpapers/aurora-wallpaper-* \
       /usr/share/wallpapers/Aurora \
       /usr/share/backgrounds/aurora \
       /usr/share/pixmaps/aurora-banner.svg
# Only the six Aevora themes are offered. Breeze itself stays: Plasma falls back to it for the
# lock screen and for anything a theme does not provide. Its dark and twilight Global Themes and
# the stock colour schemes are removed so the theme pickers list Aevora only.
rm -rf /usr/share/plasma/look-and-feel/org.kde.breezedark.desktop \
       /usr/share/plasma/look-and-feel/org.kde.breezetwilight.desktop
# (The stock colour schemes are removed at the end, after every package that ships some.)

# Aurora's own links (community, documentation, offline guide) are hidden from the menu;
# the system update entry stays, with a neutral description.
for app in dev.getaurora.discussions dev.getaurora.documentation dev.getaurora.offline-docs; do
    f="/usr/share/applications/${app}.desktop"
    if [[ -f "${f}" ]]; then
        sed -i -e '/^NoDisplay=/d' -e 's/^\[Desktop Entry\]$/[Desktop Entry]\nNoDisplay=true/' "${f}"
        grep -qx 'NoDisplay=true' "${f}" || { echo "could not hide ${f}" >&2; exit 1; }
    fi
done
# Aurora's terminal greeting (its name, links and tips) is not shown in Aevora.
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
# boot copies it into /boot/grub2 (see libexec/aevora-grub-theme). Fonts keep Latin, general
# punctuation and arrows only, so they stay small; the checks below read the fonts back.
GRUB_THEME=/usr/share/aevora/grub/themes/aevora
command -v grub2-mkfont >/dev/null || { echo "grub2-mkfont missing: review L9" >&2; exit 1; }
for f in theme.txt background.png logo.png; do put "${ART}/grub/aevora/${f}" "${GRUB_THEME}/${f}"; done
for box in select menu; do
    for part in nw n ne w c e sw s se; do put "${ART}/grub/aevora/${box}_${part}.png" "${GRUB_THEME}/${box}_${part}.png"; done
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
put_exec "${RUNTIME}/libexec/aevora-grub-theme" /usr/libexec/aevora/aevora-grub-theme
put "${RUNTIME}/systemd/aevora-grub-theme.service" /usr/lib/systemd/system/aevora-grub-theme.service
systemctl enable aevora-grub-theme.service
systemctl is-enabled aevora-grub-theme.service >/dev/null || { echo "aevora-grub-theme.service not enabled" >&2; exit 1; }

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
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/kde-rounded-corners.txt <<EOF_NOTE
KDE-Rounded-Corners ${RC_TAG} (${RC_COMMIT}), GPL-3.0, ${RC_URL}
EOF_NOTE

# Aevora application style (D14, D27): Kvantum draws the Qt widgets using two original Aevora
# themes generated from design/components/application-style (tools/make-kvantum-themes.py).
# Kvantum is the Fedora package (GPL-3.0-or-later). The stock themes in kvantum-data are not
# shipped (D20): only the Aevora themes remain. Dawn uses the "kvantum" style (theme Aevora);
# Dusk names AevoraDark in full (aevora-quick sync-style); every look sets widgetStyle=kvantum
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
# Every Aevora application-style theme: Aevora (Dawn/Dusk) and one light/dark pair per accent family.
KV_ALIASES=()
KV_THEMES=(Aevora AevoraDark AevoraCoast AevoraCoastDark AevoraEmber AevoraEmberDark
           AevoraGraphite AevoraGraphiteDark AevoraSage AevoraSageDark)
for theme in "${KV_THEMES[@]}"; do
    put "${RUNTIME}/kvantum/${theme}/${theme}.kvconfig" "/usr/share/Kvantum/${theme}/${theme}.kvconfig"
    put "${RUNTIME}/kvantum/${theme}/${theme}.svg" "/usr/share/Kvantum/${theme}/${theme}.svg"
done
put "${RUNTIME}/kvantum/kvantum.kvconfig" /etc/xdg/Kvantum/kvantum.kvconfig
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/kvantum.txt <<EOF_NOTE
Kvantum (${KV_NEVRA}), GPL-3.0-or-later, https://github.com/tsujan/Kvantum, Fedora package, unmodified.
The stock themes of kvantum-data are removed. The Aevora and AevoraDark themes are original
Aevora work generated by desktop/shell/runtime/tools/make-kvantum-themes.py.
EOF_NOTE
[[ -e /usr/lib64/qt6/plugins/styles/libkvantum.so ]] || { echo "Kvantum style plugin missing" >&2; exit 1; }
# --- R5-styles: Aevora's own application, Plasma and pointer styles --------------------------
# Original Aevora work, all generated in desktop/shell/runtime/tools. The looks choose them.
# Application styles (make-kvantum-themes.py): Mac and Eleven shapes, each Dawn and Dusk.
KV_THEMES+=(AevoraMacDawn AevoraMacDusk AevoraElevenDawn AevoraElevenDusk)
for theme in AevoraMacDawn AevoraMacDusk AevoraElevenDawn AevoraElevenDusk; do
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
# Plasma styles (make-plasma-theme.py): aevora-mac and aevora-eleven beside aevora.
for style in aevora-mac aevora-eleven; do
    while IFS= read -r -d '' src; do
        put "${src}" "/usr/share/plasma/desktoptheme/${style}/${src#"${RUNTIME}/desktoptheme/${style}/"}"
    done < <(find "${RUNTIME}/desktoptheme/${style}" -type f -print0)
done
# Pointer styles (make-cursors.py): the committed SVG cursors are what Plasma 6 draws
# (cursors_scalable); the aliases are made as links here (the sources hold no links); the
# Xcursor files for XWayland and older programs are rendered from the same SVGs by the same
# tool with rsvg-convert (Fedora's librsvg2-tools, installed so that nothing else changes).
CURSOR_THEMES=(AevoraCursors AevoraCursorsDark AevoraMacCursors AevoraElevenCursors)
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
for theme in AevoraMacDawn AevoraMacDusk AevoraElevenDawn AevoraElevenDusk; do
    { test -s "/usr/share/Kvantum/${theme}/${theme}.svg" && test -s "/usr/share/Kvantum/${theme}/${theme}.kvconfig"; } \
        || { echo "Kvantum theme ${theme} incomplete" >&2; exit 1; }
done
for style in aevora-mac aevora-eleven; do
    for f in metadata.json plasmarc widgets/panel-background.svg dialogs/background.svg widgets/tooltip.svg \
             widgets/background.svg widgets/tasks.svg solid/widgets/panel-background.svg \
             solid/dialogs/background.svg translucent/widgets/panel-background.svg translucent/dialogs/background.svg; do
        test -s "/usr/share/plasma/desktoptheme/${style}/${f}" || { echo "Plasma style ${style} missing ${f}" >&2; exit 1; }
    done
    grep -q "\"Id\": \"${style}\"" "/usr/share/plasma/desktoptheme/${style}/metadata.json" \
        || { echo "Plasma style ${style} has the wrong id" >&2; exit 1; }
done
for theme in "${CURSOR_THEMES[@]}"; do
    grep -q '^Name=Aevora' "/usr/share/icons/${theme}/index.theme" || { echo "cursor theme ${theme} unnamed" >&2; exit 1; }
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
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/waydroid.txt <<EOF_NOTE
Waydroid (${WD_NEVRA}), GPL-3.0-only, https://github.com/waydroid/waydroid, Fedora package, unmodified.
The Android system images are not part of Aevora: Waydroid downloads them when the person
sets Waydroid up (waydroid init).
EOF_NOTE
put "${RUNTIME}/systemd/aevora-waydroid.tmpfiles.conf" /usr/lib/tmpfiles.d/aevora-waydroid.conf
# R7-8: room for every app that watches files (KDE warned at 90 % of 256 instances on the Chuwi).
put "${RUNTIME}/systemd/aevora-inotify.sysctl.conf" /usr/lib/sysctl.d/60-aevora-inotify.conf
[[ -x /usr/bin/waydroid ]] || { echo "waydroid missing" >&2; exit 1; }
[[ -e /usr/lib/systemd/system/waydroid-container.service ]] \
    || { echo "waydroid-container.service missing" >&2; exit 1; }
# --- R8-9: NordVPN (Dele, 6 Dec) ---------------------------------------------------------------
# NordVPN's own Linux app (daemon, command line and GUI) from NordVPN's signed RPM repository;
# gpgcheck makes a wrong repository or key fail the build. Installed like Waydroid: nothing
# already in the image may change. The repository file goes again after the install: an Aevora
# gets NordVPN updates with the image, as it gets everything else.
cat > /etc/yum.repos.d/nordvpn.repo <<'EOF_REPO'
[nordvpn]
name=NordVPN
baseurl=https://repo.nordvpn.com/yum/nordvpn/centos/x86_64
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://repo.nordvpn.com/gpg/nordvpn_public.asc
EOF_REPO
rpm -qa --qf '%{NAME}\n' | sort -u > /tmp/rpms-before
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-before
printf '%s\n' nordvpn nordvpn-gui | sort -u > /tmp/rpms-wanted
NORD_EXCLUDE="$(comm -23 /tmp/rpms-before /tmp/rpms-wanted | paste -sd,)"
# nordvpn-gui installs under /opt, which on an image system is a link to /var/opt: the install
# gets a real /opt, the app then moves to /usr/lib/nordvpn-gui and /opt is put back as it was.
OPT_LINK=""
if [[ -L /opt ]]; then OPT_LINK="$(readlink /opt)"; rm /opt; mkdir /opt; fi
dnf -y install --setopt=install_weak_deps=False --setopt=exclude="${NORD_EXCLUDE}" nordvpn nordvpn-gui
[[ -d /opt/nordvpn-gui ]] || { echo "nordvpn-gui did not install under /opt" >&2; exit 1; }
mv /opt/nordvpn-gui /usr/lib/nordvpn-gui
rmdir /opt || { echo "something besides nordvpn-gui installed under /opt" >&2; ls -la /opt >&2; exit 1; }
if [[ -n "${OPT_LINK}" ]]; then ln -s "${OPT_LINK}" /opt; else mkdir /opt; fi
rpm -qa --qf '%{NAME}-%{EPOCHNUM}:%{VERSION}-%{RELEASE}.%{ARCH}\n' | sort > /tmp/nevra-after
comm -23 /tmp/nevra-before /tmp/nevra-after > /tmp/nevra-lost
if [[ -s /tmp/nevra-lost ]]; then
    echo "installing NordVPN changed packages that were already in the image:" >&2
    cat /tmp/nevra-lost >&2
    exit 1
fi
rm -f /etc/yum.repos.d/nordvpn.repo
rm -rf /tmp/rpms-* /tmp/nevra-* /run/dnf
NORD_NEVRA="$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH} (%{LICENSE})\n' nordvpn nordvpn-gui)"
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/nordvpn.txt <<EOF_NOTE
NordVPN's Linux app, from NordVPN's RPM repository (https://repo.nordvpn.com), unmodified:
${NORD_NEVRA}
EOF_NOTE
# /var in the image reaches a computer only when Aevora is first installed, so whatever the
# packages put there moves to /usr/share/aevora/nordvpn-var and tmpfiles makes it at boot:
# directories always, files copied when missing (the daemon may update them itself).
NORD_VAR=/usr/share/aevora/nordvpn-var
# /opt/nordvpn-gui (through /var/opt on an image system) points at the app moved to /usr/lib.
printf '%s\n' 'd /var/opt 0755 root root -' 'L+ /var/opt/nordvpn-gui - - - - /usr/lib/nordvpn-gui' > /tmp/nordvpn-tmpfiles
while IFS= read -r path; do
    [[ "${path}" == /var/* && -e "${path}" && ! -L "${path}" ]] || continue
    if [[ -d "${path}" ]]; then
        read -r mode owner group < <(stat -c '%a %U %G' "${path}")
        printf 'd %s %s %s %s -\n' "${path}" "${mode}" "${owner}" "${group}" >> /tmp/nordvpn-tmpfiles
    else
        install -D -m "$(stat -c '%a' "${path}")" "${path}" "${NORD_VAR}${path}"
        printf 'C %s - - - - %s\n' "${path}" "${NORD_VAR}${path}" >> /tmp/nordvpn-tmpfiles
    fi
done < <(rpm -ql nordvpn nordvpn-gui | sort -u)
install -D -m 0644 /tmp/nordvpn-tmpfiles /usr/lib/tmpfiles.d/aevora-nordvpn.conf
rm -f /tmp/nordvpn-tmpfiles
# The group the daemon answers to, made at boot; administrators join it (takes effect at login).
put "${RUNTIME}/vpn/aevora-nordvpn.sysusers.conf" /usr/lib/sysusers.d/aevora-nordvpn.conf
put_exec "${RUNTIME}/vpn/aevora-nordvpn-group" /usr/libexec/aevora/aevora-nordvpn-group
put "${RUNTIME}/vpn/aevora-nordvpn-group.service" /usr/lib/systemd/system/aevora-nordvpn-group.service
systemctl enable aevora-nordvpn-group.service
NORD_UNITS=()
for unit in nordvpnd.socket nordvpnd.service; do
    [[ -e "/usr/lib/systemd/system/${unit}" ]] && NORD_UNITS+=("${unit}")
done
(( ${#NORD_UNITS[@]} )) || { echo "NordVPN's daemon unit (nordvpnd) missing" >&2; exit 1; }
systemctl enable "${NORD_UNITS[@]}"
[[ -x /usr/bin/nordvpn ]] || { echo "nordvpn command missing" >&2; exit 1; }
{ [[ -d /usr/lib/nordvpn-gui ]] && grep -qxF 'L+ /var/opt/nordvpn-gui - - - - /usr/lib/nordvpn-gui' /usr/lib/tmpfiles.d/aevora-nordvpn.conf; } \
    || { echo "NordVPN app not linked from /opt" >&2; exit 1; }
rpm -q nordvpn-gui >/dev/null || { echo "NordVPN GUI missing" >&2; exit 1; }
rpm -q gpg-pubkey --qf '%{SUMMARY}\n' | grep -qi nord || { echo "NordVPN signing key not imported" >&2; exit 1; }
[[ ! -e /etc/yum.repos.d/nordvpn.repo ]] || { echo "NordVPN repository left enabled" >&2; exit 1; }
for unit in "${NORD_UNITS[@]}" aevora-nordvpn-group.service; do
    systemctl is-enabled "${unit}" >/dev/null || { echo "${unit} not enabled" >&2; exit 1; }
done
grep -qx 'g nordvpn -' /usr/lib/sysusers.d/aevora-nordvpn.conf || { echo "nordvpn group not made at boot" >&2; exit 1; }
# --- R20: Google Chrome, the Aevora browser (docs/AEVORA-BROWSER.md; the user chose Chrome for
# Google-account sync of bookmarks and passwords, which only Chrome has) --------------------------
# Google's own signed RPM (google-chrome-stable) from Google's dnf repository, installed like
# NordVPN: gpgcheck on, the key fetched over HTTPS by dnf, nothing already in the image may change,
# and the repository file goes again (Chrome updates with the image). /etc/default/google-chrome is
# written first: the package's own script adds Google's repository only when that file is missing
# or says repo_add_once="true". Chrome installs under /opt, a link to /var/opt on an image system,
# so it moves to /usr/lib/google like nordvpn-gui and /opt/google/chrome is linked back at boot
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
    > /usr/lib/tmpfiles.d/aevora-chrome.conf
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/google-chrome.txt <<EOF_NOTE
Google Chrome, from Google's RPM repository (https://dl.google.com/linux/chrome/rpm/stable), unmodified
apart from its folder (/usr/lib/google/chrome): $(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' google-chrome-stable).
Google Chrome Terms of Service: https://www.google.com/chrome/terms/
EOF_NOTE
# "Aevora Browser" in the menu, the dock and Home: Chrome's own entries, renamed, with Aevora's tile.
# R21: Chrome's windows belong to com.google.Chrome.desktop, not google-chrome.desktop: Chrome
# reports the class google-chrome, and the base image's KWin rule "chrome-fix" (kde-settings
# kwinrulesrc, asserted below) makes KWin give such windows the desktop file com.google.Chrome,
# which Plasma's task manager matches by name first. So com.google.Chrome.desktop is the browser's
# entry (the web default, Home, and through preferred://browser the dock), shown in Start, and
# google-chrome.desktop is hidden; both are named and drawn alike, so either reads "Aevora Browser".
for entry in google-chrome com.google.Chrome; do
    rename_app "/usr/share/applications/${entry}.desktop" "Aevora Browser"
    sed -i -e '/^\[Desktop Entry\]$/,/^\[/{s/^Icon=.*/Icon=org.aevora.browser/}' "/usr/share/applications/${entry}.desktop"
done
sed -i -e '/^\[Desktop Entry\]$/,/^\[/{/^NoDisplay=/d}' /usr/share/applications/com.google.Chrome.desktop
sed -i -e '/^\[Desktop Entry\]$/,/^\[/{/^NoDisplay=/d;s/^Icon=.*/&\nNoDisplay=true/}' /usr/share/applications/google-chrome.desktop
# Aevora's policies for Chrome: the same files Chromium reads (above), with the folder as the host
# sees it (/usr/share/aevora/chromium, not the sandbox's /app/chromium/policies/aevora). ECHO's
# update manifest names its CRX by path too, so Chrome gets its own copy pointing at the host path.
CHROME_POLICIES=/etc/opt/chrome/policies
SANDBOX_AEVORA=file:///app/chromium/policies/aevora/
for f in managed/aevora-quiet.json managed/aevora-privacy.json managed/aevora-echo.json recommended/aevora.json; do
    install -d "${CHROME_POLICIES}/${f%/*}"
    sed -e "s#${SANDBOX_AEVORA}#file:///usr/share/aevora/chromium/#g" -e 's#/echo/update\.xml"#/echo/update-chrome.xml"#' \
        "/usr/share/aevora/chromium/policies/${f}" > "${CHROME_POLICIES}/${f}"
done
sed "s#${SANDBOX_AEVORA}#file:///usr/share/aevora/chromium/#g" /usr/share/aevora/chromium/echo/update.xml \
    > /usr/share/aevora/chromium/echo/update-chrome.xml
# --- R16: Aevora VPN (aevora-vpn, kill switch, open Wi-Fi) -------------------------------------
# One command for NordVPN and Surfshark (Surfshark as NetworkManager WireGuard profiles made from
# its website's files). NordVPN keeps its own kill switch; for Surfshark a root helper loads an
# nftables table (inet aevora_killswitch) that drops what does not leave through a tunnel, and a
# boot unit puts it back before the network starts. A dispatcher connects the chosen VPN when an
# open Wi-Fi network comes up. Changes run through pkexec (polkit action org.aevora.vpn.manage).
put_exec "${RUNTIME}/bin/aevora-vpn" /usr/bin/aevora-vpn
put_exec "${RUNTIME}/libexec/aevora-vpn-killswitch" /usr/libexec/aevora-vpn-killswitch
put_exec "${RUNTIME}/networkmanager/61-aevora-vpn-untrusted" /usr/lib/NetworkManager/dispatcher.d/61-aevora-vpn-untrusted
put "${RUNTIME}/polkit/org.aevora.vpn.policy" /usr/share/polkit-1/actions/org.aevora.vpn.policy
put "${RUNTIME}/polkit/49-aevora-vpn.rules" /usr/share/polkit-1/rules.d/49-aevora-vpn.rules
put "${RUNTIME}/vpn/aevora-vpn-killswitch.service" /usr/lib/systemd/system/aevora-vpn-killswitch.service
systemctl enable aevora-vpn-killswitch.service
[[ -x /usr/bin/aevora-vpn ]] || { echo "aevora-vpn missing" >&2; exit 1; }
[[ -x /usr/libexec/aevora-vpn-killswitch ]] || { echo "VPN kill switch helper missing" >&2; exit 1; }
[[ -x /usr/lib/NetworkManager/dispatcher.d/61-aevora-vpn-untrusted ]] || { echo "open Wi-Fi VPN dispatcher missing" >&2; exit 1; }
grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/aevora-vpn-killswitch</annotate>' \
    /usr/share/polkit-1/actions/org.aevora.vpn.policy || { echo "VPN polkit action missing" >&2; exit 1; }
grep -q '"org.aevora.vpn.manage"' /usr/share/polkit-1/rules.d/49-aevora-vpn.rules \
    || { echo "VPN polkit rule missing" >&2; exit 1; }
grep -qx 'ExecStart=/usr/libexec/aevora-vpn-killswitch restore' /usr/lib/systemd/system/aevora-vpn-killswitch.service \
    || { echo "VPN kill switch unit wrong" >&2; exit 1; }
systemctl is-enabled aevora-vpn-killswitch.service >/dev/null || { echo "aevora-vpn-killswitch.service not enabled" >&2; exit 1; }
[[ -x /usr/sbin/nft ]] || { echo "nft missing (the VPN kill switch needs it)" >&2; exit 1; }
# --- end R16 Aevora VPN --------------------------------------------------------------------------
# --- R15: Aevora Shield antivirus (ClamAV) ----------------------------------------------------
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
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/clamav.txt <<EOF_NOTE
ClamAV, Fedora packages, unmodified; virus signatures are downloaded by freshclam, not shipped:
${CLAM_NEVRA}
EOF_NOTE
put "${RUNTIME}/systemd/aevora-clamav.tmpfiles.conf" /usr/lib/tmpfiles.d/aevora-clamav.conf
put "${RUNTIME}/systemd/aevora-clamav-freshclam-once.timer.conf" \
    /usr/lib/systemd/system/clamav-freshclam-once.timer.d/aevora.conf
systemctl enable clamav-freshclam-once.timer
# One updater only: the timer, not freshclam's resident daemon.
systemctl disable clamav-freshclam.service
# The Shield backend, its weekly quick scan (on for everyone) and real-time protection for
# Downloads (a path unit, off until switched on with "aevora-shield realtime on").
put_exec "${RUNTIME}/bin/aevora-shield" /usr/bin/aevora-shield
for unit in aevora-shield-scan.service aevora-shield-scan.timer aevora-shield-realtime.service \
    aevora-shield-realtime.path; do
    put "${RUNTIME}/systemd/${unit}" "/usr/lib/systemd/user/${unit}"
done
systemctl --global enable aevora-shield-scan.timer
# --- ECHO native, phase 1 (E5, docs/echo-native/ARCHITECTURE.md) ----------------------
# The engine: llama.cpp's llama-server (MIT) built from a pinned release tag, CPU only. Every
# x86-64 CPU variant is built and the best one for the computer is picked at run time (AVX2 on
# the Chuwi). No web UI, no HTTPS, no OpenMP: nothing the build would download or that the
# image would have to keep. Build tools are removed again and the package set must be unchanged.
LLAMA_URL=https://github.com/ggml-org/llama.cpp
LLAMA_TAG=b13032
LLAMA_COMMIT=845648f8a0a74c018feeb2209df046b16cb7522a
LLAMA_DIR=/usr/libexec/aevora/echo-llama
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
ln -sfn echo-llama/llama-server /usr/libexec/aevora/echo-llama-server
install -D -m 0644 /tmp/llama.cpp/LICENSE /usr/share/licenses/aevora/llama.cpp-LICENSE
# whisper.cpp (MIT) for ECHO's voice (E16), built in the same build-tool window so the package-set
# check below covers both. Same ggml build flags as llama.cpp; only whisper-cli is built.
WHISPER_URL=https://github.com/ggml-org/whisper.cpp
WHISPER_TAG=v1.9.6
WHISPER_COMMIT=96ec4d9823e9d0211944172da35f9f29134af990
WHISPER_DIR=/usr/libexec/aevora/echo-whisper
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
ln -sfn echo-whisper/whisper-cli /usr/libexec/aevora/echo-whisper-cli
install -D -m 0644 /tmp/whisper.cpp/LICENSE /usr/share/licenses/aevora/whisper.cpp-LICENSE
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
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/llama.cpp.txt <<EOF_NOTE
llama.cpp ${LLAMA_TAG} (${LLAMA_COMMIT}), MIT, ${LLAMA_URL}: llama-server and its libraries,
built from source for ECHO, CPU only. Licence text: llama.cpp-LICENSE. No model is included.
EOF_NOTE
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/whisper.cpp.txt <<EOF_NOTE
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
/usr/libexec/aevora/echo-llama-server --version 2>&1 | grep -q "${LLAMA_COMMIT:0:7}" \
    || { echo "echo-llama-server does not run or is not ${LLAMA_TAG}" >&2; exit 1; }
LLAMA_HELP="$(/usr/libexec/aevora/echo-llama-server --help 2>&1)"
for flag in --api-key-file --no-webui --offline --host --port; do
    grep -q -- "${flag}" <<< "${LLAMA_HELP}" || { echo "echo-llama-server lacks ${flag}: ECHO relies on it" >&2; exit 1; }
done
if ldd "${WHISPER_DIR}/whisper-cli" "${WHISPER_DIR}"/lib*.so | grep -q 'not found'; then
    echo "echo-whisper-cli is missing a library once the build tools are removed" >&2; exit 1
fi
/usr/libexec/aevora/echo-whisper-cli --version 2>&1 | grep -q "${WHISPER_TAG#v}" \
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
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/pyside6.txt <<EOF_NOTE
PySide6 ($(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' python3-pyside6)), LGPL-3.0-only, Fedora package, unmodified. Used by ECHO's window.
EOF_NOTE
install -D -m 0644 /dev/stdin /usr/share/licenses/aevora/echo-python.txt <<EOF_NOTE
$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' python3-cryptography), Apache-2.0 OR BSD-3-Clause; $(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' python3-secretstorage), BSD-3-Clause. Fedora packages, unmodified. Used by ECHO to seal chats and memory with a key kept in the wallet.
EOF_NOTE
while IFS= read -r -d '' f; do
    put "${f}" "/usr/lib/aevora/echo/${f#"${RUNTIME}/echo/"}"
done < <(find "${RUNTIME}/echo/echo_core" "${RUNTIME}/echo/echo_ui" -type f \( -name '*.py' -o -name '*.qml' \) -print0)
put "${RUNTIME}/echo/catalogue.json" /usr/share/aevora/echo/catalogue.json
put_exec "${RUNTIME}/bin/aevora-echo-native" /usr/bin/aevora-echo-native
# E24: ECHO's companion on the desktop (layer-shell avatar; off until switched on in Settings).
put_exec "${RUNTIME}/bin/aevora-echo-pet" /usr/bin/aevora-echo-pet
# E19: the helper an ECHO reminder's user timer runs (`--fire TOKEN`, text sealed in routines.db).
put_exec "${RUNTIME}/libexec/aevora-echo-daemon" /usr/libexec/aevora/aevora-echo-daemon
# Release seven: the native ECHO is "the" ECHO, under the id the dock and Home already pin
# (org.aevora.echo.desktop) and, since E15, the only ECHO. Its icon is Dele's
# companion avatar (tools/make-echo-icon.py), and the 16 companion characters are installed for
# the window (Dele's own art from the ECHO app's assets, Dele's go-ahead 6 Dec).
put "${RUNTIME}/applications/org.aevora.echo.desktop" /usr/share/applications/org.aevora.echo.desktop
while IFS= read -r -d '' f; do
    put "${f}" "/usr/share/icons/${f#"${RUNTIME}/echo/icons/"}"
done < <(find "${RUNTIME}/echo/icons/hicolor" -type f -name 'org.aevora.echo.png' -print0)
while IFS= read -r -d '' f; do
    put "${f}" "/usr/share/aevora/echo/companions/${f##*/}"
done < <(find "${RUNTIME}/echo/companions" -maxdepth 1 -type f -name '*.png' -print0)
python3 -I -m compileall -q /usr/lib/aevora/echo
for qml in Main ChatPage MessageBubble LibraryPage FirstRunPage MemoryPage SettingsPage GuardianPage ReviewCard CameraPanel \
           PetAvatar PetLayer PetFloating; do
    test -s "/usr/lib/aevora/echo/echo_ui/qml/${qml}.qml" || { echo "ECHO window file ${qml}.qml missing" >&2; exit 1; }
done
for module in org/kde/kirigami org/kde/desktop; do
    test -d "/usr/lib64/qt6/qml/${module}" || { echo "QML module ${module} missing: the ECHO window needs it" >&2; exit 1; }
done
test -d /usr/lib64/qt6/qml/org/kde/layershell \
    || { echo "QML module org/kde/layershell missing: the ECHO companion (E24) needs it" >&2; exit 1; }
test -x /usr/bin/aevora-echo-pet || { echo "the ECHO companion (aevora-echo-pet) is missing" >&2; exit 1; }
python3 -I -c 'import sys; sys.path.insert(0, "/usr/lib/aevora/echo")
import PySide6.QtQml, PySide6.QtQuickControls2, PySide6.QtWidgets, echo_ui.bridge, secretstorage
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from echo_core import backup, keys, memory, seal, vault
from echo_core import catalogue
c = catalogue.load()
assert c.default == "gemma4-e4b" and c.fallback == "gemma4-e2b", "ECHO default model changed"
assert all(m.licence in catalogue.OPEN_LICENCES or (m.requires_acceptance and m.licence_summary) for m in c.models), "a model that is neither Apache-2.0/MIT nor asks for its licence first"
assert c.speech is not None and c.speech.licence == "MIT", "the speech model is missing or not MIT"' \
    || { echo "ECHO native does not import, or its catalogue is wrong" >&2; exit 1; }
test -x /usr/libexec/aevora/aevora-echo-daemon || { echo "ECHO reminder helper missing" >&2; exit 1; }
python3 -I -c 'import sys; sys.path.insert(0, "/usr/lib/aevora/echo")
from echo_core import routines, briefing, ics' || { echo "ECHO reminder helper does not import" >&2; exit 1; }
# E20: the morning briefing (imported above with its .ics reader) runs as the helper's `--briefing`.
grep -qF -- '--briefing' /usr/libexec/aevora/aevora-echo-daemon \
    || { echo "the ECHO helper has no --briefing" >&2; exit 1; }
grep -qxF 'Exec=aevora-echo-native' /usr/share/applications/org.aevora.echo.desktop \
    || { echo "the ECHO launcher (org.aevora.echo.desktop) does not start aevora-echo-native" >&2; exit 1; }
for size in 16 22 24 32 48 64 128 256 512; do
    test -s "/usr/share/icons/hicolor/${size}x${size}/apps/org.aevora.echo.png" \
        || { echo "ECHO icon ${size}x${size} missing" >&2; exit 1; }
done
[[ "$(find /usr/share/aevora/echo/companions -name '*.png' | wc -l)" -eq 19 ]] \
    || { echo "ECHO companion art incomplete (16 characters and 3 pet sheets expected)" >&2; exit 1; }
test -x /usr/bin/pdftotext \
    || { echo "pdftotext missing (poppler-utils, from the base image): ECHO reads PDF attachments with it" >&2; exit 1; }
# Aevora Plasma theme (glass top bar, dock, pop-ups, tooltips, desktop widgets) and the
# Aevora Workspaces pill switcher. Both are original Aevora work generated or written in
# desktop/shell/runtime (tools/make-plasma-theme.py, plasmoids/org.aevora.workspaces).
while IFS= read -r -d '' src; do
    put "${src}" "/usr/share/plasma/desktoptheme/aevora/${src#"${RUNTIME}/desktoptheme/aevora/"}"
done < <(find "${RUNTIME}/desktoptheme/aevora" -type f -print0)
install_plasmoid org.aevora.workspaces
# Aevora Control Centre (top bar) and the helper that does its system work.
install_plasmoid org.aevora.controlcentre
put_exec "${RUNTIME}/bin/aevora-quick" /usr/bin/aevora-quick
# Aevora Agent: screen control for Claude (MCP server), off by default, switched on per session
# from the Control Centre with a tray indicator while on. Input uses ydotool, which is not
# installed: input waits for the owner's yes (docs/AEVORA-AGENT.md).
put_exec "${RUNTIME}/bin/aevora-agent-mcp" /usr/bin/aevora-agent-mcp
put_exec "${RUNTIME}/bin/aevora-agent" /usr/bin/aevora-agent
# Aevora Home (top bar, Meta key) and the helper that lists apps, keeps favourites and opens ECHO.
install_plasmoid org.aevora.home
put_exec "${RUNTIME}/bin/aevora-home" /usr/bin/aevora-home
# Aevora Dock (Release five, Dele 6 Dec): the Signature layout's dock, with macOS-style
# magnification and bounce and the trash built in; `aevora-dock classic|aevora` switches between it
# and Plasma's own dock (the one-time update in plasma-updates/ moves existing docks over).
# Every file of the plasmoid (R8-1: a fixed list here missed release seven's reorder.js, and the
# dock failed to load on the Chuwi); AEVORA_DOCK_FILES below names the ones the checks assert.
install_plasmoid org.aevora.dock
# Aevora Stack (R21): folder stacks; the dock loads its grid from beside it.
install_plasmoid org.aevora.stack
# Aevora Dock Space (R8-3): the widget in the thin panel that keeps windows clear of the dock.
install_plasmoid org.aevora.dockstrut
# Aevora Start: the Eleven taskbar's Start menu (pinned apps, All apps, search, power), in place of Kickoff.
install_plasmoid org.aevora.start
# Aevora desktop widgets (Release thirteen): Today, System (ksystemstats sensors) and Ask ECHO
# (aevora-home ask). The Signature and Classic layouts and plasma-updates/aevora-2026-12-widgets.js
# place them on the main desktop.
install_plasmoid org.aevora.today
install_plasmoid org.aevora.sysmon
install_plasmoid org.aevora.askecho
# Release twenty-one: Weather (Open-Meteo, no key; Lagos until the person sets a city) and Battery and
# Devices (Plasma's powermanagement engine). The layouts place them for new desktops and
# plasma-updates/aevora-2026-12-weather-power.js for existing ones.
install_plasmoid org.aevora.weather
install_plasmoid org.aevora.power-widget
AEVORA_DOCK_FILES=(metadata.json contents/config/main.xml contents/config/config.qml contents/code/magnify.js
                   contents/code/dock.js contents/code/reorder.js contents/ui/main.qml contents/ui/DockIcon.qml
                   contents/ui/configDock.qml)
put_exec "${RUNTIME}/bin/aevora-dock" /usr/bin/aevora-dock
# R8-4: the dock's settings page sizes its panels through `aevora-dock apply` and this script.
put "${RUNTIME}/lib/aevora/dock-apply.js" /usr/lib/aevora/dock-apply.js
# R19, R22: at most six background-app icons in the tray, the rest behind the arrow. The layouts and
# plasma-updates/aevora-2026-12-tray-cap.js and (Plasma 6.8) -tray-r22.js mark each tray with the limit; this service keeps
# it. `aevora-tray edit` opens the tray's settings, where each icon is set to show or go behind the arrow.
put "${RUNTIME}/lib/aevora/tray-cap.js" /usr/lib/aevora/tray-cap.js
put_exec "${RUNTIME}/libexec/aevora-tray-cap" /usr/libexec/aevora/aevora-tray-cap
put "${RUNTIME}/systemd/aevora-tray-cap.service" /usr/lib/systemd/user/aevora-tray-cap.service
put_exec "${RUNTIME}/bin/aevora-tray" /usr/bin/aevora-tray
systemctl --global enable aevora-tray-cap.service
python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' /usr/libexec/aevora/aevora-tray-cap
{ grep -q 'aevora-tray-cap: ' /usr/lib/aevora/tray-cap.js && test -x /usr/libexec/aevora/aevora-tray-cap \
    && test -s "${PLASMA_UPDATES}/aevora-2026-12-tray-cap.js" \
    && test -s "${PLASMA_UPDATES}/aevora-2026-12-tray-r22.js" && test -x /usr/bin/aevora-tray \
    && test -L /etc/systemd/user/plasma-workspace.target.wants/aevora-tray-cap.service; } \
    || { echo "tray cap (aevora-tray-cap) not installed or not enabled" >&2; exit 1; }
# Claude Desktop (decision 3A) and ChatGPT: each vendor's app runs in its own Ubuntu Distrobox
# that the helper creates on first use, asking first. Nothing of Anthropic's or OpenAI's is in
# the image except OpenAI's public signing key, which the ChatGPT helper checks the .deb with.
[[ -x /usr/bin/distrobox && -x /usr/bin/podman ]] \
    || { echo "distrobox or podman missing: Claude Desktop and ChatGPT rely on them" >&2; exit 1; }
put "${RUNTIME}/lib/aevora/distrobox-app.sh" /usr/lib/aevora/distrobox-app.sh
put "${RUNTIME}/applications/org.aevora.claude-desktop.desktop" /usr/share/applications/org.aevora.claude-desktop.desktop
put_exec "${RUNTIME}/bin/aevora-claude-desktop" /usr/bin/aevora-claude-desktop
[[ -x /usr/bin/aevora-claude-desktop ]] || { echo "aevora-claude-desktop not installed" >&2; exit 1; }
put "${RUNTIME}/keys/openai-codex-linux.asc" /usr/share/aevora/keys/openai-codex-linux.asc
put "${RUNTIME}/applications/org.aevora.chatgpt-desktop.desktop" /usr/share/applications/org.aevora.chatgpt-desktop.desktop
put_exec "${RUNTIME}/bin/aevora-chatgpt-desktop" /usr/bin/aevora-chatgpt-desktop
# Keep the application style (Kvantum) in step with the active theme, however it was chosen.
for unit in aevora-style-sync.service aevora-style-sync.path; do
    put "${RUNTIME}/systemd/${unit}" "/usr/lib/systemd/user/${unit}"
done
systemctl --global enable aevora-style-sync.path aevora-style-sync.service
# Release four: Plasma refreshes its theme and icon caches only when a file's date changes, and
# every file in this image keeps one fixed date, so new artwork was ignored after an update (tiny
# dock icons on the Chuwi, 6 Dec). Each image gets its own build id; at the first login on a new
# one, aevora-theme-cache forgets those caches before the desktop starts.
mkdir -p /usr/share/aevora
printf 'aevora-%s-%s\n' "$(date -u +%Y%m%dT%H%M%SZ)" "$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')" \
    > /usr/share/aevora/build-id
put_exec "${RUNTIME}/libexec/aevora-theme-cache" /usr/libexec/aevora/aevora-theme-cache
put "${RUNTIME}/systemd/aevora-theme-cache.service" /usr/lib/systemd/user/aevora-theme-cache.service
systemctl --global enable aevora-theme-cache.service
[[ -s /usr/share/aevora/build-id && -x /usr/libexec/aevora/aevora-theme-cache ]] \
    || { echo "theme cache refresh not installed" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/aevora-theme-cache.service \
    || { echo "theme cache refresh not enabled" >&2; exit 1; }
# R5-looks: once per person, a look that is no longer installed (the stock ones are removed
# below) moves to Aevora Dawn after login instead of Plasma's now-hidden Breeze.
put_exec "${RUNTIME}/libexec/aevora-looks-fallback" /usr/libexec/aevora/aevora-looks-fallback
put "${RUNTIME}/systemd/aevora-looks-fallback.service" /usr/lib/systemd/user/aevora-looks-fallback.service
systemctl --global enable aevora-looks-fallback.service
test -L /etc/systemd/user/plasma-workspace.target.wants/aevora-looks-fallback.service \
    || { echo "looks fallback not enabled" >&2; exit 1; }
# Aevora Updates: switch and "Check now" in the Control Centre, and a restart offer when an
# update has downloaded. Downloading is Aurora's uupd; administrators may start these units
# without a password (polkit rule, three units, "start" only).
[[ -e /usr/lib/systemd/system/uupd.timer && -e /usr/lib/systemd/system/uupd.service ]] \
    || { echo "uupd missing: Aevora Updates relies on it" >&2; exit 1; }
rpm -q libnotify >/dev/null || dnf -y install --setopt=install_weak_deps=False libnotify
put_exec "${RUNTIME}/bin/aevora-update" /usr/bin/aevora-update
for unit in aevora-update-auto-on.service aevora-update-auto-off.service; do
    put "${RUNTIME}/systemd/${unit}" "/usr/lib/systemd/system/${unit}"
done
for unit in aevora-update-notify.service aevora-update-notify.timer; do
    put "${RUNTIME}/systemd/${unit}" "/usr/lib/systemd/user/${unit}"
done
systemctl --global enable aevora-update-notify.timer
put "${RUNTIME}/polkit/49-aevora-updates.rules" /usr/share/polkit-1/rules.d/49-aevora-updates.rules
# Aevora Files (preview, reference 04): a QML view run in its own window by plasmawindowed,
# and the helper that opens it at a folder and does its file operations (paths passed as
# arguments, never via a shell).
install_plasmoid org.aevora.files
put_exec "${RUNTIME}/bin/aevora-files" /usr/bin/aevora-files
put "${RUNTIME}/applications/org.aevora.files.desktop" /usr/share/applications/org.aevora.files.desktop
# Aevora Storage backend: drives, biggest folders/files, safe cleanups and disk health as JSON
# for the Storage tray plasmoid. Cleans only the user's cache/thumbnails/Trash; never as root.
put_exec "${RUNTIME}/bin/aevora-storage" /usr/bin/aevora-storage
# Aevora Storage: its tray entry (Hardware) and a desktop entry that opens the same view in its
# own window (plasmawindowed), so Storage is in Start under System.
install_plasmoid org.aevora.storage
# Task Manager's "Startup apps" page (R17): the apps and services that start at sign-in, each
# with a switch. aevora-startup lists and toggles the user's own login items (XDG autostart
# overrides with Hidden=true, systemctl --user enable/disable); never as root. The face is a
# KSysguard/SensorFace package; the page is listed after the shipped pages (below Processes).
put_exec "${RUNTIME}/bin/aevora-startup" /usr/bin/aevora-startup
while IFS= read -r -d '' src; do
    put "${src}" "/usr/share/ksysguard/sensorfaces/org.aevora.startupapps/${src#"${RUNTIME}/sensorfaces/org.aevora.startupapps/"}"
done < <(find "${RUNTIME}/sensorfaces/org.aevora.startupapps" -type f -print0)
put "${RUNTIME}/systemmonitor/aevora-startup.page" /usr/share/plasma-systemmonitor/aevora-startup.page
put "${RUNTIME}/applications/org.aevora.storage.desktop" /usr/share/applications/org.aevora.storage.desktop
# Aevora Shield: its tray entry (security score, virus scans and quarantine, firewall, encrypted
# DNS, USB protection; runs aevora-shield and aevora-shield-net) and a desktop entry that opens
# the same view in its own window, so Shield is in Start under System.
install_plasmoid org.aevora.shield
put "${RUNTIME}/applications/org.aevora.shield.desktop" /usr/share/applications/org.aevora.shield.desktop
# Aevora VPN: its tray entry (connect NordVPN or Surfshark, location, kill switch, auto-connect on
# open Wi-Fi; runs aevora-vpn) and a desktop entry that opens the same view in its own window, so
# Aevora VPN is in Start under System.
install_plasmoid org.aevora.vpn
put "${RUNTIME}/applications/org.aevora.vpn.desktop" /usr/share/applications/org.aevora.vpn.desktop
# R21: Shield's, VPN's, Storage's and Files' windows (plasmawindowed, class org.kde.plasmawindowed)
# get their own entries in the dock and task switcher through KWin's desktop-file rule, matched by
# exact title.
put "${RUNTIME}/kwinrulesrc" /etc/xdg/kwinrulesrc
# Aevora Snap Layouts (D10, D11): drag a window to the top middle to pick a layout, then fill
# the rest from the open windows. A declarative KWin script, enabled in look/kwinrc.
for f in metadata.json contents/ui/main.qml contents/ui/Picker.qml contents/ui/Assist.qml contents/code/layouts.js; do
    put "${RUNTIME}/kwin-scripts/org.aevora.snaplayouts/${f}" "/usr/share/kwin/scripts/org.aevora.snaplayouts/${f}"
done
# Aevora window frames (KWin Aurorae themes, generated by tools/make-window-frames.py).
for theme in AevoraDawn AevoraDusk; do
    for f in metadata.desktop "${theme}rc" decoration.svg close.svg minimize.svg maximize.svg restore.svg; do
        put "${RUNTIME}/aurorae/${theme}/${f}" "/usr/share/aurorae/themes/${theme}/${f}"
    done
done

# Aevora icon themes (original artwork, D28): Aevora for Dawn (falls back to Breeze) and
# AevoraDark for Dusk (falls back to Breeze Dark); AevoraCoast, AevoraSage and AevoraEmber carry
# only the tray icons in their look's accent and inherit Aevora or AevoraDark. Generated by
# tools/make-icons.py.
for theme in Aevora AevoraDark AevoraCoast AevoraSage AevoraEmber; do
    while IFS= read -r -d '' src; do
        put "${src}" "/usr/share/icons/${theme}/${src#"${RUNTIME}/icons/${theme}/"}"
    done < <(find "${RUNTIME}/icons/${theme}" -type f -print0)
    gtk-update-icon-cache -f "/usr/share/icons/${theme}" 2>/dev/null || true
done
# The AI assistants' tiles also go in hicolor, so they show under the other icon sets too.
for icon in chatgpt claude gemini deepseek copilot perplexity github-copilot vscode; do
    put "${RUNTIME}/icons/Aevora/scalable/apps/org.aevora.ai.${icon}.svg" "/usr/share/icons/hicolor/scalable/apps/org.aevora.ai.${icon}.svg"
done
put "${RUNTIME}/icons/Aevora/scalable/apps/org.aevora.netflix.svg" /usr/share/icons/hicolor/scalable/apps/org.aevora.netflix.svg
gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true
# More looks (Dele, 6 Dec: "the feel of macOS, Windows 11 ... more good looking options").
# Open-source themes, each from a reviewed tag checked against its commit, so an update never
# changes the look by surprise: WhiteSur (macOS-like), Fluent (Windows 11-like) and Colloid
# icons (GPL-3.0, vinceliuice) and Papirus (Fedora package); WhiteSur and Fluent window
# decorations. No Apple or Microsoft artwork is involved.
LOOKS_SRC=/tmp/aevora-looks
fetch_pinned() {  # fetch_pinned REPO TAG COMMIT: shallow clone of a tag, checked against COMMIT
    local repo="$1" tag="$2" commit="$3" dest="${LOOKS_SRC}/${1##*/}"
    git clone --quiet --depth 1 --branch "${tag}" "https://github.com/${repo}.git" "${dest}"
    [[ "$(git -C "${dest}" rev-parse HEAD)" == "${commit}" ]] \
        || { echo "${repo}: ${tag} is not the reviewed commit ${commit}" >&2; exit 1; }
}
mkdir -p "${LOOKS_SRC}"
fetch_pinned vinceliuice/WhiteSur-icon-theme 2026-09-10 73d8040da51a9ed74e47c7366e7e9ff437601a5c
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
# Release seven: drop the Android launcher's old icon copy of org.aevora.echo.desktop, once per
# user, so the dock's ECHO pin opens the native ECHO (kconf_update/aevora-echo-native-launcher.py).
put "${RUNTIME}/kconf_update/aevora-echo-native-launcher.upd" /usr/share/kconf_update/aevora-echo-native-launcher.upd
put "${RUNTIME}/kconf_update/aevora-echo-native-launcher.py" /usr/share/kconf_update/aevora-echo-native-launcher.py
# E15: the Android ECHO is gone; drop its launcher copy and state files, once per user
# (kconf_update/aevora-echo-android-cleanup.py). Native ECHO's own folders are not touched.
put "${RUNTIME}/kconf_update/aevora-echo-android-cleanup.upd" /usr/share/kconf_update/aevora-echo-android-cleanup.upd
put "${RUNTIME}/kconf_update/aevora-echo-android-cleanup.py" /usr/share/kconf_update/aevora-echo-android-cleanup.py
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
# R8-8: KDE skips .upd files whose mtime is 0, as every file in the image is; run Aevora's at login.
put_exec "${RUNTIME}/libexec/aevora-user-updates" /usr/libexec/aevora/aevora-user-updates
put "${RUNTIME}/systemd/aevora-user-updates.service" /usr/lib/systemd/user/aevora-user-updates.service
systemctl --global enable aevora-user-updates.service
test -x /usr/libexec/kf6/kconf_update || { echo "kconf_update missing: Aevora's user updates cannot run" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/aevora-user-updates.service \
    || { echo "aevora-user-updates not enabled" >&2; exit 1; }

# Defaults for new users: Aevora Dawn (light) and Aevora Dusk (dark) Global Themes.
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
printf '[KSplash]\nTheme=org.aevora.dawn.desktop\n' > "${PROFILE}/ksplashrc"
sed -i -e 's/;dev\.getaurora\.aurora-docs\.desktop//' "${PROFILE}/kicker-extra-favoritesrc"
# Lock screen and login screen (Plasma Login Manager) use the Aevora wallpaper.
sed -i -e 's#file:///usr/share/wallpapers/Aurora/#file:///usr/share/wallpapers/Aevora/#g' \
    "${PROFILE}/kscreenlockerrc" /usr/lib/plasmalogin/defaults.conf
# Plasma Login reads WallpaperPluginId (the lock screen's key, WallpaperPlugin, is ignored there).
if ! grep -q '^WallpaperPluginId=' /usr/lib/plasmalogin/defaults.conf; then
    sed -i -e '/^\[Greeter\]$/a WallpaperPluginId=org.kde.image' /usr/lib/plasmalogin/defaults.conf
fi
# The login screen runs as its own user and showed plain white with the wallpaper folder
# (seen on the Chuwi, 6 Dec): it gets the picture file itself, as the setup screen does.
LOGIN_PICTURE=file:///usr/share/wallpapers/Aevora/contents/images/3840x2160.png
sed -i -e "s#^\(Image\|PreviewImage\)=file:///usr/share/wallpapers/Aevora/\$#\1=${LOGIN_PICTURE}#" \
    /usr/lib/plasmalogin/defaults.conf
printf '[Theme]\nname=aevora\n\n[Wallpapers]\ndefaultWallpaperTheme=Aevora\ndefaultFileSuffix=.png\ndefaultWidth=3840\ndefaultHeight=2160\n' > "${PROFILE}/plasmarc"
if [[ -e /usr/share/wallpapers/Default || -L /usr/share/wallpapers/Default ]]; then
    ls -ld /usr/share/wallpapers/Default
    rm -rf /usr/share/wallpapers/Default
fi
ln -s Aevora /usr/share/wallpapers/Default

# Nothing may still name the removed Aurora look-and-feel as a default.
if grep -rIl 'dev\.getaurora\.aurora' "${PROFILE}" /etc/xdg 2>/dev/null; then
    echo "Aurora look-and-feel still referenced as a default" >&2
    exit 1
fi
if grep -rIl 'wallpapers/Aurora' "${PROFILE}" /etc/xdg /usr/lib/plasmalogin 2>/dev/null; then
    echo "removed Aurora wallpaper still referenced" >&2
    exit 1
fi
grep -q 'Theme=org.aevora.dawn.desktop' "${PROFILE}/ksplashrc" || { echo "splash default missing" >&2; exit 1; }
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    grep -qx 'LookAndFeelPackage=org.aevora.dawn.desktop' "${f}" || { echo "Aevora default missing in ${f}" >&2; exit 1; }
    grep -qx 'ColorScheme=AevoraDawn' "${f}" || { echo "Aevora colour default missing in ${f}" >&2; exit 1; }
done

# --- Positive checks on the result (039 P2): every intended default must be present ------
assert_line() {  # file, exact line
    grep -qxF -- "$2" "$1" || { echo "expected '$2' in $1" >&2; exit 1; }
}
for f in /usr/lib/os-release /etc/os-release; do
    assert_line "${f}" 'NAME="Aevora"'
    assert_line "${f}" 'PRETTY_NAME="Aevora"'
    assert_line "${f}" 'LOGO=aevora'
    assert_line "${f}" 'DEFAULT_HOSTNAME="aevora"'
    assert_line "${f}" 'VARIANT="Development build"'
    assert_line "${f}" 'ID=aurora'  # kept pending the dependency audit
    if grep -qE '^(HOME|DOCUMENTATION|SUPPORT|BUG_REPORT)_URL=' "${f}"; then
        echo "product URLs must stay unset (R61): ${f}" >&2
        exit 1
    fi
done
assert_line /etc/xdg/kcm-about-distrorc 'LogoPath=/usr/share/pixmaps/aevora-logo.png'
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    assert_line "${f}" 'DefaultLightLookAndFeel=org.aevora.dawn.desktop'
    assert_line "${f}" 'DefaultDarkLookAndFeel=org.aevora.dusk.desktop'
done
grep -q 'file:///usr/share/wallpapers/Aevora/' "${PROFILE}/kscreenlockerrc" || { echo "lock wallpaper not Aevora" >&2; exit 1; }
assert_line /usr/lib/plasmalogin/defaults.conf "Image=${LOGIN_PICTURE}"
test -s /usr/share/wallpapers/Aevora/contents/images/3840x2160.png || { echo "login picture missing" >&2; exit 1; }
assert_line /usr/lib/plasmalogin/defaults.conf 'WallpaperPluginId=org.kde.image'
[[ "$(readlink /usr/share/wallpapers/Default)" == Aevora ]] || { echo "default wallpaper link wrong" >&2; exit 1; }
for lnf in org.aevora.dawn.desktop org.aevora.dusk.desktop org.aevora.coast.desktop org.aevora.sage.desktop org.aevora.ember.desktop org.aevora.graphite.desktop; do
    test -s "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
done
test -s /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/splash/Splash.qml
if grep -rIl -i 'aurora' /usr/share/icons/hicolor/scalable/places/distributor-logo*.svg; then
    echo "Aurora branding still in the distributor logo" >&2
    exit 1
fi
# First-run setup background (H5): the link, its target, the setup user's home, and the names
# the installed plasma-setup looks for (its QML is compressed inside the binary). If any of
# these change upstream, the screen would go back to white, so the build stops instead.
assert_line /usr/lib/tmpfiles.d/aevora-plasma-setup.conf 'L /run/plasma-setup/.local/share/wallpapers/Aurora/contents/images/3840x2160.jxl - - - - /usr/share/wallpapers/Aevora/contents/images_dark/3840x2160.png'
assert_line /usr/lib/sysctl.d/60-aevora-inotify.conf 'fs.inotify.max_user_instances = 1024'
assert_line /usr/lib/tmpfiles.d/aevora-plasma-setup.conf 'L /run/plasma-setup/.local/share/wallpapers/Aurora/contents/images/1440x2960.png - - - - /usr/share/wallpapers/Aevora/contents/images_dark/3840x2160.png'
test -s /usr/share/wallpapers/Aevora/contents/images_dark/3840x2160.png || { echo "setup screen wallpaper missing" >&2; exit 1; }
grep -qE '^u plasma-setup .* /run/plasma-setup ' /usr/lib/sysusers.d/plasma-setup-sysuser.conf || { echo "plasma-setup user home changed" >&2; exit 1; }
# Nothing system-wide may provide the names it looks for instead of the links.
# Tested by path, not find: Aurora ships wallpapers/Aurora as a symbolic link, which find skips.
for d in /usr/share /usr/local/share; do
    [[ ! -e "${d}/wallpapers/Aurora/contents/images/3840x2160.jxl" ]] || { echo "an Aurora setup wallpaper would hide Aevora's (${d})" >&2; exit 1; }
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
assert_line "${PROFILE}/kwinrc" 'org.aevora.snaplayoutsEnabled=true'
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
assert_line /etc/xdg/kwinrc 'org.aevora.snaplayoutsEnabled=true'
[[ -f /usr/share/kwin/scripts/org.aevora.snaplayouts/metadata.json ]] || { echo "Snap Layouts script missing" >&2; exit 1; }
assert_line "${PROFILE}/kdeglobals" 'font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    assert_line "${f}" 'widgetStyle=kvantum'
done
assert_line /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/defaults 'widgetStyle=kvantum'
for lnf in dusk ember graphite macdusk; do
    assert_line "/usr/share/plasma/look-and-feel/org.aevora.${lnf}.desktop/contents/defaults" 'widgetStyle=kvantum'
done
for pair in "${KV_ALIASES[@]}"; do   # every <Theme>Dark alias resolves to a non-empty theme
    { test -s "/usr/share/Kvantum/${pair%%:*}/${pair%%:*}.kvconfig" && test -s "/usr/share/Kvantum/${pair%%:*}/${pair%%:*}.svg" \
        && [[ "$(readlink -f "/usr/share/Kvantum/${pair%%:*}/${pair%%:*}.svg")" == "/usr/share/Kvantum/${pair#*:}/${pair#*:}.svg" ]]; } \
        || { echo "Kvantum alias ${pair} is broken" >&2; exit 1; }
done
[[ "${KV_ALIASES[*]}" == *AevoraMacDuskDark:AevoraMacDusk* && "${KV_ALIASES[*]}" == *AevoraMacDawnDark:AevoraMacDusk* ]] \
    || { echo "Kvantum Mac aliases missing" >&2; exit 1; }
assert_line /etc/xdg/Kvantum/kvantum.kvconfig 'theme=Aevora'
[[ "$(find /usr/share/Kvantum -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | paste -sd,)" == "$(printf '%s\n' "${KV_THEMES[@]}" | sort | paste -sd,)" ]] || { echo "unexpected Kvantum themes installed" >&2; exit 1; }
for theme in "${KV_THEMES[@]}"; do
    test -s "/usr/share/Kvantum/${theme}/${theme}.svg" && test -s "/usr/share/Kvantum/${theme}/${theme}.kvconfig"
done
assert_line "${PROFILE}/plasmarc" 'name=aevora'
for f in /etc/xdg/dolphinrc "${PROFILE}/dolphinrc"; do
    assert_line "${f}" 'ShowSelectionToggle=false'
    assert_line "${f}" 'IconSize=16'
    assert_line "${f}" 'ToolButtonStyle=IconOnly'
    grep -qxF '[MainWindow][Toolbar mainToolBar]' "${f}" || { echo "${f}: Dolphin toolbar group missing" >&2; exit 1; }
done
for f in /etc/xdg/kcminputrc "${PROFILE}/kcminputrc"; do
    assert_line "${f}" 'cursorTheme=AevoraCursors'
done
for lnf in org.aevora.dawn.desktop org.aevora.dusk.desktop org.aevora.coast.desktop org.aevora.sage.desktop org.aevora.ember.desktop org.aevora.graphite.desktop; do
    assert_line "/usr/share/plasma/look-and-feel/${lnf}/contents/defaults" 'name=aevora'
    if grep -q 'org.kde.plasma.pager' "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"; then
        echo "${lnf} layout still uses the stock pager" >&2; exit 1
    fi
done
for f in metadata.json plasmarc widgets/panel-background.svg dialogs/background.svg widgets/tooltip.svg \
         widgets/background.svg solid/widgets/panel-background.svg solid/dialogs/background.svg \
         translucent/widgets/panel-background.svg translucent/dialogs/background.svg; do
    test -s "/usr/share/plasma/desktoptheme/aevora/${f}" || { echo "Aevora Plasma theme missing ${f}" >&2; exit 1; }
done
test -s /usr/share/plasma/plasmoids/org.aevora.workspaces/contents/ui/main.qml
assert_line "${PROFILE}/kwinrc" 'theme=__aurorae__svg__AevoraDawn'
assert_line /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/defaults 'theme=__aurorae__svg__AevoraDawn'
assert_line /usr/share/plasma/look-and-feel/org.aevora.dusk.desktop/contents/defaults 'theme=__aurorae__svg__AevoraDusk'
grep -q 'org.aevora.controlcentre' /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js
test -x /usr/bin/aevora-quick
test -s /usr/share/applications/org.aevora.echo.desktop
[[ ! -e /usr/share/applications/org.aevora.echo-native.desktop ]] || { echo "a second native ECHO launcher" >&2; exit 1; }
[[ ! -e /usr/share/applications/org.aevora.echo-android.desktop && ! -e /usr/bin/aevora-echo ]] \
    || { echo "the Android ECHO (E15: removed) is still installed" >&2; exit 1; }
for f in aevora-echo-native-launcher aevora-echo-android-cleanup; do
    { test -s "/usr/share/kconf_update/${f}.upd" && test -s "/usr/share/kconf_update/${f}.py"; } \
        || { echo "one-time ECHO update ${f} missing" >&2; exit 1; }
done
# Every Waydroid/LXC folder in /var is also created at boot (machines that update into this image).
for d in /var/lib/lxc /var/lib/lxcfs /var/lib/waydroid; do
    grep -qE "^d ${d} " /usr/lib/tmpfiles.d/aevora-waydroid.conf || { echo "no tmpfiles entry for ${d}" >&2; exit 1; }
done
[[ "$(systemctl is-enabled waydroid-container.service)" == enabled ]] \
    || { echo "waydroid-container.service is not enabled" >&2; exit 1; }
for tool in kdialog pkexec python3 git; do
    command -v "${tool}" >/dev/null || { echo "${tool} missing: Aevora's helpers need it" >&2; exit 1; }
done
# Kvantum and other packages installed above bring colour schemes too: remove all but Aevora's.
find /usr/share/color-schemes -maxdepth 1 -type f -name '*.colors' ! -name 'Aevora*.colors' -delete
[[ -z "$(find /usr/share/color-schemes -maxdepth 1 -name '*.colors' ! -name 'Aevora*.colors')" ]] || { echo "stock colour schemes still installed" >&2; exit 1; }
# R5-looks (Dele, 6 Dec: "remove all the old themes from fedora era"): every theme list offers
# Aevora's looks only. Allow-lists, logged removals and reference checks in prune-looks.py;
# Plasma's own fallbacks (Breeze Global Theme, "default" Plasma style, Breeze icons, Breeze
# cursors) stay, hidden where Plasma allows it. Runs after every package that ships looks.
python3 /ctx/prune-looks.py /
for lnf in org.aevora.dawn.desktop org.aevora.dusk.desktop org.aevora.coast.desktop org.aevora.sage.desktop org.aevora.ember.desktop org.aevora.graphite.desktop org.aevora.mac.desktop org.aevora.macdusk.desktop org.aevora.eleven.desktop; do
    { test -s "/usr/share/plasma/look-and-feel/${lnf}/metadata.json" && test -s "/usr/share/plasma/look-and-feel/${lnf}/contents/defaults"; } \
        || { echo "Aevora Global Theme ${lnf} missing after pruning" >&2; exit 1; }
done
test -s /usr/share/plasma/look-and-feel/org.kde.breeze.desktop/metadata.json || { echo "Breeze fallback Global Theme removed" >&2; exit 1; }
test -d /usr/share/plasma/desktoptheme/default || { echo "fallback Plasma style removed" >&2; exit 1; }
for theme in breeze breeze-dark; do
    assert_line "/usr/share/icons/${theme}/index.theme" 'Hidden=true'
done
test -d /usr/share/icons/breeze_cursors/cursors || { echo "Breeze cursors removed" >&2; exit 1; }
test -s /usr/share/wallpapers/Aevora/contents/images/3840x2160.png || { echo "Aevora wallpaper removed" >&2; exit 1; }
[[ "$(readlink /usr/share/wallpapers/Next)" == Aevora ]] || { echo "Next wallpaper is not the Aevora link" >&2; exit 1; }
assert_line /usr/share/plasma/look-and-feel/org.aevora.mac.desktop/contents/defaults 'theme=__aurorae__svg__WhiteSur'
assert_line /usr/share/plasma/look-and-feel/org.aevora.macdusk.desktop/contents/defaults 'theme=__aurorae__svg__WhiteSur-dark'
assert_line /usr/share/plasma/look-and-feel/org.aevora.macdusk.desktop/contents/defaults 'Theme=WhiteSur-dark'
assert_line /usr/share/plasma/look-and-feel/org.aevora.macdusk.desktop/contents/defaults 'ColorScheme=AevoraDusk'
test -s /usr/share/icons/WhiteSur-dark/index.theme || { echo "WhiteSur-dark icons missing" >&2; exit 1; }
test -x /usr/bin/aevora-home && test -s /usr/share/plasma/plasmoids/org.aevora.home/contents/ui/main.qml
grep -q '"org.kde.plasma.launchermenu"' /usr/share/plasma/plasmoids/org.aevora.home/metadata.json
for lnf in org.aevora.dawn.desktop org.aevora.dusk.desktop; do
    layout="/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
    if ! grep -q 'org.aevora.home' "${layout}" || grep -q 'org.kde.plasma.kickoff' "${layout}"; then
        echo "${lnf} layout does not use Aevora Home" >&2; exit 1
    fi
done
# Aevora Dock: every file of the plasmoid, its helper and one-time update, and the Signature
# layouts (Dawn, Dusk) use it rather than Plasma's Icons-only Task Manager.
# Every script main.qml imports must be installed (R8-1), and the installed tree must be the source tree.
grep -o 'import "\.\./code/[^"]*"' /usr/share/plasma/plasmoids/org.aevora.dock/contents/ui/main.qml | sed 's/import "\.\.\///; s/"$//' | while read -r js; do
    test -s "/usr/share/plasma/plasmoids/org.aevora.dock/contents/${js}" || { echo "dock main.qml imports ${js}, not installed" >&2; exit 1; }
done
# R21: the dock imports the stacks' script from the sibling org.aevora.stack package; a missing
# import is a compile error that takes the whole dock away, so each one must resolve.
grep -o 'import "\.\./\.\./\.\./[^"]*"' /usr/share/plasma/plasmoids/org.aevora.dock/contents/ui/main.qml | sed 's/^import "//; s/"$//' | while read -r rel; do
    test -s "/usr/share/plasma/plasmoids/org.aevora.dock/contents/ui/${rel}" || { echo "dock main.qml imports ${rel}, not installed" >&2; exit 1; }
done
for plasmoid in org.aevora.dock org.aevora.dockstrut org.aevora.home org.aevora.workspaces org.aevora.controlcentre org.aevora.files org.aevora.start \
                org.aevora.storage org.aevora.shield org.aevora.vpn org.aevora.today org.aevora.sysmon org.aevora.askecho org.aevora.weather org.aevora.power-widget \
                org.aevora.stack; do
    [[ "$(cd "${RUNTIME}/plasmoids/${plasmoid}" && find . -type f | sort)" == "$(cd "/usr/share/plasma/plasmoids/${plasmoid}" && find . -type f | sort)" ]] \
        || { echo "installed ${plasmoid} differs from its source tree" >&2; exit 1; }
done
for f in "${AEVORA_DOCK_FILES[@]}"; do
    test -s "/usr/share/plasma/plasmoids/org.aevora.dock/${f}" || { echo "Aevora Dock missing ${f}" >&2; exit 1; }
done
grep -q '"Id": "org.aevora.dock"' /usr/share/plasma/plasmoids/org.aevora.dock/metadata.json \
    || { echo "Aevora Dock metadata has the wrong id" >&2; exit 1; }
# Aevora desktop widgets: right ids, and the layouts and the one-time update place them.
for plasmoid in org.aevora.today org.aevora.sysmon org.aevora.askecho org.aevora.weather org.aevora.power-widget; do
    { test -s "/usr/share/plasma/plasmoids/${plasmoid}/contents/ui/main.qml" \
        && grep -q "\"Id\": \"${plasmoid}\"" "/usr/share/plasma/plasmoids/${plasmoid}/metadata.json"; } \
        || { echo "${plasmoid} missing or has the wrong id" >&2; exit 1; }
done
for lnf in org.aevora.dawn.desktop org.aevora.eleven.desktop; do
    { grep -q '\["org.aevora.sysmon", 230, 13\]' "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js" \
        && grep -q '\["org.aevora.weather", 190, 21\]' "/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"; } \
        || { echo "${lnf} layout does not place the Aevora desktop widgets" >&2; exit 1; }
done
grep -q '^print("aevora-widgets: " + aevoraAddDesktopWidgets());' "${PLASMA_UPDATES}/aevora-2026-12-widgets.js" \
    || { echo "Aevora desktop widgets update script missing" >&2; exit 1; }
grep -q '^print("aevora-weather-power: " + aevoraAddDesktopWidgets(21));' "${PLASMA_UPDATES}/aevora-2026-12-weather-power.js" \
    || { echo "Aevora Weather and Battery update script missing" >&2; exit 1; }
# Aevora Weather's "Use my location" (Release twenty-two): QtPositioning's QML module and its GeoClue
# backend (qt6-qtpositioning, in the base image) and GeoClue itself (geoclue2).
{ test -s /usr/lib64/qt6/plugins/position/libqtposition_geoclue2.so && test -s /usr/lib64/qt6/qml/QtPositioning/qmldir \
    && rpm -q geoclue2 >/dev/null; } \
    || { echo "Aevora Weather: QtPositioning's GeoClue backend or GeoClue missing" >&2; exit 1; }
{ test -s /usr/lib/aevora/dock-apply.js && grep -q 'aevora-dock: apply' /usr/lib/aevora/dock-apply.js; } \
    || { echo "aevora-dock apply script missing" >&2; exit 1; }
{ test -x /usr/bin/aevora-dock && test -s "${PLASMA_UPDATES}/aevora-2026-12-dock.js"; } \
    || { echo "aevora-dock or its update script missing" >&2; exit 1; }
for lnf in org.aevora.dawn.desktop org.aevora.dusk.desktop; do
    layout="/usr/share/plasma/look-and-feel/${lnf}/contents/layouts/org.kde.plasma.desktop-layout.js"
    # The layout may read pins from an old Icons-only Task Manager (R7-4); it must not add one.
    if ! grep -q 'addWidget("org.aevora.dock")' "${layout}" || ! grep -q 'addWidget("org.aevora.dockstrut")' "${layout}" \
        || grep -q 'addWidget("org.kde.plasma.icontasks")' "${layout}"; then
        echo "${lnf} layout does not use the Aevora Dock" >&2; exit 1
    fi
done
test -x /usr/bin/aevora-files && test -s /usr/share/plasma/plasmoids/org.aevora.files/contents/ui/FilesView.qml
# Aevora Files opens the folder it is given: the entry runs `aevora-files open %u`, which hands the
# folder to the plasmoid as plasmawindowed arguments (FIXES D6).
assert_line /usr/share/applications/org.aevora.files.desktop 'Exec=aevora-files open %u'
{ grep -q '^def open_args' /usr/bin/aevora-files \
    && grep -q 'onExternalData:' /usr/share/plasma/plasmoids/org.aevora.files/contents/ui/main.qml; } \
    || { echo "Aevora Files cannot be opened at a folder" >&2; exit 1; }
test -x /usr/bin/aevora-storage
head -n 1 /usr/bin/aevora-storage | grep -qx '#!/usr/bin/python3'
python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' /usr/bin/aevora-storage
grep -q '"Id": "org.aevora.storage"' /usr/share/plasma/plasmoids/org.aevora.storage/metadata.json \
    || { echo "Aevora Storage metadata has the wrong id" >&2; exit 1; }
grep -q '"X-Plasma-NotificationArea": "true"' /usr/share/plasma/plasmoids/org.aevora.storage/metadata.json \
    || { echo "Aevora Storage (org.aevora.storage) is not a system tray entry" >&2; exit 1; }
assert_line /usr/share/applications/org.aevora.storage.desktop 'Exec=plasmawindowed org.aevora.storage'
grep -q '"Id": "org.aevora.shield"' /usr/share/plasma/plasmoids/org.aevora.shield/metadata.json \
    || { echo "Aevora Shield metadata has the wrong id" >&2; exit 1; }
grep -q '"X-Plasma-NotificationArea": "true"' /usr/share/plasma/plasmoids/org.aevora.shield/metadata.json \
    || { echo "Aevora Shield (org.aevora.shield) is not a system tray entry" >&2; exit 1; }
assert_line /usr/share/applications/org.aevora.shield.desktop 'Exec=plasmawindowed org.aevora.shield'
# Shield's app kit (shared by copy with the VPN app): FullView imports "kit".
for f in Backdrop ChoiceCard GlassCard HeroButton SectionHeader SidebarButton StatTile; do
    test -s "/usr/share/plasma/plasmoids/org.aevora.shield/contents/ui/kit/${f}.qml" \
        || { echo "Aevora Shield kit ${f}.qml is not installed" >&2; exit 1; }
done
grep -q '"Id": "org.aevora.vpn"' /usr/share/plasma/plasmoids/org.aevora.vpn/metadata.json \
    || { echo "Aevora VPN metadata has the wrong id" >&2; exit 1; }
grep -q '"X-Plasma-NotificationArea": "true"' /usr/share/plasma/plasmoids/org.aevora.vpn/metadata.json \
    || { echo "Aevora VPN (org.aevora.vpn) is not a system tray entry" >&2; exit 1; }
assert_line /usr/share/applications/org.aevora.vpn.desktop 'Exec=plasmawindowed org.aevora.vpn'
# R21: each window's rule names the class exactly, the title the plasmoid's name exactly, and the
# entry the window opens from, which is installed.
python3 - /etc/xdg/kwinrulesrc <<'PY_RULES' || { echo "Shield's, VPN's, Storage's or Files' window would show as Plasma Windowed in the dock" >&2; exit 1; }
import configparser, json, pathlib, sys
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
c.read(sys.argv[1])
for app in ("shield", "vpn", "storage", "files"):
    name = json.loads(pathlib.Path(f"/usr/share/plasma/plasmoids/org.aevora.{app}/metadata.json").read_text())["KPlugin"]["Name"]
    want = {"wmclass": "org.kde.plasmawindowed", "wmclassmatch": "1", "title": name, "titlematch": "1",
            "desktopfile": f"org.aevora.{app}", "desktopfilerule": "2"}
    if not any(all(c[g].get(k) == v for k, v in want.items()) for g in c.sections()):
        sys.exit(f"no window rule for org.aevora.{app}")
    if not pathlib.Path(f"/usr/share/applications/org.aevora.{app}.desktop").is_file():
        sys.exit(f"org.aevora.{app}.desktop missing")
PY_RULES
# The VPN app's copy of the kit (identical to Shield's): its FullView imports "kit".
for f in Backdrop ChoiceCard GlassCard HeroButton SectionHeader SidebarButton StatTile; do
    test -s "/usr/share/plasma/plasmoids/org.aevora.vpn/contents/ui/kit/${f}.qml" \
        || { echo "Aevora VPN kit ${f}.qml is not installed" >&2; exit 1; }
done
if ! command -v plasmawindowed >/dev/null || ! command -v gio >/dev/null; then
    echo "Aevora Files needs plasmawindowed and gio" >&2
    exit 1
fi
test -s /usr/share/aurorae/themes/AevoraDawn/decoration.svg && test -s /usr/share/aurorae/themes/AevoraDusk/close.svg
for f in /etc/xdg/kdeglobals "${PROFILE}/kdeglobals"; do
    assert_line "${f}" 'Theme=Aevora'
done
assert_line /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/defaults 'Theme=Aevora'
assert_line /usr/share/plasma/look-and-feel/org.aevora.dusk.desktop/contents/defaults 'Theme=AevoraDark'
assert_line /usr/share/plasma/look-and-feel/org.aevora.graphite.desktop/contents/defaults 'Theme=AevoraDark'
# Per-look tray themes: the look names it, it inherits its base, and it carries the status icons.
for pair in coast:AevoraCoast:Aevora sage:AevoraSage:Aevora ember:AevoraEmber:AevoraDark; do
    IFS=: read -r look theme parent <<< "${pair}"
    assert_line "/usr/share/plasma/look-and-feel/org.aevora.${look}.desktop/contents/defaults" "Theme=${theme}"
    assert_line "/usr/share/icons/${theme}/index.theme" "Inherits=${parent}"
    test -s "/usr/share/icons/${theme}/scalable/status/network-wireless-100-symbolic.svg" \
        || { echo "icon theme ${theme} lacks its tray icons" >&2; exit 1; }
done
for theme in Aevora AevoraDark; do
    for f in index.theme scalable/places/folder.svg scalable/apps/org.aevora.files.svg; do
        test -s "/usr/share/icons/${theme}/${f}" || { echo "icon theme ${theme} incomplete: ${f}" >&2; exit 1; }
    done
done
test -x /usr/bin/aevora-run-exe
test -s /usr/share/flatpak/preinstall.d/aevora-bottles.preinstall
# The Aevora browser is Chrome, the default for web pages, its policies valid. R21: the Chromium
# Flatpak is not preinstalled (flatpak preinstall removes it from machines that have it), and no
# Chromium policy extension is linked into Flatpak.
[[ ! -e /usr/share/flatpak/preinstall.d/aevora-browser.preinstall ]] \
    || { echo "aevora-browser.preinstall is shipped: R21 removed the Chromium preinstall" >&2; exit 1; }
! grep -rqF 'org.chromium.Chromium' /usr/share/flatpak/preinstall.d /etc/flatpak/preinstall.d 2>/dev/null \
    || { echo "org.chromium.Chromium is still preinstalled: R21 removed it" >&2; exit 1; }
[[ ! -e /usr/lib/tmpfiles.d/aevora-chromium-policy.conf ]] \
    || { echo "the Chromium Flatpak policy extension rule is shipped: R21 removed it" >&2; exit 1; }
! grep -rqF 'org.chromium.Chromium' /usr/lib/tmpfiles.d /etc/tmpfiles.d 2>/dev/null \
    || { echo "a tmpfiles rule names org.chromium.Chromium: no Chromium policy extension may be installed" >&2; exit 1; }
[[ ! -e /usr/share/aevora/bundles/browser.list ]] || { echo "the Chromium fallback bundle is shipped: R21 removed it" >&2; exit 1; }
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
[[ ! -e /usr/libexec/aevora/aevora-keep-flatpaks && ! -e /etc/flatpak/preinstall.d/aevora-kept.preinstall ]] \
    || { echo "Firefox keep step shipped: it must be removed from existing machines" >&2; exit 1; }
test -s /usr/share/aevora/chromium/start/index.html || { echo "browser start page missing" >&2; exit 1; }
python3 - /usr/share/aevora/chromium/policies/recommended/aevora.json <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
start = "file:///app/chromium/policies/aevora/start/index.html"
if p.get("HomepageLocation") != start or p.get("NewTabPageLocation") != start or p.get("BrowserThemeColor") != "#2F6FEB":
    sys.exit("browser policies do not point at the Aevora start page and colour")
PY
# The ECHO side panel: packed and signed, installed by policy from its own update manifest, its
# links allowed from its own origin only, and the desktop handler for those links registered.
# One check that can fail: the id the generator printed, the one in the policies and the one in
# the update manifest all equal the id the CRX carries (read back from its own header here).
python3 - /usr/share/aevora/chromium "${ECHO_ID}" <<'PY'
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
p = json.load(open(f"{root}/policies/managed/aevora-echo.json", encoding="utf-8"))
if printed != ext \
        or p["ExtensionInstallForcelist"] != [f"{ext};file:///app/chromium/policies/aevora/echo/update.xml",
                                              "ddkjiahejlhfcafbddmgiahcphecmpfh;https://clients2.google.com/service/update2/crx"] \
        or p["AutoLaunchProtocolsFromOrigins"][0]["allowed_origins"] != [f"chrome-extension://{ext}"] \
        or f"<app appid='{ext}'>" not in open(f"{root}/echo/update.xml", encoding="utf-8").read():
    sys.exit("ECHO id differs between the CRX, the policies and the update manifest")
PY
assert_line /etc/xdg/kde-mimeapps.list 'x-scheme-handler/aevora-echo=org.aevora.echo-link.desktop'
assert_line /usr/share/applications/org.aevora.echo-link.desktop 'Exec=aevora-home ask-url %u'
# Browser round two: privacy defaults recommended, the quiet pair managed, Aevora Browser's entry,
# icon and the login step that copies the entry in.
python3 - /usr/share/aevora/chromium/policies <<'PY'
import json, sys
rec = json.load(open(f"{sys.argv[1]}/recommended/aevora.json", encoding="utf-8"))
quiet = json.load(open(f"{sys.argv[1]}/managed/aevora-quiet.json", encoding="utf-8"))
if rec.get("BlockThirdPartyCookies") is not True or rec.get("HttpsOnlyMode") != "force_balanced_enabled" \
        or rec.get("MetricsReportingEnabled") is not False or rec.get("SearchSuggestEnabled") is not False \
        or rec.get("SafeBrowsingProtectionLevel") != 1 \
        or quiet != {"PromotionsEnabled": False, "SigninInterceptionEnabled": False}:
    sys.exit("browser privacy policies missing or changed")
PY
# R19: the managed privacy policies, and one file only naming the forcelist (Chromium takes each
# policy from one file, so a second forcelist would drop ECHO or uBlock Origin Lite).
python3 - /usr/share/aevora/chromium/policies/managed <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
p = json.load(open(d / "aevora-privacy.json", encoding="utf-8"))
lists = [f.name for f in d.glob("*.json") if "ExtensionInstallForcelist" in json.load(open(f, encoding="utf-8"))]
if p != {"AdsSettingForIntrusiveAdsSites": 2, "PrivacySandboxAdTopicsEnabled": False,
         "PrivacySandboxSiteEnabledAdsEnabled": False, "PrivacySandboxAdMeasurementEnabled": False,
         "PrivacySandboxPromptEnabled": False, "DnsOverHttpsMode": "off"} or lists != ["aevora-echo.json"]:
    sys.exit("browser R19 privacy policies missing or changed")
PY
# R20: Chrome is the Aevora browser: its program under /usr/lib/google/chrome (not /opt, which is
# machine state), the command and entry pointing there, Google's repository and its cron job off,
# Aevora's policies where Chrome reads them, none of them blocking Google sign-in, sync or the
# password manager, and Chrome the default for web pages.
[[ -x /usr/lib/google/chrome/chrome && "$(readlink -f /usr/bin/google-chrome-stable)" == /usr/lib/google/chrome/* ]] \
    || { echo "Chrome is not installed under /usr/lib/google/chrome" >&2; exit 1; }
! grep -q '/opt/google' /usr/share/applications/google-chrome.desktop /usr/share/applications/com.google.Chrome.desktop || { echo "Chrome's entry still names /opt" >&2; exit 1; }
for entry in google-chrome com.google.Chrome; do
    assert_line "/usr/share/applications/${entry}.desktop" 'Name=Aevora Browser'
    assert_line "/usr/share/applications/${entry}.desktop" 'Icon=org.aevora.browser'
done
# R21: one browser entry in Start, the one Chrome's windows resolve to (com.google.Chrome, through
# the base image's KWin rule), so the dock shows one "Aevora Browser" icon for the pin and windows.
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
assert_line /usr/lib/tmpfiles.d/aevora-chrome.conf 'd /var/opt/google 0755 root root -'
assert_line /usr/lib/tmpfiles.d/aevora-chrome.conf 'L /var/opt/google/chrome - - - - /usr/lib/google/chrome'
[[ ! -e /etc/yum.repos.d/google-chrome.repo && ! -e /etc/cron.daily/google-chrome ]] \
    || { echo "Google's Chrome repository or its cron job left enabled" >&2; exit 1; }
assert_line /etc/default/google-chrome 'repo_add_once="false"'
rpm -q gpg-pubkey --qf '%{SUMMARY}\n' | grep -qi google || { echo "Google's signing key not imported" >&2; exit 1; }
python3 - /etc/opt/chrome/policies <<'PY'
import json, pathlib, sys
d = pathlib.Path(sys.argv[1])
want = {"managed/aevora-quiet.json", "managed/aevora-privacy.json", "managed/aevora-echo.json", "recommended/aevora.json"}
have = {f.relative_to(d).as_posix() for f in d.rglob("*.json")}
if have != want:
    sys.exit(f"Chrome policies: {sorted(have)}")
p = {f: json.load(open(d / f, encoding="utf-8")) for f in want}
text = "".join(json.dumps(v) for v in p.values())
start = "file:///usr/share/aevora/chromium/start/index.html"
if "/app/chromium" in text or p["recommended/aevora.json"].get("HomepageLocation") != start \
        or p["managed/aevora-privacy.json"].get("DnsOverHttpsMode") != "off" \
        or not p["managed/aevora-echo.json"]["ExtensionInstallForcelist"][0].endswith(";file:///usr/share/aevora/chromium/echo/update-chrome.xml"):
    sys.exit("Chrome policies do not point at the host's Aevora folder")
BLOCKING = {"BrowserSignin", "SyncDisabled", "SyncTypesListDisabled", "PasswordManagerEnabled", "RestrictSigninToPattern"}
found = sorted(k for v in p.values() for k in v if k in BLOCKING)
if found:
    sys.exit(f"Chrome policies block Google sign-in, sync or passwords: {found}")
PY
grep -qF "codebase='file:///usr/share/aevora/chromium/echo/echo.crx'" /usr/share/aevora/chromium/echo/update-chrome.xml \
    || { echo "Chrome's ECHO update manifest does not name the CRX on the host" >&2; exit 1; }
test -s /usr/share/icons/hicolor/scalable/apps/org.aevora.browser.svg || { echo "Aevora Browser icon missing" >&2; exit 1; }
test -x /usr/libexec/aevora/aevora-browser-launcher || { echo "aevora-browser-launcher not installed" >&2; exit 1; }
test -L /etc/systemd/user/plasma-workspace.target.wants/aevora-browser-launcher.service \
    || { echo "aevora-browser-launcher not enabled" >&2; exit 1; }
# --- R20 Brave asserts: installed in /usr/lib/brave.com, its policies and ECHO in place, vertical
# tabs preset, no Brave repository left, and Brave not the default for anything.
test -x /usr/lib/brave.com/brave/brave || { echo "Brave binary missing from /usr/lib/brave.com" >&2; exit 1; }
[[ "$(readlink -f /usr/bin/brave-browser)" == /usr/lib/brave.com/brave/* && -x /usr/bin/brave-browser ]] \
    || { echo "/usr/bin/brave-browser does not reach Brave in /usr/lib/brave.com" >&2; exit 1; }
test -s /usr/share/applications/brave-browser.desktop || { echo "Brave's Start menu entry missing" >&2; exit 1; }
! grep -qF /opt/brave.com /usr/share/applications/brave-browser.desktop \
    || { echo "brave-browser.desktop still names /opt/brave.com" >&2; exit 1; }
assert_line /usr/lib/tmpfiles.d/aevora-brave.conf 'L /var/opt/brave.com - - - - /usr/lib/brave.com'
python3 -I - /etc/brave/policies/managed /usr/share/aevora/brave/echo/update.xml /usr/lib/brave.com/brave/initial_preferences "${ECHO_ID}" <<'PY'
import json, pathlib, sys
managed, update, prefs, ext = sys.argv[1:]
files = sorted(f.name for f in pathlib.Path(managed).iterdir())
p = json.loads(pathlib.Path(managed, "aevora-brave.json").read_text(encoding="utf-8"))
want = {"BraveRewardsDisabled": True, "BraveWalletDisabled": True, "BraveVPNDisabled": True,
        "BraveAIChatEnabled": False, "BraveNewsDisabled": True, "TorDisabled": True, "DnsOverHttpsMode": "off",
        "ExtensionInstallForcelist": [f"{ext};file:///usr/share/aevora/brave/echo/update.xml"],
        "AutoLaunchProtocolsFromOrigins": [{"protocol": "aevora-echo", "allowed_origins": [f"chrome-extension://{ext}"]}]}
if files != ["aevora-brave.json"] or p != want:
    sys.exit("Brave policies missing or changed")
xml = pathlib.Path(update).read_text(encoding="utf-8")
if f"<app appid='{ext}'>" not in xml or "codebase='file:///usr/share/aevora/chromium/echo/echo.crx'" not in xml:
    sys.exit("Brave's ECHO update manifest does not name the image's ECHO")
if json.loads(pathlib.Path(prefs).read_text(encoding="utf-8")).get("brave", {}).get("tabs", {}).get("vertical_tabs_enabled") is not True:
    sys.exit("Brave's vertical tabs are not preset")
PY
! grep -rlis 'brave' /etc/yum.repos.d || { echo "a Brave repository is left in /etc/yum.repos.d" >&2; exit 1; }
[[ ! -e /etc/cron.daily/brave-browser ]] || { echo "Brave's repository job left in cron.daily" >&2; exit 1; }
BRAVE_KEYS="$(rpm -q gpg-pubkey --qf '%{SUMMARY}\n')"
grep -qi brave <<<"${BRAVE_KEYS}" || { echo "Brave signing key not imported" >&2; exit 1; }
! grep -qi brave /etc/xdg/kde-mimeapps.list || { echo "Brave is named in kde-mimeapps.list: it must not be a default" >&2; exit 1; }
# --- end R20 Brave asserts
test -s /usr/share/flatpak/preinstall.d/aevora-office.preinstall
[[ ! -e /etc/profile.d/ublue-motd.sh ]] || { echo "Aurora terminal greeting still installed" >&2; exit 1; }
assert_line "${PROFILE}/plasma-localerc" 'LANG=en_GB.UTF-8'
# Captured first: "locale -a | grep -q" can fail under pipefail when grep exits early.
LOCALES="$(locale -a)"
grep -qix 'en_GB.utf8' <<<"${LOCALES}" || { echo "en_GB locale missing from the image" >&2; exit 1; }
assert_line /etc/xdg/kde-mimeapps.list 'application/x-ms-dos-executable=org.aevora.windows-app.desktop'
for scheme in AevoraDawn AevoraDusk AevoraCoast AevoraSage AevoraEmber AevoraGraphite; do
    test -s "/usr/share/color-schemes/${scheme}.colors" || { echo "colour scheme ${scheme} missing" >&2; exit 1; }
done
for lnf in coast sage ember graphite; do
    assert_line "/usr/share/plasma/look-and-feel/org.aevora.${lnf}.desktop/contents/defaults" "ColorScheme=Aevora${lnf^}"
done
test -L /etc/systemd/user/default.target.wants/aevora-style-sync.path
test -L /etc/systemd/user/timers.target.wants/aevora-update-notify.timer
test -x /usr/bin/aevora-update
test -s /usr/share/polkit-1/rules.d/49-aevora-updates.rules
test -x /usr/bin/aevora-startup
head -n 1 /usr/bin/aevora-startup | grep -qx '#!/usr/bin/env bash'
bash -n /usr/bin/aevora-startup
[[ "$(cd "${RUNTIME}/sensorfaces/org.aevora.startupapps" && find . -type f | sort)" \
    == "$(cd /usr/share/ksysguard/sensorfaces/org.aevora.startupapps && find . -type f | sort)" ]] \
    || { echo "Startup apps face not installed in full" >&2; exit 1; }
{ grep -q '"KPackageStructure": "KSysguard/SensorFace"' /usr/share/ksysguard/sensorfaces/org.aevora.startupapps/metadata.json \
    && grep -q '"Id": "org.aevora.startupapps"' /usr/share/ksysguard/sensorfaces/org.aevora.startupapps/metadata.json; } \
    || { echo "Startup apps face metadata is wrong" >&2; exit 1; }
grep -q 'aevora-startup ' /usr/share/ksysguard/sensorfaces/org.aevora.startupapps/contents/ui/FullRepresentation.qml \
    || { echo "Startup apps face does not run aevora-startup" >&2; exit 1; }
assert_line /usr/share/plasma-systemmonitor/aevora-startup.page 'Title=Startup apps'
assert_line /usr/share/plasma-systemmonitor/aevora-startup.page 'chartFace=org.aevora.startupapps'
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
grep -q '"applications:org.kde.plasma-systemmonitor.desktop"' /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "Task Manager not pinned in the dock" >&2; exit 1; }
# Claude Code – Aevora.
test -x /usr/bin/aevora-claude-code || { echo "Claude Code launcher missing" >&2; exit 1; }
{ test -x /usr/lib/aevora/claude-code/claude && test -s /usr/lib/aevora/claude-code/VERSION && test -x /usr/bin/claude; } \
    || { echo "Claude Code is not preinstalled" >&2; exit 1; }
DISABLE_AUTOUPDATER=1 HOME=/tmp /usr/lib/aevora/claude-code/claude --version | grep -qF "$(cat /usr/lib/aevora/claude-code/VERSION)" \
    || { echo "the preinstalled Claude Code does not run" >&2; exit 1; }
command -v konsole >/dev/null || { echo "Konsole missing: the Claude Code launcher opens in it" >&2; exit 1; }
assert_line /usr/share/applications/aevora-claude-code.desktop 'Exec=konsole -e bash -l /usr/bin/aevora-claude-code'
# Claude Desktop and ChatGPT: helpers, their shared library, launchers in the AI menu, the
# web launchers they replace gone, and OpenAI's key as pinned in the ChatGPT helper.
test -s /usr/lib/aevora/distrobox-app.sh || { echo "distrobox-app.sh missing" >&2; exit 1; }
for app in claude chatgpt; do
    test -x "/usr/bin/aevora-${app}-desktop" || { echo "aevora-${app}-desktop missing" >&2; exit 1; }
    assert_line "/usr/share/applications/org.aevora.${app}-desktop.desktop" "Exec=aevora-${app}-desktop %U"
    assert_line "/usr/share/applications/org.aevora.${app}-desktop.desktop" 'Categories=Utility;X-Aevora-AI;'
    [[ ! -e "/usr/share/applications/org.aevora.ai.${app}.desktop" ]] || { echo "web launcher org.aevora.ai.${app} still installed" >&2; exit 1; }
done
assert_line /usr/share/applications/org.aevora.chatgpt-desktop.desktop 'Icon=org.aevora.ai.chatgpt'
assert_line /usr/share/applications/org.aevora.claude-desktop.desktop 'Icon=org.aevora.ai.claude'
assert_line /usr/share/applications/org.aevora.chatgpt-desktop.desktop 'StartupWMClass=ChatGPT'
# The key in the image is one primary key, with the fingerprint the helper pins.
CHATGPT_FPR="$(sed -n 's/^KEY_FINGERPRINT=\([0-9A-F]\{40\}\)$/\1/p' /usr/bin/aevora-chatgpt-desktop)"
command -v gpg >/dev/null || { echo "gpg is needed to check OpenAI's key in the image" >&2; exit 1; }
CHATGPT_GNUPG="$(mktemp -d)"
CHATGPT_KEY_FPRS="$(gpg --homedir "${CHATGPT_GNUPG}" --batch --with-colons --show-keys /usr/share/aevora/keys/openai-codex-linux.asc \
    | awk -F: '$1 == "pub" { want = 1; next } $1 == "fpr" && want { print $10; want = 0 }')"
gpgconf --homedir "${CHATGPT_GNUPG}" --kill all >/dev/null 2>&1 || true
rm -rf "${CHATGPT_GNUPG}"
[[ -n "${CHATGPT_FPR}" && "${CHATGPT_KEY_FPRS}" == "${CHATGPT_FPR}" ]] \
    || { echo "OpenAI's signing key in the image (${CHATGPT_KEY_FPRS:-none}) isn't the one aevora-chatgpt-desktop pins (${CHATGPT_FPR:-none})" >&2; exit 1; }
# Every app pinned by a layout (dock, task bar) or by Home's default favourites is installed:
# a missing entry shows as a placeholder icon. (tools/tests/test-pinned-apps.sh checks the
# same against the repository.)
PINNED_APPS="$( { grep -ho '"applications:[^"]*\.desktop"' "${RUNTIME}"/layouts/*.js | sed 's/^"applications:\(.*\)"$/\1/'
    sed -n '/^DEFAULT_FAVOURITES = \[/,/^\]/s/^ *"\([^"]*\.desktop\)",$/\1/p' /usr/bin/aevora-home; } | sort -u)"
[[ -n "${PINNED_APPS}" ]] || { echo "no pinned apps found in the layouts and aevora-home" >&2; exit 1; }
while IFS= read -r app; do
    test -s "/usr/share/applications/${app}" \
        || grep -qxF "[Flatpak Preinstall ${app%.desktop}]" /usr/share/flatpak/preinstall.d/*.preinstall \
        || { echo "pinned app ${app} isn't installed" >&2; exit 1; }
done <<< "${PINNED_APPS}"
# AI web apps, GitHub Copilot and VS Code: helpers, entries, and their icons under every icon set.
test -x /usr/bin/aevora-web-app || { echo "AI web app helper missing" >&2; exit 1; }
test -x /usr/bin/aevora-github-copilot || { echo "GitHub Copilot launcher missing" >&2; exit 1; }
assert_line /usr/share/applications/org.aevora.ai.gemini.desktop 'Exec=aevora-web-app gemini'
assert_line /usr/share/applications/org.aevora.ai.deepseek.desktop 'Exec=aevora-web-app deepseek'
assert_line /usr/share/applications/org.aevora.ai.copilot.desktop 'Exec=aevora-web-app copilot'
assert_line /usr/share/applications/org.aevora.ai.perplexity.desktop 'Exec=aevora-web-app perplexity'
assert_line /usr/share/applications/org.aevora.netflix.desktop 'Exec=aevora-web-app netflix'
assert_line /usr/share/applications/org.aevora.netflix.desktop 'StartupWMClass=chrome-www.netflix.com__-Default'
assert_line /usr/share/applications/org.aevora.netflix.desktop 'Categories=AudioVideo;Video;'
grep -qxF '    netflix) url=https://www.netflix.com/ ;;' /usr/bin/aevora-web-app || { echo "aevora-web-app doesn't open Netflix" >&2; exit 1; }
for theme in hicolor Aevora AevoraDark; do
    test -s "/usr/share/icons/${theme}/scalable/apps/org.aevora.netflix.svg" \
        || { echo "icon org.aevora.netflix missing in ${theme}" >&2; exit 1; }
done
assert_line /usr/share/applications/org.aevora.github-copilot.desktop 'Exec=aevora-github-copilot'
# VS Code with GitHub Copilot: preinstalled from Flathub on first start, never in the image.
test -x /usr/bin/aevora-vscode || { echo "VS Code launcher missing" >&2; exit 1; }
assert_line /usr/share/applications/org.aevora.vscode.desktop 'Exec=aevora-vscode'
assert_line /usr/share/flatpak/preinstall.d/aevora-vscode.preinstall '[Flatpak Preinstall com.visualstudio.code]'
assert_line /usr/share/aevora/bundles/vscode.list "com.visualstudio.code|VS Code: Microsoft's code editor, with GitHub Copilot"
[[ ! -e /var/lib/flatpak/app/com.visualstudio.code ]] || { echo "VS Code is in the image; it must come from Flathub on first start" >&2; exit 1; }
for icon in chatgpt claude gemini deepseek copilot perplexity github-copilot vscode; do
    for theme in hicolor Aevora AevoraDark; do
        test -s "/usr/share/icons/${theme}/scalable/apps/org.aevora.ai.${icon}.svg" \
            || { echo "icon org.aevora.ai.${icon} missing in ${theme}" >&2; exit 1; }
    done
done
# Media players: preinstalled, defaults set, every type a name shared-mime-info knows.
assert_line /usr/share/flatpak/preinstall.d/aevora-surfshark.preinstall '[Flatpak Preinstall com.surfshark.Surfshark]'
[[ ! -e /var/lib/flatpak/app/com.surfshark.Surfshark ]] || { echo "Surfshark is in the image; it must come from Flathub on first start" >&2; exit 1; }
assert_line /usr/share/flatpak/preinstall.d/aevora-media.preinstall '[Flatpak Preinstall org.videolan.VLC]'
assert_line /etc/xdg/kde-mimeapps.list 'video/mp4=org.videolan.VLC.desktop'
assert_line /usr/share/flatpak/preinstall.d/aevora-media.preinstall '[Flatpak Preinstall org.kde.elisa]'
assert_line /etc/xdg/kde-mimeapps.list 'audio/mpeg=org.kde.elisa.desktop'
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
# Phone link: KDE Connect daemon, app and tray widget present; Aevora Link; firewall open.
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
assert_line /usr/share/applications/org.kde.kdeconnect.app.desktop 'Name=Aevora Link'
[[ "$(firewall-offline-cmd --get-default-zone)" == aevora-home ]] || { echo "firewall default zone is not aevora-home" >&2; exit 1; }
grep -qx yes <<<"$(firewall-offline-cmd --zone=aevora-home --query-service=kdeconnect)" || { echo "kdeconnect not open in aevora-home" >&2; exit 1; }
grep -q 'ports: 1714-1764/tcp 1714-1764/udp' <<<"$(firewall-offline-cmd --info-service=kdeconnect)" || { echo "kdeconnect firewall service changed" >&2; exit 1; }
grep -q 'aevora-quick phone' /usr/share/plasma/plasmoids/org.aevora.controlcentre/contents/ui/main.qml || { echo "Phone tile missing" >&2; exit 1; }
# Aevora Agent: server and switch installed, the Control Centre tile present, the Python modules
# they use in the image, and no device rule of Aevora's (input waits for the owner's yes).
{ test -x /usr/bin/aevora-agent-mcp && test -x /usr/bin/aevora-agent; } || { echo "Aevora Agent missing" >&2; exit 1; }
grep -q 'aevora-agent status' /usr/share/plasma/plasmoids/org.aevora.controlcentre/contents/ui/main.qml || { echo "Aevora Agent tile missing" >&2; exit 1; }
python3 -I -c 'import dbus, dbus.service, dbus.mainloop.glib; from gi.repository import GLib' \
    || { echo "python3-dbus or python3-gobject missing: Aevora Agent needs them" >&2; exit 1; }
python3 -I -c 'import ast, sys; [ast.parse(open(f).read(), f) for f in sys.argv[1:]]' /usr/bin/aevora-agent-mcp /usr/bin/aevora-agent \
    || { echo "Aevora Agent is not valid Python" >&2; exit 1; }
if grep -qs aevora-agent /etc/udev/rules.d/* /usr/lib/udev/rules.d/*; then
    echo "an Aevora Agent device rule is installed without the owner's yes" >&2; exit 1
fi
# Boot splash (H4): the Aevora mark in the image; initramfs.sh checks the rebuilt initramfs.
assert_plymouth_theme
WATERMARK_SUM="$(sha256_of /usr/share/plymouth/themes/spinner/watermark.png)"
[[ "$(sha256_of "${BOOT_LOGO}")" == "$(sha256_of "${ART}/logos/aevora-boot-white-256.png")" ]] \
    || { echo "${BOOT_LOGO} is not the Aevora boot mark" >&2; exit 1; }
for f in "${BOOT_WATERMARKS[@]}"; do
    [[ "$(sha256_of "${f}")" == "${WATERMARK_SUM}" ]] || { echo "${f} is not the Aevora watermark" >&2; exit 1; }
done
test -s /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-topbar.js
test -s /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-focus-outline.js
test -s /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-tray.js
grep -q 'showPercentage' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-battery.js
grep -q 'org.aevora.storage' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-storage.js
grep -q '"EnabledByDefault": true' /usr/share/plasma/plasmoids/org.aevora.storage/metadata.json
grep -q 'org.aevora.shield' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-shield.js
grep -q '"EnabledByDefault": true' /usr/share/plasma/plasmoids/org.aevora.shield/metadata.json
grep -q 'org.aevora.vpn' /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-vpn.js
grep -q '"EnabledByDefault": true' /usr/share/plasma/plasmoids/org.aevora.vpn/metadata.json
grep -q '"use24hFormat": 0' /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "top bar clock not 12-hour in the layout (R22)" >&2; exit 1; }
test ! -e /usr/share/plasma/shells/org.kde.plasma.desktop/contents/updates/aevora-2026-12-clock-24h.js
test -s /usr/share/icons/Aevora/scalable/status/battery-060-symbolic.svg \
    || { echo "Aevora status icons missing" >&2; exit 1; }
grep -q 'autoFontAndSize": false' /usr/share/plasma/look-and-feel/org.aevora.dawn.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "clock still auto-sized in the layout" >&2; exit 1; }
# More looks: icon sets, window decorations, Aevora Mac and Aevora Eleven.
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
grep -q 'org.aevora.start' /usr/share/plasma/look-and-feel/org.aevora.eleven.desktop/contents/layouts/org.kde.plasma.desktop-layout.js \
    || { echo "Aevora Eleven has no taskbar layout" >&2; exit 1; }
ELEVEN_LAYOUT=/usr/share/plasma/look-and-feel/org.aevora.eleven.desktop/contents/layouts/org.kde.plasma.desktop-layout.js
if ! grep -q 'addWidget("org.aevora.start")' "${ELEVEN_LAYOUT}" || grep -q 'addWidget("org.kde.plasma.kickoff")' "${ELEVEN_LAYOUT}"; then
    echo "Aevora Eleven's taskbar does not use Aevora Start" >&2; exit 1
fi
{ test -s /usr/share/plasma/plasmoids/org.aevora.start/contents/ui/main.qml \
    && grep -q '"Id": "org.aevora.start"' /usr/share/plasma/plasmoids/org.aevora.start/metadata.json \
    && grep -q '"org.kde.plasma.launchermenu"' /usr/share/plasma/plasmoids/org.aevora.start/metadata.json; } \
    || { echo "Aevora Start missing or not a launcher menu" >&2; exit 1; }
# Start's All apps browses by category (the AI menu first); Recommended lists recent apps and files.
grep -q 'id: categoryList' /usr/share/plasma/plasmoids/org.aevora.start/contents/ui/main.qml \
    || { echo "Aevora Start has no category list in All apps" >&2; exit 1; }
grep -q 'Kicker.RecentUsageModel' /usr/share/plasma/plasmoids/org.aevora.start/contents/ui/main.qml \
    || { echo "Aevora Start's Recommended has no recent-usage model" >&2; exit 1; }
# Every AI app in the AI menu: Aevora's launchers by category, the AI bundle's Flatpaks by name.
grep -qF '<Category>X-Aevora-AI</Category>' /etc/xdg/menus/applications-merged/aevora-ai.menu \
    || { echo "the AI menu does not take the X-Aevora-AI category" >&2; exit 1; }
assert_line /usr/share/applications/aevora-claude-code.desktop 'Categories=Development;X-Aevora-AI;'
while IFS='|' read -r id _; do
    [[ -z "${id}" || "${id}" == \#* ]] && continue
    grep -qF "<Filename>${id}.desktop</Filename>" /etc/xdg/menus/applications-merged/aevora-ai.menu \
        || { echo "${id} (AI bundle) is not in the AI menu" >&2; exit 1; }
done < /usr/share/aevora/bundles/ai.list
# Screenshots and system language.
REGION_SECTION="$(sed -n '/^\[Desktop Action RectangularRegionScreenShot\]$/,/^\[/p' "${SPECTACLE}")"
grep -qx 'X-KDE-Shortcuts=Meta+Shift+Print,Meta+Shift+S' <<< "${REGION_SECTION}" \
    || { echo "Meta+Shift+S not on the region screenshot" >&2; exit 1; }
REGION_OWNERS="$(readlink -f /usr/share/applications/*.desktop /usr/share/kglobalaccel/*.desktop | sort -u | xargs grep -lE '^X-KDE-Shortcuts=.*Meta\+Shift\+S(,|$)' 2>/dev/null || true)"
[[ "${REGION_OWNERS}" == "${SPECTACLE}" ]] || { echo "Meta+Shift+S claimed by: ${REGION_OWNERS}" >&2; exit 1; }
assert_line "${PROFILE}/spectaclerc" 'launchAction=TakeFullscreenScreenshot'
assert_line /etc/locale.conf 'LANG=en_GB.UTF-8'
# R15: Aevora Shield antivirus.
for p in clamav clamav-freshclam clamd; do rpm -q "${p}" >/dev/null || { echo "${p} missing" >&2; exit 1; }; done
! rpm -q clamav-data >/dev/null || { echo "clamav-data installed: signatures must not be baked into the image" >&2; exit 1; }
for b in clamscan clamdscan freshclam; do command -v "${b}" >/dev/null || { echo "${b} missing" >&2; exit 1; }; done
systemctl is-enabled clamav-freshclam-once.timer >/dev/null || { echo "freshclam timer not enabled" >&2; exit 1; }
grep -qx 'OnBootSec=5min' /usr/lib/systemd/system/clamav-freshclam-once.timer.d/aevora.conf \
    || { echo "freshclam does not run after boot" >&2; exit 1; }
for unit in clamav-freshclam.service clamd@scan.service clamav-clamonacc.service; do
    ! systemctl is-enabled "${unit}" >/dev/null 2>&1 || { echo "${unit} enabled: ClamAV must not stay resident" >&2; exit 1; }
done
grep -qx 'd /var/lib/clamav 0755 clamupdate clamupdate -' /usr/lib/tmpfiles.d/aevora-clamav.conf \
    || { echo "/var/lib/clamav not made at boot" >&2; exit 1; }
test -x /usr/bin/aevora-shield || { echo "aevora-shield not installed" >&2; exit 1; }
bash -n /usr/bin/aevora-shield
for unit in aevora-shield-scan.service aevora-shield-scan.timer aevora-shield-realtime.service aevora-shield-realtime.path; do
    test -s "/usr/lib/systemd/user/${unit}" || { echo "${unit} missing" >&2; exit 1; }
done
test -L /etc/systemd/user/timers.target.wants/aevora-shield-scan.timer || { echo "weekly Shield scan not enabled" >&2; exit 1; }
test ! -e /etc/systemd/user/default.target.wants/aevora-shield-realtime.path \
    || { echo "Shield real-time protection must start off" >&2; exit 1; }
# R18: resources.
{ test -x /usr/bin/aevora-power && test -x /usr/libexec/aevora-power-helper; } || { echo "aevora-power missing" >&2; exit 1; }
bash -n /usr/bin/aevora-power && bash -n /usr/libexec/aevora-power-helper
grep -q '<annotate key="org.freedesktop.policykit.exec.path">/usr/libexec/aevora-power-helper</annotate>' \
    /usr/share/polkit-1/actions/org.aevora.power.policy || { echo "power polkit action missing" >&2; exit 1; }
assert_line /usr/share/polkit-1/actions/org.aevora.power.policy '      <allow_active>yes</allow_active>'
assert_line /usr/lib/systemd/system/aevora-charge-limit.service 'ExecStart=/usr/libexec/aevora-power-helper apply'
systemctl is-enabled aevora-charge-limit.service >/dev/null || { echo "aevora-charge-limit.service not enabled" >&2; exit 1; }
assert_line /usr/lib/sysctl.d/61-aevora-memory.conf 'vm.swappiness = 180'
assert_line /usr/lib/sysctl.d/61-aevora-memory.conf 'vm.page-cluster = 0'
! grep -qE '^[[:space:]]*vm\.vfs_cache_pressure' /usr/lib/sysctl.d/61-aevora-memory.conf \
    || { echo "vfs_cache_pressure must stay at the kernel default" >&2; exit 1; }
# The Fedora defaults R18 relies on: swappiness 180 is only right with zram as the swap.
test -s /usr/lib/systemd/zram-generator.conf || { echo "zram-generator defaults missing" >&2; exit 1; }
for unit in systemd-oomd.service fstrim.timer tuned-ppd.service; do
    systemctl is-enabled "${unit}" >/dev/null || { echo "${unit} not enabled" >&2; exit 1; }
done
assert_line /etc/tuned/ppd.conf 'battery_detection=true'
# R22: boot never waits for the Flatpak preinstall (no implicit Before=multi-user.target), and it still runs.
FP_DROPIN=/usr/lib/systemd/system/flatpak-preinstall.service.d/50-aevora.conf
test -s /usr/lib/systemd/system/flatpak-preinstall.service || { echo "flatpak-preinstall.service missing" >&2; exit 1; }
for line in 'DefaultDependencies=no' 'Requires=sysinit.target' 'After=sysinit.target basic.target' 'Conflicts=shutdown.target' 'Before=shutdown.target'; do
    assert_line "${FP_DROPIN}" "${line}"
done
! grep -qE '^Before=.*(multi-user|graphical)\.target' "${FP_DROPIN}" /usr/lib/systemd/system/flatpak-preinstall.service \
    || { echo "flatpak-preinstall is ordered before a boot target: boot would wait for it" >&2; exit 1; }
systemctl is-enabled flatpak-preinstall.service >/dev/null || { echo "flatpak-preinstall.service no longer runs at boot" >&2; exit 1; }
# R22: plugdev, which the u2f, zsa and Logitech udev rules name, is declared (sysusers.d).
assert_line /usr/lib/sysusers.d/aevora-plugdev.conf 'g plugdev -'
grep -rqE 'GROUP[[:space:]]*:?=[[:space:]]*"plugdev"' /usr/lib/udev/rules.d \
    || echo "note: no udev rule names plugdev any more; aevora-plugdev.conf may go" >&2
# R22: systemd-remount-fs (anaconda's fstab root options on composefs) and grub-boot-success
# (/boot is read-only) no longer fail every boot; /etc/fstab is never edited.
assert_line /usr/lib/systemd/system/systemd-remount-fs.service.d/50-aevora.conf 'ConditionPathExists=!/run/ostree-booted'
test -s /usr/lib/systemd/user/grub-boot-success.service || { echo "grub-boot-success.service moved: check its drop-in" >&2; exit 1; }
assert_line /usr/lib/systemd/user/grub-boot-success.service.d/50-aevora.conf 'ConditionPathIsReadWrite=/boot'
echo "Aevora defaults verified"
