// Novrin rename (Jan 2027): widgets named before the rename carry over. Plasma runs this once per
// user. Every widget whose type starts with org.aevora. (on a panel or the desktop) is swapped for
// its org.novrin. twin at the same place with all of its settings (every config group); as in
// aevora-2026-12-dock.js the twin is added first and the old widget goes only once the twin is
// really there, so a twin that is not installed (knownWidgetTypes) or could not be added leaves the
// old widget as it was. Then launcher pins and Start favourites (applications:org.aevora.X.desktop)
// name the org.novrin. launcher where it exists, and each system tray's item lists and its own
// applets name the org.novrin. widgets. The rename rules (tools/rebrand/rename-map.tsv) are copied
// here, case-preserving. A second run finds nothing left to change.
// On an update kconf_update/novrin-rename.py has already renamed each widget's plugin= in the
// applets file before plasmashell starts (a widget whose plugin is missing loads as a placeholder
// that reports no type, so this script could not see it). The swap below is only a fallback for a
// widget that still reports an org.aevora. type; placeholders (no type) are never touched.
var NOVRIN_RENAME_PAIRS = [["aevora", "novrin"], ["Aevora", "Novrin"], ["AEVORA", "NOVRIN"]];
var NOVRIN_RENAME_OLD = "org.aevora.";

function novrinRenamed(text) {
    NOVRIN_RENAME_PAIRS.forEach(function (p) { text = text.split(p[0]).join(p[1]); });
    return text;
}
function novrinIsOld(text) {
    return NOVRIN_RENAME_PAIRS.some(function (p) { return text.indexOf(p[0]) >= 0; });
}
function novrinKnown(type) {
    return knownWidgetTypes.indexOf(type) >= 0;
}
function novrinList(v) {
    if (typeof v === "string") return v === "" ? [] : v.split(",");
    return (v || []).slice();
}
// Every key of every config group under path, from one widget to another.
function novrinCopyConfig(from, to, path) {
    from.currentConfigGroup = path;
    var keys = (from.configKeys || []).slice(), groups = (from.configGroups || []).slice();
    var values = keys.map(function (k) { return from.readConfig(k); });
    to.currentConfigGroup = path;
    keys.forEach(function (k, i) { to.writeConfig(k, values[i]); });
    groups.forEach(function (g) { novrinCopyConfig(from, to, path.concat([g])); });
}
function novrinSwap(containment, old, report) {
    var type = novrinRenamed(old.type);
    if (!novrinKnown(type)) {
        report.kept.push(old.type + " (" + type + " not installed)");
        return false;
    }
    var at = old.index;
    var main = containment.addWidget(type);
    if (!main || typeof main !== "object" || main.type !== type) {
        if (main && typeof main.remove === "function") main.remove();
        report.kept.push(old.type + " (" + type + " could not be added)");
        return false;
    }
    novrinCopyConfig(old, main, []);
    if (old.geometry && typeof old.geometry === "object") main.geometry = old.geometry;
    main.currentConfigGroup = ["General"];
    main.reloadConfig();
    if (at >= 0) main.index = at;
    old.remove();
    report.swapped++;
    return true;
}
// applications:org.aevora.X.desktop (or a bare org.aevora.X.desktop) names the new launcher.
function novrinPin(item) {
    if (!novrinIsOld(item)) return item;
    var id = item.replace(/^applications:/, "");
    if (id.indexOf("://") >= 0 || !/\.desktop$/.test(id)) return item;
    var exists = typeof applicationExists === "function" && applicationExists(novrinRenamed(id));
    return exists ? novrinRenamed(item) : item;
}
function novrinWidgetId(item) {
    return novrinIsOld(item) && novrinKnown(novrinRenamed(item)) ? novrinRenamed(item) : item;
}
function novrinRewriteList(widget, key, map) {
    var before = widget.readConfig(key, null);
    if (before === null || before === undefined) return false;
    var list = novrinList(before), after = list.map(map);
    if (JSON.stringify(after) === JSON.stringify(list)) return false;
    widget.writeConfig(key, after);
    return true;
}
function novrinRewriteWidget(w, report) {
    var changed = false;
    w.currentConfigGroup = ["General"];
    ["launchers", "favorites"].forEach(function (k) { if (novrinRewriteList(w, k, novrinPin)) changed = true; });
    if (w.type === "org.kde.plasma.systemtray") {
        ["shownItems", "hiddenItems", "extraItems", "knownItems"].forEach(function (k) {
            if (novrinRewriteList(w, k, novrinWidgetId)) changed = true;
        });
        w.currentConfigGroup = ["Applets"];
        (w.configGroups || []).slice().forEach(function (id) {
            w.currentConfigGroup = ["Applets", id];
            var plugin = w.readConfig("plugin", "");
            if (novrinWidgetId(plugin) !== plugin) {
                w.writeConfig("plugin", novrinWidgetId(plugin));
                changed = true;
            }
        });
    }
    if (changed) {
        w.currentConfigGroup = ["General"];
        w.reloadConfig();
        report.rewritten++;
    }
}

var novrinRenameReport = { swapped: 0, rewritten: 0, kept: [] };
panels().concat(desktops()).forEach(function (containment) {
    containment.widgets().forEach(function (w) {
        if (w.type && w.type.indexOf(NOVRIN_RENAME_OLD) === 0) novrinSwap(containment, w, novrinRenameReport);
    });
    containment.widgets().forEach(function (w) {
        if (w.type && w.type.indexOf(NOVRIN_RENAME_OLD) !== 0) novrinRewriteWidget(w, novrinRenameReport);
    });
});
print("novrin-rename: swapped " + novrinRenameReport.swapped + ", pins and tray items rewritten in " +
      novrinRenameReport.rewritten + (novrinRenameReport.kept.length ? ", kept " + novrinRenameReport.kept.join(", kept ") : ""));
