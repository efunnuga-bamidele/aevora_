// Runs layouts/signature.js against stand-in panels (node, no Plasma), as `aevora-layout
// signature` does: the old panels are still there while the script builds the new ones. R7-4
// (Dele, 6 Dec): the new dock keeps the person's own pins (removals and order) and the new top
// bar clock keeps its settings (12-hour time); only a desktop without them gets Aevora's.
// Usage: node tools/tests/test-signature-layout.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/layouts/signature.js"), "utf8");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
// A widget as Plasma's scripting API shows it: config per group (currentConfigGroup), configKeys
// of the current group, readConfig with a default for a missing key.
function widget(type, groups) {
    const cfg = JSON.parse(JSON.stringify(groups || {}));
    const g = (w) => (cfg[(w.currentConfigGroup || []).join("/")] ||= {});
    return { type, cfg, currentConfigGroup: [],
        get configKeys() { return Object.keys(g(this)); },
        readConfig(k, d) { const c = g(this); return k in c ? c[k] : d; },
        writeConfig(k, v) { g(this)[k] = v; },
        reloadConfig() {} };
}
function makePanel(location, widgets) {
    return { location, isNew: false, list: widgets,
        widgets(type) { return this.list.filter((w) => !type || w.type === type); },
        addWidget(type) { const w = widget(type); this.list.push(w); return w; } };
}
// Runs the script; returns the new panels it built and the context (for AEVORA_LAUNCHERS).
function run(old) {
    const all = old.slice();
    function Panel() { const p = makePanel(undefined, []); p.isNew = true; all.push(p); return p; }
    const ctx = { Panel, panels: () => all.slice(), desktopById: () => null, gridUnit: 18, print() {},
        desktopsForActivity: () => [], currentActivity: () => "a" };  // desktops: test-widgets.js
    vm.runInNewContext(src, ctx);
    const made = all.filter((p) => p.isNew);
    const dockPanel = made.find((p) => p.location === "bottom" && p.widgets("org.aevora.dock").length > 0);
    const dock = dockPanel.widgets("org.aevora.dock")[0];
    const clock = made.find((p) => p.location === "top").widgets("org.kde.plasma.digitalclock")[0];
    const strut = made.find((p) => p.widgets("org.aevora.dockstrut").length > 0);
    return { ctx, pins: dock.cfg.General.launchers, clock: clock.cfg.Appearance, dockPanel, strut, made };
}

const fresh = run([]);
check("a new desktop: the Signature pins", fresh.pins, fresh.ctx.AEVORA_LAUNCHERS);
// R8-3: windows go below the dock's tall panel; a thin panel with the Aevora Dock Space keeps them
// clear of the resting dock (94 px, magnify.js strutThickness; test-dock-magnify checks the number).
check("the dock's panel lets windows go below it", [fresh.dockPanel.height, fresh.dockPanel.hiding], [130, "windowsgobelow"]);
check("a thin left-aligned bottom panel holding only the Aevora Dock Space reserves 94 px",
    fresh.strut && [fresh.strut.location, fresh.strut.height, fresh.strut.hiding, fresh.strut.floating, fresh.strut.lengthMode,
        fresh.strut.alignment, fresh.strut.widgets().map((w) => w.type)],
    ["bottom", 94, "none", false, "fit", "left", ["org.aevora.dockstrut"]]);
check("two bottom panels in all: the dock and its strut", fresh.made.filter((p) => p.location === "bottom").length, 2);
check("a new desktop: Aevora's clock (Inter 7 Regular, date beside the time)",
    [fresh.clock.fontFamily, fresh.clock.fontSize, fresh.clock.fontStyleName, fresh.clock.fontWeight,
     fresh.clock.dateDisplayFormat],
    ["Inter", 7, "Regular", 400, "BesideTime"]);
// R7-10: Plasma 6.8.3's top bar clock showed 12-hour time on an en_GB session; Aevora's is always
// 24-hour (Digital Clock's use24hFormat: 0 12-hour, 1 region default, 2 24-hour).
check("a new desktop: the top bar clock is 24-hour (use24hFormat=2)", fresh.clock.use24hFormat, 2);

// Dele's desktop: ECHO and System Monitor removed, Konsole moved first; 12-hour clock.
const MINE = ["applications:org.kde.konsole.desktop", "preferred://filemanager", "preferred://browser",
              "applications:systemsettings.desktop"];
const mine = () => [
    makePanel("top", [widget("org.aevora.home"), widget("org.kde.plasma.digitalclock",
        { Appearance: { use24hFormat: "0", fontFamily: "Inter", fontSize: "10", showSeconds: "Always" } })]),
    makePanel("bottom", [widget("org.aevora.dock", { General: { launchers: MINE } })])];
const again = run(mine());
check("layout run again: the dock keeps the person's pins, removals and order included", again.pins, MINE);
check("layout run again: the clock keeps 12-hour time and the person's other clock settings",
    [again.clock.use24hFormat, again.clock.showSeconds], ["0", "Always"]);
check("layout run again: Aevora's clock settings the person never changed are still set",
    [again.clock.dateFormat, again.clock.autoFontAndSize], ["custom", false]);

const empty = run([makePanel("bottom", [widget("org.aevora.dock", { General: { launchers: [] } })])]);
check("a dock emptied on purpose stays empty", empty.pins, []);

const icontasks = run([makePanel("bottom", [widget("org.kde.plasma.icontasks", { General: { launchers: "a.desktop,b.desktop" } })])]);
check("an Icons-only Task Manager dock (before Release five) hands over its pins", icontasks.pins, ["a.desktop", "b.desktop"]);

const developer = run([makePanel("top", [widget("org.kde.plasma.icontasks", { General: { launchers: ["x.desktop"] } })])]);
check("a top panel's task manager (Developer layout) is not the dock: Signature pins", developer.pins, developer.ctx.AEVORA_LAUNCHERS);
console.log(`signature-layout: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
