// Runs plasma-updates/novrin-2027-01-rename.js against stand-in panels (node, no Plasma): every
// widget named before the rename (org.aevora.*) becomes its org.novrin.* twin at the same place
// with the same settings, and dock pins, Start favourites and tray items that name an old
// launcher or widget name the new one. A twin that is not installed leaves the old widget alone.
// Usage: node tools/tests/test-plasma-update-rename.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/plasma-updates/novrin-2027-01-rename.js"), "utf8");
let fail = 0, nextId = 100;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
// readConfig as plasmashell's scripting API answers it (measured with evaluateScript on a tray
// whose General group has shownItems): readConfig(key, null) gives undefined even where the key is
// there, readConfig(key, []) gives the stored list, and a missing key gives the default given. Asked
// with no default at all, the stored value (or undefined) comes back.
function readLikePlasma(group, k, d, argc) {
    const g = group || {};
    if (argc >= 2 && (d === null || d === undefined)) return undefined;
    return k in g ? g[k] : d;
}
// makePanel from test-plasma-update-dock.js, with a widget's settings kept per config group as
// Plasma's scripting API shows them (currentConfigGroup, configKeys, configGroups). cfg is keyed by
// the group path joined with "/"; a plain object given for a widget is its "General" group.
function makePanel(props, widgets) {
    const panel = Object.assign({ location: "bottom", floating: true, lengthMode: "fit", height: 65, hiding: "none" }, props);
    panel.order = [];
    function widget(type, cfg) {
        const groups = cfg && cfg.groups ? JSON.parse(JSON.stringify(cfg.groups)) : { General: Object.assign({}, cfg || {}) };
        const w = { id: nextId++, type, cfg: groups, currentConfigGroup: [], reloaded: false,
            get g() { return this.currentConfigGroup.join("/"); },
            readConfig(k, d) { return readLikePlasma(this.cfg[this.g], k, d, arguments.length); },
            writeConfig(k, v) { (this.cfg[this.g] ||= {})[k] = v; },
            get configKeys() { return Object.keys(this.cfg[this.g] || {}); },
            get configGroups() {
                const pre = this.g ? this.g + "/" : "";
                return [...new Set(Object.keys(this.cfg).filter((p) => p.startsWith(pre) && p !== this.g)
                    .map((p) => p.slice(pre.length).split("/")[0]))];
            },
            reloadConfig() { this.reloaded = true; },
            remove() { panel.order = panel.order.filter((x) => x !== this); } };
        Object.defineProperty(w, "index", {
            get() { return panel.order.indexOf(this); },
            set(i) {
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
const KNOWN = ["org.novrin.dock", "org.novrin.home", "org.novrin.storage", "org.novrin.shield", "org.novrin.start",
    "org.kde.plasma.systemtray", "org.kde.plasma.digitalclock"];
const APPS = ["org.novrin.echo.desktop", "org.novrin.files.desktop", "org.kde.konsole.desktop"];
function run(panels, desktops, known, byId) {
    const printed = [];
    vm.runInNewContext(src, { panels: () => panels.slice(), desktops: () => (desktops || []).slice(),
        desktopById: (id) => (byId || {})[id] || null,
        print: (s) => printed.push(s), knownWidgetTypes: known || KNOWN,
        applicationExists: (n) => APPS.indexOf(n) >= 0 });
    return printed.join("\n");
}
const types = (p) => p.widgets().map((w) => w.type);
const snapshot = (ps) => JSON.stringify(ps.map((p) => p.widgets().map((w) => [w.type, w.index, w.cfg])));
const OLD_PINS = ["preferred://filemanager", "applications:org.aevora.echo.desktop", "applications:org.kde.konsole.desktop",
    "applications:org.aevora.files.desktop", "applications:org.aevora.gone.desktop"];
const NEW_PINS = ["preferred://filemanager", "applications:org.novrin.echo.desktop", "applications:org.kde.konsole.desktop",
    "applications:org.novrin.files.desktop", "applications:org.aevora.gone.desktop"];
const MAGNIFY = { General: { launchers: OLD_PINS.slice(), magnification: 1.75, bounce: true },
    Appearance: { iconSize: 64 }, "Appearance/Extra": { glow: "soft" } };

// dock_swapped_keeps_config
const dock = makePanel({}, [["org.kde.plasma.kickoff"], ["org.aevora.dock", { groups: MAGNIFY }], ["org.kde.plasma.digitalclock"]]);
const out = run([dock]);
const nd = dock.widgets("org.novrin.dock")[0];
check("dock_swapped_keeps_config: org.aevora.dock becomes org.novrin.dock at the same index", types(dock),
    ["org.kde.plasma.kickoff", "org.novrin.dock", "org.kde.plasma.digitalclock"]);
check("dock_swapped_keeps_config: magnify settings and every config group carried over",
    nd && [nd.cfg.General.magnification, nd.cfg.General.bounce, nd.cfg.Appearance, nd.cfg["Appearance/Extra"]],
    [1.75, true, { iconSize: 64 }, { glow: "soft" }]);
check("dock_swapped_keeps_config: the new dock reloads its config", nd && nd.reloaded, true);
// pins_rewritten
check("pins_rewritten: old launcher pins name the new desktop files; a pin with no twin stays",
    nd && nd.cfg.General.launchers, NEW_PINS);
const start = makePanel({ location: "top" }, [["org.novrin.start", { favorites: OLD_PINS.join(",") }],
    ["org.kde.plasma.icontasks", { launchers: OLD_PINS.slice() }]]);
run([start]);
check("pins_rewritten: Start favourites (comma string) and a Plasma task manager's launchers",
    [start.widgets("org.novrin.start")[0].cfg.General.favorites, start.widgets("org.kde.plasma.icontasks")[0].cfg.General.launchers],
    [NEW_PINS, NEW_PINS]);
// The real layout: the panel's tray applet names its inner containment (SystrayContainmentId, in
// the applet's top config group); the item lists are that containment's [General], and the tray's
// widgets are its [Applets][N] children.
function makeContainment(id, groups) {
    return { id, type: "org.kde.plasma.private.systemtray", cfg: JSON.parse(JSON.stringify(groups)), currentConfigGroup: [],
        reloaded: false, widgets: () => [],
        get g() { return this.currentConfigGroup.join("/"); },
        readConfig(k, d) { return readLikePlasma(this.cfg[this.g], k, d, arguments.length); },
        writeConfig(k, v) { (this.cfg[this.g] ||= {})[k] = v; },
        get configGroups() {
            const pre = this.g ? this.g + "/" : "";
            return [...new Set(Object.keys(this.cfg).filter((p) => p.startsWith(pre) && p !== this.g)
                .map((p) => p.slice(pre.length).split("/")[0]))];
        },
        reloadConfig() { this.reloaded = true; } };
}
const inner = makeContainment(8, {
    General: { shownItems: ["org.kde.kdeconnect", "org.kde.plasma.volume", "org.aevora.storage", "org.aevora.shield"],
        extraItems: "org.aevora.storage,org.novrin.storage,org.aevora.shield,org.aevora.vpn",
        knownItems: ["org.novrin.shield", "org.kde.plasma.battery", "org.aevora.shield"] },
    "Applets/21": { plugin: "org.aevora.storage" }, "Applets/22": { plugin: "org.aevora.vpn" } });
const tray = makePanel({ location: "top" }, [["org.kde.plasma.systemtray", { groups: { "": { SystrayContainmentId: 8 }, General: {} } }]]);
run([tray], [], null, { 8: inner });
const t = inner.cfg;
check("tray_lists_rewritten: the inner containment's lists and applets name the new widgets (vpn has no twin here)",
    [t.General.shownItems, t["Applets/21"].plugin, t["Applets/22"].plugin],
    [["org.kde.kdeconnect", "org.kde.plasma.volume", "org.novrin.storage", "org.novrin.shield"], "org.novrin.storage", "org.aevora.vpn"]);
check("tray_lists_rewritten: a duplicate left by the rename keeps its first place",
    [t.General.extraItems, t.General.knownItems],
    [["org.novrin.storage", "org.novrin.shield", "org.aevora.vpn"], ["org.novrin.shield", "org.kde.plasma.battery"]]);
check("tray_lists_rewritten: the inner containment reloads its config", inner.reloaded, true);
const innerOnce = JSON.stringify(inner.cfg);
run([tray], [], null, { 8: inner });
check("tray_lists_rewritten: a second run changes nothing", JSON.stringify(inner.cfg), innerOnce);
const desk = makePanel({ location: "floating" }, [["org.aevora.home", { groups: { General: { city: "Lagos" } } }]]);
run([], [desk]);
check("widgets on the desktop are swapped too", [types(desk), desk.widgets()[0].cfg.General.city], [["org.novrin.home"], "Lagos"]);

// missing_twin_left_alone
const failed = makePanel({ failAdd: "org.novrin.dock" }, [["org.aevora.dock", { groups: MAGNIFY }], ["org.aevora.weather", { city: "Abuja" }]]);
const failedBefore = snapshot([failed]);
const outFailed = run([failed]);
check("missing_twin_left_alone: a twin that cannot be added or is not installed leaves the old widget as it was",
    snapshot([failed]), failedBefore);
check("missing_twin_left_alone: reported", /kept org\.aevora\.dock/.test(outFailed) && /kept org\.aevora\.weather/.test(outFailed), true);

// placeholder_untouched: on a real update a widget whose plasmoid is missing loads as a placeholder
// that reports type "" while its applet group still says plugin=org.aevora.dock (novrin-rename.py
// renames that before plasmashell starts). The script must not remove, duplicate or edit it.
const ph = makePanel({}, [["org.kde.plasma.kickoff"], ["", { groups: MAGNIFY }]]);
ph.widgets()[1].plugin = "org.aevora.dock";
const phBefore = snapshot([ph]);
const outPh = run([ph]);
check("placeholder_untouched: a placeholder (type \"\") is neither swapped, duplicated nor edited",
    [snapshot([ph]), ph.widgets().length, /swapped 0, pins and tray items rewritten in 0/.test(outPh)], [phBefore, 2, true]);

// idempotent_second_run
const twice = makePanel({}, [["org.aevora.dock", { groups: MAGNIFY }], ["org.aevora.storage"]]);
run([twice]);
const afterOne = snapshot([twice]);
const again = run([twice]);
check("idempotent_second_run: a second run changes nothing", snapshot([twice]), afterOne);
check("idempotent_second_run: reports nothing swapped", /swapped 0/.test(again), true);
check("the first run reports what it swapped", /swapped 1/.test(out), true);

// ---- plasma-updates/novrin-2027-01-rename-lists.js: the second pass over the tray lists and pins,
// for machines where the first script already ran (Plasma records it by file name) and threw at a
// Plasma 6.8 tray before it reached the dock.
const LISTS = path.join(__dirname, "../../desktop/shell/runtime/plasma-updates/novrin-2027-01-rename-lists.js");
const srcLists = fs.existsSync(LISTS) ? fs.readFileSync(LISTS, "utf8") : "throw new Error('novrin-2027-01-rename-lists.js missing')";
// As in Plasma: desktopById of anything but a known id is an Error object, not null.
function runLists(panels, opts) {
    const o = opts || {}, printed = [];
    let threw = null;
    try {
        vm.runInNewContext(srcLists, { panels: () => panels.slice(), desktops: () => (o.desktops || []).slice(),
            desktopById: (id) => (typeof id === "number" && (o.byId || {})[id]) || new Error("desktopById required an id"),
            print: (x) => printed.push(x), knownWidgetTypes: o.known || KNOWN_ALL,
            applicationExists: (n) => (o.apps || APPS_ALL).indexOf(n) >= 0 });
    } catch (e) { threw = String(e); }
    return { out: printed.join("\n"), threw };
}
const KNOWN_ALL = KNOWN.concat(["org.novrin.vpn"]);
const APPS_ALL = APPS.concat(["org.novrin.claude-desktop.desktop", "org.novrin.chatgpt-desktop.desktop"]);
// The Chuwi's lines, as readConfig gives a list entry: one comma-separated string.
const CHUWI_SHOWN = "org.kde.kdeconnect,org.kde.plasma.volume,org.kde.plasma.networkmanagement,org.kde.plasma.battery,org.aevora.storage,org.aevora.shield,org.aevora.vpn";
const CHUWI_LAUNCHERS = "preferred://filemanager,applications:com.google.Chrome.desktop,applications:org.kde.konsole.desktop,applications:io.github.kolunmi.Bazaar.desktop,applications:org.aevora.echo.desktop,applications:org.aevora.claude-desktop.desktop,applications:org.aevora.chatgpt-desktop.desktop,applications:org.kde.plasma-systemmonitor.desktop,applications:systemsettings.desktop,applications:brave-browser.desktop";
const CHUWI_LAST = '{"hidden":["org.kde.plasma.clipboard"],"capped":[]}';
const novrinOf = (csv) => csv.split(",").map((i) => i.replace("org.aevora.", "org.novrin."));
// Plasma 6.8: the tray is a containment nested in the panel's applet slot. Applet::config() of a
// containment is its own group ([Containments][P][Applets][T]), so currentConfigGroup ["General"]
// is [Containments][P][Applets][T][General] (the lists) and ["Applets", id] its own widgets. Its
// top group has no SystrayContainmentId.
function chuwi() {
    const top = makePanel({ location: "top" }, [["org.kde.plasma.systemtray", { groups: {
        "": { formfactor: 0, plugin: "org.kde.plasma.systemtray", wallpaperplugin: "org.kde.image" },
        General: { aevoraAppIconLimit: 6, aevoraLastWritten: CHUWI_LAST, shownItems: CHUWI_SHOWN, extraItems: "org.kde.plasma.volume,org.novrin.shield,org.aevora.shield",
            hiddenItems: "org.kde.plasma.clipboard" },
        "Applets/2830": { plugin: "org.novrin.shield" }, "Applets/2846": { plugin: "org.kde.plasma.volume" } } }]]);
    const bottom = makePanel({}, [["org.novrin.dock", { groups: { General: { launchers: CHUWI_LAUNCHERS, stacks: "xdg:DOWNLOAD" } } }]]);
    return [top, bottom];
}
{
    const [top, bottom] = chuwi();
    const r = runLists([top, bottom]);
    const tg = top.widgets()[0].cfg, dg = bottom.widgets()[0].cfg;
    check("lists_nested_tray: runs without an error although the tray has no SystrayContainmentId", r.threw, null);
    check("lists_nested_tray: the nested tray's shownItems name the Novrin widgets, in order",
        tg.General.shownItems, novrinOf(CHUWI_SHOWN));
    check("lists_nested_tray: a duplicate the rename makes keeps its first place; other lists and groups untouched",
        [tg.General.extraItems, tg.General.hiddenItems, tg[""], tg["Applets/2830"]],
        [["org.kde.plasma.volume", "org.novrin.shield"], "org.kde.plasma.clipboard",
         { formfactor: 0, plugin: "org.kde.plasma.systemtray", wallpaperplugin: "org.kde.image" }, { plugin: "org.novrin.shield" }]);
    check("lists_nested_tray: the tray reloads its config", top.widgets()[0].reloaded, true);
    check("lists_dock_pins: the dock's launchers (on the panel after the tray's) name the Novrin launchers",
        [dg.General.launchers, dg.General.stacks], [novrinOf(CHUWI_LAUNCHERS), "xdg:DOWNLOAD"]);
    check("lists_tray_cap_keys: the tray cap's limit and last-written keys are copied to the novrin names, values intact",
        [tg.General.novrinAppIconLimit, tg.General.novrinLastWritten], [6, CHUWI_LAST]);
    const once = snapshot([top, bottom]);
    const r2 = runLists([top, bottom]);
    check("lists_idempotent: a second run changes nothing", [snapshot([top, bottom]), r2.threw], [once, null]);
}
{
    // A key already at the new name wins; the other old keys are still copied.
    const [top, bottom] = chuwi();
    const g = top.widgets()[0].cfg.General;
    g.novrinAppIconLimit = 3; g.aevoraUserReleased = ["a"];
    runLists([top, bottom]);
    check("lists_tray_cap_keys_existing: an existing novrin key is kept, a missing one is filled in",
        [g.novrinAppIconLimit, g.novrinUserReleased, g.novrinLastWritten], [3, ["a"], CHUWI_LAST]);
    const inner3 = makeContainment(9, { General: { aevoraAppIconLimit: 5 } });
    const tray3 = makePanel({ location: "top" }, [["org.kde.plasma.systemtray", { groups: { "": { SystrayContainmentId: 9 }, General: {} } }]]);
    runLists([tray3], { byId: { 9: inner3 } });
    check("lists_tray_cap_keys_inner: the inner containment's key is copied too", inner3.cfg.General.novrinAppIconLimit, 5);
}
{
    const [top, bottom] = chuwi();
    runLists([top, bottom], { known: KNOWN, apps: APPS.concat(["org.novrin.claude-desktop.desktop"]) });
    check("lists_missing_twin: an item whose twin is not installed stays where it is",
        [top.widgets()[0].cfg.General.shownItems.slice(-3), bottom.widgets()[0].cfg.General.launchers.slice(4, 7)],
        [["org.novrin.storage", "org.novrin.shield", "org.aevora.vpn"],
         ["applications:org.novrin.echo.desktop", "applications:org.novrin.claude-desktop.desktop", "applications:org.aevora.chatgpt-desktop.desktop"]]);
}
{
    // Older Plasma: the lists are on the inner containment the tray names in SystrayContainmentId.
    const inner2 = makeContainment(9, { General: { shownItems: CHUWI_SHOWN }, "Applets/31": { plugin: "org.aevora.storage" } });
    const tray2 = makePanel({ location: "top" }, [["org.kde.plasma.systemtray", { groups: { "": { SystrayContainmentId: 9 }, General: {} } }],
        ["org.novrin.start", { favorites: "applications:org.novrin.echo.desktop,applications:org.aevora.echo.desktop,org.aevora.files.desktop" }]]);
    const r = runLists([tray2], { byId: { 9: inner2 } });
    check("lists_inner_containment: the older shape still works (lists and the tray's widgets on the inner containment)",
        [r.threw, inner2.cfg.General.shownItems, inner2.cfg["Applets/31"].plugin, tray2.widgets()[0].cfg.General],
        [null, novrinOf(CHUWI_SHOWN), "org.novrin.storage", {}]);
    check("lists_start_favorites: Start favourites renamed, a duplicate keeps its first place, a bare id too",
        tray2.widgets()[1].cfg.General.favorites, ["applications:org.novrin.echo.desktop", "org.novrin.files.desktop"]);
}
{
    // A list that mixes the bare and the applications: form of one launcher: they are one pin, the
    // first stays. Pins only; a hyphen-style id (aevora-<name>.desktop) is renamed like the others.
    const mixed = makePanel({ location: "top" }, [["org.novrin.start", { favorites: "org.aevora.files.desktop,applications:org.novrin.files.desktop,applications:org.novrin.echo.desktop,org.aevora.echo.desktop,applications:aevora-claude-code.desktop" }]]);
    runLists([mixed], { apps: APPS_ALL.concat(["novrin-claude-code.desktop"]) });
    check("lists_pins_mixed_forms: bare and applications: forms of one launcher are one pin; the first is kept",
        mixed.widgets()[0].cfg.General.favorites,
        ["org.novrin.files.desktop", "applications:org.novrin.echo.desktop", "applications:novrin-claude-code.desktop"]);
}
{
    const ph2 = makePanel({}, [["", { groups: { General: { launchers: CHUWI_LAUNCHERS } } }]]);
    const before = snapshot([ph2]);
    runLists([ph2]);
    check("lists_placeholder_untouched: a placeholder (type \"\") is left as it was", snapshot([ph2]), before);
}

console.log(`rename update: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
