#!/usr/bin/env bash
# How the OS installs, places and configures Novrin VPN and Novrin Shield (Plan 4). These cases came
# from the app suites the OS repository had before the apps moved to their own repositories; each
# app keeps the list in its docs/os-side-checks.md. The app repositories are not needed here.
#
# One row per item of those two lists: where it is enforced now. "case X" is a result line below;
# build.sh line numbers are the in-image assertions (the build fails there), as of this commit.
#
# novrin-vpn docs/os-side-checks.md
#  V1  build.sh installs the command, helper, dispatcher, polkit files and unit, checks nft
#        case V1 (apps.lock + files-expected + build.sh text); build.sh:1085 (dnf install), :1114 (ownership/mode), :1151-1161
#  V2  kit: org.novrin.vpn ships its own kit        case V2/S1 (kit files listed); build.sh asserts each
#  V3  build.sh: asserts the VPN app's kit is installed       case V3; build.sh:1963
#  V4  tray: shown on new desktops and added for existing users   case "tray: org.novrin.vpn"; build.sh:213 (updates installed)
#  V5  build.sh: install_plasmoid org.novrin.vpn (now the novrin-vpn RPM)   case "install: novrin-vpn"; build.sh:1085, :1104
#  V6  build.sh: in the installed-tree comparison loop (now: every plasmoid file is the package's)
#        case "plasmoid tree: novrin-vpn"; build.sh:1117 (find ... rpm -qf), :1114
#  V7  build.sh: installs org.novrin.vpn.desktop     case "desktop entry: novrin-vpn"; build.sh:1114, :1944
#  V8  build.sh: asserts metadata id, notification area key, tray update, desktop entry   case V8; build.sh:1940-1944, :2364
#  V9  R21: KWin rule gives the plasmawindowed "Novrin VPN" window the org.novrin.vpn entry   case "R21 window rule: vpn"; build.sh:1946
#  V10 R21: build.sh installs kwinrulesrc and checks it       case R21-build (shared with S14); build.sh:1487, :1946
# novrin-shield docs/os-side-checks.md
#  N1  build.sh asserts the home zone's ports and ssh, no public ports, and Domains=~.   case N1; build.sh:1124-1135, :498
#  N2  the image default routes every lookup without its own domain (~.) to Quad9   case N2; build.sh:498
#  N3  novrin-dns.resolved.conf and novrin-hardening.sysctl.conf match what Shield's tests embed
#        case N3 (both files, every setting, pinned below); build.sh:458, :460 (installed), :497-506
#  U1  build.sh installs the notifier and enables it for everyone   case U1; build.sh:1114, :1148-1149
#  U2  wheel may list and watch USB devices but not change them (IPC access control file)   case U2; build.sh:495, :512-516
#  S1  kit: org.novrin.shield ships its own kit    case V2/S1; build.sh asserts each
#  S2  build.sh: asserts the kit is installed       case S2; build.sh:1937
#  S3  tray: shown on new desktops and added for existing users   case "tray: org.novrin.shield"; build.sh:213
#  S4  build.sh: install_plasmoid org.novrin.shield (now the novrin-shield RPM)   case "install: novrin-shield"; build.sh:1085, :1104
#  S5  build.sh: in the installed-tree comparison loop   case "plasmoid tree: novrin-shield"; build.sh:1117, :1114
#  S6  build.sh: installs org.novrin.shield.desktop   case "desktop entry: novrin-shield"; build.sh:1114, :1934
#  S7  build.sh: asserts metadata id, notification area key and tray update   case S7; build.sh:1930-1934, :2362
#  S8  R21: KWin rule gives the plasmawindowed "Novrin Shield" window the org.novrin.shield entry   case "R21 window rule: shield"; build.sh:1946
#  S9  R21: build.sh installs kwinrulesrc and checks it   case R21-build (shared with V10); build.sh:1487, :1946
# 24 items, 24 rows.
#
# Usage: bash tools/tests/test-novrin-apps-wiring.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RUNTIME="${ROOT}/desktop/shell/runtime"
FILES="${ROOT}/desktop/image/build_files"
BUILD="${BUILD:-${FILES}/build.sh}"
LOCK="${FILES}/apps.lock"
pass=0; fail=0
result() { if [[ "$2" -eq 0 ]]; then pass=$((pass + 1)); echo "ok   $1"; else fail=$((fail + 1)); echo "FAIL $1"; fi; }
# all_in FILE LINE...: every LINE is a whole line of FILE (fixed string); names each one missing.
all_in() {
    local file="$1" missing=0 line; shift
    for line in "$@"; do grep -qxF -- "${line}" "${file}" || { echo "    $(basename "${file}") lacks: ${line}"; missing=1; }; done
    return "${missing}"
}
# has_text FILE TEXT...: every TEXT occurs in a line of FILE that is not a comment (fixed string;
# a commented-out assertion does not count).
has_text() {
    local file="$1" missing=0 text code; shift
    code="$(grep -vE '^[[:space:]]*#' "${file}")"
    for text in "$@"; do
        grep -qF -- "${text}" <<< "${code}" || { echo "    $(basename "${file}") lacks: ${text}"; missing=1; }
    done
    return "${missing}"
}
# has_lines FILE, all_lines FILE: has_text and all_in with the TEXTs or LINEs one per line on standard
# input. A quoted heredoc (<<'EOF') keeps the $ and the quotes of the build.sh source text literal.
has_lines() { local file="$1"; local -a texts; mapfile -t texts; has_text "${file}" "${texts[@]}"; }
all_lines() { local file="$1"; local -a lines; mapfile -t lines; all_in "${file}" "${lines[@]}"; }
expected() { echo "${FILES}/apps/$1.files-expected"; }

# --- V1: the VPN's command, helper, dispatcher, polkit files and unit, and nft --------------------
if all_in "$(expected novrin-vpn)" '0755 /usr/bin/novrin-vpn' '0755 /usr/libexec/novrin-vpn-killswitch' \
        '0755 /usr/lib/NetworkManager/dispatcher.d/61-novrin-vpn-untrusted' '0644 /usr/share/polkit-1/actions/org.novrin.vpn.policy' \
        '0644 /usr/share/polkit-1/rules.d/49-novrin-vpn.rules' '0644 /usr/lib/systemd/system/novrin-vpn-killswitch.service' \
    && has_text "${BUILD}" '[[ -x /usr/bin/novrin-vpn ]]' '[[ -x /usr/libexec/novrin-vpn-killswitch ]]' \
        '[[ -x /usr/lib/NetworkManager/dispatcher.d/61-novrin-vpn-untrusted ]]' \
        "/usr/share/polkit-1/actions/org.novrin.vpn.policy || { echo \"VPN polkit action missing\"" \
        "grep -q '\"org.novrin.vpn.manage\"' /usr/share/polkit-1/rules.d/49-novrin-vpn.rules" \
        "grep -qx 'ExecStart=/usr/libexec/novrin-vpn-killswitch restore' /usr/lib/systemd/system/novrin-vpn-killswitch.service" \
        'systemctl is-enabled novrin-vpn-killswitch.service' '[[ -x /usr/sbin/nft ]]'; then rc=0; else rc=1; fi
result "V1: build.sh installs the command, helper, dispatcher, polkit files and unit, and checks nft" "${rc}"

# --- install: each app comes from its pinned release RPM, not from install_plasmoid (V5, S4) ------
for name in novrin-vpn novrin-shield; do
    rc=0
    grep -qE "^${name} [0-9][0-9.]* https://github\.com/efunnuga-bamidele/${name}/releases/download/v[0-9.]+/${name}-[0-9.]+-[0-9]+\.noarch\.rpm [0-9a-f]{64}\$" "${LOCK}" \
        || { echo "    apps.lock does not pin ${name} to a release RPM and its SHA-256"; rc=1; }
    has_lines "${BUILD}" <<'EOF' || rc=1
dnf -y install --setopt=install_weak_deps=False "${APP_RPMS[@]}"
[[ "$(rpm -q --qf '%{VERSION}' "${name}")" == "${APP_VERSION[${name}]}" ]]
EOF
    ! grep -qE "^[[:space:]]*install_plasmoid org\.novrin\.${name#novrin-}\b" "${BUILD}" \
        || { echo "    build.sh still installs org.novrin.${name#novrin-} from a source tree"; rc=1; }
    result "install: ${name} from its pinned release RPM at its version, no install_plasmoid" "${rc}"
done

# --- plasmoid tree: every installed file is the package's, the core files with their mode (V6, S5)
for name in novrin-vpn novrin-shield; do
    p="org.novrin.${name#novrin-}"; rc=0
    all_in "$(expected "${name}")" "0644 /usr/share/plasma/plasmoids/${p}/metadata.json" \
        "0644 /usr/share/plasma/plasmoids/${p}/contents/ui/main.qml" "0644 /usr/share/plasma/plasmoids/${p}/contents/ui/FullView.qml" || rc=1
    has_lines "${BUILD}" <<'EOF' || rc=1
done < "/ctx/apps/${name}.files-expected"
[[ "$(rpm -qf --qf '%{NAME}' "${path}")" == "${name}" ]]
widget="/usr/share/plasma/plasmoids/org.novrin.${widget_id//-/}"
done < <(find "${widget}" -type f -print0)
EOF
    # The source-tree comparison would fail: there is no source tree any more.
    ! sed -n '/^for plasmoid in org.novrin.dock /,/; do$/p' "${BUILD}" | grep -qw "${p}" \
        || { echo "    ${p} is still in the source-tree comparison loop"; rc=1; }
    result "plasmoid tree: ${name} owns every file of ${p} (files-expected and the find loop)" "${rc}"
done

# --- desktop entry: installed by the package, checked for its Exec line (V7, S6) ----------------
for name in novrin-vpn novrin-shield; do
    p="org.novrin.${name#novrin-}"
    if all_in "$(expected "${name}")" "0644 /usr/share/applications/${p}.desktop" \
        && has_text "${BUILD}" "assert_line /usr/share/applications/${p}.desktop 'Exec=plasmawindowed ${p}'"; then rc=0; else rc=1; fi
    result "desktop entry: ${name} installs ${p}.desktop and build.sh checks it opens plasmawindowed ${p}" "${rc}"
done

# --- kits: each app ships its own kit (V2, S1, V3, S2) --------------------------------------------
kit_of() { sed -n "s|^0644 /usr/share/plasma/plasmoids/$2/contents/ui/kit/||p" "$(expected "$1")"; }
rc=0
for f in Fill GlassTile HeroCard NovrinBackdrop NovrinSwitch RoundAction StatusDot Tokens; do
    kit_of novrin-shield org.novrin.shield | grep -qxF "${f}.qml" || { echo "    Shield's kit lacks ${f}.qml"; rc=1; }
    kit_of novrin-vpn org.novrin.vpn | grep -qxF "${f}.qml" || { echo "    VPN's kit lacks ${f}.qml"; rc=1; }
done
result "V2/S1: kit: both apps list the kit files build.sh checks" "${rc}"
rc=0
has_lines "${BUILD}" <<'EOF' || rc=1
for f in Fill GlassTile HeroCard NovrinBackdrop NovrinSwitch RoundAction StatusDot Tokens; do
test -s "/usr/share/plasma/plasmoids/org.novrin.vpn/contents/ui/kit/${f}.qml"
EOF
result "V3: build.sh: asserts the VPN app's kit is installed" "${rc}"
rc=0
has_lines "${BUILD}" <<'EOF' || rc=1
for f in Fill GlassTile HeroCard NovrinBackdrop NovrinSwitch RoundAction StatusDot Tokens; do
test -s "/usr/share/plasma/plasmoids/org.novrin.shield/contents/ui/kit/${f}.qml"
EOF
result "S2: build.sh: asserts the Shield kit is installed" "${rc}"

# --- tray: both layouts show it, a one-time update adds it for existing users (V4, S3) -----------
for app in vpn shield; do
    rc=0
    for layout in signature classic; do
        grep -qF "\"org.novrin.${app}\"" "${RUNTIME}/layouts/${layout}.js" || { echo "    ${layout}.js does not show org.novrin.${app}"; rc=1; }
    done
    # The update script's name keeps the old brand (frozen): picked by its date and app, not by name.
    updates=("${RUNTIME}"/plasma-updates/*-2026-12-"${app}".js)
    if [[ ${#updates[@]} -eq 1 && -f "${updates[0]}" ]]; then
        has_text "${updates[0]}" 'panel.widgets("org.kde.plasma.systemtray")' \
            "if (shown.indexOf(\"org.novrin.${app}\") < 0) inner.writeConfig(\"shownItems\", shown.concat([\"org.novrin.${app}\"]));" || rc=1
    else
        echo "    no single plasma-updates/*-2026-12-${app}.js"; rc=1
    fi
    has_lines "${BUILD}" <<'EOF' || rc=1
for script in "${RUNTIME}"/plasma-updates/*.js; do
EOF
    result "tray: org.novrin.${app} shown on new desktops and added for existing users" "${rc}"
done

# --- build.sh asserts metadata id, notification area key, tray update, desktop entry (V8, S7) -----
for app in vpn shield; do
    rc=0
    has_text "${BUILD}" "grep -q '\"Id\": \"org.novrin.${app}\"' /usr/share/plasma/plasmoids/org.novrin.${app}/metadata.json" \
        "assert_line /usr/share/applications/org.novrin.${app}.desktop 'Exec=plasmawindowed org.novrin.${app}'" || rc=1
    grep -q "X-Plasma-NotificationArea.*org.novrin.${app}/metadata.json" "${BUILD}" || { echo "    no notification area check for ${app}"; rc=1; }
    grep -qE "^grep -q 'org\.novrin\.${app}' /usr/share/plasma/shells/org\.kde\.plasma\.desktop/contents/updates/[a-z]+-2026-12-${app}\.js\$" "${BUILD}" \
        || { echo "    no tray update check for ${app}"; rc=1; }
    label=V8; [[ ${app} == shield ]] && label=S7
    result "${label}: build.sh asserts org.novrin.${app}'s metadata id, notification area key, tray update and desktop entry" "${rc}"
done

# --- R21: the KWin window rules (V9, S8, V10/S9) -------------------------------------------------
# The titles are the plasmoids' KPlugin.Name in their own repositories (metadata.json), which
# plasmawindowed sets as the window title; build.sh re-reads the installed metadata.json.
for pair in "vpn:Novrin VPN" "shield:Novrin Shield"; do
    app="${pair%%:*}"; title="${pair#*:}"
    python3 - "${RUNTIME}/kwinrulesrc" "${app}" "${title}" <<'PY'
import configparser, sys
rules, app, title = sys.argv[1:4]
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
c.read(rules)
want = {"wmclass": "org.kde.plasmawindowed", "wmclassmatch": "1", "title": title, "titlematch": "1",
        "desktopfile": f"org.novrin.{app}", "desktopfilerule": "2"}
mine = [g for g in c.sections() if all(c[g].get(k) == v for k, v in want.items())]
pw = [g for g in c.sections() if c[g].get("wmclass") == "org.kde.plasmawindowed"]
narrow = all(c[g].get("titlematch") == "1" and c[g].get("title") and c[g].get("wmclassmatch") == "1" for g in pw)
if len(mine) != 1: print(f"    {len(mine)} rules for org.novrin.{app}, want 1")
if not narrow: print("    a plasmawindowed rule does not match an exact class and title")
sys.exit(0 if len(mine) == 1 and narrow else 1)
PY
    result "R21 window rule: KWin gives the plasmawindowed window titled ${title} the org.novrin.${app} entry" $?
done
rc=0
all_lines "${BUILD}" <<'EOF' || rc=1
put "${RUNTIME}/kwinrulesrc" /etc/xdg/kwinrulesrc
EOF
has_lines "${BUILD}" <<'EOF' || rc=1
Shield's, VPN's, Storage's, Files' or Memory Guard's window would show as Plasma Windowed in the dock
for app in ("shield", "vpn", "storage", "files", "memoryguard"):
pathlib.Path(f"/usr/share/plasma/plasmoids/org.novrin.{app}/metadata.json").read_text())["KPlugin"]["Name"]
EOF
result "R21-build: build.sh installs the window rules as /etc/xdg/kwinrulesrc and checks them against the installed apps" "${rc}"

# --- Shield (network): zones and DNS in build.sh (N1, N2) ----------------------------------------
rc=0
has_lines "${BUILD}" <<'EOF' || rc=1
for port in 1025-65535/tcp 1025-65535/udp; do
query-port="${port}"
for svc in dhcpv6-client ssh mdns kdeconnect; do
zone=novrin-public --list-ports
grep -qx 'Domains=~.' /usr/lib/systemd/resolved.conf.d/60-novrin-dns.conf
EOF
result "N1: build.sh asserts the home zone's ports and ssh, no public ports, and Domains=~." "${rc}"
# The home zone is the default zone, set after the apps' RPMs are installed (their %post scriptlets
# and firewalld's own defaults must not undo it, and it must exist before it is chosen).
rc=0
has_text "${BUILD}" 'firewall-offline-cmd --set-default-zone=novrin-home' || rc=1
zone_line="$(grep -nE '^[[:space:]]*firewall-offline-cmd --set-default-zone=novrin-home' "${BUILD}" | head -n 1 | cut -d: -f1)"
install_line="$(grep -nF "dnf -y install --setopt=install_weak_deps=False \"\${APP_RPMS[@]}\"" "${BUILD}" | grep -vE '^[0-9]+:[[:space:]]*#' | head -n 1 | cut -d: -f1)"
if [[ -z "${zone_line}" || -z "${install_line}" || "${zone_line}" -le "${install_line}" ]]; then
    echo "    --set-default-zone=novrin-home (line ${zone_line:-none}) is not after the apps' RPM install (line ${install_line:-none})"; rc=1
fi
result "N1b: build.sh sets the novrin-home default zone, after the apps' RPM install" "${rc}"
rc=0
all_in "${RUNTIME}/systemd/novrin-dns.resolved.conf" 'Domains=~.' || rc=1
all_lines "${BUILD}" <<'EOF' || rc=1
put "${RUNTIME}/systemd/novrin-dns.resolved.conf" /usr/lib/systemd/resolved.conf.d/60-novrin-dns.conf
EOF
result "N2: the image default routes every lookup without its own domain (~.) to Quad9" "${rc}"

# --- N3: the OS's DNS default and hardening match what Novrin Shield expects ---------------------
# novrin-shield's tests/test-novrin-shield-net.sh writes these same settings as the image default
# (its DNS status and score cases read them). Change one here only together with that copy.
DNS_PIN=('[Resolve]'
    'DNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net 2620:fe::9#dns.quad9.net'
    'Domains=~.' 'DNSOverTLS=opportunistic' 'DNSSEC=allow-downgrade')
HARDENING_PIN=('kernel.kptr_restrict = 2' 'kernel.dmesg_restrict = 1' 'kernel.unprivileged_bpf_disabled = 1'
    'net.core.bpf_jit_harden = 2' 'kernel.kexec_load_disabled = 1' 'kernel.yama.ptrace_scope = 1'
    'fs.protected_fifos = 2' 'fs.protected_regular = 2' 'fs.suid_dumpable = 0'
    'net.ipv4.conf.all.rp_filter = 2' 'net.ipv4.conf.all.accept_redirects = 0' 'net.ipv4.conf.default.accept_redirects = 0'
    'net.ipv4.conf.all.send_redirects = 0' 'net.ipv4.conf.default.send_redirects = 0'
    'net.ipv6.conf.all.accept_redirects = 0' 'net.ipv6.conf.default.accept_redirects = 0'
    'net.ipv4.tcp_syncookies = 1' 'net.ipv4.icmp_echo_ignore_broadcasts = 1')
settings() { grep -vE '^[[:space:]]*(#|$)' "$1"; }
rc=0
diff <(printf '%s\n' "${DNS_PIN[@]}") <(settings "${RUNTIME}/systemd/novrin-dns.resolved.conf") || rc=1
diff <(printf '%s\n' "${HARDENING_PIN[@]}") <(settings "${RUNTIME}/systemd/novrin-hardening.sysctl.conf") || rc=1
all_lines "${BUILD}" <<'EOF' || rc=1
put "${RUNTIME}/systemd/novrin-hardening.sysctl.conf" /usr/lib/sysctl.d/60-novrin-hardening.conf
EOF
result "N3: novrin-dns.resolved.conf and novrin-hardening.sysctl.conf hold exactly the settings Shield's tests embed" "${rc}"

# --- USB: the notifier and the IPC access control file (U1, U2) ---------------------------------
rc=0
all_in "$(expected novrin-shield)" '0755 /usr/libexec/novrin/novrin-usb-notify' '0644 /usr/lib/systemd/user/novrin-usb-notify.service' \
    '0644 /usr/lib/systemd/user-preset/80-novrin-shield.preset' || rc=1
has_text "${BUILD}" '[[ -x /usr/libexec/novrin/novrin-usb-notify ]]' \
    'test -L /etc/systemd/user/plasma-workspace.target.wants/novrin-usb-notify.service' || rc=1
result "U1: build.sh installs the notifier (novrin-shield RPM) and checks it is enabled for everyone" "${rc}"
IPC="${RUNTIME}/usbguard/IPCAccessControl-wheel"
rc=0
[[ "$(cat "${IPC}")" == Devices=list,listen ]] || rc=1
all_lines "${BUILD}" <<'EOF' || rc=1
install -D -m 0600 "${RUNTIME}/usbguard/IPCAccessControl-wheel" /etc/usbguard/IPCAccessControl.d/:wheel
EOF
has_lines "${BUILD}" <<'EOF' || rc=1
s|^IPCAllowedGroups=.*|IPCAllowedGroups=|
! grep -qE '^IPCAllowedGroups=.*[^[:space:]]'
[[ "$(cat /etc/usbguard/IPCAccessControl.d/:wheel)" == Devices=list,listen ]]
[[ "$(stat -c %a /etc/usbguard/IPCAccessControl.d/:wheel)" == 600 ]]
EOF
result "U2: wheel may list and watch USB devices but not change them (IPC access control file)" "${rc}"

echo "apps wiring: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
