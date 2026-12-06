// Aevora, Dec 2026: the camera indicator is no longer kept behind the tray's arrow, so it shows
// (green, Aevora status icons) while an application uses the camera, as on macOS (Dele, 6 Dec).
// Plasma hides it whenever no camera is open. Only Aevora's top bar is touched: the top panel
// that holds Aevora Home. Plasma runs each update script once per user.
panels().forEach(function (panel) {
    if (panel.location !== "top" || panel.widgets("org.aevora.home").length === 0) return;
    panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
        var inner = desktopById(tray.readConfig("SystrayContainmentId"));
        if (!inner) return;
        inner.currentConfigGroup = ["General"];
        var hidden = inner.readConfig("hiddenItems", []);
        if (typeof hidden === "string") hidden = hidden === "" ? [] : hidden.split(",");
        inner.writeConfig("hiddenItems", hidden.filter(function (id) {
            return id !== "org.kde.plasma.cameraindicator";
        }));
    });
});
