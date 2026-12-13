// Novrin, Release five (Dele, 6 Dec): the Signature layout's dock becomes the Novrin Dock
// (org.novrin.dock: macOS-style magnification and bounce, trash built in), keeping its pins.
// Plasma runs each update script once per user; it changes only the floating bottom dock of the
// Signature layout (Classic's taskbar is not floating, Developer has no bottom panel).
// `novrin-dock classic` runs this same script with NOVRIN_DOCK_TO = "classic" to go back to
// Plasma's Icons-only Task Manager with the same pins, a separator and the trash widget.
// Nothing changes unless the dock to switch to is installed (Plasma's knownWidgetTypes) and was
// really added: Plasma adds a placeholder ("Could not find requested component") for a missing one.
// Release eight (R8-3): going to the Novrin Dock also lets windows go below its panel and adds the
// strut panel (Novrin Dock Space) that keeps them clear of the resting dock; classic takes it away.
var NOVRIN_DOCK_TO = (typeof NOVRIN_DOCK_TO === "undefined") ? "novrin" : NOVRIN_DOCK_TO;
// Tall enough for a 64 px icon magnified 1.75 times (magnify.js thickness(); the test checks it).
var NOVRIN_DOCK_HEIGHT = 130;
// R8-3: the dock's panel lets windows go below it; a thin invisible panel holding the Novrin Dock
// Space widget reserves the resting dock plus a small gap (magnify.js strutThickness()).
var NOVRIN_DOCK_STRUT = 94;

function novrinDockLaunchers(widget) {
    widget.currentConfigGroup = ["General"];
    var launchers = widget.readConfig("launchers", []);
    if (typeof launchers === "string") launchers = launchers === "" ? [] : launchers.split(",");
    return launchers;
}
function novrinDockSet(widget, values) {
    widget.currentConfigGroup = ["General"];
    for (var key in values) widget.writeConfig(key, values[key]);
    widget.reloadConfig();
}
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
function novrinRemoveStruts() {
    novrinStrutPanels().forEach(function (p) { p.remove(); });
}
function novrinDockSwap(panel, to) {
    var from = to === "novrin" ? "org.kde.plasma.icontasks" : "org.novrin.dock";
    var type = to === "novrin" ? "org.novrin.dock" : "org.kde.plasma.icontasks";
    var old = panel.widgets(from);
    if (old.length !== 1 || panel.widgets(type).length > 0) {
        return false;
    }
    var launchers = novrinDockLaunchers(old[0]);
    var at = old[0].index;
    var added = [];
    // The new dock first; the old one and its neighbours go only once it is really there.
    var main = panel.addWidget(type);
    if (!novrinIsWidget(main, type)) {
        if (main && typeof main.remove === "function") main.remove();
        return false;
    }
    if (to === "novrin") {
        novrinDockSet(main, {"launchers": launchers});
        added.push(main);
        // The Novrin Dock draws its own trash at the end.
        ["org.kde.plasma.trash", "org.kde.plasma.marginsseparator"].forEach(function (t) {
            panel.widgets(t).forEach(function (w) { w.remove(); });
        });
        panel.height = NOVRIN_DOCK_HEIGHT;
        // Windows go below the tall panel only while a strut panel keeps them clear of the dock.
        panel.hiding = novrinEnsureStrut(panel) ? "windowsgobelow" : "none";
    } else {
        novrinDockSet(main, {"launchers": launchers, "iconSpacing": 2, "maxStripes": 1});
        added.push(main);
        if (panel.widgets("org.kde.plasma.trash").length === 0) {
            added.push(panel.addWidget("org.kde.plasma.marginsseparator"), panel.addWidget("org.kde.plasma.trash"));
        }
        panel.height = Math.round(gridUnit * 3.6);
        panel.hiding = "none";
        novrinRemoveStruts();
        // The Novrin Dock gives its panel's own background back (main.qml releasePanel).
        novrinDockSet(old[0], {"releasePanel": true});
    }
    // Same place in the panel as the widget it replaces.
    if (at >= 0) {
        added.forEach(function (w, i) { w.index = at + i; });
    }
    old[0].remove();
    return true;
}

if (knownWidgetTypes.indexOf(NOVRIN_DOCK_TO === "novrin" ? "org.novrin.dock" : "org.kde.plasma.icontasks") < 0) {
    print("novrin-dock: " + NOVRIN_DOCK_TO + " unavailable");
} else {
    var novrinDockChanged = 0;
    panels().forEach(function (panel) {
        if (novrinIsDockPanel(panel) && novrinDockSwap(panel, NOVRIN_DOCK_TO)) novrinDockChanged++;
    });
    print("novrin-dock: " + NOVRIN_DOCK_TO + " " + novrinDockChanged);
}
