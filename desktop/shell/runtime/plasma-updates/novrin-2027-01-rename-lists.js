// Novrin rename, second pass (Jan 2027): each system tray's item lists, launcher pins and Start
// favourites name the org.novrin. widgets and launchers. Plasma runs this once per user, also
// where novrin-2027-01-rename.js already ran (Plasma records that by file name): on a Plasma 6.8
// tray that script asked desktopById for a SystrayContainmentId the tray does not have, got an
// Error object back and stopped there, before the dock's pins. Frozen from now: never rename.
// kconf_update/novrin-tray-and-pins.py does the same in the applets file before plasmashell
// starts; this is the fallback, and finds nothing left to change after it.
// Where the lists are: Plasma 6.8's tray is a containment nested in the panel's applet slot, and
// a containment's Applet::config() is its own group ([Containments][P][Applets][T]), so
// currentConfigGroup ["General"] is [Containments][P][Applets][T][General] and ["Applets", id] its
// widgets. Older Plasma keeps them on a separate containment named by the tray's
// SystrayContainmentId (lib/novrin/tray-cap.js reads both the same way). A pin's applet is not a
// containment, so its ["General"] is [Containments][P][Applets][A][Configuration][General].
// Each item with an installed twin takes the new id in place; when the old and the new id both end
// up in a list, the first stays and the later ones go. Every other item stays as it is. The rename
// rules (tools/rebrand/rename-map.tsv) are copied here, case-preserving.
var NOVRIN_LISTS_PAIRS = [["aevora", "novrin"], ["Aevora", "Novrin"], ["AEVORA", "NOVRIN"]];

function novrinListsRenamed(text) {
    NOVRIN_LISTS_PAIRS.forEach(function (p) { text = text.split(p[0]).join(p[1]); });
    return text;
}
function novrinListsIsOld(text) {
    return NOVRIN_LISTS_PAIRS.some(function (p) { return text.indexOf(p[0]) >= 0; });
}
function novrinListsSplit(v) {
    if (typeof v === "string") return v === "" ? [] : v.split(",");
    return (v || []).slice();
}
// applications:org.aevora.X.desktop (or a bare org.aevora.X.desktop) names the new launcher.
function novrinListsPin(item) {
    if (!novrinListsIsOld(item)) return item;
    var id = item.replace(/^applications:/, "");
    if (id.indexOf("://") >= 0 || !/\.desktop$/.test(id)) return item;
    var exists = typeof applicationExists === "function" && applicationExists(novrinListsRenamed(id));
    return exists ? novrinListsRenamed(item) : item;
}
function novrinListsWidgetId(item) {
    return novrinListsIsOld(item) && knownWidgetTypes.indexOf(novrinListsRenamed(item)) >= 0 ? novrinListsRenamed(item) : item;
}
function novrinListsMap(list, map) {
    var targets = list.filter(function (i) { return map(i) !== i; }).map(map);
    var out = [];
    list.map(map).forEach(function (i) {
        if (targets.indexOf(i) >= 0 && out.indexOf(i) >= 0) return;
        out.push(i);
    });
    return out;
}
function novrinListsRewrite(target, key, map) {
    var before = target.readConfig(key, null);
    if (before === null || before === undefined) return false;
    var list = novrinListsSplit(before), after = novrinListsMap(list, map);
    if (JSON.stringify(after) === JSON.stringify(list)) return false;
    target.writeConfig(key, after);
    return true;
}
// The tray cap's four keys (lib/novrin/tray-cap.js) sit in the same General group, still under the
// old prefix on a renamed machine. Each is copied to the new name when the new name is absent, value
// as read. Plasma's scripting API has no way to delete a key, so the old one stays (nothing reads
// it); a key already at the new name wins, so a second run finds nothing to do.
var NOVRIN_LISTS_CAP_KEYS = ["AppIconLimit", "CappedItems", "UserReleased", "LastWritten"];
function novrinListsCapKeys(target) {
    var changed = false;
    NOVRIN_LISTS_CAP_KEYS.forEach(function (suffix) {
        var old = NOVRIN_LISTS_PAIRS[0][0] + suffix, now = NOVRIN_LISTS_PAIRS[0][1] + suffix;
        var value = target.readConfig(old, null);
        if (value === null || value === undefined) return;
        var present = target.readConfig(now, null);
        if (present !== null && present !== undefined) return;
        target.writeConfig(now, value);
        changed = true;
    });
    return changed;
}
// The tray's own settings: the inner containment, or the tray itself (desktopById of anything but
// an id is an Error object, not null, so it is only asked for an id).
function novrinListsTrayOf(tray) {
    tray.currentConfigGroup = [];
    var trayId = tray.readConfig("SystrayContainmentId"), inner = trayId ? desktopById(trayId) : null;
    return inner && typeof inner.readConfig === "function" ? inner : tray;
}
function novrinListsTray(target) {
    var changed = false;
    target.currentConfigGroup = ["General"];
    ["shownItems", "hiddenItems", "extraItems", "knownItems"].forEach(function (k) {
        if (novrinListsRewrite(target, k, novrinListsWidgetId)) changed = true;
    });
    target.currentConfigGroup = ["Applets"];
    (target.configGroups || []).slice().forEach(function (id) {
        target.currentConfigGroup = ["Applets", id];
        var plugin = target.readConfig("plugin", "");
        if (novrinListsWidgetId(plugin) !== plugin) {
            target.writeConfig("plugin", novrinListsWidgetId(plugin));
            changed = true;
        }
    });
    target.currentConfigGroup = ["General"];
    if (novrinListsCapKeys(target)) changed = true;
    if (changed) {
        target.currentConfigGroup = ["General"];
        target.reloadConfig();
    }
    return changed;
}
function novrinListsPins(w) {
    var changed = false;
    w.currentConfigGroup = ["General"];
    ["launchers", "favorites"].forEach(function (k) { if (novrinListsRewrite(w, k, novrinListsPin)) changed = true; });
    if (changed) w.reloadConfig();
    return changed;
}

var novrinListsCount = 0;
panels().concat(desktops()).forEach(function (containment) {
    containment.widgets().forEach(function (w) {
        if (!w.type) return;  // a placeholder (its plugin is missing) is never touched
        if (w.type === "org.kde.plasma.systemtray" && novrinListsTray(novrinListsTrayOf(w))) novrinListsCount++;
        if (novrinListsPins(w)) novrinListsCount++;
    });
});
print("novrin-rename-lists: pins and tray items rewritten in " + novrinListsCount);
