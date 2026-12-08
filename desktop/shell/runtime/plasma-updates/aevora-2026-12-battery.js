// Aevora, Dec 2026: the battery is always in the tray and shows its charge as a number (Dele,
// 7 Dec). Every panel's tray gets the battery in its shown items (out of the hidden ones) and the
// battery widget's "show percentage" on. Plasma runs this once per user.
panels().forEach(function (panel) {
    panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
        var inner = desktopById(tray.readConfig("SystrayContainmentId"));
        if (!inner) return;
        inner.currentConfigGroup = ["General"];
        var shown = inner.readConfig("shownItems", []);
        if (shown.indexOf("org.kde.plasma.battery") < 0) shown = shown.concat(["org.kde.plasma.battery"]);
        inner.writeConfig("shownItems", shown);
        inner.writeConfig("hiddenItems", inner.readConfig("hiddenItems", []).filter(function (id) {
            return id !== "org.kde.plasma.battery";
        }));
        var battery = inner.widgets("org.kde.plasma.battery")[0] || inner.addWidget("org.kde.plasma.battery");
        if (!battery) return;
        battery.currentConfigGroup = ["General"];
        battery.writeConfig("showPercentage", true);
        battery.reloadConfig();
    });
});
