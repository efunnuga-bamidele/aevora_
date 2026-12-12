// Aevora Classic layout (D27; references desktop-layout-references-v1, images 01-03), also the
// Aevora Eleven look's layout: a full-width, translucent bottom taskbar about 48 px tall with one
// centred group (Start, a search field, then the pinned and open apps) and, at the right, the
// status area and a two-line clock (time over the date). Nothing at the
// left. Used by `aevora-layout classic` and the Eleven Global Theme.
var AEVORA_LAUNCHERS = [
    "preferred://filemanager",
    "preferred://browser",
    "applications:org.kde.konsole.desktop",
    "applications:io.github.kolunmi.Bazaar.desktop",
    "applications:org.kde.plasma-systemmonitor.desktop",
    "applications:systemsettings.desktop"
];

function aevoraSet(widget, group, values) {
    widget.currentConfigGroup = group;
    for (var key in values) {
        widget.writeConfig(key, values[key]);
    }
    widget.reloadConfig();
}

var aevoraBar = new Panel;
aevoraBar.location = "bottom";
// 48 px at Plasma's usual 18 px grid unit, the height of Windows 11's taskbar.
aevoraBar.height = Math.round(gridUnit * 2.67);
aevoraBar.hiding = "none";
aevoraBar.floating = false;
aevoraBar.lengthMode = "fill";
try { aevoraBar.opacity = "translucent"; } catch (e) { /* keep adaptive */ }
aevoraBar.addWidget("org.kde.plasma.panelspacer");
// Start: Aevora Start (plasmoids/org.aevora.start) with the Aevora mark (no Windows logo): a
// centred menu of pinned apps, All apps, search and the power menu.
aevoraSet(aevoraBar.addWidget("org.aevora.start"), ["General"], {"icon": "aevora-launcher-symbolic"});
// Search: Plasma's Search widget (KRunner's results in a pop-up), right of Start.
aevoraBar.addWidget("org.kde.milou");
aevoraSet(aevoraBar.addWidget("org.kde.plasma.icontasks"), ["General"],
          {"launchers": AEVORA_LAUNCHERS, "iconSpacing": 0, "maxStripes": 1});
// Downloads and Documents stacks after the apps (R21; Aevora Stack, its folder setting).
aevoraSet(aevoraBar.addWidget("org.aevora.stack"), ["General"], {"folder": "xdg:DOWNLOAD"});
aevoraSet(aevoraBar.addWidget("org.aevora.stack"), ["General"], {"folder": "xdg:DOCUMENTS"});
aevoraBar.addWidget("org.kde.plasma.panelspacer");
// The battery is always shown in the tray, with its charge as a number (Dele, 7 Dec).
(function (tray) {
    // Plasma 6.8 keeps the tray's settings in the tray itself; older Plasma in a separate
    // containment named by SystrayContainmentId (R22). desktopById(undefined) is an Error, not null.
    var trayId = tray.readConfig("SystrayContainmentId"), inner = trayId ? desktopById(trayId) : null;
    if (!inner || typeof inner.readConfig !== "function") inner = tray;
    inner.currentConfigGroup = ["General"];
    inner.writeConfig("shownItems", ["org.kde.plasma.battery", "org.aevora.storage", "org.aevora.shield", "org.aevora.vpn"]);
    // At most six background-app icons; the rest behind the arrow (R19, R22: aevora-tray-cap).
    inner.writeConfig("aevoraAppIconLimit", 6);
    // Plasma 6.8: the tray script object lists no widgets; its battery is set up by
    // plasma-updates/aevora-2026-12-tray-r22.js once the tray has made it.
    if (typeof inner.widgets !== "function") return;
    var battery = inner.widgets("org.kde.plasma.battery")[0] || inner.addWidget("org.kde.plasma.battery");
    if (!battery) return;
    battery.currentConfigGroup = ["General"];
    battery.writeConfig("showPercentage", true);
})(aevoraBar.addWidget("org.kde.plasma.systemtray"));
aevoraSet(aevoraBar.addWidget("org.kde.plasma.digitalclock"), ["Appearance"],
          {"dateFormat": "custom", "customDateFormat": "dd/MM/yyyy", "dateDisplayFormat": "BelowTime",
           "showDate": true, "use24hFormat": 0});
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
