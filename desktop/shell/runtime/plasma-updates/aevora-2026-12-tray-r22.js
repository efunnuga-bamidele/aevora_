// Aevora, Dec 2026 (R22): the tray set-up the earlier tray scripts meant to do, for Plasma 6.8.
// aevora-2026-12-{battery,camera,shield,storage,tray,tray-cap,vpn}.js looked for the tray's
// settings in a separate containment named by SystrayContainmentId. Plasma 6.8 has none: the
// tray is itself a containment inside the panel and keeps its settings in
// [Containments][<panel>][Applets][<tray>][General], which the tray's own script object reads.
// Those scripts did nothing and Plasma will not run them again, so this one does it all:
//  * every tray: at most six background-app icons (aevoraAppIconLimit 6, read by aevora-tray-cap;
//    a limit other than Aevora's old four is kept); battery, Storage, Shield and VPN always shown,
//    and the battery shows its charge as a number;
//  * Aevora's top bar (the top panel holding Aevora Home): the tidy tray of the Signature layout
//    (phone, sound, network, battery, Storage, Shield, VPN shown; clipboard, media, Bluetooth,
//    brightness and the rest behind the arrow), but only where the person has not chosen anything
//    yet (no shownItems and no hiddenItems); the camera indicator is never behind the arrow.
// It also works on an older Plasma's separate containment. It prints what it found and did.
var AEVORA_LIMIT = 6, AEVORA_OLD_LIMIT = 4;
var AEVORA_ALWAYS = ["org.kde.plasma.battery", "org.aevora.storage", "org.aevora.shield", "org.aevora.vpn"];
var AEVORA_TOP_SHOWN = ["org.kde.kdeconnect", "org.kde.plasma.volume", "org.kde.plasma.networkmanagement",
                        "org.kde.plasma.battery", "org.aevora.storage", "org.aevora.shield", "org.aevora.vpn"];
var AEVORA_TOP_HIDDEN = ["org.kde.plasma.clipboard", "org.kde.plasma.mediacontroller",
                         "org.kde.plasma.bluetooth", "org.kde.plasma.brightness",
                         "org.kde.plasma.keyboardindicator", "org.kde.plasma.keyboardlayout",
                         "org.kde.plasma.manage-inputmethod", "org.kde.plasma.devicenotifier",
                         "org.kde.plasma.printmanager"];
function aevoraList(v) {
    if (typeof v === "string") return v === "" ? [] : v.split(",");
    return (v || []).slice();
}
function aevoraTrayR22() {
    var report = [];
    panels().forEach(function (panel) {
        var top = panel.location === "top" && panel.widgets("org.aevora.home").length > 0;
        panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
            tray.currentConfigGroup = [];
            var trayId = tray.readConfig("SystrayContainmentId");
            var inner = trayId ? desktopById(trayId) : null, shape = "separate containment " + trayId;
            if (!inner || typeof inner.readConfig !== "function") { inner = tray; shape = "nested (6.8)"; }
            inner.currentConfigGroup = ["General"];
            var done = [];
            var limit = Number(inner.readConfig("aevoraAppIconLimit", -1));
            if (!(limit >= 0) || limit === AEVORA_OLD_LIMIT) {
                inner.writeConfig("aevoraAppIconLimit", AEVORA_LIMIT);
                done.push("limit " + AEVORA_LIMIT);
            }
            var shown = aevoraList(inner.readConfig("shownItems", [])), hidden = aevoraList(inner.readConfig("hiddenItems", []));
            var extra = aevoraList(inner.readConfig("extraItems", []));
            var add = AEVORA_ALWAYS;
            if (top && shown.length === 0 && hidden.length === 0) {
                add = AEVORA_TOP_SHOWN;
                hidden = AEVORA_TOP_HIDDEN.slice();
                done.push("tidy top bar");
            }
            add.forEach(function (id) {
                if (shown.indexOf(id) < 0) shown.push(id);
                if (extra.length > 0 && extra.indexOf(id) < 0) extra.push(id);
            });
            hidden = hidden.filter(function (id) {
                return add.indexOf(id) < 0 && !(top && id === "org.kde.plasma.cameraindicator");
            });
            inner.writeConfig("shownItems", shown);
            inner.writeConfig("hiddenItems", hidden);
            if (extra.length > 0) inner.writeConfig("extraItems", extra);
            done.push("shown " + shown.length + ", hidden " + hidden.length);
            // The battery's own settings: a widget of the separate containment, or on 6.8 a
            // group of the tray's own [Applets].
            var battery = null;
            if (typeof inner.widgets === "function") {
                battery = inner.widgets("org.kde.plasma.battery")[0] || null;
                if (battery) battery.currentConfigGroup = ["General"];
            } else {
                inner.currentConfigGroup = ["Applets"];
                inner.configGroups.forEach(function (id) {
                    inner.currentConfigGroup = ["Applets", id];
                    if (!battery && inner.readConfig("plugin", "") === "org.kde.plasma.battery") battery = id;
                });
                if (battery) inner.currentConfigGroup = ["Applets", battery, "Configuration", "General"];
                battery = battery ? inner : null;
            }
            if (battery) {
                battery.writeConfig("showPercentage", true);
                done.push("battery percentage");
            }
            inner.currentConfigGroup = ["General"];
            inner.reloadConfig();
            report.push((top ? "top bar" : "panel") + " tray, " + shape + ": " + done.join(", "));
        });
    });
    return report.length ? report.join("; ") : "no tray found";
}
print("aevora-tray-r22: " + aevoraTrayR22());
