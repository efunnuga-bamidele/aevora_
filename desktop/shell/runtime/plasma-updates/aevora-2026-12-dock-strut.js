// Aevora, Release eight (Dele, 6 Dec, R8-3): a maximised window stopped 130 px above the screen's
// bottom, the full height of the Aevora Dock's panel (room for its magnified icons), leaving a
// wide empty band above the resting dock. Now the dock's panel lets windows go below it, and a
// thin, invisible panel at the bottom left holding the Aevora Dock Space widget (a pixel wide, no
// background) reserves the resting dock plus a small gap instead. Plasma runs this once per user;
// it changes only Signature docks that hold the Aevora Dock (layouts/signature.js builds new
// desktops this way, and aevora-2026-12-dock.js keeps it in step when the dock is switched).
// Nothing changes unless the Aevora Dock Space is installed (knownWidgetTypes) and really added.
// Height: the resting dock plus the gap (magnify.js strutThickness(); the test checks it).
var AEVORA_DOCK_STRUT = 94;

function aevoraIsWidget(w, type) {
    return !!w && typeof w === "object" && w.type === type;
}
function aevoraIsDockPanel(panel) {
    return panel.location === "bottom" && panel.floating === true && panel.lengthMode !== "fill";
}
function aevoraStrutPanels() {
    return panels().filter(function (p) { return p.widgets("org.aevora.dockstrut").length > 0; });
}
// True once a strut panel is there (already, or added now beside the dock's panel).
function aevoraEnsureStrut(dockPanel) {
    if (aevoraStrutPanels().length > 0) return true;
    if (knownWidgetTypes.indexOf("org.aevora.dockstrut") < 0) return false;
    var strut = new Panel;
    if (typeof dockPanel.screen === "number") strut.screen = dockPanel.screen;
    strut.location = "bottom";
    strut.height = AEVORA_DOCK_STRUT;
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

var aevoraStrutChanged = 0;
panels().forEach(function (panel) {
    if (!aevoraIsDockPanel(panel) || panel.widgets("org.aevora.dock").length === 0) return;
    // Windows go below the tall panel only while a strut panel keeps them clear of the dock.
    // (Set outright: the scripting API reads this mode back as "none".)
    if (aevoraEnsureStrut(panel)) {
        panel.hiding = "windowsgobelow";
        aevoraStrutChanged++;
    }
});
print("aevora-dock-strut: " + aevoraStrutChanged);
