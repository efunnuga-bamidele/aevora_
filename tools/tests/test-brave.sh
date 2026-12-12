#!/usr/bin/env bash
# Brave (R20): a second, preinstalled browser beside the default one. Checks its managed policies
# (only names that exist in brave-core's policy templates or Chromium's), the ECHO force-install
# entry, the vertical-tabs initial preferences, and build.sh's "R20 Brave" install and assert
# blocks: Brave's signed repository over HTTPS, the move to /usr/lib/brave.com, the repository
# removed again, and no default application, dock pin or web-app launcher changed.
# Cheap and CI-safe: no image build; needs python3. Usage: bash tools/tests/test-brave.sh
# shellcheck disable=SC2016  # the quoted strings are build.sh source text to find, not expansions
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${HERE}/../.."
RT="${ROOT}/desktop/shell/runtime"
BUILD="${ROOT}/desktop/image/build_files/build.sh"
POLICY="${RT}/browser/brave/policies/managed/aevora-brave.json"
PREFS="${RT}/browser/brave/initial_preferences"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}
# The install block and the assert block, each between its own markers in build.sh.
INSTALL="$(sed -n '/^# --- R20 Brave: /,/^# --- end R20 Brave -/p' "${BUILD}")"
ASSERTS="$(sed -n '/^# --- R20 Brave asserts/,/^# --- end R20 Brave asserts/p' "${BUILD}")"
in_install() { grep -qF -- "$1" <<<"${INSTALL}"; }
in_asserts() { grep -qF -- "$1" <<<"${ASSERTS}"; }

# --- Policies ---------------------------------------------------------------------------------
python3 -I - "${POLICY}" <<'PY'
import json, sys
try:
    p = json.load(open(sys.argv[1], encoding="utf-8"))
except (OSError, ValueError) as e:
    sys.exit(f"policy file unreadable: {e}")
want = {
    "BraveRewardsDisabled": True,
    "BraveWalletDisabled": True,
    "BraveVPNDisabled": True,
    "BraveAIChatEnabled": False,
    "BraveNewsDisabled": True,
    "TorDisabled": True,
    "DnsOverHttpsMode": "off",   # Shield's Quad9-over-TLS resolver answers instead
    "ExtensionInstallForcelist": ["@ECHO_ID@;file:///usr/share/aevora/brave/echo/update.xml"],
    "AutoLaunchProtocolsFromOrigins": [
        {"protocol": "aevora-echo", "allowed_origins": ["chrome-extension://@ECHO_ID@"]}],
}
if p != want:
    sys.exit(f"keys {sorted(p)} or values differ from {sorted(want)}")
PY
result "managed policies: valid JSON, exactly the intended keys and values" $?
python3 -I - "${POLICY}" <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
# Brave's own names, each a file in brave-core's components/policy/resources/templates/
# policy_definitions/BraveSoftware (TorDisabled: chrome.linux:93-), and Chromium's.
brave = {"BraveRewardsDisabled", "BraveWalletDisabled", "BraveVPNDisabled", "BraveAIChatEnabled",
         "BraveNewsDisabled", "TorDisabled"}
chromium = {"DnsOverHttpsMode", "ExtensionInstallForcelist", "AutoLaunchProtocolsFromOrigins"}
sys.exit(0 if set(p) <= brave | chromium and brave <= set(p) else 1)
PY
result "every policy name is a real Brave or Chromium policy, and all six Brave switches are set" $?
python3 -I - "${POLICY}" <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if p.get("BraveWalletDisabled") is True and p.get("BraveRewardsDisabled") is True
         and p.get("BraveVPNDisabled") is True and p.get("BraveAIChatEnabled") is False
         and p.get("BraveNewsDisabled") is True and p.get("TorDisabled") is True else 1)
PY
result "Wallet, Rewards, Brave VPN, Leo, News and Tor are off" $?
python3 -I - "${POLICY}" <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if not any(k.startswith(("DefaultBrave", "BraveShields")) for k in p) else 1)
PY
result "Shields keep their defaults (no Shields policy set)" $?
python3 -I - "${POLICY}" <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if p.get("ExtensionInstallForcelist") == ["@ECHO_ID@;file:///usr/share/aevora/brave/echo/update.xml"] else 1)
PY
result "ECHO forcelist entry present (the image's ECHO id, Brave's update manifest)" $?
in_install 'sed "s/@ECHO_ID@/${ECHO_ID}/g" "${RUNTIME}/browser/brave/policies/managed/aevora-brave.json"' \
    && in_install 'install -D -m 0644 /dev/stdin /etc/brave/policies/managed/aevora-brave.json'
result "build.sh fills in pack-echo.py's ECHO id and installs the policies in /etc/brave/policies/managed" $?
in_install "sed 's#file:///app/chromium/policies/aevora/#file:///usr/share/aevora/chromium/#' /usr/share/aevora/chromium/echo/update.xml" \
    && in_install 'install -D -m 0644 /dev/stdin /usr/share/aevora/brave/echo/update.xml'
result "Brave's ECHO update manifest is the browser's, pointing at the CRX outside the sandbox" $?

# --- Vertical tabs ----------------------------------------------------------------------------
python3 -I - "${PREFS}" <<'PY'
import json, sys
p = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if p == {"brave": {"tabs": {"vertical_tabs_enabled": True}}} else 1)
PY
result "initial_preferences: valid JSON, vertical tabs on and nothing else" $?
in_install 'require_file "${RUNTIME}/browser/brave/initial_preferences"' \
    && in_install '/usr/lib/brave.com/brave <<'"'"'PY'"'"
result "build.sh writes initial_preferences next to the Brave binary" $?

# --- Install block ----------------------------------------------------------------------------
[[ -n "${INSTALL}" && -n "${ASSERTS}" ]]
result "build.sh has the R20 Brave install and assert blocks" $?
in_install 'baseurl=https://brave-browser-rpm-release.s3.brave.com/$basearch' \
    && in_install 'gpgkey=https://brave-browser-rpm-release.s3.brave.com/brave-core.asc'
result "Brave's official repository and key, over HTTPS" $?
in_install 'gpgcheck=1' && ! grep -qE 'gpgcheck=0|sslverify=(0|false)|--nogpgcheck|--no-gpgchecks|http://' <<<"${INSTALL}"
result "gpgcheck=1, and no TLS or signature check is bypassed" $?
in_install 'mv /opt/brave.com /usr/lib/brave.com' \
    && in_install 'ln -sfn "/usr/lib/brave.com/${target#/opt/brave.com/}" "${path}"' \
    && in_install "sed -i 's#/opt/brave\\.com/#/usr/lib/brave.com/#g' \"\${path}\""
result "Brave moves from /opt to /usr/lib/brave.com, its links and entry paths with it" $?
in_install "'L /var/opt/brave.com - - - - /usr/lib/brave.com'" && ! in_install "'L+ /var/opt/brave.com" \
    && in_asserts "aevora-brave.conf 'L /var/opt/brave.com - - - - /usr/lib/brave.com'"
result "/var/opt/brave.com is linked back with L, never L+ (which would delete what is there)" $?
in_install 'if [[ -n "${BRAVE_OPT_LINK}" ]]; then ln -s "${BRAVE_OPT_LINK}" /opt; else mkdir /opt; fi'
result "/opt is put back as it was" $?
in_install 'rm -f /etc/yum.repos.d/brave-browser*.repo'
result "the repository file is removed after the install" $?
# mimeapps lists are named only where their checksums are read; nothing sets a default.
! grep -v '^ *for f in /etc/xdg/kde-mimeapps.list ' <<<"${INSTALL}" | grep -v '^#' | grep -qE 'mimeapps|xdg-mime|xdg-settings|update-alternatives' \
    && in_install 'installing Brave changed the default applications'
result "the install block changes no mimeapps default and fails the build if the package does" $?
! grep -rqi brave "${RT}/kde-mimeapps.list"
result "Brave is not a default in kde-mimeapps.list" $?
! grep -rliI brave "${RT}" --exclude-dir=brave
result "no dock pin, web-app launcher or other runtime file names Brave" $?

# --- Asserts ----------------------------------------------------------------------------------
in_asserts 'test -x /usr/lib/brave.com/brave/brave'
result "build.sh asserts the Brave binary is in /usr/lib/brave.com" $?
in_asserts '/etc/brave/policies/managed /usr/share/aevora/brave/echo/update.xml' \
    && in_asserts 'sys.exit("Brave policies missing or changed")'
result "build.sh asserts the policies are installed" $?
in_asserts "! grep -rlis 'brave' /etc/yum.repos.d"
result "build.sh asserts no Brave repository is left" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
