// Novrin Dock settings, applied to its panels (R8-4, Dele 6 Dec). `novrin-dock apply` sends this
// to the desktop shell's scripting API after the dock's own geometry module (magnify.js: options,
// thickness, strutThickness), so the numbers here are the dock's. For every Signature dock holding
// the Novrin Dock: the panel's height fits the icons at the chosen size and zoom (no zoom when
// magnification is off); auto-hide hides the panel until the pointer reaches the screen's bottom
// edge and takes the strut panel away (hidden, the dock needs no room); otherwise windows go below
// the panel and the strut panel (Novrin Dock Space, R8-3) keeps them clear of the resting dock.
// Run as often as the settings change; it changes only what differs. Original Novrin work.

function novrinIsWidget(w, type) {
    return !!w && typeof w === "object" && w.type === type;
}
function novrinIsDockPanel(panel) {
    return panel.location === "bottom" && panel.floating === true && panel.lengthMode !== "fill";
}
function novrinStrutPanels() {
    return panels().filter(function (p) { return p.widgets("org.novrin.dockstrut").length > 0; });
}
// A strut panel of the given height beside the dock's panel: the existing ones resized, or one
// added. True once there is one.
function novrinStrut(dockPanel, height) {
    var have = novrinStrutPanels();
    if (have.length > 0) {
        have.forEach(function (p) { if (p.height !== height) p.height = height; });
        return true;
    }
    if (knownWidgetTypes.indexOf("org.novrin.dockstrut") < 0) return false;
    var strut = new Panel;
    if (typeof dockPanel.screen === "number") strut.screen = dockPanel.screen;
    strut.location = "bottom";
    strut.height = height;
    strut.hiding = "none";
    strut.floating = false;
    strut.lengthMode = "fit";
    strut.alignment = "left";
    var w = strut.addWidget("org.novrin.dockstrut");
    if (!novrinIsWidget(w, "org.novrin.dockstrut")) {
        strut.remove();
        return false;
    }
    return true;
}
// Config values come back as they were stored: booleans, or the strings a config file holds.
function novrinBool(v, fallback) {
    if (v === undefined || v === null || v === "") return fallback;
    return !(v === false || v === "false" || v === 0 || v === "0");
}
function novrinNumber(v, fallback) {
    var n = Number(v);
    return isFinite(n) && n > 0 ? n : fallback;
}

var novrinApplied = 0;
panels().forEach(function (panel) {
    if (!novrinIsDockPanel(panel)) return;
    var docks = panel.widgets("org.novrin.dock");
    if (docks.length === 0) return;
    var dock = docks[0];
    dock.currentConfigGroup = ["General"];
    var magnification = novrinBool(dock.readConfig("magnification", true), true);
    var o = options({
        iconSize: Math.round(novrinNumber(dock.readConfig("iconSize", 64), 64)),
        maxScale: magnification ? novrinNumber(dock.readConfig("maxScale", 1.75), 1.75) : 1
    });
    var height = thickness(o);
    if (panel.height !== height) panel.height = height;
    if (novrinBool(dock.readConfig("autoHide", false), false)) {
        novrinStrutPanels().forEach(function (p) { p.remove(); });
        panel.hiding = "autohide";
    } else {
        // Windows go below the tall panel only while a strut panel keeps them clear of the dock.
        panel.hiding = novrinStrut(panel, strutThickness(o)) ? "windowsgobelow" : "none";
    }
    novrinApplied++;
});
print("novrin-dock: apply " + novrinApplied);
