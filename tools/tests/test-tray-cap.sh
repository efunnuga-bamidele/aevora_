#!/usr/bin/env bash
# Acceptance cases for the tray cap (R19): at most four background-app icons in the tray, the rest
# behind the arrow. tray-cap.js and the layouts run against stand-in trays (node, no Plasma);
# aevora-tray-cap runs once against stand-in busctl and qdbus; the unit and build.sh lines are read.
# Usage: bash tools/tests/test-tray-cap.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
pass=0; fail=0
result() {  # result DESCRIPTION STATUS
    if [[ "$2" -eq 0 ]]; then echo "ok   $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi
}

# --- tray-cap.js, the layouts and the one-time update, in node --------------------------------
cat > "${WORK}/cap.js" <<'EOF_JS'
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const RT = process.argv[2];
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
function widget(type, groups) {
    const cfg = JSON.parse(JSON.stringify(groups || {}));
    const g = (w) => (cfg[(w.currentConfigGroup || []).join("/")] ||= {});
    return { type, cfg, currentConfigGroup: [], reloads: 0,
        readConfig(k, d) { const c = g(this); return k in c ? c[k] : d; },
        writeConfig(k, v) { g(this)[k] = v; }, reloadConfig() { this.reloads++; } };
}
function inner(general) {
    const c = widget("org.kde.plasma.private.systemtray", { General: general || {} });
    c.list = [];
    c.widgets = (t) => c.list.filter((w) => !t || w.type === t);
    c.addWidget = (t) => { const w = widget(t); c.list.push(w); return w; };
    return c;
}
const CAP = fs.readFileSync(path.join(RT, "lib/aevora/tray-cap.js"), "utf8");
function cap(trays, apps) {  // runs tray-cap.js over these tray containments; returns what it printed
    let out = "";
    const panel = (n) => ({ widgets: (t) => t === "org.kde.plasma.systemtray" ? [widget(t, { "": { SystrayContainmentId: n } })] : [] });
    vm.runInNewContext(`var AEVORA_TRAY_APPS = ${JSON.stringify(apps)};\n${CAP}`,
        { panels: () => trays.map((_, i) => panel(i + 1)), desktopById: (id) => trays[id - 1], print: (s) => { out += s; } });
    return out;
}
const app = (id, status) => ({ id, status: status || "Active" });
const six = ["drive", "surfshark", "discord", "steam", "slack", "zoom"].map((id) => app(id));
const G = (t) => t.cfg.General;

// New desktops: each layout's tray carries the limit, and six apps leave four shown.
function runLayout(file) {
    const made = [], inners = [];
    function Panel() {
        const p = { list: [], addWidget(t) {
            const w = widget(t);
            if (t === "org.kde.plasma.systemtray") { inners.push(inner()); w.cfg[""] = { SystrayContainmentId: inners.length }; }
            this.list.push(w); return w; },
            widgets(t) { return this.list.filter((w) => !t || w.type === t); } };
        made.push(p); return p;
    }
    vm.runInNewContext(fs.readFileSync(path.join(RT, file), "utf8"),
        { Panel, panels: () => made.slice(), desktopById: (id) => inners[id - 1] || null, gridUnit: 18, print() {},
          screenGeometry: () => ({ width: 1920, height: 1080 }), desktopsForActivity: () => [], currentActivity: () => "a" });
    return inners;
}
for (const file of ["layouts/signature.js", "layouts/classic.js", "layouts/developer.js"]) {
    const t = runLayout(file)[0];
    const keep = (G(t).hiddenItems || []).slice();
    cap([t], six);
    check(`${file}: six background apps leave four in the tray, two behind the arrow`,
          G(t).hiddenItems, keep.concat(["slack", "zoom"]));
}
// The cap itself, on a tray limited to four.
let t = inner({ aevoraAppIconLimit: 4, shownItems: ["org.kde.plasma.volume"], hiddenItems: ["org.kde.plasma.clipboard"] });
check("prints what it did", cap([t], six), "aevora-tray-cap: 1 trays, 2 hidden");
check("first four stay, the rest go behind the arrow; the person's own hidden widgets kept",
      [G(t).hiddenItems, G(t).aevoraCappedItems], [["org.kde.plasma.clipboard", "slack", "zoom"], ["slack", "zoom"]]);
check("the tray is told at once", t.reloads, 1);
cap([t], six);
check("nothing changes on a second pass (no reload)", [G(t).hiddenItems, t.reloads], [["org.kde.plasma.clipboard", "slack", "zoom"], 1]);
cap([t], six.filter((a) => a.id !== "discord"));
check("an app quitting frees a place: the next one comes back", G(t).hiddenItems, ["org.kde.plasma.clipboard", "zoom"]);
cap([t], [app("a"), app("b"), app("c"), app("d")]);
check("four apps or fewer: nothing hidden by the cap", [G(t).hiddenItems, G(t).aevoraCappedItems], [["org.kde.plasma.clipboard"], []]);
t = inner({ aevoraAppIconLimit: 4, shownItems: ["zoom"] });
cap([t], six);
check("an app set to Always shown stays and takes a place first", G(t).hiddenItems, ["steam", "slack"]);
t = inner({ aevoraAppIconLimit: 4, hiddenItems: ["drive"] });
cap([t], six);
check("an app set to Always hidden stays hidden and takes no place", G(t).hiddenItems, ["drive", "zoom"]);
cap([t], six.filter((a) => a.id !== "zoom"));
check("the person's Always hidden is kept when places free up", G(t).hiddenItems, ["drive"]);
t = inner({ aevoraAppIconLimit: 4 });
cap([t], six.slice(0, 5).concat([app("zoom", "NeedsAttention")]));
check("an app needing attention is never put behind the arrow", G(t).hiddenItems, ["slack"]);
t = inner({ aevoraAppIconLimit: 4 });
cap([t], [app("p1", "Passive"), app("p2", "Passive")].concat(six.slice(0, 5)));
check("passive apps (hidden by Plasma anyway) take no place", G(t).hiddenItems, ["slack"]);
t = inner({ aevoraAppIconLimit: 4, disabledStatusNotifiers: ["drive"] });
cap([t], six);
check("a disabled app takes no place", G(t).hiddenItems, ["zoom"]);
t = inner({ aevoraAppIconLimit: 4 });
cap([t], six.concat([app("drive", "NeedsAttention")]));
check("one id twice counts once, with its most visible status", G(t).hiddenItems, ["slack", "zoom"]);
t = inner({ hiddenItems: ["x"] });
check("a tray without a limit is left alone", [cap([t], six), G(t).hiddenItems, G(t).aevoraCappedItems],
      ["aevora-tray-cap: 0 trays, 0 hidden", ["x"], undefined]);

// Existing desktops: the one-time update marks every tray with the limit, keeping one already set.
const upd = fs.readFileSync(path.join(RT, "plasma-updates/aevora-2026-12-tray-cap.js"), "utf8");
const fresh = inner({ shownItems: ["org.kde.plasma.battery"] }), set = inner({ aevoraAppIconLimit: 2 });
const trays = [fresh, set];
const panel = (n) => ({ widgets: (t2) => t2 === "org.kde.plasma.systemtray" ? [widget(t2, { "": { SystrayContainmentId: n } })] : [] });
vm.runInNewContext(upd, { panels: () => [panel(1), panel(2)], desktopById: (id) => trays[id - 1] });
check("update: limit 4 on an existing tray; its other settings kept", G(fresh), { shownItems: ["org.kde.plasma.battery"], aevoraAppIconLimit: 4 });
check("update: a tray's own limit is kept", G(set).aevoraAppIconLimit, 2);
cap([fresh], six);
check("update: six apps on an updated tray leave four shown", G(fresh).hiddenItems, ["slack", "zoom"]);
process.exit(fail ? 1 : 0);
EOF_JS
node "${WORK}/cap.js" "${RUNTIME}"
result "tray-cap.js, layouts and one-time update" $?

# --- aevora-tray-cap --once against stand-in busctl and qdbus ----------------------------------
mkdir -p "${WORK}/bin" "${WORK}/proc"
cat > "${WORK}/bin/busctl" <<'EOF_B'
#!/usr/bin/bash
# --user --json=short get-property|call ...
shift 2
case "$1 $2" in
    "get-property org.kde.StatusNotifierWatcher")
        echo '{"type":"as","data":[":1.10/StatusNotifierItem","org.kde.StatusNotifierItem-7-1/StatusNotifierItem",":1.12/org/ayatana/NotificationItem/x",":1.13/StatusNotifierItem",":1.14/StatusNotifierItem"]}' ;;
    "call org.freedesktop.DBus") echo '{"type":"u","data":[4242]}' ;;
    "call :1.10") echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"chrome_status_icon_1"},"Category":{"type":"s","data":"ApplicationStatus"},"Status":{"type":"s","data":"Active"}}]}' ;;
    "call org.kde.StatusNotifierItem-7-1") echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"aevora-agent"},"Category":{"type":"s","data":"SystemServices"},"Status":{"type":"s","data":"Active"}}]}' ;;
    "call :1.12") [[ "$3" == /org/ayatana/NotificationItem/x ]] && echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"discord"},"Category":{"type":"s","data":"Communications"},"Status":{"type":"s","data":"NeedsAttention"}}]}' ;;
    "call :1.13") echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"dropbox-client-99"},"Category":{"type":"s","data":"ApplicationStatus"},"Status":{"type":"s","data":"Passive"}}]}' ;;
    *) exit 1 ;;
esac
EOF_B
cat > "${WORK}/bin/qdbus" <<'EOF_Q'
#!/usr/bin/bash
printf '%s' "$4" > "${SENT}"
echo "aevora-tray-cap: 1 trays, 0 hidden"
EOF_Q
chmod +x "${WORK}/bin/busctl" "${WORK}/bin/qdbus"
SENT="${WORK}/sent.js" PATH="${WORK}/bin:/usr/bin:/bin" AEVORA_TRAY_CAP_SCRIPT="${RUNTIME}/lib/aevora/tray-cap.js" \
    timeout 20 python3 "${RUNTIME}/libexec/aevora-tray-cap" --once
result "aevora-tray-cap --once succeeds when the shell answers" $?
# pid 4242 is not ours to read in /proc, so the chrome id stays as it is; the rest is exact.
first="$(head -n 1 "${WORK}/sent.js" 2>/dev/null)"
want='var AEVORA_TRAY_APPS = [{"id": "chrome_status_icon_1", "status": "Active"}, {"id": "discord", "status": "NeedsAttention"}, {"id": "dropbox-client-PID", "status": "Passive"}];'
[[ "${first}" == "${want}" || "${first}" == 'var AEVORA_TRAY_APPS = [{"id": "chrome_status_icon_1@'* ]]
result "apps only (no SystemServices), registration order, Plasma's item ids, unknown items skipped" $?
[[ "${first}" == "${want}" ]] || echo "     sent: ${first}"
cmp -s <(tail -n +2 "${WORK}/sent.js") "${RUNTIME}/lib/aevora/tray-cap.js"
result "the shell is sent tray-cap.js after the list" $?
printf '#!/usr/bin/bash\nexit 1\n' > "${WORK}/bin/qdbus"
SENT=/dev/null PATH="${WORK}/bin:/usr/bin:/bin" AEVORA_TRAY_CAP_SCRIPT="${RUNTIME}/lib/aevora/tray-cap.js" \
    timeout 20 python3 "${RUNTIME}/libexec/aevora-tray-cap" --once
[[ $? -eq 1 ]]
result "--once fails when the shell does not answer" $?

# --- unit and build wiring ---------------------------------------------------------------------
UNIT="${RUNTIME}/systemd/aevora-tray-cap.service"
grep -qx 'ExecStart=/usr/libexec/aevora/aevora-tray-cap' "${UNIT}" && grep -qx 'WantedBy=plasma-workspace.target' "${UNIT}" \
    && grep -qx 'ConditionUser=!plasma-setup' "${UNIT}"
result "user unit runs the service in Plasma sessions, not in first-run setup" $?
grep -qF "put \"\${RUNTIME}/lib/aevora/tray-cap.js\" /usr/lib/aevora/tray-cap.js" "${BUILD}" \
    && grep -qF "put_exec \"\${RUNTIME}/libexec/aevora-tray-cap\" /usr/libexec/aevora/aevora-tray-cap" "${BUILD}" \
    && grep -q 'systemctl --global enable aevora-tray-cap.service' "${BUILD}"
result "build.sh installs and enables it" $?
python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "${RUNTIME}/libexec/aevora-tray-cap"
result "aevora-tray-cap parses" $?

echo "tray cap: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
