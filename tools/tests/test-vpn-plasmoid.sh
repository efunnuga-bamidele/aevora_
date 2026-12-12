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
      and m.get("KPackageStructure") == "Plasma/Applet" and m["KPlugin"]["Icon"] == "network-vpn-symbolic"
      and m["KPlugin"]["Name"] == "Aevora VPN" and m["KPlugin"].get("EnabledByDefault") is True)
sys.exit(0 if ok else 1)
PY
result "metadata: id org.aevora.vpn, a system tray entry with the VPN icon" $?

# Commands: run() is called only by vpn(), which prefixes exactly aevora-vpn, and by openWindow(),
# which opens this plasmoid in its own window (the popup's Open Aevora VPN); every call of vpn()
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
if 'function openWindow() { run(["plasmawindowed", "org.aevora.vpn"], () => {}); }' not in src: bad.append("openWindow changed")
if len(re.findall(r"(?<!function )\brun\(", src)) != 2: bad.append("run( used outside the vpn wrapper and openWindow")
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
result "commands: only aevora-vpn (and plasmawindowed org.aevora.vpn), every command line from its contract, all of the contract used" $?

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
    && grep -q 'source: root.vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"' "${UI}/main.qml" \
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
      and "onExpandedChanged: if (root.expanded) refreshAll()" in src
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
! grep -nE '#[0-9a-fA-F]{3,8}\b|Qt\.(rgba?|hsla?|hsva?)\(|color:\s*"' "${UI}"/*.qml "${UI}"/kit/*.qml
result "colours: no hard-coded colour literals (the view and its kit)" $?

# The app kit is Shield's, kept by copy: identical, imported by FullView, and installed.
SHIELD_KIT="${RUNTIME}/plasmoids/org.aevora.shield/contents/ui/kit"
diff -r "${SHIELD_KIT}" "${UI}/kit" && grep -qx 'import "kit" as Kit' "${UI}/FullView.qml"
result "kit: identical to org.aevora.shield's, and FullView imports it" $?
grep -q 'org.aevora.vpn/contents/ui/kit/' "${BUILD}"
result "build.sh: asserts the VPN app's kit is installed" $?
# The window is an app, the tray popup compact; Open Aevora VPN in the compact view.
grep -q 'readonly property bool appMode: store.windowed && width >= 720' "${UI}/FullView.qml" \
    && grep -q 'onClicked: {$' "${UI}/FullView.qml" && grep -q 'view.store.openWindow();' "${UI}/FullView.qml" \
    && grep -q 'text: i18n("Open Aevora VPN")' "${UI}/FullView.qml" \
    && grep -q 'Layout.minimumWidth: root.windowed ? Kirigami.Units.gridUnit \* 52' "${UI}/main.qml" \
    && grep -q 'Layout.minimumHeight: root.windowed ? Kirigami.Units.gridUnit \* 34' "${UI}/main.qml"
result "window: an app at 52x34 gridUnit at least; the popup opens it with Open Aevora VPN" $?
# Remove applies only to profiles added by hand; list locations are "Country – City".
grep -q 'visible: view.chosen === "surfshark" && !view.isListLocation(row.modelData)' "${UI}/FullView.qml" \
    && grep -q 'function isListLocation(name) { return name.indexOf(" – ") >= 0; }' "${UI}/FullView.qml"
result "locations: Remove only for Surfshark profiles added by hand" $?

# R22: the tray icon is the theme's network-vpn glyph (its Start entry's icon), the disconnected variant when off.
ok=0
grep -q 'Plasmoid.icon: vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"' "${UI}/main.qml" || ok=1
grep -q '^Icon=network-vpn$' "${DESKTOP}" || ok=1
result "R22: the tray icon is the theme's network-vpn glyph, the disconnected variant when off" "${ok}"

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
    qmllint "${UI}"/*.qml "${UI}"/kit/*.qml >/dev/null 2>&1
    result "qmllint" $?
else
    echo "skip qmllint (not installed)"
fi

# R16-1: plasmawindowed puts the applet in an Application-form-factor containment (formfactor=4 in
# ~/.config/plasmawindowed-appletsrc), so a window must count as windowed there, not only on Planar.
grep -qF 'readonly property bool windowed: Plasmoid.formFactor === PlasmaCore.Types.Planar || Plasmoid.formFactor === PlasmaCore.Types.Application' \
    "$(dirname "$0")/../../desktop/shell/runtime/plasmoids/org.aevora.vpn/contents/ui/main.qml"
result "a plasmawindowed window (Application form factor) opens the full app, not the popup (R16-1)" $?

# R19: the tray icon's right-click menu (Plasmoid.contextualActions, which the tray's menu lists)
# and a double click on the tray icon opening the app window (the first click's popup closed again).
# The actions run commands only through main.qml's functions, which the commands check above holds.
python3 - "${UI}" <<'PY'
import pathlib, re, sys
src = (pathlib.Path(sys.argv[1]) / "main.qml").read_text(encoding="utf-8")
full = (pathlib.Path(sys.argv[1]) / "FullView.qml").read_text(encoding="utf-8")
WANT = [(("Open Aevora VPN",), "root.openWindow()"),
        (("Connect", "Disconnect"), 'root.vpnState === "disconnected" ? root.connect() : root.disconnect()'),
        (("Kill switch: On", "Kill switch: Off"), 'root.setKillswitch(root.vpnStatus.killswitch !== "on")')]
bad = []
m = re.search(r"\n    Plasmoid\.contextualActions: \[\n(.*?)\n    \]\n", src, re.S)
actions = re.findall(r"PlasmaCore\.Action \{(.*?)\n        \}", m.group(1), re.S) if m else []
if len(actions) != len(WANT): bad.append(f"{len(actions)} actions, want {len(WANT)}")
for body, (texts, trigger) in zip(actions, WANT):
    for t in texts:
        if f'i18n("{t}")' not in body: bad.append(f"no text {t!r}")
    got = re.search(r"onTriggered: (.*)", body)
    if (got.group(1).strip() if got else None) != trigger: bad.append(f"{texts[0]}: onTriggered {got and got.group(1)!r}, want {trigger!r}")
    if re.search(r"(?<![\w.-])(run|vpn)\(", body): bad.append(f"{texts[0]}: runs a command itself")
# Connect goes only when the view's Connect could (one canConnect for both), after reading what
# the popup reads when it opens (providers and places).
if len(actions) == 3 and "root.canConnect" not in actions[1]: bad.append("Connect does not wait for canConnect")
if "readonly property bool canConnect: store.canConnect" not in full: bad.append("the view and the menu do not share canConnect")
if not re.search(r"function onContextualActionsAboutToShow\(\) \{ root\.refreshAll\(\); \}", src):
    bad.append("nothing is read as the menu opens")
c = re.search(r"compactRepresentation: MouseArea \{(.*?)\n    \}\n", src, re.S)
c = c.group(1) if c else ""
if "onClicked: root.expanded = !root.expanded" not in c: bad.append("a single click no longer toggles the popup")
if not re.search(r"onDoubleClicked: \{\s*root\.expanded = false;\s*root\.openWindow\(\);\s*\}", c):
    bad.append("onDoubleClicked does not close the popup and call openWindow()")
for b in bad: print("   ", b)
sys.exit(0 if not bad else 1)
PY
result "tray menu: Open Aevora VPN, Connect/Disconnect, Kill switch: On/Off; a double click opens the window (R19)" $?

# R21: the window opened by plasmawindowed says it is org.kde.plasmawindowed, so without a rule the
# dock shows "Plasma Windowed". A KWin desktop-file rule (installed as /etc/xdg/kwinrulesrc) gives it
# this app's entry: class org.kde.plasmawindowed exactly, title exactly the plasmoid's name (which
# plasmawindowed sets as the window title), Force. Every plasmawindowed rule matches an exact title,
# so no other plasmoid's window is renamed.
python3 - "${RUNTIME}/kwinrulesrc" "${PLASMOID}/metadata.json" "${DESKTOP}" vpn <<'PY'
import configparser, json, pathlib, sys
rules, meta, entry, app = sys.argv[1:5]
c = configparser.ConfigParser(interpolation=None)
c.optionxform = str
c.read(rules)
name = json.loads(pathlib.Path(meta).read_text())["KPlugin"]["Name"]
want = {"wmclass": "org.kde.plasmawindowed", "wmclassmatch": "1", "title": name, "titlematch": "1",
        "desktopfile": f"org.aevora.{app}", "desktopfilerule": "2"}
mine = [g for g in c.sections() if all(c[g].get(k) == v for k, v in want.items())]
pw = [g for g in c.sections() if c[g].get("wmclass") == "org.kde.plasmawindowed"]
narrow = all(c[g].get("titlematch") == "1" and c[g].get("title") and c[g].get("wmclassmatch") == "1" for g in pw)
ok = len(mine) == 1 and narrow and pathlib.Path(entry).is_file() and pathlib.Path(entry).stem == f"org.aevora.{app}"
sys.exit(0 if ok else 1)
PY
result "R21: KWin gives the plasmawindowed window titled with the plasmoid's name the org.aevora.vpn entry (dock icon and name)" $?
! grep -qE 'Plasmoid\.title|^\s*title:' "${UI}/main.qml"
result "R21: main.qml leaves the window title at the plasmoid's name, which the KWin rule matches" $?
grep -qxF "put \"\${RUNTIME}/kwinrulesrc\" /etc/xdg/kwinrulesrc" "${BUILD}" \
    && grep -qF "Shield's, VPN's, Storage's or Files' window would show as Plasma Windowed in the dock" "${BUILD}"
result "R21: build.sh installs the window rules as /etc/xdg/kwinrulesrc and checks them" $?

# R22: an injected-parameter-style bare `expanded` in a handler logs "Parameter "expanded" is not declared".
! grep -qE 'on[A-Za-z]+Changed: *(\{ *)?if \(expanded\)' "${PLASMOID}/contents/ui/main.qml"
result "R22: onExpandedChanged reads root.expanded, not a bare expanded" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
