// Aevora, Dec 2026: Aevora Shield (security score, virus scans, firewall, DNS, USB) joins every tray on
// existing desktops, shown next to Storage. A tray that lists its enabled extras gets it
// added to that list; one that does not uses the defaults, where it is enabled. Plasma runs
// this once per user.
panels().forEach(function (panel) {
    panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
        var inner = desktopById(tray.readConfig("SystrayContainmentId"));
        if (!inner) return;
        inner.currentConfigGroup = ["General"];
        var extra = inner.readConfig("extraItems", []);
        if (extra.length > 0 && extra.indexOf("org.aevora.shield") < 0) {
            inner.writeConfig("extraItems", extra.concat(["org.aevora.shield"]));
        }
        var shown = inner.readConfig("shownItems", []);
        if (shown.indexOf("org.aevora.shield") < 0) inner.writeConfig("shownItems", shown.concat(["org.aevora.shield"]));
        inner.writeConfig("hiddenItems", inner.readConfig("hiddenItems", []).filter(function (id) {
            return id !== "org.aevora.shield";
        }));
        inner.reloadConfig();
    });
});
