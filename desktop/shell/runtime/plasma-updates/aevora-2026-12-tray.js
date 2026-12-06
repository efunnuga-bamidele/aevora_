// Aevora, Dec 2026: a tidier tray on existing desktops, as on macOS (Dele, 6 Dec): phone, sound,
// network and battery shown; clipboard, media, Bluetooth, brightness and the rest behind the
// arrow (the Control Centre has Wi-Fi, Bluetooth and brightness). Only Aevora's top bar (the
// top panel holding Aevora Home) is touched. Plasma runs this once per user.
var shown = ["org.kde.kdeconnect", "org.kde.plasma.volume",
             "org.kde.plasma.networkmanagement", "org.kde.plasma.battery"];
var hidden = ["org.kde.plasma.clipboard", "org.kde.plasma.mediacontroller",
              "org.kde.plasma.bluetooth", "org.kde.plasma.brightness",
              "org.kde.plasma.keyboardindicator", "org.kde.plasma.keyboardlayout",
              "org.kde.plasma.manage-inputmethod", "org.kde.plasma.devicenotifier",
              "org.kde.plasma.printmanager", "org.kde.plasma.cameraindicator"];
panels().forEach(function (panel) {
    if (panel.location !== "top" || panel.widgets("org.aevora.home").length === 0) return;
    panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
        var inner = desktopById(tray.readConfig("SystrayContainmentId"));
        if (!inner) return;
        inner.currentConfigGroup = ["General"];
        inner.writeConfig("shownItems", shown);
        inner.writeConfig("hiddenItems", hidden);
    });
});
