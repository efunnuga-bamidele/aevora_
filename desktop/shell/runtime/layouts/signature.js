// Novrin Signature layout (D27; references desktop-layout-references-v1, image 05):
// slim translucent top bar (Novrin Home, the active app's menus, named workspaces,
// status and date/time) and a centred, floating, translucent dock with a trash at the end.
// Used by the Novrin Global Themes and by `novrin-layout signature`.
var NOVRIN_LAUNCHERS = [
    "preferred://filemanager",
    "preferred://browser",
    "applications:org.kde.konsole.desktop",
    "applications:io.github.kolunmi.Bazaar.desktop",
    "applications:org.novrin.echo.desktop",
    "applications:org.novrin.claude-desktop.desktop",
    "applications:org.novrin.chatgpt-desktop.desktop",
    "applications:org.kde.plasma-systemmonitor.desktop",
    "applications:systemsettings.desktop"
];

// The pins of the dock this desktop already has, or null when it has none (R7-4, Dele 6 Dec:
// apps he had removed from the dock came back). `novrin-layout signature` builds the new panels
// before it removes the old ones, and used to give the new dock NOVRIN_LAUNCHERS, so a person's
// removals and order were lost. The Novrin Dock first, else Plasma's Icons-only Task Manager in
// a bottom panel (the Signature dock before Release five, or the Classic taskbar). A Global
// Theme applied with its layout starts from an empty desktop (Plasma's
// loadLookAndFeelDefaultLayout deletes the panels first), so it, like a new desktop, gets
// NOVRIN_LAUNCHERS. Read before any new panel exists.
function novrinCurrentPins() {
    var types = ["org.novrin.dock", "org.kde.plasma.icontasks"];
    var all = panels();
    for (var t = 0; t < types.length; t++) {
        for (var p = 0; p < all.length; p++) {
            if (all[p].location !== "bottom") continue;
            var found = all[p].widgets(types[t]);
            if (found.length === 0) continue;
            found[0].currentConfigGroup = ["General"];
            var pins = found[0].readConfig("launchers", []);
            if (typeof pins === "string") pins = pins === "" ? [] : pins.split(",");
            return pins;
        }
    }
    return null;
}
var novrinPins = novrinCurrentPins() || NOVRIN_LAUNCHERS;
// The Server edition (build.sh puts NOVRIN_EDITION before this script) has no ECHO: no pin for it.
// NOVRIN_SERVER_DROPS: the apps Server pins nowhere; build.sh's pinned-apps check reads this line.
var NOVRIN_SERVER_DROPS = ["org.novrin.echo.desktop"];
// NOVRIN_SERVER_PINS: the apps only Server pins, after the browser, on a new dock (R44-34); a dock the
// person already has keeps their pins. build.sh's pinned-apps check reads this line.
var NOVRIN_SERVER_PINS = ["applications:org.novrin.server-control.desktop"];
var novrinServer = (typeof NOVRIN_EDITION !== "undefined" && NOVRIN_EDITION === "server");
if (novrinServer && novrinPins === NOVRIN_LAUNCHERS) {
    novrinPins = NOVRIN_LAUNCHERS.slice();
    novrinPins.splice.apply(novrinPins, [novrinPins.indexOf("preferred://browser") + 1, 0].concat(NOVRIN_SERVER_PINS));
}
if (novrinServer) novrinPins = novrinPins.filter(function (p) { return NOVRIN_SERVER_DROPS.indexOf(p.replace(/^applications:/, "")) < 0; });
// Downloads and Documents stacks before the trash (R21, Novrin Stack's folder format); an
// existing Novrin Dock's own stacks, removals included, are kept.
var NOVRIN_STACKS = ["xdg:DOWNLOAD", "xdg:DOCUMENTS"];
function novrinCurrentStacks() {
    var all = panels();
    for (var p = 0; p < all.length; p++) {
        if (all[p].location !== "bottom") continue;
        var found = all[p].widgets("org.novrin.dock");
        if (found.length === 0) continue;
        found[0].currentConfigGroup = ["General"];
        if ((found[0].configKeys || []).indexOf("stacks") < 0) return null;
        var stacks = found[0].readConfig("stacks", []);
        if (typeof stacks === "string") stacks = stacks === "" ? [] : stacks.split(",");
        return stacks;
    }
    return null;
}
// Server: no Downloads and Documents stacks on a new dock (a dock's own stacks are kept).
if (novrinServer) NOVRIN_STACKS = [];
var novrinStacks = novrinCurrentStacks() || NOVRIN_STACKS;
// Likewise the top bar clock's own settings (R7-4, Dele 6 Dec: his 12-hour clock went back to
// the default): every Appearance key of the clock in the existing top panel, laid over Novrin's
// clock settings below. {} when there is no top bar clock yet.
function novrinCurrentClock() {
    var all = panels(), out = {};
    for (var p = 0; p < all.length; p++) {
        if (all[p].location !== "top") continue;
        var clocks = all[p].widgets("org.kde.plasma.digitalclock");
        if (clocks.length === 0) continue;
        clocks[0].currentConfigGroup = ["Appearance"];
        var keys = clocks[0].configKeys || [];
        for (var k = 0; k < keys.length; k++) out[keys[k]] = clocks[0].readConfig(keys[k], "");
        return out;
    }
    return out;
}
var novrinClock = novrinCurrentClock();
function novrinOver(base, mine) {
    var out = {};
    for (var a in base) out[a] = base[a];
    for (var b in mine) out[b] = mine[b];
    return out;
}

function novrinSet(widget, group, values) {
    widget.currentConfigGroup = group;
    for (var key in values) {
        widget.writeConfig(key, values[key]);
    }
    widget.reloadConfig();
}

function novrinTranslucent(panel) {
    try { panel.opacity = "translucent"; } catch (e) { /* older scripting API: keep adaptive */ }
}

var novrinTop = new Panel;
novrinTop.location = "top";
// 40 px (Dele, 6 Dec): room for the icons and text, close to a macOS menu bar.
novrinTop.height = Math.max(40, Math.round(gridUnit * 2.2));
novrinTop.hiding = "none";
novrinTop.floating = true;
novrinTranslucent(novrinTop);
// Novrin Home (from the tablet Home): search, Ask ECHO, workspaces, favourites; also on Meta.
novrinTop.addWidget("org.novrin.home");
novrinTop.addWidget("org.kde.plasma.appmenu");
novrinTop.addWidget("org.kde.plasma.panelspacer");
novrinTop.addWidget("org.novrin.workspaces");
novrinTop.addWidget("org.kde.plasma.panelspacer");
// The tray shows little, as on macOS: phone, sound, network and battery. The rest sits behind
// the arrow; Wi-Fi, Bluetooth, brightness and the theme are in the Control Centre anyway.
// The camera indicator is left to Plasma, which shows it only while a camera is open (green
// while in use), like the microphone indicator; it hides itself otherwise.
var NOVRIN_TRAY_SHOWN = ["org.kde.kdeconnect", "org.kde.plasma.volume",
                         "org.kde.plasma.networkmanagement", "org.kde.plasma.battery",
                         "org.novrin.storage", "org.novrin.shield", "org.novrin.vpn",
                         "org.novrin.memoryguard"];
var NOVRIN_TRAY_HIDDEN = ["org.kde.plasma.clipboard", "org.kde.plasma.mediacontroller",
                          "org.kde.plasma.bluetooth", "org.kde.plasma.brightness",
                          "org.kde.plasma.keyboardindicator", "org.kde.plasma.keyboardlayout",
                          "org.kde.plasma.manage-inputmethod", "org.kde.plasma.devicenotifier",
                          "org.kde.plasma.printmanager"];
function novrinTidyTray(tray) {
    // Plasma 6.8 keeps the tray's settings in the tray itself; older Plasma in a separate
    // containment named by SystrayContainmentId (R22). desktopById(undefined) is an Error, not null.
    var trayId = tray.readConfig("SystrayContainmentId"), inner = trayId ? desktopById(trayId) : null;
    if (!inner || typeof inner.readConfig !== "function") inner = tray;
    inner.currentConfigGroup = ["General"];
    inner.writeConfig("shownItems", NOVRIN_TRAY_SHOWN);
    inner.writeConfig("hiddenItems", NOVRIN_TRAY_HIDDEN);
    // At most six background-app icons; the rest behind the arrow (R19, R22: novrin-tray-cap).
    inner.writeConfig("novrinAppIconLimit", 6);
    novrinBatteryPercent(inner);
}
// The battery is always in the tray and shows its charge as a number (Dele, 7 Dec). The tray
// reuses a battery widget already in its containment, so it is added here with the setting.
function novrinBatteryPercent(inner) {
    // Plasma 6.8: the tray script object lists no widgets; its battery is set up by
    // plasma-updates/aevora-2026-12-tray-r22.js once the tray has made it.
    if (typeof inner.widgets !== "function") return;
    var battery = inner.widgets("org.kde.plasma.battery")[0] || inner.addWidget("org.kde.plasma.battery");
    if (!battery) return;
    battery.currentConfigGroup = ["General"];
    battery.writeConfig("showPercentage", true);
}
novrinTidyTray(novrinTop.addWidget("org.kde.plasma.systemtray"));
novrinTop.addWidget("org.novrin.controlcentre");
novrinSet(novrinTop.addWidget("org.kde.plasma.digitalclock"), ["Appearance"], novrinOver(
          {"dateFormat": "custom", "customDateFormat": "ddd d MMM",
           "dateDisplayFormat": "BesideTime", "showDate": true,
           // Inter 7 Regular, not scaled to the bar's height (Dele set it so on the Chuwi, 6 Dec).
           "autoFontAndSize": false, "fontFamily": "Inter", "fontSize": 7,
           "fontStyleName": "Regular", "fontWeight": 400,
           // 12-hour time (R22; use24hFormat: 0 12-hour, 1 region default, 2 24-hour). A person's
           // own choice on the existing top bar clock still wins (novrinClock).
           "use24hFormat": 0}, novrinClock));

// The Novrin Dock (Release five, Dele 6 Dec): 64 px icons that magnify up to 1.75 times under
// the pointer and bounce while an app starts, with the trash at the end. The panel is as tall as
// the magnified icons; the dock draws its own glass at the bottom and keeps the strip above it
// clear (its panel's background is switched off by the dock itself).
// Tall enough for a 64 px icon magnified 1.75 times (magnify.js thickness(); the test checks it).
var NOVRIN_DOCK_HEIGHT = 130;
var novrinDock = new Panel;
novrinDock.location = "bottom";
novrinDock.height = NOVRIN_DOCK_HEIGHT;
// R8-3 (Dele, 6 Dec): windows go below the dock's tall panel rather than stopping 130 px up; the
// strut panel below keeps them clear of the resting dock.
novrinDock.hiding = "windowsgobelow";
novrinDock.floating = true;
novrinDock.lengthMode = "fit";
novrinDock.alignment = "center";
novrinTranslucent(novrinDock);
novrinSet(novrinDock.addWidget("org.novrin.dock"), ["General"], {"launchers": novrinPins, "stacks": novrinStacks});

// The room windows keep clear of the dock: a thin, invisible panel at the bottom left holding the
// Novrin Dock Space widget (a pixel wide, no background; an empty panel reserves nothing). Its
// height is the resting dock plus a small gap (magnify.js strutThickness(); the test checks it).
var NOVRIN_DOCK_STRUT = 94;
var novrinStrut = new Panel;
novrinStrut.location = "bottom";
novrinStrut.height = NOVRIN_DOCK_STRUT;
novrinStrut.hiding = "none";
novrinStrut.floating = false;
novrinStrut.lengthMode = "fit";
novrinStrut.alignment = "left";
novrinStrut.addWidget("org.novrin.dockstrut");
// --- Novrin desktop widgets (Releases thirteen and twenty-one; the same block in layouts/signature.js,
// layouts/classic.js and plasma-updates/aevora-2026-12-weather-power.js; test-widgets.sh checks that.
// plasma-updates/aevora-2026-12-widgets.js keeps the Release thirteen block: Plasma has already run
// it on existing installs, so the twenty-one cards reach those only through the new script) ---
// Today, System and Ask ECHO (Release thirteen), then Weather and Battery and Devices (Release
// twenty-one), stacked at the right of the main screen's desktop, 340 px wide, clear of the top bar
// and of the bottom panel that keeps windows clear (the dock's strut, or Classic's taskbar). A card
// that would reach the bottom panel starts a new column to the left, at the top, as long as that
// column stays in the right half of the screen; otherwise it is left for Add Widgets. Widgets this
// image does not have are skipped. The cards come in two sets (thirteen, twenty-one): a desktop that
// already has any card of a set keeps that set as it is, so running this again, or after a person
// has arranged or removed some, changes nothing, and nothing already on the desktop is moved.
// The slots are the same whichever sets are added, so the later set lands under the earlier one.
var NOVRIN_WIDGETS = [["org.novrin.today", 410, 13], ["org.novrin.sysmon", 230, 13], ["org.novrin.askecho", 170, 13],
                      ["org.novrin.weather", 190, 21], ["org.novrin.power-widget", 150, 21]];
var NOVRIN_WIDGET_WIDTH = 340, NOVRIN_WIDGET_GAP = 12, NOVRIN_WIDGET_MARGIN = 24;
function novrinPanelClearance(location) {
    var most = 0, all = panels();
    for (var i = 0; i < all.length; i++) {
        // The dock's tall panel lets windows go below it and sits centred, away from the widgets.
        if (all[i].location !== location || all[i].widgets("org.novrin.dock").length > 0) continue;
        most = Math.max(most, Number(all[i].height) || 0);
    }
    return most + NOVRIN_WIDGET_MARGIN;
}
// Adds the cards of the given set (13 or 21), or of both when none is given; returns how many.
function novrinAddDesktopWidgets(onlySet) {
    var known = typeof knownWidgetTypes === "undefined" ? null : knownWidgetTypes;
    var list = desktopsForActivity(currentActivity());
    var main = list.filter(function (d) { return d.screen === 0; });
    if (main.length === 0 && list.length > 0) main = [list[0]];
    var top = novrinPanelClearance("top"), bottom = novrinPanelClearance("bottom"), added = 0;
    main.forEach(function (desk) {
        var keep = {};
        for (var k = 0; k < NOVRIN_WIDGETS.length; k++) {
            if (desk.widgets(NOVRIN_WIDGETS[k][0]).length > 0) keep[NOVRIN_WIDGETS[k][2]] = true;
        }
        var screen = null;
        try { screen = screenGeometry(desk.screen >= 0 ? desk.screen : 0); } catch (e) { screen = null; }
        var width = screen && screen.width > 0 ? screen.width : 1920;
        var height = screen && screen.height > 0 ? screen.height : 1080;
        var x = width - NOVRIN_WIDGET_WIDTH - NOVRIN_WIDGET_MARGIN, y = top;
        for (var w = 0; w < NOVRIN_WIDGETS.length; w++) {
            var type = NOVRIN_WIDGETS[w][0], tall = NOVRIN_WIDGETS[w][1], set = NOVRIN_WIDGETS[w][2];
            if (known && known.indexOf(type) < 0) continue;
            if (y + tall > height - bottom) {
                var left = x - NOVRIN_WIDGET_WIDTH - NOVRIN_WIDGET_GAP;
                if (left < width / 2 || top + tall > height - bottom) continue;
                x = left;
                y = top;
            }
            // addWidget's x and y count from the desktop's available area (the screen less the
            // panels' struts), not from the screen's corner: the stack starts a margin below the top bar.
            if (!keep[set] && (onlySet === undefined || onlySet === set)) {
                desk.addWidget(type, x, y - top + NOVRIN_WIDGET_MARGIN, NOVRIN_WIDGET_WIDTH, tall);
                added++;
            }
            y += tall + NOVRIN_WIDGET_GAP;
        }
    });
    return added;
}
// --- end of the Novrin desktop widgets block ---
// Server: only Plasma's CPU and Memory monitors on the desktop, in the same slots (one set: a desktop
// with either keeps what it has).
if (novrinServer) NOVRIN_WIDGETS = [["org.kde.plasma.systemmonitor.cpu", 230, 13], ["org.kde.plasma.systemmonitor.memory", 230, 13]];
novrinAddDesktopWidgets();
