// The battery is always in the tray with its charge shown as a number (Dele, 7 Dec), on new
// desktops (layouts/signature.js, layouts/classic.js) and on existing ones (the one-time
// plasma-updates/aevora-2026-12-battery.js). Runs each against stand-in panels and tray
// containments (node, no Plasma).
// Usage: node tools/tests/test-tray-battery.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const RT = path.join(__dirname, "../../desktop/shell/runtime");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
function widget(type, groups) {
    const cfg = JSON.parse(JSON.stringify(groups || {}));
    const g = (w) => (cfg[(w.currentConfigGroup || []).join("/")] ||= {});
    return { type, cfg, currentConfigGroup: [],
        readConfig(k, d) { const c = g(this); return k in c ? c[k] : d; },
        writeConfig(k, v) { g(this)[k] = v; }, reloadConfig() {} };
}
// A tray's inner containment: widgets(type) and addWidget, config like a widget.
function inner(groups, widgets) {
    const c = widget("org.kde.plasma.private.systemtray", groups);
    c.list = widgets || [];
    c.widgets = (t) => c.list.filter((w) => !t || w.type === t);
    c.addWidget = (t) => { const w = widget(t); c.list.push(w); return w; };
    return c;
}
function runLayout(file) {
    const made = [], inners = [];
    function Panel() {
        const p = { list: [], addWidget(t) {
            const w = widget(t);
            if (t === "org.kde.plasma.systemtray") { inners.push(inner()); w.cfg[""] = { SystrayContainmentId: inners.length }; }
            this.list.push(w); return w; },
            widgets(t) { return this.list.filter((w) => !t || w.type === t); } };
        made.push(p); return p;
    }
    const src = fs.readFileSync(path.join(RT, file), "utf8");
    vm.runInNewContext(src, { Panel, panels: () => made.slice(), desktopById: (id) => inners[id - 1] || null,
                              gridUnit: 18, print() {}, screenGeometry: () => ({ width: 1920, height: 1080 }),
                              desktopsForActivity: () => [], currentActivity: () => "a" });  // desktops: test-widgets.js
    return inners;
}
const pct = (c) => { const b = c.widgets("org.kde.plasma.battery")[0]; return b ? b.cfg.General.showPercentage : undefined; };
for (const file of ["layouts/signature.js", "layouts/classic.js"]) {
    const inners = runLayout(file);
    check(`${file}: one tray`, inners.length, 1);
    check(`${file}: battery always shown`, inners[0].cfg.General.shownItems.includes("org.kde.plasma.battery"), true);
    check(`${file}: battery shows its percentage`, pct(inners[0]), true);
    check(`${file}: one battery widget`, inners[0].widgets("org.kde.plasma.battery").length, 1);
}
// Existing desktops: a tray that hid the battery, and one that already has a battery widget.
const upd = fs.readFileSync(path.join(RT, "plasma-updates/aevora-2026-12-battery.js"), "utf8");
const hidIt = inner({ General: { shownItems: ["org.kde.plasma.volume"], hiddenItems: ["org.kde.plasma.battery", "org.kde.plasma.clipboard"] } });
const hasOne = inner({ General: {} }, [widget("org.kde.plasma.battery", { General: { showPercentage: false } })]);
const trays = [hidIt, hasOne];
const panel = (n) => ({ widgets: (t) => t === "org.kde.plasma.systemtray" ? [widget(t, { "": { SystrayContainmentId: n } })] : [] });
vm.runInNewContext(upd, { panels: () => [panel(1), panel(2)], desktopById: (id) => trays[id - 1] });
check("update: battery moved from hidden to shown", [hidIt.cfg.General.shownItems, hidIt.cfg.General.hiddenItems],
      [["org.kde.plasma.volume", "org.kde.plasma.battery"], ["org.kde.plasma.clipboard"]]);
check("update: percentage on for a new battery widget", pct(hidIt), true);
check("update: the existing battery widget is reused and shows its percentage",
      [hasOne.widgets("org.kde.plasma.battery").length, pct(hasOne)], [1, true]);
// Aevora Storage in the tray: shown on new desktops; on existing ones added to the tray's
// enabled extras (when it lists them) and shown.
for (const file of ["layouts/signature.js", "layouts/classic.js"]) {
    check(`${file}: Aevora Storage shown in the tray`, runLayout(file)[0].cfg.General.shownItems.includes("org.aevora.storage"), true);
}
const st = fs.readFileSync(path.join(RT, "plasma-updates/aevora-2026-12-storage.js"), "utf8");
const listed = inner({ General: { extraItems: ["org.kde.plasma.battery"], shownItems: ["org.kde.plasma.volume"], hiddenItems: ["org.aevora.storage"] } });
const defaults = inner({ General: {} });
const st2 = [listed, defaults];
vm.runInNewContext(st, { panels: () => [panel(1), panel(2)], desktopById: (id) => st2[id - 1] });
check("storage update: added to the listed extras, shown, not hidden",
      [listed.cfg.General.extraItems, listed.cfg.General.shownItems, listed.cfg.General.hiddenItems],
      [["org.kde.plasma.battery", "org.aevora.storage"], ["org.kde.plasma.volume", "org.aevora.storage"], []]);
check("storage update: a tray on defaults keeps them (no extras list written)", defaults.cfg.General.extraItems, undefined);
vm.runInNewContext(st, { panels: () => [panel(1)], desktopById: () => listed });
check("storage update: running twice adds nothing twice", listed.cfg.General.shownItems.filter((x) => x === "org.aevora.storage").length, 1);
console.log(`tray battery: ${fail ? fail + " failed" : "all passed"}`);
process.exit(fail ? 1 : 0);
