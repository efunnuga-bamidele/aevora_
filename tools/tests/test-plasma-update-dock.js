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
// A panel as Plasma's scripting API shows it: widgets in AppletOrder, config per widget.
function makePanel(props, widgets) {
    const panel = Object.assign({ location: "bottom", floating: true, lengthMode: "fit", height: 65 }, props);
    panel.order = [];
    function widget(type, cfg) {
        const w = { id: nextId++, type, cfg: Object.assign({}, cfg || {}), currentConfigGroup: null, reloaded: false,
            readConfig(k, d) { return k in this.cfg ? this.cfg[k] : d; },
            writeConfig(k, v) { this.cfg[k] = v; },
            reloadConfig() { this.reloaded = true; },
            remove() { panel.order = panel.order.filter((x) => x !== this); } };
        Object.defineProperty(w, "index", {
            get() { return panel.order.indexOf(this); },
            set(i) {   // as Widget::setIndex (plasma-workspace 6.8): take it out, insert at i clamped to [0, n - 1]
                panel.order = panel.order.filter((x) => x !== this);
                panel.order.splice(Math.min(Math.max(0, i), panel.order.length - 1), 0, this);
            } });
        panel.order.push(w);
        return w;
    }
    panel.addWidget = (type) => widget(type);
    panel.widgets = (type) => panel.order.filter((w) => !type || w.type === type);
    widgets.forEach(([type, cfg]) => widget(type, cfg));
    return panel;
}
function run(panels, to) {
    const printed = [];
    const ctx = { panels: () => panels, gridUnit: 18, print: (s) => printed.push(s) };
    vm.runInNewContext((to ? `var AEVORA_DOCK_TO = "${to}";\n` : "") + src, ctx);
    return printed.join("\n");
}
const types = (p) => p.widgets().map((w) => w.type);
const PINS = ["preferred://filemanager", "applications:org.kde.konsole.desktop", "applications:org.aevora.echo.desktop"];
const signatureDock = () => makePanel({}, [["org.kde.plasma.icontasks", { launchers: PINS.slice(), iconSpacing: 2 }],
    ["org.kde.plasma.marginsseparator"], ["org.kde.plasma.trash"]]);

const dock = signatureDock();
const out = run([dock]);
check("Signature dock: icontasks, separator and trash become the Aevora Dock", types(dock), ["org.aevora.dock"]);
check("pins are carried over in order", dock.widgets("org.aevora.dock")[0].cfg.launchers, PINS);
check("the dock reloads its config", dock.widgets("org.aevora.dock")[0].reloaded, true);
check("panel is as tall as the magnified icons", dock.height, 130);
check("the script reports what it changed", out, "aevora-dock: aevora 1");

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
run([twice]); const again = run([twice]);
check("running it again changes nothing", [types(twice), again], [["org.aevora.dock"], "aevora-dock: aevora 0"]);

const back = signatureDock();
run([back]);
back.widgets("org.aevora.dock")[0].cfg.launchers = PINS.concat(["applications:org.kde.kate.desktop"]);
const outBack = run([back], "classic");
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

console.log(`dock update: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
