// Runs lib/aevora/dock-apply.js after magnify.js (as `aevora-dock apply` sends them) against
// stand-in panels (node, no Plasma): R8-4, the Aevora Dock's settings size its panels. The dock's
// panel is thickness() tall for the icon size and zoom chosen (no zoom when magnification is
// off); auto-hide hides the panel and takes the strut panel away; otherwise windows go below the
// panel and a strut panel of strutThickness() keeps them clear of the resting dock.
// Usage: node tools/tests/test-dock-apply.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const RT = path.join(__dirname, "../../desktop/shell/runtime");
const magnify = fs.readFileSync(path.join(RT, "plasmoids/org.aevora.dock/contents/code/magnify.js"), "utf8").replace(/^\.pragma library$/m, "");
const apply = fs.readFileSync(path.join(RT, "lib/aevora/dock-apply.js"), "utf8");
const M = {};
vm.runInNewContext(magnify, M);
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
// A panel as Plasma's scripting API shows it; a widget's readConfig answers from cfg (values as
// a config file holds them: strings, when given so).
function makePanel(props, widgets) {
    const panel = Object.assign({ location: "bottom", floating: true, lengthMode: "fit", height: 130, hiding: "none", screen: 0 }, props);
    panel.list = widgets.map(([type, cfg]) => ({ type, cfg: cfg || {}, currentConfigGroup: null, readConfig(k, d) { return k in this.cfg ? this.cfg[k] : d; } }));
    panel.addWidget = (type) => { if (type === panel.failAdd) return new Error(`Could not create the ${type} widget!`); const w = { type, cfg: {} }; panel.list.push(w); return w; };
    panel.widgets = (type) => panel.list.filter((w) => !type || w.type === type);
    return panel;
}
const KNOWN = ["org.aevora.dock", "org.aevora.dockstrut", "org.kde.plasma.icontasks"];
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
    vm.runInNewContext(magnify + "\n" + apply, ctx);
    return printed.join("\n");
}
const strutOf = (desktop) => desktop.find((p) => p.widgets("org.aevora.dockstrut").length > 0);
const o = (iconSize, maxScale) => M.options({ iconSize, maxScale });

// Defaults: as the layout builds it (130 px panel, 94 px strut, windows go below).
const dock = makePanel({ height: 65, screen: 1 }, [["org.aevora.dock", {}]]);
const desktop = [dock];
const out = run(desktop);
check("defaults: the dock's panel is thickness() tall and lets windows go below it", [dock.height, dock.hiding], [130, "windowsgobelow"]);
let strut = strutOf(desktop);
check("defaults: a strut panel of strutThickness() on the dock's screen", strut && [strut.height, strut.location, strut.floating, strut.alignment, strut.screen, strut.hiding], [94, "bottom", false, "left", 1, "none"]);
check("reported", out, "aevora-dock: apply 1");

// Smaller icons, more zoom; values as a config file holds them.
dock.widgets("org.aevora.dock")[0].cfg = { iconSize: "48", maxScale: "2", magnification: "true", autoHide: "false" };
run(desktop);
check("48 px icons at 2x: panel and strut follow", [dock.height, strutOf(desktop).height, desktop.length],
    [M.thickness(o(48, 2)), M.strutThickness(o(48, 2)), 2]);

// Magnification off: the panel is just the glass (and the strut the glass plus the gap).
dock.widgets("org.aevora.dock")[0].cfg = { iconSize: 64, maxScale: 1.75, magnification: false };
run(desktop);
check("magnification off: the panel still holds the whole glass", [dock.height, strutOf(desktop).height],
    [M.thickness(o(64, 1)), M.strutThickness(o(64, 1))]);
check("magnification off, as a config file string too", (() => { dock.widgets("org.aevora.dock")[0].cfg = { magnification: "false" }; run(desktop); return dock.height; })(), M.thickness(o(64, 1)));

// Auto-hide: the panel hides, the strut goes; off again: both back.
dock.widgets("org.aevora.dock")[0].cfg = { autoHide: true };
run(desktop);
check("auto-hide: the dock's panel hides itself and the strut panel goes", [dock.hiding, dock.height, desktop.length], ["autohide", 130, 1]);
dock.widgets("org.aevora.dock")[0].cfg = { autoHide: "false" };
run(desktop);
strut = strutOf(desktop);
check("auto-hide off: windows go below again and the strut panel is back", [dock.hiding, strut && strut.height], ["windowsgobelow", 94]);

// Left alone: a classic dock, other panels; and the dock keeps windows above it when there can
// be no strut (widget not installed, or not added).
const classic = makePanel({ height: 65 }, [["org.kde.plasma.icontasks", {}]]);
const top = makePanel({ location: "top", height: 40 }, [["org.aevora.home", {}]]);
const others = [classic, top];
const outOthers = run(others);
check("a classic dock and other panels are left alone", [classic.height, classic.hiding, top.height, others.length, outOthers], [65, "none", 40, 2, "aevora-dock: apply 0"]);
const noStrut = [makePanel({ height: 65 }, [["org.aevora.dock", {}]])];
run(noStrut, KNOWN.filter((t) => t !== "org.aevora.dockstrut"));
check("Aevora Dock Space not installed: panel sized, windows stay above it, no strut", [noStrut[0].height, noStrut[0].hiding, noStrut.length], [130, "none", 1]);
const notAdded = [makePanel({ height: 65 }, [["org.aevora.dock", {}]])];
run(notAdded, KNOWN, "org.aevora.dockstrut");
check("Aevora Dock Space could not be added: its panel is removed again, windows stay above the dock's", [notAdded[0].hiding, notAdded.length], ["none", 1]);

console.log(`dock apply: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
