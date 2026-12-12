// Runs plasma-updates/aevora-2026-12-stacks.js against stand-in panels (node, no Plasma), R21:
// Downloads and Documents stacks join the Aevora Dock before its trash (the dock's "stacks"
// setting; the dock draws them after the apps and before the trash). Once per user, but running it
// again adds nothing; only the Signature dock; a person's own stacks are kept.
// Usage: node tools/tests/test-plasma-update-stacks.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const RT = path.join(__dirname, "../../desktop/shell/runtime");
const src = fs.readFileSync(path.join(RT, "plasma-updates/aevora-2026-12-stacks.js"), "utf8");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
function widget(type, general) {
    const cfg = { General: Object.assign({}, general || {}) };
    return { type, cfg, currentConfigGroup: [],
        readConfig(k, d) { const g = cfg[this.currentConfigGroup.join("/")] || {}; return k in g ? g[k] : d; },
        writeConfig(k, v) { (cfg[this.currentConfigGroup.join("/")] ||= {})[k] = v; },
        reloadConfig() {} };
}
function makePanel(props, widgets) {
    return Object.assign({ location: "bottom", floating: true, lengthMode: "fit", list: widgets,
        widgets(type) { return this.list.filter((w) => !type || w.type === type); } }, props);
}
function run(desktop) {
    const printed = [];
    vm.runInNewContext(src, { panels: () => desktop.slice(), print: (s) => printed.push(s) });
    return printed.join("\n");
}
const STACKS = ["xdg:DOWNLOAD", "xdg:DOCUMENTS"];
const PINS = ["preferred://filemanager", "applications:org.kde.konsole.desktop"];

// A Signature desktop from before R21: the top bar and the Aevora Dock, pins and the trash.
const dock = widget("org.aevora.dock", { launchers: PINS, showTrash: true });
const desktop = [makePanel({ location: "top" }, [widget("org.kde.plasma.digitalclock")]), makePanel({}, [dock])];
const out = run(desktop);
check("the dock gets the Downloads and Documents stacks, in that order", dock.cfg.General.stacks, STACKS);
check("the stacks go before the trash: the trash stays at the end, the pins are untouched",
    [dock.cfg.General.showTrash, dock.cfg.General.launchers], [true, PINS]);
check("reported", out, "aevora-stacks: 1");

// The dock draws the stacks after the apps and before the trash.
const qml = fs.readFileSync(path.join(RT, "plasmoids/org.aevora.dock/contents/ui/main.qml"), "utf8");
check("the dock places its stacks after the apps and puts the trash after the stacks",
    [qml.includes("readonly property int trashIndex: taskCount + stackCount"),
     qml.includes("dock.geo.items[dock.taskCount + index]"), qml.includes("dock.geo.items[dock.trashIndex]"),
     qml.indexOf("model: root.stacks") < qml.indexOf("id: trash\n")],
    [true, true, true, true]);

const again = run(desktop);
check("running it again inserts nothing twice", [dock.cfg.General.stacks, again], [STACKS, "aevora-stacks: 0"]);

// A dock that already has a stack (a config file holds a comma-separated string) gets the other.
const mine = widget("org.aevora.dock", { stacks: "/home/a/Projects,xdg:DOCUMENTS" });
run([makePanel({}, [mine])]);
check("a person's own stacks are kept; only the missing one is added",
    mine.cfg.General.stacks, ["/home/a/Projects", "xdg:DOCUMENTS", "xdg:DOWNLOAD"]);

// Other layouts: Classic's taskbar (full width, not floating), a top panel, the classic dock.
const classic = widget("org.aevora.dock");
const icontasks = widget("org.kde.plasma.icontasks");
const outOthers = run([makePanel({ lengthMode: "fill", floating: false }, [classic]),
    makePanel({ location: "top" }, [widget("org.aevora.dock")]), makePanel({}, [icontasks, widget("org.kde.plasma.trash")])]);
check("other panels are left alone", [classic.cfg.General.stacks, icontasks.cfg.General.stacks, outOthers],
    [undefined, undefined, "aevora-stacks: 0"]);

// Installed: build.sh copies every plasma-updates/*.js; the stack widget is installed beside the dock.
const build = fs.readFileSync(path.join(__dirname, "../../desktop/image/build_files/build.sh"), "utf8");
check("build.sh installs Aevora Stack", /^install_plasmoid org\.aevora\.stack$/m.test(build), true);

console.log(`stacks update: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
