#!/usr/bin/env bash
# Acceptance cases for the tray cap (R19; six from R22): at most six background-app icons in the tray,
# the rest behind the arrow. The cap itself is run at whatever limit a tray carries (four in the
# R19 cases). tray-cap.js and the layouts run against stand-in trays (node, no Plasma);
# aevora-tray-cap runs once against stand-in busctl and qdbus; the unit and build.sh lines are read.
# Usage: bash tools/tests/test-tray-cap.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
RUNTIME="${HERE}/../../desktop/shell/runtime"
BUILD="${HERE}/../../desktop/image/build_files/build.sh"
WORK="$(mktemp -d)"
trap 'kill ${ASAR_PID:-} ${PLAIN_PID:-} 2>/dev/null; rm -rf "${WORK}"' EXIT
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
        writeConfig(k, v) { g(this)[k] = v; }, reloadConfig() { this.reloads++; },
        get configGroups() {  // the subgroups of the current group, as the scripting API's configGroups
            const p = (this.currentConfigGroup || []).join("/"), out = new Set();
            for (const k of Object.keys(cfg)) if (p && k.startsWith(p + "/")) out.add(k.slice(p.length + 1).split("/")[0]);
            return [...out]; } };
}
function inner(general) {
    const c = widget("org.kde.plasma.private.systemtray", { General: general || {} });
    c.list = [];
    c.widgets = (t) => c.list.filter((w) => !t || w.type === t);
    c.addWidget = (t) => { const w = widget(t); c.list.push(w); return w; };
    return c;
}
const CAP = fs.readFileSync(path.join(RT, "lib/aevora/tray-cap.js"), "utf8");
function cap(trays, apps, releaseAll) {  // runs tray-cap.js over these tray containments; returns what it printed
    let out = "";
    const panel = (n) => ({ widgets: (t) => t === "org.kde.plasma.systemtray" ? [widget(t, { "": { SystrayContainmentId: n } })] : [] });
    vm.runInNewContext(`var AEVORA_TRAY_APPS = ${JSON.stringify(apps)};\n${releaseAll ? "var AEVORA_TRAY_RELEASE_ALL = true;\n" : ""}${CAP}`,
        { panels: () => trays.map((_, i) => panel(i + 1)), desktopById: (id) => trays[id - 1], print: (s) => { out += s; } });
    return out;
}
// Plasma 6.8 (R22): no separate tray containment. The tray widget keeps its own [General] and
// [Applets]; desktopById(undefined) gives an Error object (scriptengine_v1.cpp), not null.
const scriptError = (id) => id === undefined ? new Error("desktopById required an id") : undefined;
function capNested(trays, apps) {
    let out = "";
    vm.runInNewContext(`var AEVORA_TRAY_APPS = ${JSON.stringify(apps)};\n${CAP}`,
        { panels: () => trays.map((t) => ({ widgets: (w) => w === "org.kde.plasma.systemtray" ? [t] : [] })),
          desktopById: scriptError, print: (s) => { out += s; } });
    return out;
}
const nested = (general, more) => widget("org.kde.plasma.systemtray", Object.assign({ General: general || {} }, more || {}));
const app = (id, status) => ({ id, status: status || "Active" });
const six = ["drive", "surfshark", "discord", "steam", "slack", "zoom"].map((id) => app(id));
const eight = six.concat([app("teams"), app("notion")]);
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
    cap([t], eight);
    check(`${file}: eight background apps leave six in the tray, two behind the arrow`,
          G(t).hiddenItems, keep.concat(["teams", "notion"]));
}
// The layouts on Plasma 6.8: the tray they add is itself the containment, with no SystrayContainmentId.
function runLayoutNested(file) {
    const made = [];
    function Panel() {
        const p = { list: [], addWidget(t) { const w = t === "org.kde.plasma.systemtray" ? nested() : widget(t); this.list.push(w); return w; },
            widgets(t) { return this.list.filter((w) => !t || w.type === t); } };
        made.push(p); return p;
    }
    vm.runInNewContext(fs.readFileSync(path.join(RT, file), "utf8"),
        { Panel, panels: () => made.slice(), desktopById: scriptError, gridUnit: 18, print() {},
          screenGeometry: () => ({ width: 1920, height: 1080 }), desktopsForActivity: () => [], currentActivity: () => "a" });
    return made.map((p) => p.widgets("org.kde.plasma.systemtray")[0]).filter(Boolean);
}
for (const file of ["layouts/signature.js", "layouts/classic.js", "layouts/developer.js"]) {
    const t = runLayoutNested(file)[0];
    check(`${file} on 6.8 (nested tray): the limit of six is in the tray's own General`, G(t).aevoraAppIconLimit, 6);
    const keep = (G(t).hiddenItems || []).slice();
    capNested([t], eight);
    check(`${file} on 6.8 (nested tray): eight apps leave six shown`, G(t).hiddenItems, keep.concat(["teams", "notion"]));
}
check("signature on 6.8: the tidy tray lands in the tray's own General",
      [G(runLayoutNested("layouts/signature.js")[0]).shownItems.length, G(runLayoutNested("layouts/signature.js")[0]).hiddenItems.length], [7, 9]);

// The cap at six, and the person's own choices (R22).
let t;
t = inner({ aevoraAppIconLimit: 6 });
cap([t], eight);
check("limit six: eight apps leave six shown, the last two behind the arrow", G(t).hiddenItems, ["teams", "notion"]);
const pinned = eight.map((a) => a.id);
t = inner({ aevoraAppIconLimit: 6, shownItems: pinned });
cap([t], eight.concat([app("spotify")]));
check("the person pinned eight (Always show): all eight stay on the bar; only the unpinned ninth goes behind",
      [G(t).hiddenItems, G(t).aevoraCappedItems], [["spotify"], ["spotify"]]);
t = inner({ aevoraAppIconLimit: 6, hiddenItems: ["discord"] });
cap([t], eight);
check("the person hid one of the first six (Show only in popup): it stays behind, the next app fills its place",
      [G(t).hiddenItems, G(t).aevoraCappedItems], [["discord", "notion"], ["notion"]]);
t = nested({ aevoraAppIconLimit: 6, extraItems: ["org.kde.plasma.battery"], knownItems: ["org.kde.plasma.battery"] });
check("nested 6.8 tray: the cap finds it and says so", capNested([t], eight), "aevora-tray-cap: 1 trays, 2 hidden");
check("nested 6.8 tray: the capped apps go into the tray's own hiddenItems, and the tray is told",
      [G(t).hiddenItems, t.reloads], [["teams", "notion"], 1]);
t = nested({});
check("nested 6.8 tray without a limit is left alone", [capNested([t], eight), G(t).hiddenItems], ["aevora-tray-cap: 0 trays, 0 hidden", undefined]);
// The cap itself, on a tray limited to four.
t = inner({ aevoraAppIconLimit: 4, shownItems: ["org.kde.plasma.volume"], hiddenItems: ["org.kde.plasma.clipboard"] });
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
t = inner({ aevoraAppIconLimit: 4 });
cap([t], ["constructor", "toString", "__proto__", "valueOf", "hasOwnProperty", "isPrototypeOf"].map((id) => app(id)));
check("ids named like built-in object properties are capped like any other",
      [G(t).hiddenItems, G(t).aevoraCappedItems], [["hasOwnProperty", "isPrototypeOf"], ["hasOwnProperty", "isPrototypeOf"]]);
t = inner({ aevoraAppIconLimit: 4 });
cap([t], ["a", "b", "c", "d"].map((id) => app(id)).concat([app("e", "constructor"), app("f", "toString")]));
check("a status named like a built-in property counts as shown", G(t).hiddenItems, ["e", "f"]);

// The person's choices and the cap share hiddenItems (R19-fix).
const five = six.slice(0, 5), noDiscord = (list) => list.filter((a) => a.id !== "discord");
t = inner({ aevoraAppIconLimit: 4 });
cap([t], five);
let dialog = G(t).hiddenItems.slice();  // a settings dialog opens now and loads ["slack"]
cap([t], noDiscord(five));
check("stale dialog: the cap releases Slack while the dialog is open", G(t).hiddenItems, []);
G(t).hiddenItems = dialog;              // Apply writes back the list it loaded
cap([t], noDiscord(five));
check("stale dialog: the written-back Slack is released again, not made the person's",
      [G(t).hiddenItems, G(t).aevoraCappedItems, G(t).aevoraUserReleased || []], [[], [], []]);
G(t).hiddenItems = ["slack"];           // the person now sets Slack to Always hidden
cap([t], noDiscord(five));
cap([t], noDiscord(five).slice(1));
check("stale dialog: the same change made again is the person's Always hidden, kept as places free",
      [G(t).hiddenItems, G(t).aevoraCappedItems], [["slack"], []]);
t = inner({ aevoraAppIconLimit: 4, hiddenItems: ["org.kde.plasma.clipboard"] });
cap([t], five);
dialog = G(t).hiddenItems.slice();      // ["org.kde.plasma.clipboard", "slack"]
cap([t], noDiscord(five));
cap([t], noDiscord(five).concat([app("zoom")]));
check("stale dialog over several changes: Zoom capped after it opened", G(t).hiddenItems, ["org.kde.plasma.clipboard", "zoom"]);
G(t).hiddenItems = dialog;
cap([t], noDiscord(five).concat([app("zoom")]));
check("stale dialog over several changes: Slack released again, Zoom kept capped, nothing the person's",
      [G(t).hiddenItems, G(t).aevoraCappedItems, G(t).aevoraUserReleased || []],
      [["org.kde.plasma.clipboard", "zoom"], ["zoom"], []]);
t = inner({ aevoraAppIconLimit: 4 });
cap([t], six);
G(t).hiddenItems = ["zoom"];            // the person sets the capped Slack to Shown when relevant
cap([t], six);
check("an app the cap hid that the person shows is theirs: shown, and it takes a place",
      [G(t).hiddenItems, G(t).aevoraCappedItems, G(t).aevoraUserReleased], [["steam", "zoom"], ["steam", "zoom"], ["slack"]]);
cap([t], six.concat([app("teams")]));
check("the cap never hides an app the person showed", G(t).hiddenItems.includes("slack"), false);
G(t).hiddenItems = G(t).hiddenItems.concat(["slack"]);  // then sets it to Always hidden
cap([t], six);
cap([t], noDiscord(six));
check("the person's Always hidden on an app the cap had hidden survives a place freeing up",
      G(t).hiddenItems.includes("slack"), true);
t = inner({ aevoraAppIconLimit: 4 });
cap([t], six.slice(0, 4));
cap([t], five);                         // Slack capped; the list before was []
G(t).hiddenItems = [];                  // the person shows it: equal to an earlier list, but adds nothing back
cap([t], five);
check("showing an app the cap just hid is the person's even when the list matches an earlier one",
      [G(t).hiddenItems, G(t).aevoraUserReleased], [["steam"], ["slack"]]);  // Slack takes a place: Steam goes behind
t = inner({ aevoraAppIconLimit: 4, hiddenItems: ["org.kde.plasma.clipboard"] });
cap([t], six);
check("release-all: prints what it did", cap([t], [], true), "aevora-tray-cap: 1 trays, 0 hidden");
check("release-all: every capped app comes back; the person's own hidden kept",
      [G(t).hiddenItems, G(t).aevoraCappedItems], [["org.kde.plasma.clipboard"], []]);
cap([t], six);
check("after release-all the next start caps again; the release is not taken as the person's",
      [G(t).hiddenItems, G(t).aevoraUserReleased || []], [["org.kde.plasma.clipboard", "slack", "zoom"], []]);
t = inner({ hiddenItems: ["x", "slack"], aevoraCappedItems: ["slack"] });
cap([t], [], true);
check("release-all also clears a tray whose limit was removed", [G(t).hiddenItems, G(t).aevoraCappedItems], [["x"], []]);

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

// R22: the one update that redoes the earlier tray updates on Plasma 6.8's nested tray.
const r22 = fs.readFileSync(path.join(RT, "plasma-updates/aevora-2026-12-tray-r22.js"), "utf8");
function runR22(panelsList, byId) {
    let out = "";
    vm.runInNewContext(r22, { panels: () => panelsList, desktopById: byId || scriptError, print: (s) => { out += s; } });
    return out;
}
const topPanel = (tray) => ({ location: "top", widgets: (w) => w === "org.aevora.home" ? [{}] : w === "org.kde.plasma.systemtray" ? [tray] : [] });
const live = nested({ extraItems: ["org.kde.plasma.battery", "org.kde.plasma.clipboard"], knownItems: ["org.kde.plasma.battery"] },
                    { "Applets/41": { plugin: "org.kde.plasma.clipboard" }, "Applets/42": { plugin: "org.kde.plasma.battery" } });
check("r22 update: prints what it found and did on the live 6.8 shape", runR22([topPanel(live)]),
      "aevora-tray-r22: top bar tray, nested (6.8): limit 6, tidy top bar, shown 7, hidden 9, battery percentage");
check("r22 update: limit six, the tidy top bar, Storage, Shield and VPN added to extraItems",
      [G(live).aevoraAppIconLimit, G(live).shownItems, G(live).hiddenItems.includes("org.kde.plasma.clipboard"),
       ["org.aevora.storage", "org.aevora.shield", "org.aevora.vpn"].every((id) => G(live).extraItems.includes(id))],
      [6, ["org.kde.kdeconnect", "org.kde.plasma.volume", "org.kde.plasma.networkmanagement", "org.kde.plasma.battery",
           "org.aevora.storage", "org.aevora.shield", "org.aevora.vpn"], true, true]);
check("r22 update: the battery in the tray's own Applets shows its charge", live.cfg["Applets/42/Configuration/General"], { showPercentage: true });
check("r22 update: the tray is told", live.reloads, 1);
const chosen = nested({ shownItems: ["discord"], hiddenItems: ["org.aevora.vpn", "org.kde.plasma.cameraindicator"], aevoraAppIconLimit: 2 });
runR22([topPanel(chosen)]);
check("r22 update: the person's own choices and limit are kept (VPN and the camera indicator stay behind the arrow)",
      [G(chosen).shownItems, G(chosen).hiddenItems, G(chosen).aevoraAppIconLimit],
      [["discord", "org.kde.plasma.battery", "org.aevora.storage", "org.aevora.shield"],
       ["org.aevora.vpn", "org.kde.plasma.cameraindicator"], 2]);
const offShield = nested({ shownItems: ["org.kde.plasma.battery", "org.aevora.storage", "org.aevora.vpn"],
                           extraItems: ["org.kde.plasma.battery", "org.aevora.storage", "org.aevora.vpn"],
                           knownItems: ["org.kde.plasma.battery", "org.aevora.storage", "org.aevora.shield", "org.aevora.vpn"] });
runR22([{ location: "bottom", widgets: (w) => w === "org.kde.plasma.systemtray" ? [offShield] : [] }]);
check("r22 update: a Shield the person disabled (known, not in extraItems) stays disabled; the lists are unchanged",
      [G(offShield).shownItems, G(offShield).extraItems],
      [["org.kde.plasma.battery", "org.aevora.storage", "org.aevora.vpn"], ["org.kde.plasma.battery", "org.aevora.storage", "org.aevora.vpn"]]);
const noPct = nested({ shownItems: ["org.kde.plasma.battery"] },
                     { "Applets/42": { plugin: "org.kde.plasma.battery" }, "Applets/42/Configuration/General": { showPercentage: false } });
runR22([{ location: "bottom", widgets: (w) => w === "org.kde.plasma.systemtray" ? [noPct] : [] }]);
check("r22 update: a battery percentage the person turned off stays off", noPct.cfg["Applets/42/Configuration/General"], { showPercentage: false });
const old4 = inner({ aevoraAppIconLimit: 4 });
check("r22 update: an older Plasma's separate containment is found too, and four becomes six",
      [runR22([{ location: "bottom", widgets: (w) => w === "org.kde.plasma.systemtray" ? [widget(w, { "": { SystrayContainmentId: 1 } })] : [] }],
              (id) => id === undefined ? scriptError(id) : [old4][id - 1]), G(old4).aevoraAppIconLimit],
      ["aevora-tray-r22: panel tray, separate containment 1: limit 6, shown 4, hidden 0", 6]);
check("r22 update: no panels, says so", runR22([]), "aevora-tray-r22: no tray found");
process.exit(fail ? 1 : 0);
EOF_JS
node "${WORK}/cap.js" "${RUNTIME}"
result "tray-cap.js, layouts and one-time update" $?

# --- aevora-tray-cap --once against stand-in busctl and qdbus ----------------------------------
mkdir -p "${WORK}/bin" "${WORK}/proc"
cat > "${WORK}/bin/busctl" <<'EOF_B'
#!/usr/bin/bash
# --user --json=short get-property|call ...   or   --user monitor --json=short --match ...
shift 1; [[ "$1" == monitor ]] || shift 1
case "$1 $2" in
    "get-property org.kde.StatusNotifierWatcher")
        echo '{"type":"as","data":[":1.10/StatusNotifierItem","org.kde.StatusNotifierItem-7-1/StatusNotifierItem",":1.12/org/ayatana/NotificationItem/x",":1.13/StatusNotifierItem",":1.14/StatusNotifierItem",":1.15/StatusNotifierItem",":1.16/StatusNotifierItem"]}' ;;
    "call org.freedesktop.DBus") case "$7" in
            :1.10) echo "{\"type\":\"u\",\"data\":[${ASAR_PID}]}" ;;
            *) echo "{\"type\":\"u\",\"data\":[${PLAIN_PID}]}" ;;
        esac ;;
    "call :1.10") echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"chrome_status_icon_1"},"Category":{"type":"s","data":"ApplicationStatus"},"Status":{"type":"s","data":"Active"}}]}' ;;
    "call org.kde.StatusNotifierItem-7-1") echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"aevora-agent"},"Category":{"type":"s","data":"SystemServices"},"Status":{"type":"s","data":"Active"}}]}' ;;
    "call :1.12") [[ "$3" == /org/ayatana/NotificationItem/x ]] && echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"discord"},"Category":{"type":"s","data":"Communications"},"Status":{"type":"s","data":"NeedsAttention"}}]}' ;;
    "call :1.13") echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"dropbox-client-99"},"Category":{"type":"s","data":"ApplicationStatus"},"Status":{"type":"s","data":"Passive"}}]}' ;;
    "call :1.15") echo "{\"type\":\"a{sv}\",\"data\":[{\"Id\":{\"type\":\"s\",\"data\":\"$(printf 'x%.0s' {1..600})\"},\"Category\":{\"type\":\"s\",\"data\":\"ApplicationStatus\"},\"Status\":{\"type\":\"s\",\"data\":\"Active\"}}]}" ;;
    "call :1.16") echo '{"type":"a{sv}","data":[{"Id":{"type":"s","data":"chrome_status_icon_2"},"Category":{"type":"s","data":"ApplicationStatus"},"Status":{"type":"s","data":"Active"}}]}' ;;
    "monitor --json=short")  # MONITOR=flood: an event every 0.1 s; otherwise quiet; both end with the service
        while kill -0 "${PPID}" 2>/dev/null; do
            [[ "${MONITOR:-}" == flood ]] && echo '{"type":"signal"}'
            sleep 0.1
        done ;;
    *) exit 1 ;;
esac
EOF_B
cat > "${WORK}/bin/qdbus" <<'EOF_Q'
#!/usr/bin/bash
printf '%s' "$4" > "${SENT}"
[[ -n "${CALLS:-}" ]] && echo x >> "${CALLS}"
echo "aevora-tray-cap: 1 trays, 0 hidden"
EOF_Q
chmod +x "${WORK}/bin/busctl" "${WORK}/bin/qdbus"
# Two processes of our own stand in for the Electron apps: one running an .asar, one not (comm "sleep").
mkdir -p "${WORK}/Slacky"
python3 -c 'import time; time.sleep(60)' "${WORK}/Slacky/app.asar" & ASAR_PID=$!
sleep 60 & PLAIN_PID=$!
export ASAR_PID PLAIN_PID
SENT="${WORK}/sent.js" PATH="${WORK}/bin:/usr/bin:/bin" AEVORA_TRAY_CAP_SCRIPT="${RUNTIME}/lib/aevora/tray-cap.js" \
    timeout 20 python3 "${RUNTIME}/libexec/aevora-tray-cap" --once 2> "${WORK}/once.err"
result "aevora-tray-cap --once succeeds when the shell answers" $?
first="$(head -n 1 "${WORK}/sent.js" 2>/dev/null)"
want='var AEVORA_TRAY_APPS = [{"id": "chrome_status_icon_1@Slacky", "status": "Active"}, {"id": "discord", "status": "NeedsAttention"}, {"id": "dropbox-client-PID", "status": "Passive"}, {"id": "chrome_status_icon_2@sleep", "status": "Active"}];'
[[ "${first}" == "${want}" ]]
result "apps only (no SystemServices), registration order, Plasma's item ids (.asar folder, else comm), unknown items skipped" $?
[[ "${first}" == "${want}" ]] || echo "     sent: ${first}"
grep -q 'skipping :1.15: its id is 600 characters long' "${WORK}/once.err"
result "an item with an id over 512 characters is left out, and said so" $?
cmp -s <(tail -n +2 "${WORK}/sent.js") "${RUNTIME}/lib/aevora/tray-cap.js"
result "the shell is sent tray-cap.js after the list" $?
printf '#!/usr/bin/bash\nexit 1\n' > "${WORK}/bin/qdbus"
SENT=/dev/null PATH="${WORK}/bin:/usr/bin:/bin" AEVORA_TRAY_CAP_SCRIPT="${RUNTIME}/lib/aevora/tray-cap.js" \
    timeout 20 python3 "${RUNTIME}/libexec/aevora-tray-cap" --once 2>/dev/null
[[ $? -eq 1 ]]
result "--once fails when the shell does not answer" $?
cat > "${WORK}/bin/qdbus" <<'EOF_Q'
#!/usr/bin/bash
printf '%s' "$4" > "${SENT}"
[[ -n "${CALLS:-}" ]] && echo x >> "${CALLS}"
echo "aevora-tray-cap: 1 trays, 0 hidden"
EOF_Q
SENT="${WORK}/release.js" PATH="${WORK}/bin:/usr/bin:/bin" AEVORA_TRAY_CAP_SCRIPT="${RUNTIME}/lib/aevora/tray-cap.js" \
    timeout 20 python3 "${RUNTIME}/libexec/aevora-tray-cap" --release-all
[[ $? -eq 0 && "$(head -n 2 "${WORK}/release.js")" == $'var AEVORA_TRAY_APPS = [];\nvar AEVORA_TRAY_RELEASE_ALL = true;' ]]
result "--release-all asks the shell to release everything" $?

# The watching service, for a few seconds each (stopped by its pid).
serve() {  # serve SECONDS MONITOR [touch-at SECONDS]: number of passes it made
    local calls="${WORK}/calls.$2" pid
    : > "${calls}"; mkdir -p "${WORK}/cfg"; : > "${WORK}/cfg/plasma-org.kde.plasma.desktop-appletsrc"
    CALLS="${calls}" MONITOR="$2" SENT=/dev/null XDG_CONFIG_HOME="${WORK}/cfg" PATH="${WORK}/bin:/usr/bin:/bin" \
        AEVORA_TRAY_CAP_SCRIPT="${RUNTIME}/lib/aevora/tray-cap.js" python3 "${RUNTIME}/libexec/aevora-tray-cap" 2>/dev/null &
    pid=$!
    if [[ -n "${3:-}" ]]; then sleep "$3"; echo "[x]" >> "${WORK}/cfg/plasma-org.kde.plasma.desktop-appletsrc"; sleep "$(( $1 - $3 ))"
    else sleep "$1"; fi
    kill "${pid}"; wait "${pid}" 2>/dev/null
    wc -l < "${calls}"
}
n="$(serve 4 flood)"
[[ "${n}" -ge 1 ]]
result "a stream of tray events does not hold the cap off past two seconds (passes in 4 s: ${n})" $?
n="$(serve 6 quiet 3)"
[[ "${n}" -eq 2 ]]
result "a pass at start and another when the tray's settings file changes (passes: ${n})" $?
kill "${ASAR_PID}" "${PLAIN_PID}"; wait "${ASAR_PID}" "${PLAIN_PID}" 2>/dev/null

# --- unit and build wiring ---------------------------------------------------------------------
UNIT="${RUNTIME}/systemd/aevora-tray-cap.service"
grep -qx 'ExecStart=/usr/libexec/aevora/aevora-tray-cap' "${UNIT}" && grep -qx 'WantedBy=plasma-workspace.target' "${UNIT}" \
    && grep -qx 'ConditionUser=!plasma-setup' "${UNIT}"
result "user unit runs the service in Plasma sessions, not in first-run setup" $?
grep -qx 'ExecStopPost=-/usr/libexec/aevora/aevora-tray-cap --release-all' "${UNIT}"
result "stopping or disabling the service releases every icon it hid" $?
sed -n '/^\[Unit\]/,/^\[/p' "${UNIT}" | grep -qx 'StartLimitIntervalSec=300' \
    && sed -n '/^\[Unit\]/,/^\[/p' "${UNIT}" | grep -qx 'StartLimitBurst=5'
result "the unit gives up after five failed starts in five minutes" $?
grep -qF "put \"\${RUNTIME}/lib/aevora/tray-cap.js\" /usr/lib/aevora/tray-cap.js" "${BUILD}" \
    && grep -qF "put_exec \"\${RUNTIME}/libexec/aevora-tray-cap\" /usr/libexec/aevora/aevora-tray-cap" "${BUILD}" \
    && grep -q 'systemctl --global enable aevora-tray-cap.service' "${BUILD}"
result "build.sh installs and enables it" $?
python3 -I -c 'import ast, sys; ast.parse(open(sys.argv[1]).read())' "${RUNTIME}/libexec/aevora-tray-cap"
result "aevora-tray-cap parses" $?

echo "tray cap: ${pass} passed, ${fail} failed"
[[ ${fail} -eq 0 ]]
