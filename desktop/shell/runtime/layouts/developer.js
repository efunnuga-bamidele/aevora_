// Aevora Developer layout (D27; message 028): slim top panel with workspaces,
// optional side launcher with terminal, files, editor and settings.
// Used by `aevora-layout developer [--no-side]`. AEVORA_SIDE is set by the tool.
var aevoraSide = (typeof AEVORA_SIDE === "undefined") ? true : AEVORA_SIDE;

var aevoraTop = new Panel;
aevoraTop.location = "top";
aevoraTop.height = Math.max(26, Math.round(gridUnit * 1.6));
aevoraTop.hiding = "none";
aevoraTop.floating = false;
var aevoraKickoff = aevoraTop.addWidget("org.kde.plasma.kickoff");
aevoraKickoff.currentConfigGroup = ["General"];
aevoraKickoff.writeConfig("icon", "aevora-launcher-symbolic");
aevoraKickoff.reloadConfig();
aevoraTop.addWidget("org.aevora.workspaces");
var aevoraTopTasks = aevoraTop.addWidget("org.kde.plasma.icontasks");
aevoraTopTasks.currentConfigGroup = ["General"];
aevoraTopTasks.writeConfig("launchers", aevoraSide ? [] : ["applications:org.kde.konsole.desktop", "preferred://filemanager"]);
aevoraTopTasks.reloadConfig();
// At most four background-app icons; the rest behind the arrow (R19, aevora-tray-cap).
(function (tray) {
    var inner = desktopById(tray.readConfig("SystrayContainmentId"));
    if (!inner) return;
    inner.currentConfigGroup = ["General"];
    inner.writeConfig("aevoraAppIconLimit", 4);
})(aevoraTop.addWidget("org.kde.plasma.systemtray"));
aevoraTop.addWidget("org.kde.plasma.digitalclock");

if (aevoraSide) {
    var aevoraRail = new Panel;
    aevoraRail.location = "left";
    aevoraRail.height = Math.round(gridUnit * 3);
    aevoraRail.hiding = "none";
    aevoraRail.floating = false;
    var aevoraRailTasks = aevoraRail.addWidget("org.kde.plasma.icontasks");
    aevoraRailTasks.currentConfigGroup = ["General"];
    aevoraRailTasks.writeConfig("launchers", [
        "applications:org.kde.konsole.desktop",
        "preferred://filemanager",
        "applications:org.kde.kate.desktop",
        "applications:systemsettings.desktop"
    ]);
    aevoraRailTasks.reloadConfig();
}
