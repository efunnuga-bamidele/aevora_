// Novrin Developer layout (D27; message 028): slim top panel with workspaces,
// optional side launcher with terminal, files, editor and settings.
// Used by `novrin-layout developer [--no-side]`. NOVRIN_SIDE is set by the tool.
var novrinSide = (typeof NOVRIN_SIDE === "undefined") ? true : NOVRIN_SIDE;

var novrinTop = new Panel;
novrinTop.location = "top";
novrinTop.height = Math.max(26, Math.round(gridUnit * 1.6));
novrinTop.hiding = "none";
novrinTop.floating = false;
var novrinKickoff = novrinTop.addWidget("org.kde.plasma.kickoff");
novrinKickoff.currentConfigGroup = ["General"];
novrinKickoff.writeConfig("icon", "novrin-launcher-symbolic");
novrinKickoff.reloadConfig();
novrinTop.addWidget("org.novrin.workspaces");
var novrinTopTasks = novrinTop.addWidget("org.kde.plasma.icontasks");
novrinTopTasks.currentConfigGroup = ["General"];
novrinTopTasks.writeConfig("launchers", novrinSide ? [] : ["applications:org.kde.konsole.desktop", "preferred://filemanager"]);
novrinTopTasks.reloadConfig();
// At most six background-app icons; the rest behind the arrow (R19, R22: novrin-tray-cap).
(function (tray) {
    // Plasma 6.8 keeps the tray's settings in the tray itself; older Plasma in a separate
    // containment named by SystrayContainmentId (R22). desktopById(undefined) is an Error, not null.
    var trayId = tray.readConfig("SystrayContainmentId"), inner = trayId ? desktopById(trayId) : null;
    if (!inner || typeof inner.readConfig !== "function") inner = tray;
    inner.currentConfigGroup = ["General"];
    inner.writeConfig("novrinAppIconLimit", 6);
})(novrinTop.addWidget("org.kde.plasma.systemtray"));
novrinTop.addWidget("org.kde.plasma.digitalclock");

if (novrinSide) {
    var novrinRail = new Panel;
    novrinRail.location = "left";
    novrinRail.height = Math.round(gridUnit * 3);
    novrinRail.hiding = "none";
    novrinRail.floating = false;
    var novrinRailTasks = novrinRail.addWidget("org.kde.plasma.icontasks");
    novrinRailTasks.currentConfigGroup = ["General"];
    novrinRailTasks.writeConfig("launchers", [
        "applications:org.kde.konsole.desktop",
        "preferred://filemanager",
        "applications:org.kde.kate.desktop",
        "applications:systemsettings.desktop"
    ]);
    novrinRailTasks.reloadConfig();
}
