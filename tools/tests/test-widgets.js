// The Aevora desktop widgets (Today, System, Ask ECHO; Release thirteen) are placed on the main
// screen's desktop by layouts/signature.js and layouts/classic.js (new desktops) and by the
// one-time plasma-updates/aevora-2026-12-widgets.js (desktops that already exist). Runs each
// against stand-in panels and desktops (node, no Plasma).
//  - Stacked at the right, 340 px wide (410, 230, 170 tall), 12 px apart, 24 px from the edge.
//  - addWidget's x and y count from the desktop's available area (the screen less the panels'
//    struts), so the stack starts 24 px below it, whatever the top bar's height.
//  - A widget that would not fit above the bottom panel (the dock's strut, Classic's taskbar) is
//    left out; so is one this image does not have (knownWidgetTypes).
//  - A desktop that already has any of the three is left alone, so a second run changes nothing.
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
    return { screen, list: (types || []).map((t) => ({ type: t })), placed: [],
        widgets(t) { return this.list.filter((w) => !t || w.type === t); },
        addWidget(t, x, y, w, h) { this.list.push({ type: t }); this.placed.push([t, x, y, w, h]); return widget(t); } };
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

console.log(`widgets: ${fail ? fail + " failed" : "all passed"}`);
process.exit(fail ? 1 : 0);
