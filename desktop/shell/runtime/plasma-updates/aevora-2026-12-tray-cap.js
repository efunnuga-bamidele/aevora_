// Aevora, Dec 2026 (R19, Dele 11 Dec): at most four background-app icons in the tray, the rest
// behind the arrow, as on Windows and macOS. Every panel's tray is marked with the limit that
// aevora-tray-cap (a user service; /usr/lib/aevora/tray-cap.js) keeps it to; a tray that already
// has a limit keeps it. Plasma runs this once per user.
var AEVORA_APP_ICON_LIMIT = 4;
panels().forEach(function (panel) {
    panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
        var inner = desktopById(tray.readConfig("SystrayContainmentId"));
        if (!inner) return;
        inner.currentConfigGroup = ["General"];
        if (Number(inner.readConfig("aevoraAppIconLimit", -1)) >= 0) return;
        inner.writeConfig("aevoraAppIconLimit", AEVORA_APP_ICON_LIMIT);
    });
});
