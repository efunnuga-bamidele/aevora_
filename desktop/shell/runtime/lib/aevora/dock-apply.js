// Aevora Dock settings, applied to its panels (R8-4, Dele 6 Dec). `aevora-dock apply` sends this
// to the desktop shell's scripting API after the dock's own geometry module (magnify.js: options,
// thickness, strutThickness), so the numbers here are the dock's. For every Signature dock holding
// the Aevora Dock: the panel's height fits the icons at the chosen size and zoom (no zoom when
// magnification is off); auto-hide hides the panel until the pointer reaches the screen's bottom
// edge and takes the strut panel away (hidden, the dock needs no room); otherwise windows go below
// the panel and the strut panel (Aevora Dock Space, R8-3) keeps them clear of the resting dock.
// Run as often as the settings change; it changes only what differs. Original Aevora work.

function aevoraIsWidget(w, type) {
    return !!w && typeof w === "object" && w.type === type;
}
function aevoraIsDockPanel(panel) {
    return panel.location === "bottom" && panel.floating === true && panel.lengthMode !== "fill";
}
function aevoraStrutPanels() {
    return panels().filter(function (p) { return p.widgets("org.aevora.dockstrut").length > 0; });
}
// A strut panel of the given height beside the dock's panel: the existing ones resized, or one
// added. True once there is one.
function aevoraStrut(dockPanel, height) {
    var have = aevoraStrutPanels();
    if (have.length > 0) {
        have.forEach(function (p) { if (p.height !== height) p.height = height; });
        return true;
    }
    if (knownWidgetTypes.indexOf("org.aevora.dockstrut") < 0) return false;
    var strut = new Panel;
    if (typeof dockPanel.screen === "number") strut.screen = dockPanel.screen;
    strut.location = "bottom";
    strut.height = height;
    strut.hiding = "none";
    strut.floating = false;
    strut.lengthMode = "fit";
    strut.alignment = "left";
    var w = strut.addWidget("org.aevora.dockstrut");
    if (!aevoraIsWidget(w, "org.aevora.dockstrut")) {
        strut.remove();
        return false;
    }
    return true;
}
// Config values come back as they were stored: booleans, or the strings a config file holds.
function aevoraBool(v, fallback) {
    if (v === undefined || v === null || v === "") return fallback;
    return !(v === false || v === "false" || v === 0 || v === "0");
}
function aevoraNumber(v, fallback) {
    var n = Number(v);
    return isFinite(n) && n > 0 ? n : fallback;
}

var aevoraApplied = 0;
panels().forEach(function (panel) {
    if (!aevoraIsDockPanel(panel)) return;
    var docks = panel.widgets("org.aevora.dock");
    if (docks.length === 0) return;
    var dock = docks[0];
    dock.currentConfigGroup = ["General"];
    var magnification = aevoraBool(dock.readConfig("magnification", true), true);
    var o = options({
        iconSize: Math.round(aevoraNumber(dock.readConfig("iconSize", 64), 64)),
        maxScale: magnification ? aevoraNumber(dock.readConfig("maxScale", 1.75), 1.75) : 1
    });
    var height = thickness(o);
    if (panel.height !== height) panel.height = height;
    if (aevoraBool(dock.readConfig("autoHide", false), false)) {
        aevoraStrutPanels().forEach(function (p) { p.remove(); });
        panel.hiding = "autohide";
    } else {
        // Windows go below the tall panel only while a strut panel keeps them clear of the dock.
        panel.hiding = aevoraStrut(panel, strutThickness(o)) ? "windowsgobelow" : "none";
    }
    aevoraApplied++;
});
print("aevora-dock: apply " + aevoraApplied);
