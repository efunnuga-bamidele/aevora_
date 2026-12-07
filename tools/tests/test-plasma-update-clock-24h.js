// Runs plasma-updates/aevora-2026-12-clock-24h.js against stand-in panels (node, no Plasma):
// R7-10, the top bar clock went 12-hour on an en_GB session (appletsrc use24hFormat=0). The update
// sets 24-hour (2) on the clock in Aevora's top bar, only where it is 0 and the session's short
// time format is 24-hour. The session locale is stood in for by Date's toLocaleTimeString, which
// Plasma's script engine (QJSEngine) takes from the session's time locale (LC_TIME).
// Usage: node tools/tests/test-plasma-update-clock-24h.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/plasma-updates/aevora-2026-12-clock-24h.js"), "utf8");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
// A widget as Plasma's scripting API shows it: config per group (currentConfigGroup), readConfig
// with a default for a missing key.
function widget(type, groups) {
    const cfg = JSON.parse(JSON.stringify(groups || {}));
    const g = (w) => (cfg[(w.currentConfigGroup || []).join("/")] ||= {});
    return { type, cfg, currentConfigGroup: [],
        readConfig(k, d) { const c = g(this); return k in c ? c[k] : d; },
        writeConfig(k, v) { g(this)[k] = v; },
        reloadConfig() {} };
}
function makePanel(location, widgets) {
    return { location, list: widgets, widgets(type) { return this.list.filter((w) => !type || w.type === type); } };
}
const clock = (use24) => widget("org.kde.plasma.digitalclock",
    { Appearance: use24 === undefined ? { fontFamily: "Inter" } : { use24hFormat: use24, fontFamily: "Inter" } });
const topBar = (c) => makePanel("top", [widget("org.aevora.home"), widget("org.aevora.workspaces"), c]);
// Runs the script with the session's short time format: "13:05" (en_GB) or "1:05 PM" (en_US).
function run(panels, shortTime) {
    const printed = [];
    class SessionDate extends Date { toLocaleTimeString() { return shortTime; } }
    vm.runInNewContext(src, { panels: () => panels.slice(), print: (s) => printed.push(s), Date: SessionDate });
    return printed.join("\n");
}
const use24 = (c) => c.cfg.Appearance.use24hFormat;

// Dele's Chuwi: en_GB, the top bar clock at 0 (12-hour).
const chuwi = clock("0");
const outChuwi = run([topBar(chuwi)], "13:05");
check("en_GB, top bar clock at 0: set to 24-hour", [use24(chuwi), outChuwi], [2, "aevora-clock-24h: 1"]);
check("the clock's other settings are kept", chuwi.cfg.Appearance.fontFamily, "Inter");
const asNumber = clock(0);
run([topBar(asNumber)], "13:05");
check("0 read back as a number (a typed config entry) is changed too", use24(asNumber), 2);

// A 12-hour session keeps its 12-hour clock.
const us = clock("0");
const outUs = run([topBar(us)], "1:05 PM");
check("en_US (1:05 PM), clock at 0: left alone", [use24(us), outUs], ["0", "aevora-clock-24h: 0"]);

// Settings other than 0 are the person's own or Plasma's default: left alone.
const regional = clock("1"), forced = clock("2"), unset = clock(undefined);
const outOthers = run([topBar(regional), topBar(forced), topBar(unset)], "13:05");
check("clock at 1 (region default), 2 (24-hour) or unset: left alone",
    [use24(regional), use24(forced), "use24hFormat" in unset.cfg.Appearance, outOthers], ["1", "2", false, "aevora-clock-24h: 0"]);

// Only Aevora's top bar: not a clock in a bottom panel, nor a top panel without Aevora Home
// (Developer layout).
const bottomClock = clock("0"), devClock = clock("0");
const outElsewhere = run([makePanel("bottom", [widget("org.kde.plasma.icontasks"), bottomClock]),
    makePanel("top", [widget("org.kde.plasma.kickoff"), devClock])], "13:05");
check("clocks outside Aevora's top bar: left alone", [use24(bottomClock), use24(devClock), outElsewhere],
    ["0", "0", "aevora-clock-24h: 0"]);

console.log(`clock 24h update: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
