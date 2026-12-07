// Aevora Classic layout (D27; references desktop-layout-references-v1, images 01-03), also the
// Aevora Eleven look's layout: a full-width, translucent bottom taskbar about 48 px tall with one
// centred group (Start, a search field, then the pinned and open apps) and, at the right, the
// status area, a two-line clock (time over the date) and the show-desktop sliver. Nothing at the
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
// Start: Kickoff with the Aevora mark (no Windows logo), compact, favourites as a grid.
aevoraSet(aevoraBar.addWidget("org.kde.plasma.kickoff"), ["General"],
          {"icon": "aevora-launcher-symbolic", "favoritesDisplay": 0, "applicationsDisplay": 1,
           "compactMode": true, "showActionButtonCaptions": false});
// Search: Plasma's Search widget (KRunner's results in a pop-up), right of Start.
aevoraBar.addWidget("org.kde.milou");
aevoraSet(aevoraBar.addWidget("org.kde.plasma.icontasks"), ["General"],
          {"launchers": AEVORA_LAUNCHERS, "iconSpacing": 1, "maxStripes": 1});
aevoraBar.addWidget("org.kde.plasma.panelspacer");
aevoraBar.addWidget("org.kde.plasma.systemtray");
aevoraSet(aevoraBar.addWidget("org.kde.plasma.digitalclock"), ["Appearance"],
          {"dateFormat": "shortDate", "dateDisplayFormat": "BelowTime", "showDate": true});
aevoraBar.addWidget("org.kde.plasma.showdesktop");
