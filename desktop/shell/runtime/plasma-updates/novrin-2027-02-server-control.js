// Novrin Server Control on the Server dock (Feb 2027, R44-34): a desktop made before the launcher
// existed gets it pinned once, as a new desktop's layout pins it. Installed in the Server edition
// only (build.sh); Plasma runs it once per user, so a person who unpins it later never has it back.
// The dock is the one the layouts read a person's pins from (layouts/signature.js,
// novrinCurrentPins): the Novrin Dock in a bottom panel, else Plasma's Icons-only Task Manager in
// one (the Classic taskbar). The pin goes right after the browser, or at the end when the browser
// is not pinned; a dock that already has it is left as it is. Nothing happens when the launcher
// is not installed (the Normal edition has none), so no placeholder icon is pinned. Prints what it did.
var NOVRIN_SERVER_CONTROL = "applications:org.novrin.server-control.desktop";
var NOVRIN_BROWSER = "preferred://browser";
var novrinReport = { added: 0 };

function novrinList(v) {
    if (typeof v === "string") return v === "" ? [] : v.split(",");
    return (v || []).slice();
}
function novrinDock() {
    var types = ["org.novrin.dock", "org.kde.plasma.icontasks"];
    var all = panels();
    for (var t = 0; t < types.length; t++) {
        for (var p = 0; p < all.length; p++) {
            if (all[p].location !== "bottom") continue;
            var found = all[p].widgets(types[t]);
            if (found.length > 0) return found[0];
        }
    }
    return null;
}

var novrinInstalled = typeof applicationExists === "function"
    && applicationExists(NOVRIN_SERVER_CONTROL.replace(/^applications:/, ""));
var novrinTarget = novrinInstalled ? novrinDock() : null;
if (novrinTarget) {
    novrinTarget.currentConfigGroup = ["General"];
    var novrinPins = novrinList(novrinTarget.readConfig("launchers", []));
    var novrinHas = novrinPins.some(function (p) {
        return p.replace(/^applications:/, "") === NOVRIN_SERVER_CONTROL.replace(/^applications:/, "");
    });
    if (!novrinHas) {
        var novrinAt = novrinPins.indexOf(NOVRIN_BROWSER);
        novrinPins.splice(novrinAt < 0 ? novrinPins.length : novrinAt + 1, 0, NOVRIN_SERVER_CONTROL);
        novrinTarget.writeConfig("launchers", novrinPins);
        novrinTarget.reloadConfig();
        novrinReport.added++;
    }
}
print("novrin-server-control: " + JSON.stringify(novrinReport));
