// Runs plasma-updates/aevora-2026-12-dock-strut.js against stand-in panels (node, no Plasma):
// R8-3, the Aevora Dock's panel lets windows go below it and a thin panel holding the Aevora Dock
// Space (94 px, magnify.js strutThickness) keeps them clear of the resting dock. Once per user;
// only Signature docks holding the Aevora Dock; one strut panel, however often it runs.
// Usage: node tools/tests/test-plasma-update-dock-strut.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/plasma-updates/aevora-2026-12-dock-strut.js"), "utf8");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
// A panel as Plasma's scripting API shows it. props.failAdd: addWidget of that type returns an
// error, as Containment::addWidget does when no applet could be created.
function makePanel(props, widgets) {
    const panel = Object.assign({ location: "bottom", floating: true, lengthMode: "fit", height: 130, hiding: "none", screen: 0 }, props);
    panel.list = widgets.map((type) => ({ type }));
    panel.addWidget = (type) => { if (type === panel.failAdd) return new Error(`Could not create the ${type} widget!`); const w = { type }; panel.list.push(w); return w; };
    panel.widgets = (type) => panel.list.filter((w) => !type || w.type === type);
    return panel;
}
const KNOWN = ["org.aevora.dock", "org.aevora.dockstrut", "org.kde.plasma.icontasks"];
// `desktop` is the array of panels: the script's `new Panel` adds to it, panel.remove() takes out.
function run(desktop, known, failAdd) {
    const printed = [];
    desktop.forEach((p) => { p.remove = () => { desktop.splice(desktop.indexOf(p), 1); }; });
    function Panel() {
        const p = makePanel({ isNew: true, height: 0, alignment: "center", floating: false, screen: -1, failAdd }, []);
        p.remove = () => { desktop.splice(desktop.indexOf(p), 1); };
        desktop.push(p);
        return p;
    }
    const ctx = { panels: () => desktop.slice(), Panel, print: (s) => printed.push(s), knownWidgetTypes: known || KNOWN };
    vm.runInNewContext(src, ctx);
    return printed.join("\n");
}
const snapshot = (p) => JSON.stringify([p.location, p.height, p.hiding, p.floating, p.widgets().map((w) => w.type)]);

// A Signature desktop on release seven: the top bar and the Aevora Dock, no strut yet.
const top = makePanel({ location: "top", floating: true, height: 40 }, ["org.aevora.home", "org.kde.plasma.digitalclock"]);
const dock = makePanel({ screen: 1 }, ["org.aevora.dock"]);
const desktop = [top, dock];
const out = run(desktop);
check("the dock's panel lets windows go below it", [dock.height, dock.hiding], [130, "windowsgobelow"]);
const strut = desktop.find((p) => p.isNew);
check("a thin left-aligned bottom panel holding only the Aevora Dock Space reserves 94 px, on the dock's screen",
    strut && [strut.location, strut.height, strut.hiding, strut.floating, strut.lengthMode, strut.alignment, strut.screen, strut.widgets().map((w) => w.type)],
    ["bottom", 94, "none", false, "fit", "left", 1, ["org.aevora.dockstrut"]]);
check("the top bar is left alone", snapshot(top), JSON.stringify(["top", 40, "none", true, ["org.aevora.home", "org.kde.plasma.digitalclock"]]));
check("reported", out, "aevora-dock-strut: 1");

const again = run(desktop);
check("running it again adds no second strut panel", [desktop.length, again], [3, "aevora-dock-strut: 1"]);

// Desktops without the Aevora Dock: Classic's taskbar (not floating), Developer's top task
// manager, a full-width bottom panel, or a Signature dock already switched to classic.
const classicBar = makePanel({ floating: false, lengthMode: "fill", height: 48 }, ["org.kde.plasma.icontasks"]);
const devTop = makePanel({ location: "top" }, ["org.kde.plasma.icontasks"]);
const filled = makePanel({ lengthMode: "fill" }, ["org.aevora.dock"]);
const classicDock = makePanel({ height: 65 }, ["org.kde.plasma.icontasks", "org.kde.plasma.marginsseparator", "org.kde.plasma.trash"]);
const others = [classicBar, devTop, filled, classicDock];
const before = others.map(snapshot);
const outOthers = run(others);
check("other layouts and a classic dock are left alone, no strut panel", [others.map(snapshot), others.length, outOthers], [before, 4, "aevora-dock-strut: 0"]);

// Nothing changes unless the Aevora Dock Space is installed and was really added.
const noPlugin = [makePanel({}, ["org.aevora.dock"])];
const outNoPlugin = run(noPlugin, KNOWN.filter((t) => t !== "org.aevora.dockstrut"));
check("Aevora Dock Space not installed: the dock's panel keeps windows above it, no strut panel",
    [noPlugin[0].hiding, noPlugin.length, outNoPlugin], ["none", 1, "aevora-dock-strut: 0"]);
const failed = [makePanel({}, ["org.aevora.dock"])];
const outFailed = run(failed, KNOWN, "org.aevora.dockstrut");
check("the Aevora Dock Space could not be added: its panel is removed again, the dock's panel unchanged",
    [failed[0].hiding, failed.length, outFailed], ["none", 1, "aevora-dock-strut: 0"]);

console.log(`dock strut update: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
