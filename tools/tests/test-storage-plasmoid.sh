#!/usr/bin/env bash
# Static checks for the Aevora Storage tray plasmoid (org.aevora.storage): a Hardware tray entry,
# every cleanup command sits inside the confirmation dialog's accepted handler (never run any
# other way), theme colours only, its desktop entry, and build.sh installs and asserts it.
# Usage: bash tools/tests/test-storage-plasmoid.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
PLASMOID="${RUNTIME}/plasmoids/org.aevora.storage"
DESKTOP="${RUNTIME}/applications/org.aevora.storage.desktop"
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

python3 - "${PLASMOID}/metadata.json" <<'PY'
import json, sys
m = json.load(open(sys.argv[1], encoding="utf-8"))
ok = (m["KPlugin"]["Id"] == "org.aevora.storage" and m.get("X-Plasma-NotificationArea") == "true"
      and m.get("X-Plasma-NotificationAreaCategory") == "Hardware"
      and m.get("KPackageStructure") == "Plasma/Applet")
sys.exit(0 if ok else 1)
PY
result "metadata: id org.aevora.storage, a system tray entry in the Hardware category" $?

grep -q 'aevora-storage-symbolic' "${PLASMOID}/contents/ui/main.qml" && grep -q 'toolTipSubText:.*systemDrive' "${PLASMOID}/contents/ui/main.qml"
result "tray: Aevora's symbolic drive icon and a tooltip with the system drive's free space" $?
grep -q 'd.percent > 90' "${PLASMOID}/contents/ui/main.qml" && grep -q 'neutralTextColor : Kirigami.Theme.textColor' "${PLASMOID}/contents/ui/main.qml"
result "tray: the icon takes the warning colour when a drive is over 90% full" $?

# Scans run when the popup opens; only the drives-only check runs on a timer.
python3 - "${PLASMOID}/contents/ui/main.qml" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
timers = re.findall(r"Timer \{(.*?)\n    \}", src, re.S)
ok = (len(timers) == 1 and "10 * 60 * 1000" in timers[0] and "checkDrives()" in timers[0]
      and "refreshAll" not in timers[0]
      and re.search(r'function checkDrives\(\) \{[^}]*"overview", "--drives-only"', src)
      and "onExpandedChanged: if (root.expanded) refreshAll()" in src)
sys.exit(0 if ok else 1)
PY
result "scans: full scans when the popup opens, a drives-only check every 10 minutes" $?

# Every cleanup command (the "clean" argument, --confirm, or a written-out "aevora-storage clean")
# in any QML file is inside the onAccepted handler of the dialog with id confirmClean.
python3 - "${PLASMOID}/contents/ui" <<'PY'
import pathlib, re, sys
CLEAN = re.compile(r"""["']clean["']|--confirm|aevora-storage\s+clean""")
def block_after(src, start):
    """(open, close) offsets of the { } block that starts at or after start."""
    i = src.index("{", start)
    depth = 0
    for j in range(i, len(src)):
        depth += {"{": 1, "}": -1}.get(src[j], 0)
        if depth == 0:
            return i, j
    raise ValueError("unbalanced")
found, bad, dialogs = 0, [], 0
for f in sorted(pathlib.Path(sys.argv[1]).glob("*.qml")):
    src = f.read_text(encoding="utf-8")
    allowed = []
    for m in re.finditer(r"\bid:\s*confirmClean\b", src):
        dialogs += 1
        head = src.rfind("Kirigami.PromptDialog {", 0, m.start())
        d_open, d_close = block_after(src, head)
        acc = src.find("onAccepted:", d_open, d_close)
        if acc < 0:
            bad.append(f"{f.name}: confirmClean has no onAccepted")
            continue
        allowed.append(block_after(src, acc))
    for m in CLEAN.finditer(src):
        found += 1
        if not any(a < m.start() < b for a, b in allowed):
            line = src.count("\n", 0, m.start()) + 1
            bad.append(f"{f.name}:{line}: {m.group(0)} outside the confirmation dialog's onAccepted")
for b in bad:
    print("   ", b)
sys.exit(0 if dialogs == 1 and found >= 2 and not bad else 1)
PY
result "clean: every clean/--confirm is inside the confirmation dialog's accepted handler" $?

grep -q 'standardButtons: Kirigami.Dialog.NoButton' "${PLASMOID}/contents/ui/FullView.qml" \
    && grep -q 'cannot be undone' "${PLASMOID}/contents/ui/main.qml" \
    && grep -q 'subtitle: item ? view.store.describeCleanup(item)' "${PLASMOID}/contents/ui/FullView.qml"
result "clean: the dialog names what is removed and that it cannot be undone" $?
! grep -niE 'clean all|cleanAll' "${PLASMOID}"/contents/ui/*.qml
result "clean: no clean-all action" $?

# One cleanup at a time: the accepted handler returns first if one is running, and both the
# Clean… buttons and the dialog's Clean action are disabled meanwhile.
python3 - "${PLASMOID}/contents/ui/FullView.qml" <<'PY'
import re, sys
src = open(sys.argv[1], encoding="utf-8").read()
acc = re.search(r"onAccepted: \{\s*(.*?)\n", src)
ok = (acc and acc.group(1).startswith('if (view.store.cleaningId !== "") return;')
      and 'enabled: modelData.available === true && view.store.cleaningId === ""' in src
      and re.search(r'enabled: view\.store\.cleaningId === ""\s*onTriggered: confirmClean\.accept\(\)', src))
sys.exit(0 if ok else 1)
PY
result "clean: a second confirm while a cleanup runs starts nothing; Clean is disabled meanwhile" $?

# What the dialog says is what the backend removes.
python3 - "${PLASMOID}/contents/ui" "${RUNTIME}/bin/aevora-storage" <<'PY'
import re, sys
main = open(sys.argv[1] + "/main.qml", encoding="utf-8").read()
full = open(sys.argv[1] + "/FullView.qml", encoding="utf-8").read()
tool = open(sys.argv[2], encoding="utf-8").read()
branch = lambda cid: re.search(r'item\.id === "%s"\) \{(.*?)\} else' % cid, main, re.S).group(1)
trash, flatpak, podman = branch("trash"), branch("flatpak-unused"), branch("podman-images")
ok = ('TRASH_PARTS = ("files", "info")' in tool and "item.paths" in trash
      and "other drives is not touched" in trash and "gio" not in tool.split("def cmd_clean(")[0].split("def clean_trash")[1]
      # flatpak: the dialog lists item.refs and the accepted handler passes exactly those
      and "item.refs" in flatpak and '"--ref", r' in full and "--unused" not in tool
      # podman: prune removes every untagged image no container uses; the dialog says so
      and "with no tag that no container uses" in podman and '"--external"' in tool)
sys.exit(0 if ok else 1)
PY
result "clean: the dialog names exactly what is removed (Trash files/info, the listed refs, prune)" $?

# Theme colours only: no #rgb literals, Qt.rgba/hsla constructors or named colour strings.
! grep -nE '#[0-9a-fA-F]{3,8}\b|Qt\.(rgba?|hsla?|hsva?)\(|color:\s*"' "${PLASMOID}"/contents/ui/*.qml
result "colours: no hard-coded colour literals" $?
for c in positiveTextColor neutralTextColor negativeTextColor; do
    grep -q "Kirigami.Theme.${c}" "${PLASMOID}/contents/ui/main.qml" || { false; break; }
done
result "colours: the fill bar uses the theme's positive, neutral and negative colours" $?

grep -qx 'Exec=plasmawindowed org.aevora.storage' "${DESKTOP}" && grep -qx 'Name=Storage' "${DESKTOP}" \
    && grep -qx 'Categories=System;' "${DESKTOP}"
result "desktop entry: Storage in System, opens plasmawindowed org.aevora.storage" $?

# build.sh: installed, compared with its source tree, desktop entry installed, asserts present.
grep -qx 'install_plasmoid org.aevora.storage' "${BUILD}"
result "build.sh: install_plasmoid org.aevora.storage" $?
sed -n '/^for plasmoid in org.aevora.dock /,/; do$/p' "${BUILD}" | grep -qw 'org.aevora.storage'
result "build.sh: in the installed-tree comparison loop" $?
grep -qF "put \"\${RUNTIME}/applications/org.aevora.storage.desktop\" /usr/share/applications/org.aevora.storage.desktop" "${BUILD}"
result "build.sh: installs org.aevora.storage.desktop" $?
grep -qF "grep -q '\"Id\": \"org.aevora.storage\"' /usr/share/plasma/plasmoids/org.aevora.storage/metadata.json" "${BUILD}" \
    && grep -q "X-Plasma-NotificationArea.*org.aevora.storage\|org.aevora.storage.*X-Plasma-NotificationArea" "${BUILD}"
result "build.sh: asserts the metadata id and the notification area key" $?
# Each of those asserts holds against the source files they check once installed.
{ grep -q '"Id": "org.aevora.storage"' "${PLASMOID}/metadata.json" \
    && grep -q '"X-Plasma-NotificationArea": "true"' "${PLASMOID}/metadata.json" \
    && grep -qxF 'Exec=plasmawindowed org.aevora.storage' "${DESKTOP}"; }
result "build.sh asserts hold against the source files" $?

# A masked (single-colour) icon must be a recolourable symbolic SVG in both Aevora icon themes:
# a full-colour icon drawn as a mask turns into a solid blob (the first tray icon did).
ok=0
for t in Aevora AevoraDark; do
    f="${RUNTIME}/icons/${t}/scalable/status/aevora-storage-symbolic.svg"
    grep -q 'class="ColorScheme-Text"' "${f}" 2>/dev/null || { echo "  ${t}: no symbolic storage icon"; ok=1; }
done
grep -q 'source: "aevora-storage-symbolic"' "${PLASMOID}/contents/ui/main.qml" || ok=1
grep -q '"Icon": "aevora-storage-symbolic"' "${PLASMOID}/metadata.json" || ok=1
result "the tray icon is Aevora's recolourable symbolic drive, in both icon themes" "${ok}"

# R16-1: plasmawindowed puts the applet in an Application-form-factor containment (formfactor=4 in
# ~/.config/plasmawindowed-appletsrc), so a window must count as windowed there, not only on Planar.
grep -qF 'readonly property bool windowed: Plasmoid.formFactor === PlasmaCore.Types.Planar || Plasmoid.formFactor === PlasmaCore.Types.Application' \
    "$(dirname "$0")/../../desktop/shell/runtime/plasmoids/org.aevora.storage/contents/ui/main.qml"
result "a plasmawindowed window (Application form factor) opens the full app, not the popup (R16-1)" $?

# R21: the window opened by plasmawindowed says it is org.kde.plasmawindowed, so without a rule the
# dock shows "Plasma Windowed". A KWin desktop-file rule (installed as /etc/xdg/kwinrulesrc) gives it
# this app's entry: class org.kde.plasmawindowed exactly, title exactly the plasmoid's name (which
# plasmawindowed sets as the window title), Force. Every plasmawindowed rule matches an exact title,
# so no other plasmoid's window is renamed.
python3 - "${RUNTIME}/kwinrulesrc" "${PLASMOID}/metadata.json" "${DESKTOP}" storage <<'PY'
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
result "R21: KWin gives the plasmawindowed window titled with the plasmoid's name the org.aevora.storage entry (dock icon and name)" $?
! grep -qE 'Plasmoid\.title|^\s*title:' "${PLASMOID}/contents/ui/main.qml"
result "R21: main.qml leaves the window title at the plasmoid's name, which the KWin rule matches" $?
grep -qxF "put \"\${RUNTIME}/kwinrulesrc\" /etc/xdg/kwinrulesrc" "${BUILD}" \
    && grep -qF "Shield's, VPN's, Storage's or Files' window would show as Plasma Windowed in the dock" "${BUILD}" \
    && grep -qF 'for app in ("shield", "vpn", "storage", "files"):' "${BUILD}"
result "R21: build.sh installs the window rules as /etc/xdg/kwinrulesrc and checks this app's rule" $?

# R22: an injected-parameter-style bare `expanded` in a handler logs "Parameter "expanded" is not declared".
! grep -qE 'on[A-Za-z]+Changed: *(\{ *)?if \(expanded\)' "${PLASMOID}/contents/ui/main.qml"
result "R22: onExpandedChanged reads root.expanded, not a bare expanded" $?

echo "${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
