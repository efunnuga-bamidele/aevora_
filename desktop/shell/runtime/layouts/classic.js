// Aevora Classic layout (D27; references desktop-layout-references-v1, images 01-03):
// translucent bottom taskbar with the Aevora app menu and pinned/open apps centred,
// status and date/time at the right. Used by `aevora-layout classic`.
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
aevoraBar.height = Math.round(gridUnit * 2.6);
aevoraBar.hiding = "none";
aevoraBar.floating = false;
aevoraBar.lengthMode = "fill";
try { aevoraBar.opacity = "translucent"; } catch (e) { /* keep adaptive */ }
aevoraBar.addWidget("org.kde.plasma.panelspacer");
aevoraSet(aevoraBar.addWidget("org.kde.plasma.kickoff"), ["General"],
          {"icon": "aevora-launcher-symbolic", "favoritesDisplay": 0, "applicationsDisplay": 1});
aevoraSet(aevoraBar.addWidget("org.kde.plasma.icontasks"), ["General"],
          {"launchers": AEVORA_LAUNCHERS, "iconSpacing": 1});
aevoraBar.addWidget("org.kde.plasma.panelspacer");
aevoraBar.addWidget("org.kde.plasma.systemtray");
aevoraSet(aevoraBar.addWidget("org.kde.plasma.digitalclock"), ["Appearance"],
          {"dateFormat": "shortDate", "dateDisplayFormat": "BelowTime", "showDate": true});
aevoraBar.addWidget("org.kde.plasma.showdesktop");
