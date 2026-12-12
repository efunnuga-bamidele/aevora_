// Aevora tray cap (R19, Dele 11 Dec; six from R22): at most six background-app icons in the tray, the rest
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
//
// The cap and the person share hiddenItems, so each pass first works out what the person did
// since the cap last wrote it (R19-fix). aevoraLastWritten keeps the last few lists the cap left,
// newest first, each as JSON {"hidden": [...], "capped": [...]}:
//  * an app the cap had hidden that is gone from hiddenItems was shown by the person ("Shown when
//    relevant" or "Always shown"): it goes into aevoraUserReleased and the cap never hides it again
//    (it still takes a place while visible, as an Always shown app does);
//  * an entry that is new in hiddenItems is the person's "Always hidden", with one exception: when
//    hiddenItems is exactly an older list the cap left, and every new entry is one the cap had
//    capped then, a settings dialog opened before the cap's later changes wrote back, unchanged, the
//    list it had loaded. That is undone, and the older list forgotten, so the same change made again
//    is taken as the person's. (A person who in a fresh dialog hides exactly the app the cap just
//    released, and nothing else, is read the same way once: the config cannot tell the two apart.)
// AEVORA_TRAY_RELEASE_ALL (aevora-tray-cap --release-all, run when the service stops) takes every
// entry of the cap's out of hiddenItems and leaves the person's choices as they are.
var AEVORA_TRAY_HISTORY = 5;
function aevoraTrayCap(apps, releaseAll) {
    var has = function (o, k) { return Object.prototype.hasOwnProperty.call(o, k); };
    var rank = Object.create(null);  // never an inherited name such as "constructor"
    rank.NeedsAttention = 2;
    rank.Passive = 0;
    var byId = Object.create(null), order = [];
    apps.forEach(function (a) {  // one entry per item id; the most visible status wins
        var r = has(rank, a.status) ? rank[a.status] : 1;
        if (!has(byId, a.id)) { order.push(a.id); byId[a.id] = r; } else if (r > byId[a.id]) byId[a.id] = r;
    });
    var same = function (a, b) { return JSON.stringify(a) === JSON.stringify(b); };
    var inList = function (list, id) { return list.indexOf(id) >= 0; };
    var without = function (list, drop) { return list.filter(function (id) { return !inList(drop, id); }); };
    var capped = 0, trays = 0;
    panels().forEach(function (panel) {
        panel.widgets("org.kde.plasma.systemtray").forEach(function (tray) {
            // Plasma 6.8 keeps the tray's settings in the tray itself ([Applets][<tray>][General]);
            // older Plasma in a separate containment named by SystrayContainmentId (R22).
            // desktopById(undefined) is an Error object, not null, so it is only asked for an id.
            var trayId = tray.readConfig("SystrayContainmentId"), inner = trayId ? desktopById(trayId) : null;
            if (!inner || typeof inner.readConfig !== "function") inner = tray;
            inner.currentConfigGroup = ["General"];
            var read = function (key) { return (inner.readConfig(key, []) || []).slice(); };
            var limit = Number(inner.readConfig("aevoraAppIconLimit", -1));
            var mineRead = read("aevoraCappedItems");
            if (!(limit >= 0) && !(releaseAll && mineRead.length)) return;
            if (releaseAll) limit = Infinity;
            trays++;
            var shown = read("shownItems"), hiddenRead = read("hiddenItems"), disabled = read("disabledStatusNotifiers");
            var releasedRead = read("aevoraUserReleased"), histRead = read("aevoraLastWritten");
            var hist = [];
            histRead.forEach(function (s) {
                try {
                    var h = JSON.parse(s);
                    if (h && Array.isArray(h.hidden) && Array.isArray(h.capped)) hist.push(h);
                } catch (e) { /* not ours: skip */ }
            });
            var hidden = hiddenRead.slice(), mine = mineRead.slice(), released = releasedRead.slice();
            var last = hist.length ? hist[0].hidden : hidden;
            if (!same(hidden, last)) {
                var back = without(hidden, last), k = 0;
                for (var i = 1; i < hist.length && !k; i++) if (same(hidden, hist[i].hidden)) k = i;
                var stale = k > 0 && back.length > 0 && back.every(function (id) {
                    return inList(hist[k].capped, id) && !inList(released, id);
                });
                if (stale) {  // an unchanged write-back from a dialog opened earlier: not the person's
                    hidden = last.slice();
                    hist = hist.slice(0, k);
                } else {      // the person's own change: a capped app they showed is theirs now
                    mine.forEach(function (id) {
                        if (!inList(hidden, id) && !inList(released, id)) released.push(id);
                    });
                    mine = mine.filter(function (id) { return inList(hidden, id); });
                }
            }
            var own = without(hidden, mine);  // the person's
            var places = limit, over = [];
            order.forEach(function (id) {
                if (inList(shown, id) || (inList(released, id) && byId[id] > 0 && !inList(own, id)
                                          && !inList(disabled, id))) places--;
            });
            order.forEach(function (id) {
                if (inList(shown, id) || inList(own, id) || inList(disabled, id) || inList(released, id)) return;
                if (byId[id] === 0) return;
                if (places > 0) places--;
                else if (byId[id] < 2) over.push(id);
            });
            var next = own.concat(over);
            if (!hist.length || !same(next, hist[0].hidden) || !same(over, hist[0].capped))
                hist = [{ hidden: next, capped: over }].concat(hist).slice(0, AEVORA_TRAY_HISTORY);
            var histNext = hist.map(function (h) { return JSON.stringify(h); });
            if (!same(over, mineRead)) inner.writeConfig("aevoraCappedItems", over);
            if (!same(released, releasedRead)) inner.writeConfig("aevoraUserReleased", released);
            if (!same(histNext, histRead)) inner.writeConfig("aevoraLastWritten", histNext);
            if (!same(next, hiddenRead)) {
                inner.writeConfig("hiddenItems", next);  // the tray takes it at once
                inner.reloadConfig();
            }
            capped += over.length;
        });
    });
    return trays + " trays, " + capped + " hidden";
}
print("aevora-tray-cap: " + aevoraTrayCap(typeof AEVORA_TRAY_APPS === "undefined" ? [] : AEVORA_TRAY_APPS,
                                          typeof AEVORA_TRAY_RELEASE_ALL !== "undefined" && AEVORA_TRAY_RELEASE_ALL === true));
