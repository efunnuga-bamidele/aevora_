// Runs layouts/classic.js (the Classic layout and the Aevora Eleven look's taskbar) against
// stand-in panels (node, no Plasma) and checks the Windows 11-like essentials: one full-width
// bottom bar about 48 px tall, a centred group of Start (Aevora Start), Search and the pinned apps
// between two spacers, and the status area, clock and show-desktop at the right.
// Usage: node tools/tests/test-classic-layout.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/layouts/classic.js"), "utf8");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
function widget(type) {
    const cfg = {};
    const g = (w) => (cfg[(w.currentConfigGroup || []).join("/")] ||= {});
    return { type, cfg, currentConfigGroup: [],
        readConfig(k, d) { const c = g(this); return k in c ? c[k] : d; },
        writeConfig(k, v) { g(this)[k] = v; }, reloadConfig() {} };
}
const made = [];
function Panel() { const p = { list: [], addWidget(t) { const w = widget(t); this.list.push(w); return w; },
    widgets(t) { return this.list.filter((w) => !t || w.type === t); } }; made.push(p); return p; }
// Desktops (the Aevora desktop widgets) are covered by test-widgets.js.
vm.runInNewContext(src, { Panel, panels: () => made.slice(), desktopById: () => null, gridUnit: 18, print() {},
    desktopsForActivity: () => [], currentActivity: () => "a" });

check("one panel", made.length, 1);
const bar = made[0];
check("bottom, full width, not floating, always shown",
    [bar.location, bar.lengthMode, bar.floating, bar.hiding], ["bottom", "fill", false, "none"]);
check("48 px tall at an 18 px grid unit", bar.height, 48);
check("centred group (R21: the Downloads and Documents stacks after the apps), then status at the right", bar.list.map((w) => w.type), [
    "org.kde.plasma.panelspacer", "org.aevora.start", "org.kde.milou", "org.kde.plasma.icontasks",
    "org.aevora.stack", "org.aevora.stack",
    "org.kde.plasma.panelspacer", "org.kde.plasma.systemtray", "org.kde.plasma.digitalclock"]);
check("R21: the stacks' folders are Downloads then Documents",
    bar.list.filter((w) => w.type === "org.aevora.stack").map((w) => w.cfg && w.cfg.General && w.cfg.General.folder),
    ["xdg:DOWNLOAD", "xdg:DOCUMENTS"]);
const start = bar.list.find((w) => w.type === "org.aevora.start");
check("Start: Aevora Start, not Kickoff", [!!start, bar.list.some((w) => w.type === "org.kde.plasma.kickoff")], [true, false]);
check("Start: the Aevora mark", start && start.cfg.General.icon, "aevora-launcher-symbolic");
const tasks = bar.list.find((w) => w.type === "org.kde.plasma.icontasks").cfg.General;
check("pinned apps: Files, Browser, Terminal, Store, Task Manager, Settings", tasks.launchers, [
    "preferred://filemanager", "preferred://browser", "applications:org.kde.konsole.desktop",
    "applications:io.github.kolunmi.Bazaar.desktop", "applications:org.kde.plasma-systemmonitor.desktop",
    "applications:systemsettings.desktop"]);
check("one row of task icons", tasks.maxStripes, 1);
check("clock: time over the short date",
    bar.list.find((w) => w.type === "org.kde.plasma.digitalclock").cfg.Appearance.dateDisplayFormat, "BelowTime");
const clock = bar.list.find((w) => w.type === "org.kde.plasma.digitalclock").cfg.Appearance;
check("clock: UK dd/MM/yyyy date, 24-hour", [clock.dateFormat, clock.customDateFormat, clock.use24hFormat],
    ["custom", "dd/MM/yyyy", 2]);
check("no show-desktop widget", bar.list.some((w) => w.type === "org.kde.plasma.showdesktop"), false);
check("task icons: least spacing, so the largest icons", tasks.iconSpacing, 0);
console.log(`classic layout: ${fail ? fail + " failed" : "all passed"}`);
process.exit(fail ? 1 : 0);
