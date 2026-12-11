// Aevora tray cap (R19, Dele 11 Dec): at most a few background-app icons in the tray, the rest
// behind the arrow, as on Windows and macOS. Run inside plasmashell by aevora-tray-cap
// (/usr/libexec/aevora/aevora-tray-cap) through evaluateScript, prefixed with
//   var AEVORA_TRAY_APPS = [{"id": "<tray item id>", "status": "Active|Passive|NeedsAttention"}, ...];
// the application tray icons (StatusNotifierItem category ApplicationStatus or Communications) in
// the order they appeared. Plasma's own widgets (network, sound, battery, Shield, VPN, Storage and
// the rest) are not in that list and are never touched.
//
// Only trays whose General group has aevoraAppIconLimit (written by the layouts and by
// plasma-updates/aevora-2026-12-tray-cap.js) are capped. For each:
//  * an app the person set to "Always shown" (shownItems) stays shown and takes a place first;
//  * an app the person set to "Always hidden" (hiddenItems, not put there by the cap) stays hidden;
//  * the other apps that would show take the remaining places in the order they appeared; the rest
//    go into hiddenItems, and are remembered in aevoraCappedItems so they come back when a place
//    frees up. Passive apps are hidden by Plasma anyway and take no place;
//  * an app asking for attention (NeedsAttention) is never put behind the arrow (Plasma would hide
//    it there), as Windows shows alerts. One in the first places keeps its place.
// Plasma itself hides a hiddenItems entry even when it needs attention, hence the last rule.
function aevoraTrayCap(apps) {
    var rank = { "NeedsAttention": 2, "Passive": 0 };
    var byId = {}, order = [];
    apps.forEach(function (a) {  // one entry per item id; the most visible status wins
        var r = a.status in rank ? rank[a.status] : 1;
        if (!(a.id in byId)) { order.push(a.id); byId[a.id] = r; } else if (r > byId[a.id]) byId[a.id] = r;
    });
    var capped = 0, trays = 0;
    panels().forEach(function (panel) {
        panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
            var inner = desktopById(tray.readConfig("SystrayContainmentId"));
            if (!inner) return;
            inner.currentConfigGroup = ["General"];
            var limit = Number(inner.readConfig("aevoraAppIconLimit", -1));
            if (!(limit >= 0)) return;
            trays++;
            var shown = inner.readConfig("shownItems", []);
            var hidden = inner.readConfig("hiddenItems", []);
            var before = inner.readConfig("aevoraCappedItems", []);
            var disabled = inner.readConfig("disabledStatusNotifiers", []);
            var own = hidden.filter(function (id) { return before.indexOf(id) < 0; });  // the person's
            var places = limit, over = [];
            order.forEach(function (id) {
                if (shown.indexOf(id) >= 0) places--;
            });
            order.forEach(function (id) {
                if (shown.indexOf(id) >= 0 || own.indexOf(id) >= 0 || disabled.indexOf(id) >= 0) return;
                if (byId[id] === 0) return;
                if (places > 0) places--;
                else if (byId[id] < 2) over.push(id);
            });
            var next = own.concat(over);
            if (JSON.stringify(over) !== JSON.stringify(before)) inner.writeConfig("aevoraCappedItems", over);
            if (JSON.stringify(next) !== JSON.stringify(hidden)) {
                inner.writeConfig("hiddenItems", next);  // the tray takes it at once
                inner.reloadConfig();
            }
            capped += over.length;
        });
    });
    return trays + " trays, " + capped + " hidden";
}
print("aevora-tray-cap: " + aevoraTrayCap(typeof AEVORA_TRAY_APPS === "undefined" ? [] : AEVORA_TRAY_APPS));
