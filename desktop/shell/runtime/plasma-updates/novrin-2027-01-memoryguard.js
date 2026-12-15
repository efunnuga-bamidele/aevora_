// Novrin, Jan 2027 (R32): Novrin Memory Guard joins every tray on existing desktops, shown next to
// Shield and VPN. Plasma 6.8 keeps the tray's settings in the tray itself; an older Plasma in a
// separate containment named by SystrayContainmentId (R22). The person's choices win: a tray that
// lists its enabled extras gets it added to that list unless they disabled it (in knownItems but
// not extraItems), and it is shown only where it is in neither shownItems nor hiddenItems.
// Plasma runs this once per user. It prints what it did.
var NOVRIN_MG = "org.novrin.memoryguard";
function novrinMgList(v) {
    if (typeof v === "string") return v === "" ? [] : v.split(",");
    return (v || []).slice();
}
function novrinMemoryGuard() {
    var report = [];
    panels().forEach(function (panel) {
        panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
            tray.currentConfigGroup = [];
            var trayId = tray.readConfig("SystrayContainmentId");
            var inner = trayId ? desktopById(trayId) : null;
            if (!inner || typeof inner.readConfig !== "function") inner = tray;
            inner.currentConfigGroup = ["General"];
            var shown = novrinMgList(inner.readConfig("shownItems", []));
            var hidden = novrinMgList(inner.readConfig("hiddenItems", []));
            var extra = novrinMgList(inner.readConfig("extraItems", []));
            var known = novrinMgList(inner.readConfig("knownItems", []));
            if (known.indexOf(NOVRIN_MG) >= 0 && extra.indexOf(NOVRIN_MG) < 0) {
                report.push("tray: left off (disabled)");
                return;
            }
            if (extra.length > 0 && extra.indexOf(NOVRIN_MG) < 0) inner.writeConfig("extraItems", extra.concat([NOVRIN_MG]));
            if (shown.indexOf(NOVRIN_MG) < 0 && hidden.indexOf(NOVRIN_MG) < 0) inner.writeConfig("shownItems", shown.concat([NOVRIN_MG]));
            inner.reloadConfig();
            report.push("tray: added");
        });
    });
    return report.length ? report.join("; ") : "no tray found";
}
print("novrin-memoryguard: " + novrinMemoryGuard());
