// The Server edition's desktop (node, no Plasma): layouts/signature.js and layouts/classic.js run
// with and without NOVRIN_EDITION = "server" (build.sh puts it before Server's copies), and the
// Server-only one-time plasma-updates/novrin-2027-01-server-desktop.js against a Normal desktop, and
// R44-34's novrin-2027-02-server-control.js (Novrin Server Control on the Server dock).
//  - Normal (no NOVRIN_EDITION): exactly what the layout makes without the edition code, compared
//    with a snapshot of the base layouts when NOVRIN_SNAPSHOT_DIR names one (G3), else unchecked.
//  - Server: no Ask ECHO, no ECHO pin, only Plasma's CPU and Memory monitors on the desktop, no
//    Novrin Stack, Weather or Storage applet in the panels (nor stacks in the dock), the launcher,
//    tray and clock still there, and the tray still marked with the six-icon cap.
// Usage: node tools/tests/test-server-desktop.js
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
    return { type, cfg, currentConfigGroup: [], removed: false,
        get configKeys() { return Object.keys(g(this)); },
        readConfig(k, d) { const c = g(this); return k in c ? c[k] : d; },
        writeConfig(k, v) { g(this)[k] = v; }, reloadConfig() {},
        remove() { this.removed = true; } };
}
function container(extra, types) {
    return Object.assign({ list: (types || []).map((t) => (typeof t === "string" ? widget(t) : t)), placed: [],
        widgets(t) { return this.list.filter((w) => !w.removed && (!t || w.type === t)); },
        addWidget(t, x, y, w, h) { const n = widget(t); this.list.push(n); if (x !== undefined) this.placed.push([t, x, y, w, h]); return n; } },
        extra);
}
const SYSMON = ["org.kde.plasma.systemmonitor.cpu", "org.kde.plasma.systemmonitor.memory"];
const KNOWN = ["org.novrin.today", "org.novrin.sysmon", "org.novrin.askecho", "org.novrin.weather",
               "org.novrin.power-widget"].concat(SYSMON);
const PANEL_EXTRAS = ["org.novrin.stack", "org.novrin.weather", "org.novrin.storage"];
const GEOMETRY = [{ x: 0, y: 0, width: 1920, height: 1080 }];
function ctx(desks, made, extra) {
    return Object.assign({ currentActivity: () => "work", desktopsForActivity: () => desks, desktops: () => desks,
        screenGeometry: (s) => GEOMETRY[s], knownWidgetTypes: KNOWN, gridUnit: 18, print() {}, desktopById: () => null,
        Panel: function () { const p = container({}); made.push(p); return p; }, panels: () => made.slice() }, extra || {});
}
// What a layout makes: every panel's widgets with their config, and the desktop's placed widgets.
function runLayout(file, edition) {
    const src = (edition ? `var NOVRIN_EDITION = ${JSON.stringify(edition)};\n` : "") +
        fs.readFileSync(path.join(RT, "layouts", file), "utf8");
    const made = [], desk = container({ screen: 0 });
    vm.runInNewContext(src, ctx([desk], made));
    return { panels: made.map((p) => ({ location: p.location, height: p.height,
        widgets: p.list.map((w) => ({ type: w.type, cfg: w.cfg })) })), desktop: desk.placed };
}
const json = (o) => JSON.stringify(o);
const CONTROL = "applications:org.novrin.server-control.desktop";
// A layout's NOVRIN_LAUNCHERS as Normal's layout sees it (the list itself, not what the dock got).
function layoutLaunchers(file) {
    const c = ctx([container({ screen: 0 })], []);
    vm.runInNewContext(fs.readFileSync(path.join(RT, "layouts", file), "utf8"), c);
    return JSON.parse(JSON.stringify(c.NOVRIN_LAUNCHERS));
}
for (const file of ["signature.js", "classic.js"]) {
    const normal = runLayout(file);
    const snapDir = process.env.NOVRIN_SNAPSHOT_DIR;
    if (snapDir) {
        const snap = fs.readFileSync(path.join(snapDir, file + ".json"), "utf8");
        check(`${file} Normal: the same as the base layout's snapshot`, json(normal) === snap.trim(), true);
    }
    if (process.env.NOVRIN_SNAPSHOT_WRITE) fs.writeFileSync(path.join(process.env.NOVRIN_SNAPSHOT_WRITE, file + ".json"), json(normal) + "\n");
    check(`${file} Normal: the Novrin cards on the desktop`, normal.desktop.some((p) => p[0] === "org.novrin.today"), true);
    const server = runLayout(file, "server");
    const s = json(server);
    check(`${file} Server: no Ask ECHO anywhere`, s.includes("org.novrin.askecho"), false);
    check(`${file} Server: no ECHO pin`, s.includes("org.novrin.echo.desktop"), false);
    check(`${file} Server: only the CPU and Memory monitors on the desktop, at the right`, server.desktop,
          [[SYSMON[0], 1920 - 340 - 24, 24, 340, 230], [SYSMON[1], 1920 - 340 - 24, 24 + 230 + 12, 340, 230]]);
    const tray = server.panels.flatMap((p) => p.widgets).find((w) => w.type === "org.kde.plasma.systemtray");
    check(`${file} Server: the tray is still marked with the six-icon cap`, tray && tray.cfg.General.novrinAppIconLimit, 6);
    const types = server.panels.flatMap((p) => p.widgets.map((w) => w.type));
    check(`${file} Server: no Novrin Stack, Weather or Storage applet in the panels`,
          types.filter((t) => PANEL_EXTRAS.includes(t)), []);
    check(`${file} Server: no stacks in the dock`, server.panels.flatMap((p) => p.widgets)
          .filter((w) => w.type === "org.novrin.dock").map((w) => w.cfg.General.stacks), file === "signature.js" ? [[]] : []);
    check(`${file} Server: the launcher, the tray and the clock are still in the panels`,
          [types.some((t) => t === "org.novrin.home" || t === "org.novrin.start"),
           types.includes("org.kde.plasma.systemtray"), types.includes("org.kde.plasma.digitalclock")], [true, true, true]);
    // Normal's panels less the ECHO pin, the stack applets and the dock's stacks.
    const lessExtras = (panels) => json(panels.map((p) => Object.assign({}, p, { widgets: p.widgets
        .filter((w) => !PANEL_EXTRAS.includes(w.type))
        .map((w) => (w.type === "org.novrin.dock" ? { type: w.type, cfg: { General: Object.assign({}, w.cfg.General, { stacks: [] }) } } : w)) })))
        .split(',"applications:org.novrin.echo.desktop"').join("").split(',"' + CONTROL + '"').join("");
    check(`${file} Server: the panels are Normal's, less the ECHO pin and the stacks, plus Server Control`,
          lessExtras(server.panels), lessExtras(normal.panels));
    // R44-34: a new Server dock pins Novrin Server Control right after the browser; Normal's is unchanged.
    const dockType = file === "signature.js" ? "org.novrin.dock" : "org.kde.plasma.icontasks";
    const pinsOf = (made) => made.panels.flatMap((p) => p.widgets).find((w) => w.type === dockType).cfg.General.launchers;
    const launchers = layoutLaunchers(file);
    check(`${file} Normal: the dock pins NOVRIN_LAUNCHERS, unchanged, and not Server Control`,
          [pinsOf(normal), pinsOf(normal).includes(CONTROL)], [launchers, false]);
    const want = launchers.filter((p) => p !== "applications:org.novrin.echo.desktop");
    want.splice(want.indexOf("preferred://browser") + 1, 0, CONTROL);
    check(`${file} Server: the dock pins Server Control right after the browser, once`, pinsOf(server), want);
}
// Signature on a desktop that already has a dock with ECHO pinned (novrin-layout signature in Server).
{
    const made = [container({ location: "bottom" }, [widget("org.novrin.dock",
        { General: { launchers: ["preferred://browser", "applications:org.novrin.echo.desktop"] } })])];
    const src = 'var NOVRIN_EDITION = "server";\n' + fs.readFileSync(path.join(RT, "layouts/signature.js"), "utf8");
    vm.runInNewContext(src, ctx([], made));
    const dock = made.slice(1).flatMap((p) => p.list).find((w) => w.type === "org.novrin.dock");
    check("signature Server, run again: the person's pins less ECHO", dock.cfg.General.launchers, ["preferred://browser"]);
}

// --- The one-time update: a Normal desktop moved to Server -----------------------------------------
const update = fs.readFileSync(path.join(RT, "plasma-updates/novrin-2027-01-server-desktop.js"), "utf8");
function normalDesktop(extraDesk) {
    const dock = widget("org.novrin.dock", { General: { launchers: ["preferred://browser", "applications:org.novrin.echo.desktop"],
                                                        stacks: ["xdg:DOWNLOAD"] } });
    const start = widget("org.novrin.start", { General: { favorites: "org.kde.dolphin.desktop,org.novrin.echo.desktop" } });
    const tasks = widget("org.kde.plasma.icontasks", { General: { launchers: "applications:org.novrin.echo.desktop" } });
    const tray = widget("org.kde.plasma.systemtray", { General: { novrinAppIconLimit: 6 } });
    const top = container({ location: "top" }, ["org.novrin.home", tray, "org.novrin.askecho"]);
    const bottom = container({ location: "bottom" }, [dock, start, tasks, "org.novrin.stack", "org.novrin.weather",
        "org.kde.plasma.digitalclock"]);
    const desk = container({ screen: 0 }, ["org.novrin.today", "org.novrin.sysmon", "org.novrin.askecho",
        "org.novrin.weather", "org.novrin.power-widget", "org.kde.plasma.notes"].concat(extraDesk || []));
    const other = container({ screen: 1 }, ["org.novrin.weather"]);
    return { panels: [top, bottom], desks: [desk, other], desk, other, dock, start, tasks, tray, top, bottom };
}
function runUpdate(d) {
    const out = [];
    vm.runInNewContext(update, ctx(d.desks, d.panels, { print: (s) => out.push(s), desktopsForActivity: () => d.desks }));
    return out;
}
{
    const d = normalDesktop();
    const out = runUpdate(d);
    const types = (c) => c.widgets().map((w) => w.type);
    check("update: Ask ECHO leaves the top bar; Home and the tray stay", types(d.top), ["org.novrin.home", "org.kde.plasma.systemtray"]);
    check("update: ECHO leaves the dock's pins; its stacks go", [d.dock.cfg.General.launchers, d.dock.cfg.General.stacks],
          [["preferred://browser"], []]);
    check("update: the Stack and Weather applets leave the panels; the launcher, dock, tray and clock stay",
          [types(d.top), types(d.bottom)], [["org.novrin.home", "org.kde.plasma.systemtray"],
          ["org.novrin.dock", "org.novrin.start", "org.kde.plasma.icontasks", "org.kde.plasma.digitalclock"]]);
    check("update: ECHO leaves a task manager's pins and Start's favourites",
          [d.tasks.cfg.General.launchers, d.start.cfg.General.favorites], [[], ["org.kde.dolphin.desktop"]]);
    check("update: the tray keeps its six-icon cap", d.tray.cfg.General.novrinAppIconLimit, 6);
    check("update: the main desktop has the person's notes and the CPU and Memory monitors only",
          types(d.desk), ["org.kde.plasma.notes"].concat(SYSMON));
    check("update: the monitors sit at the right, where the cards were", d.desk.placed,
          [[SYSMON[0], 1920 - 340 - 24, 24, 340, 230], [SYSMON[1], 1920 - 340 - 24, 24 + 230 + 12, 340, 230]]);
    check("update: another screen's cards go too, with nothing added there", [types(d.other), d.other.placed], [[], []]);
    check("update: says what it did", out, ['novrin-server-desktop: {"askecho":2,"pins":3,"cards":5,"added":2,"panel":3}']);
    runUpdate(d);
    check("update run again: nothing more is added", d.desk.widgets().map((w) => w.type), ["org.kde.plasma.notes"].concat(SYSMON));
}
{
    // A docked laptop: the only desktop of the activity was saved on screen 1. The layouts then use the
    // first desktop; so does the update, or the cards would go and nothing would replace them.
    const d = normalDesktop();
    d.desks = [d.other];
    d.other.widgets().forEach((w) => w.remove());
    ["org.novrin.today", "org.novrin.weather"].forEach((t) => d.other.addWidget(t));
    runUpdate(d);
    check("update: with no desktop on screen 0, the first desktop gets the CPU and Memory monitors",
          d.other.widgets().map((w) => w.type), SYSMON);
}
{
    const d = normalDesktop([SYSMON[1]]);
    runUpdate(d);
    check("update: a desktop that already has a monitor keeps it and gets no other",
          [d.desk.widgets().map((w) => w.type), d.desk.placed], [["org.kde.plasma.notes", SYSMON[1]], []]);
}

// --- The one-time update R44-34: Novrin Server Control pinned on a dock made before it ----------
const control = fs.readFileSync(path.join(RT, "plasma-updates/novrin-2027-02-server-control.js"), "utf8");
// installed: whether applicationExists finds the launcher (Server has it; Normal does not).
function runControl(panelList, installed) {
    const out = [], asked = [];
    vm.runInNewContext(control, ctx([], panelList, { print: (s) => out.push(s),
        applicationExists: (id) => { asked.push(id); return installed; } }));
    return { out, asked };
}
function dockDesktop(type, launchers) {
    const dock = widget(type, { General: { launchers } });
    return { dock, panels: [container({ location: "bottom" }, [dock])] };
}
{
    const d = dockDesktop("org.novrin.dock", ["preferred://filemanager", "preferred://browser", "applications:org.kde.konsole.desktop"]);
    const r = runControl(d.panels, true);
    check("control update: Server Control goes right after the browser in the Novrin Dock", d.dock.cfg.General.launchers,
          ["preferred://filemanager", "preferred://browser", CONTROL, "applications:org.kde.konsole.desktop"]);
    check("control update: asks for the launcher by its entry name and says what it did",
          [r.asked, r.out], [["org.novrin.server-control.desktop"], ['novrin-server-control: {"added":1}']]);
    const again = runControl(d.panels, true);
    check("control update run again: still one Server Control, in the same place",
          [d.dock.cfg.General.launchers, again.out], [["preferred://filemanager", "preferred://browser", CONTROL,
          "applications:org.kde.konsole.desktop"], ['novrin-server-control: {"added":0}']]);
}
{
    const d = dockDesktop("org.novrin.dock", ["preferred://filemanager", "preferred://browser"]);
    const r = runControl(d.panels, false);
    check("control update on Normal (no launcher installed): the dock is unchanged",
          [d.dock.cfg.General.launchers, r.out], [["preferred://filemanager", "preferred://browser"], ['novrin-server-control: {"added":0}']]);
}
{
    const d = dockDesktop("org.novrin.dock", ["applications:org.kde.konsole.desktop", "preferred://filemanager"]);
    runControl(d.panels, true);
    check("control update: with no browser pinned, Server Control goes at the end", d.dock.cfg.General.launchers,
          ["applications:org.kde.konsole.desktop", "preferred://filemanager", CONTROL]);
}
{
    const d = dockDesktop("org.novrin.dock", ["preferred://browser", "applications:org.novrin.server-control.desktop", "preferred://filemanager"]);
    runControl(d.panels, true);
    check("control update: a dock that already has it is left as it is", d.dock.cfg.General.launchers,
          ["preferred://browser", CONTROL, "preferred://filemanager"]);
}
{
    // The Classic taskbar: Plasma's task manager in a bottom panel, its pins one comma-separated string;
    // a top panel's task manager (Developer layout) is not the dock and gets nothing.
    const top = widget("org.kde.plasma.icontasks", { General: { launchers: "preferred://browser" } });
    const d = dockDesktop("org.kde.plasma.icontasks", "preferred://filemanager,preferred://browser,applications:systemsettings.desktop");
    runControl([container({ location: "top" }, [top])].concat(d.panels), true);
    check("control update: the Classic taskbar gets it after the browser; a top panel's task manager does not",
          [d.dock.cfg.General.launchers, top.cfg.General.launchers],
          [["preferred://filemanager", "preferred://browser", CONTROL, "applications:systemsettings.desktop"], "preferred://browser"]);
}
console.log(`server-desktop: ${fail ? fail + " failed" : "all passed"}`);
process.exit(fail ? 1 : 0);
