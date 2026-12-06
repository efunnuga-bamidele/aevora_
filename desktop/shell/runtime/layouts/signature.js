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
                         "org.kde.plasma.networkmanagement", "org.kde.plasma.battery"];
var AEVORA_TRAY_HIDDEN = ["org.kde.plasma.clipboard", "org.kde.plasma.mediacontroller",
                          "org.kde.plasma.bluetooth", "org.kde.plasma.brightness",
                          "org.kde.plasma.keyboardindicator", "org.kde.plasma.keyboardlayout",
                          "org.kde.plasma.manage-inputmethod", "org.kde.plasma.devicenotifier",
                          "org.kde.plasma.printmanager"];
function aevoraTidyTray(tray) {
    var inner = desktopById(tray.readConfig("SystrayContainmentId"));
    if (!inner) return;
    inner.currentConfigGroup = ["General"];
    inner.writeConfig("shownItems", AEVORA_TRAY_SHOWN);
    inner.writeConfig("hiddenItems", AEVORA_TRAY_HIDDEN);
}
aevoraTidyTray(aevoraTop.addWidget("org.kde.plasma.systemtray"));
aevoraTop.addWidget("org.aevora.controlcentre");
aevoraSet(aevoraTop.addWidget("org.kde.plasma.digitalclock"), ["Appearance"],
          {"dateFormat": "custom", "customDateFormat": "ddd d MMM",
           "dateDisplayFormat": "BesideTime", "showDate": true,
           // Same face and size as the rest of the bar, not scaled to the bar's height.
           "autoFontAndSize": false, "fontFamily": "Inter", "fontSize": 10});

// The Aevora Dock (Release five, Dele 6 Dec): 64 px icons that magnify up to 1.75 times under
// the pointer and bounce while an app starts, with the trash at the end. The panel is as tall as
// the magnified icons; the dock draws its own glass at the bottom and keeps the strip above it
// clear (its panel's background is switched off by the dock itself).
// Tall enough for a 64 px icon magnified 1.75 times (magnify.js thickness(); the test checks it).
var AEVORA_DOCK_HEIGHT = 130;
var aevoraDock = new Panel;
aevoraDock.location = "bottom";
aevoraDock.height = AEVORA_DOCK_HEIGHT;
aevoraDock.hiding = "none";
aevoraDock.floating = true;
aevoraDock.lengthMode = "fit";
aevoraDock.alignment = "center";
aevoraTranslucent(aevoraDock);
aevoraSet(aevoraDock.addWidget("org.aevora.dock"), ["General"], {"launchers": AEVORA_LAUNCHERS});
