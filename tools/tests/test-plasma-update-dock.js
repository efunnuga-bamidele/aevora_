// Runs plasma-updates/aevora-2026-12-dock.js against stand-in panels (node, no Plasma): the
// Signature dock's Icons-only Task Manager becomes the Aevora Dock with the same pins, and
// `aevora-dock classic` (the same script with AEVORA_DOCK_TO = "classic") brings it back.
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/plasma-updates/aevora-2026-12-dock.js"), "utf8");
let fail = 0, nextId = 100;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
// A panel as Plasma's scripting API shows it: widgets in AppletOrder, config per widget. A widget
// keeps the config it had when it was removed (removedCfg). props.failAdd: addWidget of that type
// returns an error, as Containment::addWidget does when no applet could be created.
function makePanel(props, widgets) {
    const panel = Object.assign({ location: "bottom", floating: true, lengthMode: "fit", height: 65, hiding: "none" }, props);
    panel.order = [];
    function widget(type, cfg) {
        const w = { id: nextId++, type, cfg: Object.assign({}, cfg || {}), currentConfigGroup: null, reloaded: false,
            readConfig(k, d) { return k in this.cfg ? this.cfg[k] : d; },
            writeConfig(k, v) { this.cfg[k] = v; },
            reloadConfig() { this.reloaded = true; },
            remove() { this.removedCfg = Object.assign({}, this.cfg); panel.order = panel.order.filter((x) => x !== this); } };
        Object.defineProperty(w, "index", {
            get() { return panel.order.indexOf(this); },
            set(i) {   // as Widget::setIndex (plasma-workspace 6.8): take it out, insert at i clamped to [0, n - 1]
                panel.order = panel.order.filter((x) => x !== this);
                panel.order.splice(Math.min(Math.max(0, i), panel.order.length - 1), 0, this);
            } });
        panel.order.push(w);
        return w;
    }
    panel.addWidget = (type) => (type === panel.failAdd ? new Error(`Could not create the ${type} widget!`) : widget(type));
    panel.widgets = (type) => panel.order.filter((w) => !type || w.type === type);
    widgets.forEach(([type, cfg]) => widget(type, cfg));
    return panel;
}
// Plasma's knownWidgetTypes: every installed widget (the Aevora Dock and Plasma's own by default).
const KNOWN = ["org.aevora.dock", "org.aevora.dockstrut", "org.kde.plasma.icontasks", "org.kde.plasma.marginsseparator", "org.kde.plasma.trash"];
// `panels` is the desktop: the script's `new Panel` adds to it and panel.remove() takes out of it
// (R8-3: the strut panel), so pass the same array across runs to keep what a run made.
function run(panels, to, known, failAdd) {   // failAdd: a widget type no new panel can add
    const printed = [];
    const removable = (p) => { p.remove = () => { panels.splice(panels.indexOf(p), 1); }; return p; };
    panels.forEach(removable);
    function Panel() { const p = removable(makePanel({ isNew: true, height: 0, hiding: "none", alignment: "center", failAdd }, [])); panels.push(p); return p; }
    const ctx = { panels: () => panels.slice(), Panel, gridUnit: 18, print: (s) => printed.push(s), knownWidgetTypes: known || KNOWN };
    vm.runInNewContext((to ? `var AEVORA_DOCK_TO = "${to}";\n` : "") + src, ctx);
    return printed.join("\n");
}
const types = (p) => p.widgets().map((w) => w.type);
const PINS = ["preferred://filemanager", "applications:org.kde.konsole.desktop", "applications:org.aevora.echo.desktop"];
const signatureDock = () => makePanel({}, [["org.kde.plasma.icontasks", { launchers: PINS.slice(), iconSpacing: 2 }],
    ["org.kde.plasma.marginsseparator"], ["org.kde.plasma.trash"]]);

const dock = signatureDock();
const desktop = [dock];
const out = run(desktop);
check("Signature dock: icontasks, separator and trash become the Aevora Dock", types(dock), ["org.aevora.dock"]);
check("pins are carried over in order", dock.widgets("org.aevora.dock")[0].cfg.launchers, PINS);
check("the dock reloads its config", dock.widgets("org.aevora.dock")[0].reloaded, true);
check("panel is as tall as the magnified icons", dock.height, 130);
check("the script reports what it changed", out, "aevora-dock: aevora 1");
// R8-3: windows go below the dock's tall panel; a thin panel with the Aevora Dock Space keeps them
// clear of the resting dock (94 px, magnify.js strutThickness; test-dock-magnify checks the number).
check("the dock's panel lets windows go below it", dock.hiding, "windowsgobelow");
const strut = desktop.find((p) => p !== dock);
check("a thin left-aligned panel holding the Aevora Dock Space reserves the resting dock's room",
    strut && [strut.location, strut.height, strut.floating, strut.alignment, strut.hiding, strut.lengthMode, types(strut)],
    ["bottom", 94, false, "left", "none", "fit", ["org.aevora.dockstrut"]]);

const busy = makePanel({}, [["org.kde.plasma.kickoff"], ["org.kde.plasma.icontasks", { launchers: "a.desktop,b.desktop" }],
    ["org.kde.plasma.marginsseparator"], ["org.kde.plasma.trash"], ["org.kde.plasma.digitalclock"]]);
run([busy]);
check("other widgets keep their places; the dock takes icontasks' place", types(busy),
    ["org.kde.plasma.kickoff", "org.aevora.dock", "org.kde.plasma.digitalclock"]);
check("comma-separated launchers string is handled", busy.widgets("org.aevora.dock")[0].cfg.launchers, ["a.desktop", "b.desktop"]);

const classicBar = makePanel({ floating: false, lengthMode: "fill", height: 48 }, [["org.kde.plasma.icontasks", { launchers: PINS.slice() }]]);
const top = makePanel({ location: "top" }, [["org.kde.plasma.icontasks", { launchers: PINS.slice() }]]);
const left = makePanel({ location: "left", floating: false }, [["org.kde.plasma.icontasks", {}]]);
const filled = makePanel({ lengthMode: "fill" }, [["org.kde.plasma.icontasks", {}]]);
run([classicBar, top, left, filled]);
check("Classic taskbar (not floating), top and side panels and a full-width bottom panel are left alone",
    [classicBar, top, left, filled].map((p) => types(p).join() + "@" + p.height),
    ["org.kde.plasma.icontasks@48", "org.kde.plasma.icontasks@65", "org.kde.plasma.icontasks@65", "org.kde.plasma.icontasks@65"]);

const twice = signatureDock();
const twiceDesktop = [twice];
run(twiceDesktop); const again = run(twiceDesktop);
check("running it again changes nothing (one strut panel, not two)", [types(twice), again, twiceDesktop.length],
    [["org.aevora.dock"], "aevora-dock: aevora 0", 2]);

const back = signatureDock();
const backDesktop = [back];
run(backDesktop);
const dockBefore = back.widgets("org.aevora.dock")[0];
back.widgets("org.aevora.dock")[0].cfg.launchers = PINS.concat(["applications:org.kde.kate.desktop"]);
const outBack = run(backDesktop, "classic");
check("classic: the strut panel goes and windows stop above the dock's panel again", [backDesktop.length, back.hiding], [1, "none"]);
check("classic: the Aevora Dock becomes icontasks, separator and trash again", types(back),
    ["org.kde.plasma.icontasks", "org.kde.plasma.marginsseparator", "org.kde.plasma.trash"]);
check("classic: pins (including ones added since) are carried back", back.widgets("org.kde.plasma.icontasks")[0].cfg.launchers,
    PINS.concat(["applications:org.kde.kate.desktop"]));
check("classic: icontasks gets the Signature layout's settings and height",
    [back.widgets("org.kde.plasma.icontasks")[0].cfg.iconSpacing, back.widgets("org.kde.plasma.icontasks")[0].cfg.maxStripes, back.height],
    [2, 1, Math.round(18 * 3.6)]);
check("classic: reported", outBack, "aevora-dock: classic 1");
const withTrash = makePanel({}, [["org.aevora.dock", { launchers: [] }], ["org.kde.plasma.trash"]]);
run([withTrash], "classic");
check("classic: no second trash where one is already there", types(withTrash), ["org.kde.plasma.icontasks", "org.kde.plasma.trash"]);
const noDock = signatureDock();
check("classic on a dock that is already classic changes nothing", [run([noDock], "classic"), types(noDock)],
    ["aevora-dock: classic 0", ["org.kde.plasma.icontasks", "org.kde.plasma.marginsseparator", "org.kde.plasma.trash"]]);

check("classic: the Aevora Dock is told to give the panel its background back before it goes",
    back.order.length === 3 && dockBefore.removedCfg && dockBefore.removedCfg.releasePanel, true);

// Only when the dock to switch to is installed and was really added.
const snapshot = (p) => JSON.stringify([types(p), p.height, p.widgets().map((w) => w.cfg)]);
const noPlugin = signatureDock(), noPluginBefore = snapshot(noPlugin);
const outNoPlugin = run([noPlugin], undefined, KNOWN.filter((t) => t !== "org.aevora.dock"));
check("Aevora Dock not installed: panel unchanged", snapshot(noPlugin), noPluginBefore);
check("Aevora Dock not installed: reported", outNoPlugin, "aevora-dock: aevora unavailable");
const noStrutDesktop = [signatureDock()];
run(noStrutDesktop, undefined, KNOWN.filter((t) => t !== "org.aevora.dockstrut"));
check("Aevora Dock Space not installed: the dock still moves over, no strut panel, windows stop above the panel",
    [types(noStrutDesktop[0]), noStrutDesktop.length, noStrutDesktop[0].hiding], [["org.aevora.dock"], 1, "none"]);
const strutFailed = [signatureDock()];
run(strutFailed, undefined, KNOWN, "org.aevora.dockstrut");
check("the Aevora Dock Space could not be added: its panel is removed again, windows stop above the dock's panel",
    [strutFailed.length, strutFailed[0].hiding], [1, "none"]);
const withPlugin = signatureDock();
run([withPlugin], undefined, KNOWN);
check("Aevora Dock installed: migrated", [types(withPlugin), withPlugin.widgets("org.aevora.dock")[0].cfg.launchers], [["org.aevora.dock"], PINS]);
const noTasks = signatureDock();
run([noTasks]);
const noTasksBefore = snapshot(noTasks);
const outNoTasks = run([noTasks], "classic", KNOWN.filter((t) => t !== "org.kde.plasma.icontasks"));
check("classic, Icons-only Task Manager not installed: panel unchanged", [snapshot(noTasks), outNoTasks],
    [noTasksBefore, "aevora-dock: classic unavailable"]);
const failed = makePanel({ failAdd: "org.aevora.dock" }, [["org.kde.plasma.icontasks", { launchers: PINS.slice() }],
    ["org.kde.plasma.marginsseparator"], ["org.kde.plasma.trash"]]);
const failedBefore = snapshot(failed);
const outFailed = run([failed]);
check("the dock could not be added: old dock, separator and trash stay", [snapshot(failed), outFailed], [failedBefore, "aevora-dock: aevora 0"]);

console.log(`dock update: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
