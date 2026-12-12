// Aevora Signature layout (D27; references desktop-layout-references-v1, image 05):
// slim translucent top bar (Aevora Home, the active app's menus, named workspaces,
// status and date/time) and a centred, floating, translucent dock with a trash at the end.
// Used by the Aevora Global Themes and by `aevora-layout signature`.
var AEVORA_LAUNCHERS = [
    "preferred://filemanager",
    "preferred://browser",
    "applications:org.kde.konsole.desktop",
    "applications:io.github.kolunmi.Bazaar.desktop",
    "applications:org.aevora.echo.desktop",
    "applications:org.aevora.claude-desktop.desktop",
    "applications:org.aevora.chatgpt-desktop.desktop",
    "applications:org.kde.plasma-systemmonitor.desktop",
    "applications:systemsettings.desktop"
];

// The pins of the dock this desktop already has, or null when it has none (R7-4, Dele 6 Dec:
// apps he had removed from the dock came back). `aevora-layout signature` builds the new panels
// before it removes the old ones, and used to give the new dock AEVORA_LAUNCHERS, so a person's
// removals and order were lost. The Aevora Dock first, else Plasma's Icons-only Task Manager in
// a bottom panel (the Signature dock before Release five, or the Classic taskbar). A Global
// Theme applied with its layout starts from an empty desktop (Plasma's
// loadLookAndFeelDefaultLayout deletes the panels first), so it, like a new desktop, gets
// AEVORA_LAUNCHERS. Read before any new panel exists.
function aevoraCurrentPins() {
    var types = ["org.aevora.dock", "org.kde.plasma.icontasks"];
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
var aevoraPins = aevoraCurrentPins() || AEVORA_LAUNCHERS;
// Downloads and Documents stacks before the trash (R21, Aevora Stack's folder format); an
// existing Aevora Dock's own stacks, removals included, are kept.
var AEVORA_STACKS = ["xdg:DOWNLOAD", "xdg:DOCUMENTS"];
function aevoraCurrentStacks() {
    var all = panels();
    for (var p = 0; p < all.length; p++) {
        if (all[p].location !== "bottom") continue;
        var found = all[p].widgets("org.aevora.dock");
        if (found.length === 0) continue;
        found[0].currentConfigGroup = ["General"];
        if ((found[0].configKeys || []).indexOf("stacks") < 0) return null;
        var stacks = found[0].readConfig("stacks", []);
        if (typeof stacks === "string") stacks = stacks === "" ? [] : stacks.split(",");
        return stacks;
    }
    return null;
}
var aevoraStacks = aevoraCurrentStacks() || AEVORA_STACKS;
// Likewise the top bar clock's own settings (R7-4, Dele 6 Dec: his 12-hour clock went back to
// the default): every Appearance key of the clock in the existing top panel, laid over Aevora's
// clock settings below. {} when there is no top bar clock yet.
function aevoraCurrentClock() {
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
var aevoraClock = aevoraCurrentClock();
function aevoraOver(base, mine) {
    var out = {};
    for (var a in base) out[a] = base[a];
    for (var b in mine) out[b] = mine[b];
    return out;
}

function aevoraSet(widget, group, values) {
    widget.currentConfigGroup = group;
    for (var key in values) {
        widget.writeConfig(key, values[key]);
    }
    widget.reloadConfig();
}

function aevoraTranslucent(panel) {
    try { panel.opacity = "translucent"; } catch (e) { /* older scripting API: keep adaptive */ }
}

var aevoraTop = new Panel;
aevoraTop.location = "top";
// 40 px (Dele, 6 Dec): room for the icons and text, close to a macOS menu bar.
aevoraTop.height = Math.max(40, Math.round(gridUnit * 2.2));
aevoraTop.hiding = "none";
aevoraTop.floating = true;
aevoraTranslucent(aevoraTop);
// Aevora Home (from the tablet Home): search, Ask ECHO, workspaces, favourites; also on Meta.
aevoraTop.addWidget("org.aevora.home");
aevoraTop.addWidget("org.kde.plasma.appmenu");
aevoraTop.addWidget("org.kde.plasma.panelspacer");
aevoraTop.addWidget("org.aevora.workspaces");
aevoraTop.addWidget("org.kde.plasma.panelspacer");
// The tray shows little, as on macOS: phone, sound, network and battery. The rest sits behind
// the arrow; Wi-Fi, Bluetooth, brightness and the theme are in the Control Centre anyway.
// The camera indicator is left to Plasma, which shows it only while a camera is open (green
// while in use), like the microphone indicator; it hides itself otherwise.
var AEVORA_TRAY_SHOWN = ["org.kde.kdeconnect", "org.kde.plasma.volume",
                         "org.kde.plasma.networkmanagement", "org.kde.plasma.battery",
                         "org.aevora.storage", "org.aevora.shield", "org.aevora.vpn"];
var AEVORA_TRAY_HIDDEN = ["org.kde.plasma.clipboard", "org.kde.plasma.mediacontroller",
                          "org.kde.plasma.bluetooth", "org.kde.plasma.brightness",
                          "org.kde.plasma.keyboardindicator", "org.kde.plasma.keyboardlayout",
                          "org.kde.plasma.manage-inputmethod", "org.kde.plasma.devicenotifier",
                          "org.kde.plasma.printmanager"];
function aevoraTidyTray(tray) {
    // Plasma 6.8 keeps the tray's settings in the tray itself; older Plasma in a separate
    // containment named by SystrayContainmentId (R22). desktopById(undefined) is an Error, not null.
    var trayId = tray.readConfig("SystrayContainmentId"), inner = trayId ? desktopById(trayId) : null;
    if (!inner || typeof inner.readConfig !== "function") inner = tray;
    inner.currentConfigGroup = ["General"];
    inner.writeConfig("shownItems", AEVORA_TRAY_SHOWN);
    inner.writeConfig("hiddenItems", AEVORA_TRAY_HIDDEN);
    // At most six background-app icons; the rest behind the arrow (R19, R22: aevora-tray-cap).
    inner.writeConfig("aevoraAppIconLimit", 6);
    aevoraBatteryPercent(inner);
}
// The battery is always in the tray and shows its charge as a number (Dele, 7 Dec). The tray
// reuses a battery widget already in its containment, so it is added here with the setting.
function aevoraBatteryPercent(inner) {
    // Plasma 6.8: the tray script object lists no widgets; its battery is set up by
    // plasma-updates/aevora-2026-12-tray-r22.js once the tray has made it.
    if (typeof inner.widgets !== "function") return;
    var battery = inner.widgets("org.kde.plasma.battery")[0] || inner.addWidget("org.kde.plasma.battery");
    if (!battery) return;
    battery.currentConfigGroup = ["General"];
    battery.writeConfig("showPercentage", true);
}
aevoraTidyTray(aevoraTop.addWidget("org.kde.plasma.systemtray"));
aevoraTop.addWidget("org.aevora.controlcentre");
aevoraSet(aevoraTop.addWidget("org.kde.plasma.digitalclock"), ["Appearance"], aevoraOver(
          {"dateFormat": "custom", "customDateFormat": "ddd d MMM",
           "dateDisplayFormat": "BesideTime", "showDate": true,
           // Inter 7 Regular, not scaled to the bar's height (Dele set it so on the Chuwi, 6 Dec).
           "autoFontAndSize": false, "fontFamily": "Inter", "fontSize": 7,
           "fontStyleName": "Regular", "fontWeight": 400,
           // Always 24-hour (R7-10): on Plasma 6.8.3 the top bar showed 12-hour time on an en_GB
           // session while Home's clock, from the same locale, showed 24-hour. A person's own
           // choice on the existing top bar clock still wins (aevoraClock).
           "use24hFormat": 2}, aevoraClock));

// The Aevora Dock (Release five, Dele 6 Dec): 64 px icons that magnify up to 1.75 times under
// the pointer and bounce while an app starts, with the trash at the end. The panel is as tall as
// the magnified icons; the dock draws its own glass at the bottom and keeps the strip above it
// clear (its panel's background is switched off by the dock itself).
// Tall enough for a 64 px icon magnified 1.75 times (magnify.js thickness(); the test checks it).
var AEVORA_DOCK_HEIGHT = 130;
var aevoraDock = new Panel;
aevoraDock.location = "bottom";
aevoraDock.height = AEVORA_DOCK_HEIGHT;
// R8-3 (Dele, 6 Dec): windows go below the dock's tall panel rather than stopping 130 px up; the
// strut panel below keeps them clear of the resting dock.
aevoraDock.hiding = "windowsgobelow";
aevoraDock.floating = true;
aevoraDock.lengthMode = "fit";
aevoraDock.alignment = "center";
aevoraTranslucent(aevoraDock);
aevoraSet(aevoraDock.addWidget("org.aevora.dock"), ["General"], {"launchers": aevoraPins, "stacks": aevoraStacks});

// The room windows keep clear of the dock: a thin, invisible panel at the bottom left holding the
// Aevora Dock Space widget (a pixel wide, no background; an empty panel reserves nothing). Its
// height is the resting dock plus a small gap (magnify.js strutThickness(); the test checks it).
var AEVORA_DOCK_STRUT = 94;
var aevoraStrut = new Panel;
aevoraStrut.location = "bottom";
aevoraStrut.height = AEVORA_DOCK_STRUT;
aevoraStrut.hiding = "none";
aevoraStrut.floating = false;
aevoraStrut.lengthMode = "fit";
aevoraStrut.alignment = "left";
aevoraStrut.addWidget("org.aevora.dockstrut");
// --- Aevora desktop widgets (Releases thirteen and twenty-one; the same block in layouts/signature.js,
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
var AEVORA_WIDGETS = [["org.aevora.today", 410, 13], ["org.aevora.sysmon", 230, 13], ["org.aevora.askecho", 170, 13],
                      ["org.aevora.weather", 190, 21], ["org.aevora.power-widget", 150, 21]];
var AEVORA_WIDGET_WIDTH = 340, AEVORA_WIDGET_GAP = 12, AEVORA_WIDGET_MARGIN = 24;
function aevoraPanelClearance(location) {
    var most = 0, all = panels();
    for (var i = 0; i < all.length; i++) {
        // The dock's tall panel lets windows go below it and sits centred, away from the widgets.
        if (all[i].location !== location || all[i].widgets("org.aevora.dock").length > 0) continue;
        most = Math.max(most, Number(all[i].height) || 0);
    }
    return most + AEVORA_WIDGET_MARGIN;
}
// Adds the cards of the given set (13 or 21), or of both when none is given; returns how many.
function aevoraAddDesktopWidgets(onlySet) {
    var known = typeof knownWidgetTypes === "undefined" ? null : knownWidgetTypes;
    var list = desktopsForActivity(currentActivity());
    var main = list.filter(function (d) { return d.screen === 0; });
    if (main.length === 0 && list.length > 0) main = [list[0]];
    var top = aevoraPanelClearance("top"), bottom = aevoraPanelClearance("bottom"), added = 0;
    main.forEach(function (desk) {
        var keep = {};
        for (var k = 0; k < AEVORA_WIDGETS.length; k++) {
            if (desk.widgets(AEVORA_WIDGETS[k][0]).length > 0) keep[AEVORA_WIDGETS[k][2]] = true;
        }
        var screen = null;
        try { screen = screenGeometry(desk.screen >= 0 ? desk.screen : 0); } catch (e) { screen = null; }
        var width = screen && screen.width > 0 ? screen.width : 1920;
        var height = screen && screen.height > 0 ? screen.height : 1080;
        var x = width - AEVORA_WIDGET_WIDTH - AEVORA_WIDGET_MARGIN, y = top;
        for (var w = 0; w < AEVORA_WIDGETS.length; w++) {
            var type = AEVORA_WIDGETS[w][0], tall = AEVORA_WIDGETS[w][1], set = AEVORA_WIDGETS[w][2];
            if (known && known.indexOf(type) < 0) continue;
            if (y + tall > height - bottom) {
                var left = x - AEVORA_WIDGET_WIDTH - AEVORA_WIDGET_GAP;
                if (left < width / 2 || top + tall > height - bottom) continue;
                x = left;
                y = top;
            }
            // addWidget's x and y count from the desktop's available area (the screen less the
            // panels' struts), not from the screen's corner: the stack starts a margin below the top bar.
            if (!keep[set] && (onlySet === undefined || onlySet === set)) {
                desk.addWidget(type, x, y - top + AEVORA_WIDGET_MARGIN, AEVORA_WIDGET_WIDTH, tall);
                added++;
            }
            y += tall + AEVORA_WIDGET_GAP;
        }
    });
    return added;
}
// --- end of the Aevora desktop widgets block ---
aevoraAddDesktopWidgets();
