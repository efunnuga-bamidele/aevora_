#!/usr/bin/env bash
# Static checks for the Aevora VPN tray plasmoid (org.aevora.vpn): its metadata, the only commands
# it runs (the aevora-vpn contract), the tray icon's state colours, the private-key and remove
# confirmations, polling only while open, the wording, theme colours, its desktop entry, the tray,
# and build.sh. qmllint when present.
# Usage: bash tools/tests/test-vpn-plasmoid.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
PLASMOID="${RUNTIME}/plasmoids/org.aevora.vpn"
UI="${PLASMOID}/contents/ui"
DESKTOP="${RUNTIME}/applications/org.aevora.vpn.desktop"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

python3 - "${PLASMOID}/metadata.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
ok = (m["KPlugin"]["Id"] == "org.aevora.vpn" and m.get("X-Plasma-NotificationArea") == "true"
      and m.get("KPackageStructure") == "Plasma/Applet" and m["KPlugin"]["Icon"] == "aevora-vpn-symbolic"
      and m["KPlugin"]["Name"] == "Aevora VPN" and m["KPlugin"].get("EnabledByDefault") is True)
sys.exit(0 if ok else 1)
PY
result "metadata: id org.aevora.vpn, a system tray entry with the VPN icon" $?

# Commands: run() is called only by vpn(), which prefixes exactly aevora-vpn; every call of vpn()
# is a command line of the aevora-vpn contract (COUNTRY, PROFILE, FILE: the values chosen), and
# every command of the contract the view needs is used.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
CONTRACT = {
    ("status",), ("providers",), ("countries", "nordvpn"), ("countries", "surfshark"),
    ("connect", "nordvpn"), ("connect", "nordvpn", "COUNTRY"), ("connect", "surfshark", "PROFILE"),
    ("disconnect",), ("surfshark", "import", "FILE"), ("surfshark", "forget-file", "FILE"),
    ("surfshark", "remove", "PROFILE"), ("open-app", "nordvpn"), ("open-app", "surfshark"),
    ("killswitch", "on"), ("killswitch", "off"), ("autoconnect-untrusted", "on"), ("autoconnect-untrusted", "off"),
}
VARS = {"country": "COUNTRY", "profile": "PROFILE", "file": "FILE"}
src = "\n".join(f.read_text(encoding="utf-8") for f in sorted(pathlib.Path(sys.argv[1]).glob("*.qml")))
bad = []
if 'function vpn(args, done) { run(["aevora-vpn"].concat(args), done); }' not in src: bad.append("wrapper vpn changed")
if len(re.findall(r"(?<!function )\brun\(", src)) != 1: bad.append("run( used outside the vpn wrapper")
if len(re.findall(r"\bconnectSource\(", src)) != 1: bad.append("connectSource used outside run()")
used = set()
for m in re.finditer(r"\bvpn\(\[([^\]]*)\]", src):
    args = tuple(VARS.get(a.strip(), a.strip().strip('"')) for a in m.group(1).split(","))
    used.add(args)
    if args not in CONTRACT: bad.append(f"not in the contract: aevora-vpn {' '.join(args)}")
if re.search(r"(?<![\w-])vpn\((?!\[|args)", src): bad.append("vpn() called without a literal list")
for missing in sorted(CONTRACT - used): bad.append(f"never used: aevora-vpn {' '.join(missing)}")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "commands: only aevora-vpn, every command line from its contract, all of the contract used" $?

# Tray icon colours, evaluated: positive connected, neutral connecting, negative when the kill
# switch is on and the VPN down, the plain text colour when simply disconnected.
node - "${UI}/main.qml" <<'JS'
const src = require("fs").readFileSync(process.argv[2], "utf8");
const body = src.match(/function iconColor\(state, killswitch\) \{[\s\S]*?\n    \}/)[0];
const Kirigami = { Theme: { textColor: "text", positiveTextColor: "positive", neutralTextColor: "neutral", negativeTextColor: "negative" } };
const iconColor = new Function("Kirigami", body + "; return iconColor;")(Kirigami);
const want = [["connected", "off", "positive"], ["connected", "on", "positive"], ["connecting", "off", "neutral"],
              ["connecting", "on", "neutral"], ["disconnected", "off", "text"], ["disconnected", "on", "negative"],
              ["disconnected", undefined, "text"]];
const bad = want.filter(([s, k, c]) => iconColor(s, k) !== c);
bad.forEach(([s, k, c]) => console.log(`    ${s}/${k}: ${iconColor(s, k)}, want ${c}`));
process.exit(bad.length ? 1 : 0);
JS
result "icon tint: positive connected, neutral connecting, negative blocked by the kill switch, plain off" $?
grep -q 'isMask: true' "${UI}/main.qml" && grep -q 'color: root.iconColor(root.vpnState, root.vpnStatus.killswitch)' "${UI}/main.qml" \
    && grep -q 'source: "aevora-vpn-symbolic"' "${UI}/main.qml" \
    && grep -q 'readonly property bool blocked: vpnState === "disconnected" && vpnStatus.killswitch === "on"' "${UI}/main.qml"
result "the tray icon is a mask tinted by the connection state and the kill switch" $?

# Deleting the downloaded config and removing a Surfshark location start only from their dialogs.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
def block_after(src, start):
    i = src.index("{", start); depth = 0
    for j in range(i, len(src)):
        depth += {"{": 1, "}": -1}.get(src[j], 0)
        if depth == 0: return i, j
def accepted(src, dialog):
    m = re.search(r"\bid:\s*%s\b" % dialog, src)
    if not m: return None
    head = src.rfind("Kirigami.PromptDialog {", 0, m.start())
    d0, d1 = block_after(src, head)
    acc = src.find("onAccepted:", d0, d1)
    return src[d0:d1] if acc >= 0 else None
main = (pathlib.Path(sys.argv[1]) / "main.qml").read_text(encoding="utf-8")
full = (pathlib.Path(sys.argv[1]) / "FullView.qml").read_text(encoding="utf-8")
ok = True
forget, remove = accepted(full, "confirmForget"), accepted(full, "confirmRemove")
ok &= bool(forget) and "view.store.forgetFile(confirmForget.file)" in forget and full.count("forgetFile(") == 1
ok &= 'title: i18n("Delete the downloaded file?")' in forget and 'subtitle: i18n("It contains your private key.")' in forget
ok &= 'text: i18n("Delete")' in forget
ok &= "forgetFile(" not in main.replace("function forgetFile(", "")
ok &= re.search(r'function forgetFile\(file\) \{[^}]*"surfshark", "forget-file", file', main) is not None
ok &= main.count('"surfshark", "forget-file"') == 1
# The question is asked after a successful import only.
ok &= "if (answer.code === 0) root.imported(file);" in main and "confirmForget.open();" in full
ok &= bool(remove) and "view.store.removeProfile(confirmRemove.profile)" in remove and full.count("removeProfile(") == 1
ok &= 'title: i18n("Remove %1?", confirmRemove.profile)' in remove and 'text: i18n("Remove")' in remove
ok &= "removeProfile(" not in main.replace("function removeProfile(", "")
ok &= re.search(r'function removeProfile\(profile\) \{[^}]*"surfshark", "remove", profile', main) is not None
ok &= main.count('"surfshark", "remove"') == 1
sys.exit(0 if ok else 1)
PY
result "confirmations: private-key delete prompt after import, and remove, run only from their dialogs" $?

# Polling: status every 5 s while open and connecting, otherwise every 30 s while open; a full
# read when it opens; one status read at load; the counter's clock timer runs no command.
python3 - "${UI}/main.qml" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
timers = re.findall(r"Timer \{(.*?)\n    \}", src, re.S)
poll = [t for t in timers if "refresh" in t]
ok = (len(timers) == 2 and len(poll) == 1
      and 'interval: root.vpnState === "connecting" ? 5 * 1000 : 30 * 1000' in poll[0]
      and "running: root.viewOpen" in poll[0]
      and all("vpn(" not in t and "refresh" not in t and "running: root.viewOpen &&" in t for t in timers if t is not poll[0])
      and "readonly property bool viewOpen: expanded || windowed" in src
      and "onExpandedChanged: if (expanded) refreshAll()" in src
      and "Component.onCompleted: refreshStatus()" in src)
sys.exit(0 if ok else 1)
PY
result "polling: 5 s connecting, 30 s otherwise, only while open; one read at load" $?

# Every root.NAME = assignment in main.qml names a property the plasmoid has (an assignment to a
# missing one throws, and the status read stopped there).
python3 - "${UI}/main.qml" <<'PY2'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
props = set(re.findall(r"\bproperty\s+[\w.]+\s+(\w+)", src)) | {"expanded"}
bad = sorted({m.group(1) for m in re.finditer(r"\broot\.(\w+)\s*=(?!=)", src)} - props)
for b in bad: print("    root." + b + " is not a property")
sys.exit(0 if not bad else 1)
PY2
result "status: every value main.qml stores is a declared property" $?

python3 - "${UI}/FullView.qml" <<'PY'
import sys
src = open(sys.argv[1], encoding="utf-8").read()
need = ['i18n("Kill switch")', 'i18n("Blocks the internet if the VPN drops")', 'i18n("Auto-connect on open Wi-Fi")',
        'i18n("Open NordVPN")', 'view.readiness === "Sign in needed"', 'i18n("Add Surfshark config…")',
        'view.readiness === "Add a config"', 'i18n("Open Surfshark app")', 'i18n("Fastest")',
        'i18n("Get a config from your Surfshark account → Manual setup → WireGuard")',
        'https://my.surfshark.com/vpn/manual-setup/main', 'Qt.openUrlExternally(link)',
        'nameFilters: [i18n("WireGuard configs (*.conf)")]', 'i18n("Search countries")',
        'i18n("Disconnect")', 'i18n("Connect")', 'i18np("Connected for %1 min"', 'text: "NordVPN"', 'text: "Surfshark"']
missing = [n for n in need if n not in src]
for m in missing: print("    missing", m)
sys.exit(0 if not missing else 1)
PY
result "wording and controls: kill switch, auto-connect, provider actions, Surfshark how-to, *.conf, Fastest" $?
! grep -nE '#[0-9a-fA-F]{3,8}\b|Qt\.(rgba?|hsla?|hsva?)\(|color:\s*"' "${UI}"/*.qml
result "colours: no hard-coded colour literals" $?

ok=0
for t in Aevora AevoraDark; do
    grep -q 'class="ColorScheme-Text"' "${RUNTIME}/icons/${t}/scalable/status/aevora-vpn-symbolic.svg" 2>/dev/null || ok=1
done
grep -q 'both("aevora-vpn", vpn)' "${RUNTIME}/tools/status_icons.py" || ok=1
result "the tray icon is a recolourable symbolic glyph from status_icons.py in both icon themes" "${ok}"

grep -qx 'Exec=plasmawindowed org.aevora.vpn' "${DESKTOP}" && grep -qx 'Name=Aevora VPN' "${DESKTOP}" \
    && grep -qx 'Categories=System;' "${DESKTOP}"
result "desktop entry: Aevora VPN opens plasmawindowed org.aevora.vpn" $?

# Tray on new desktops (both layouts) and existing ones (the one-time update).
grep -q '"org.aevora.vpn"' "${RUNTIME}/layouts/signature.js" && grep -q '"org.aevora.vpn"' "${RUNTIME}/layouts/classic.js" \
    && grep -q 'org.aevora.vpn' "${RUNTIME}/plasma-updates/aevora-2026-12-vpn.js"
result "tray: shown on new desktops and added for existing users" $?

grep -qx 'install_plasmoid org.aevora.vpn' "${BUILD}"
result "build.sh: install_plasmoid org.aevora.vpn" $?
sed -n '/^for plasmoid in org.aevora.dock /,/; do$/p' "${BUILD}" | grep -qw 'org.aevora.vpn'
result "build.sh: in the installed-tree comparison loop" $?
grep -qF "put \"\${RUNTIME}/applications/org.aevora.vpn.desktop\" /usr/share/applications/org.aevora.vpn.desktop" "${BUILD}"
result "build.sh: installs org.aevora.vpn.desktop" $?
grep -qF "grep -q '\"Id\": \"org.aevora.vpn\"' /usr/share/plasma/plasmoids/org.aevora.vpn/metadata.json" "${BUILD}" \
    && grep -q "X-Plasma-NotificationArea.*org.aevora.vpn/metadata.json" "${BUILD}" \
    && grep -q 'org.aevora.vpn.*updates/aevora-2026-12-vpn.js' "${BUILD}" \
    && grep -qF "assert_line /usr/share/applications/org.aevora.vpn.desktop 'Exec=plasmawindowed org.aevora.vpn'" "${BUILD}"
result "build.sh: asserts the metadata id, the notification area key, the tray update and the desktop entry" $?

if command -v qmllint >/dev/null 2>&1; then
    qmllint "${UI}"/*.qml >/dev/null 2>&1
    result "qmllint" $?
else
    echo "skip qmllint (not installed)"
fi

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
