// Novrin, Release eight (Dele, 6 Dec, R8-3): a maximised window stopped 130 px above the screen's
// bottom, the full height of the Novrin Dock's panel (room for its magnified icons), leaving a
// wide empty band above the resting dock. Now the dock's panel lets windows go below it, and a
// thin, invisible panel at the bottom left holding the Novrin Dock Space widget (a pixel wide, no
// background) reserves the resting dock plus a small gap instead. Plasma runs this once per user;
// it changes only Signature docks that hold the Novrin Dock (layouts/signature.js builds new
// desktops this way, and aevora-2026-12-dock.js keeps it in step when the dock is switched).
// Nothing changes unless the Novrin Dock Space is installed (knownWidgetTypes) and really added.
// Height: the resting dock plus the gap (magnify.js strutThickness(); the test checks it).
var NOVRIN_DOCK_STRUT = 94;

function novrinIsWidget(w, type) {
    return !!w && typeof w === "object" && w.type === type;
}
function novrinIsDockPanel(panel) {
    return panel.location === "bottom" && panel.floating === true && panel.lengthMode !== "fill";
}
function novrinStrutPanels() {
    return panels().filter(function (p) { return p.widgets("org.novrin.dockstrut").length > 0; });
}
// True once a strut panel is there (already, or added now beside the dock's panel).
function novrinEnsureStrut(dockPanel) {
    if (novrinStrutPanels().length > 0) return true;
    if (knownWidgetTypes.indexOf("org.novrin.dockstrut") < 0) return false;
    var strut = new Panel;
    if (typeof dockPanel.screen === "number") strut.screen = dockPanel.screen;
    strut.location = "bottom";
    strut.height = NOVRIN_DOCK_STRUT;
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

var novrinStrutChanged = 0;
panels().forEach(function (panel) {
    if (!novrinIsDockPanel(panel) || panel.widgets("org.novrin.dock").length === 0) return;
    // Windows go below the tall panel only while a strut panel keeps them clear of the dock.
    // (Set outright: the scripting API reads this mode back as "none".)
    if (novrinEnsureStrut(panel)) {
        panel.hiding = "windowsgobelow";
        novrinStrutChanged++;
    }
});
print("novrin-dock-strut: " + novrinStrutChanged);
