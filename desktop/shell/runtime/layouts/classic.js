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
aevoraBar.addWidget("org.kde.plasma.panelspacer");
// The battery is always shown in the tray, with its charge as a number (Dele, 7 Dec).
(function (tray) {
    var inner = desktopById(tray.readConfig("SystrayContainmentId"));
    if (!inner) return;
    inner.currentConfigGroup = ["General"];
    inner.writeConfig("shownItems", ["org.kde.plasma.battery", "org.aevora.storage"]);
    var battery = inner.widgets("org.kde.plasma.battery")[0] || inner.addWidget("org.kde.plasma.battery");
    if (!battery) return;
    battery.currentConfigGroup = ["General"];
    battery.writeConfig("showPercentage", true);
})(aevoraBar.addWidget("org.kde.plasma.systemtray"));
aevoraSet(aevoraBar.addWidget("org.kde.plasma.digitalclock"), ["Appearance"],
          {"dateFormat": "custom", "customDateFormat": "dd/MM/yyyy", "dateDisplayFormat": "BelowTime",
           "showDate": true, "use24hFormat": 2});
