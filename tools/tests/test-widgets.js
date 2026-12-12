// The Aevora desktop widgets (Today, System, Ask ECHO; Release thirteen; Weather, Battery and
// Devices: Release twenty-one) are placed on the main screen's desktop by layouts/signature.js and
// layouts/classic.js (new desktops) and by the one-time plasma-updates/aevora-2026-12-widgets.js
// (thirteen) and aevora-2026-12-weather-power.js (twenty-one) on desktops that already exist. Runs
// each against stand-in panels and desktops (node, no Plasma).
//  - Stacked at the right, 340 px wide (410, 230, 170 tall), 12 px apart, 24 px from the edge.
//  - addWidget's x and y count from the desktop's available area (the screen less the panels'
//    struts), so the stack starts 24 px below it, whatever the top bar's height.
//  - A widget that would not fit above the bottom panel (the dock's strut, Classic's taskbar) is
//    left out; so is one this image does not have (knownWidgetTypes).
//  - A desktop that already has any of the three is left alone, so a second run changes nothing.
//  - The twenty-one cards go under the thirteen ones or, where they would reach the bottom panel,
//    in a column to their left; a desktop with either keeps what it has, and nothing is moved.
// Usage: node tools/tests/test-widgets.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const RT = path.join(__dirname, "../../desktop/shell/runtime");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
const ALL = ["org.aevora.today", "org.aevora.sysmon", "org.aevora.askecho"];
function widget(type) {
    const cfg = {};
    const g = (w) => (cfg[(w.currentConfigGroup || []).join("/")] ||= {});
    return { type, currentConfigGroup: [], get configKeys() { return Object.keys(g(this)); },
        readConfig(k, d) { const c = g(this); return k in c ? c[k] : d; },
        writeConfig(k, v) { g(this)[k] = v; }, reloadConfig() {} };
}
function panel(location, height, types) {
    return { location, height, list: (types || []).map(widget),
        widgets(t) { return this.list.filter((w) => !t || w.type === t); },
        addWidget(t) { const w = widget(t); this.list.push(w); return w; } };
}
// A desktop containment: addWidget(type, x, y, width, height) is recorded as [type, x, y, w, h].
function desktop(screen, types) {
    return { screen, list: (types || []).map(existing), placed: [],
        widgets(t) { return this.list.filter((w) => !t || w.type === t); },
        addWidget(t, x, y, w, h) { this.list.push({ type: t }); this.placed.push([t, x, y, w, h]); return widget(t); } };
}
// A widget already on a desktop records any property the script sets on it (it must not move it).
const moved = [];
function existing(t) {
    return new Proxy({ type: t }, { set(o, k, v) { moved.push([t, k]); o[k] = v; return true; } });
}
// desks: { activity id: [desktops] }; the current activity is "work".
function context(desks, geometry, known, extra) {
    return Object.assign({
        currentActivity: () => "work",
        desktopsForActivity: (id) => desks[id] || [],
        screenGeometry: (s) => geometry[s],
        knownWidgetTypes: known || ALL.concat(["org.kde.plasma.digitalclock"]),
        gridUnit: 18, print() {}, desktopById: () => null,
    }, extra || {});
}
function runLayout(file, desks, geometry, known) {
    const made = [];
    function Panel() { const p = panel(undefined, undefined); made.push(p); return p; }
    const src = fs.readFileSync(path.join(RT, file), "utf8");
    vm.runInNewContext(src, context(desks, geometry, known, { Panel, panels: () => made.slice() }));
    return made;
}
const FULL_HD = [{ x: 0, y: 0, width: 1920, height: 1080 }, { x: 1920, y: 0, width: 1280, height: 1024 }];
const stack = (x, ys) => ALL.map((t, i) => [t, x, ys[i], 340, [410, 230, 170][i]]);

// --- New desktops: Signature (top bar 40 px; the dock's strut 94 px) ------------------------------
let main = desktop(0), second = desktop(1), other = desktop(0);
runLayout("layouts/signature.js", { work: [second, main], play: [other] }, FULL_HD);
check("signature: three widgets stacked at the right of the main desktop, from its available area",
      main.placed, stack(1920 - 340 - 24, [24, 24 + 410 + 12, 24 + 410 + 12 + 230 + 12]));
check("signature: the second screen's desktop is left alone", second.placed, []);
check("signature: another activity's desktop is left alone", other.placed, []);

// A 1366x768 laptop: below the top bar, 768 - 40 - 94 = 634 px; only Today fits with its margins.
main = desktop(0);
runLayout("layouts/signature.js", { work: [main] }, [{ x: 0, y: 0, width: 1366, height: 768 }]);
check("signature 1366x768: widgets that would reach the dock's strut are left out",
      main.placed, [["org.aevora.today", 1366 - 340 - 24, 24, 340, 410]]);

// --- New desktops: Classic (Eleven; a 48 px taskbar at the bottom, no top bar) --------------------
main = desktop(0);
runLayout("layouts/classic.js", { work: [main] }, FULL_HD);
check("classic: three widgets stacked at the right of the main desktop",
      main.placed, stack(1556, [24, 446, 688]));

// Widgets this image does not have are skipped and the rest close up.
main = desktop(0);
runLayout("layouts/classic.js", { work: [main] }, FULL_HD, ["org.aevora.today", "org.aevora.askecho"]);
check("classic: a widget missing from knownWidgetTypes is skipped",
      main.placed, [["org.aevora.today", 1556, 24, 340, 410], ["org.aevora.askecho", 1556, 446, 340, 170]]);

// --- Existing desktops: the one-time update ---------------------------------------------------
const upd = fs.readFileSync(path.join(RT, "plasma-updates/aevora-2026-12-widgets.js"), "utf8");
const signaturePanels = [panel("top", 40, ["org.kde.plasma.digitalclock"]),
                         panel("bottom", 130, ["org.aevora.dock"]), panel("bottom", 94, ["org.aevora.dockstrut"])];
function runUpdate(desks) {
    const out = [];
    vm.runInNewContext(upd, context(desks, FULL_HD, null, { panels: () => signaturePanels.slice(),
                                                             print: (s) => out.push(s) }));
    return out;
}
const kept = desktop(0, ["org.aevora.sysmon", "org.kde.plasma.notes"]);
check("update: a desktop that has one of the widgets is left alone",
      [runUpdate({ work: [kept] }), kept.placed], [["aevora-widgets: 0"], []]);
const fresh = desktop(0, ["org.kde.plasma.notes"]);
check("update: an existing desktop without them gets all three",
      [runUpdate({ work: [fresh] }), fresh.placed],
      [["aevora-widgets: 3"], stack(1556, [24, 446, 688])]);
check("update: a second run changes nothing",
      [runUpdate({ work: [fresh] }), fresh.placed.length, fresh.widgets().length],
      [["aevora-widgets: 0"], 3, 4]);

// --- Release twenty-one: Weather and Battery and Devices --------------------------------------
const NEW = ["org.aevora.weather", "org.aevora.power-widget"];
const KNOWN = ALL.concat(NEW, ["org.kde.plasma.digitalclock"]);
// 1920x1080 leaves no room under the three: a column to their left, 352 px further in.
const column = (x, ys) => [["org.aevora.weather", x, ys[0], 340, 190], ["org.aevora.power-widget", x, ys[1], 340, 150]];
main = desktop(0);
runLayout("layouts/signature.js", { work: [main] }, FULL_HD, KNOWN);
check("signature: weather and battery in a column left of the three, from the top",
      main.placed, stack(1556, [24, 446, 688]).concat(column(1204, [24, 226])));
main = desktop(0);
runLayout("layouts/classic.js", { work: [main] }, FULL_HD, KNOWN);
check("classic: weather and battery in a column left of the three, from the top",
      main.placed, stack(1556, [24, 446, 688]).concat(column(1204, [24, 226])));
// A taller screen: they fit under the three.
main = desktop(0);
runLayout("layouts/classic.js", { work: [main] }, [{ x: 0, y: 0, width: 2560, height: 1440 }], KNOWN);
check("classic 2560x1440: weather and battery under the three",
      main.placed, stack(2196, [24, 446, 688]).concat(column(2196, [870, 1072])));
main = desktop(0, ["org.aevora.today", "org.aevora.weather"]);
runLayout("layouts/signature.js", { work: [main] }, FULL_HD, KNOWN);
check("signature: a desktop with a card of each set is left alone", main.placed, []);

const upd21 = fs.readFileSync(path.join(RT, "plasma-updates/aevora-2026-12-weather-power.js"), "utf8");
function runUpdate21(desks) {
    const out = [];
    vm.runInNewContext(upd21, context(desks, FULL_HD, KNOWN, { panels: () => signaturePanels.slice(),
                                                               print: (s) => out.push(s) }));
    return out;
}
moved.length = 0;
const r13 = desktop(0, ALL.concat(["org.kde.plasma.notes"]));
check("weather-power update: a desktop with the three gets weather and battery beside them",
      [runUpdate21({ work: [r13] }), r13.placed], [["aevora-weather-power: 2"], column(1204, [24, 226])]);
check("weather-power update: a second run adds nothing",
      [runUpdate21({ work: [r13] }), r13.placed.length, r13.widgets("org.aevora.weather").length, r13.widgets().length],
      [["aevora-weather-power: 0"], 2, 1, 6]);
check("weather-power update: nothing already on the desktop is moved", moved, []);
const hasWeather = desktop(0, ALL.concat(["org.aevora.weather"])), hasPower = desktop(0, ["org.aevora.power-widget"]);
check("weather-power update: a desktop with either card keeps what it has",
      [runUpdate21({ work: [hasWeather] }), hasWeather.placed, runUpdate21({ work: [hasPower] }), hasPower.placed],
      [["aevora-weather-power: 0"], [], ["aevora-weather-power: 0"], []]);
const bare = desktop(0, ["org.kde.plasma.notes"]);
check("weather-power update: Today, System and Ask ECHO a person removed are not put back",
      [runUpdate21({ work: [bare] }), bare.placed], [["aevora-weather-power: 2"], column(1204, [24, 226])]);
const oldUpd = runUpdate({ work: [desktop(0, ["org.kde.plasma.notes"])] });
check("the Release thirteen update still adds only its three", oldUpd, ["aevora-widgets: 3"]);

console.log(`widgets: ${fail ? fail + " failed" : "all passed"}`);
process.exit(fail ? 1 : 0);
