// Aevora, Release five (Dele, 6 Dec): the Signature layout's dock becomes the Aevora Dock
// (org.aevora.dock: macOS-style magnification and bounce, trash built in), keeping its pins.
// Plasma runs each update script once per user; it changes only the floating bottom dock of the
// Signature layout (Classic's taskbar is not floating, Developer has no bottom panel).
// `aevora-dock classic` runs this same script with AEVORA_DOCK_TO = "classic" to go back to
// Plasma's Icons-only Task Manager with the same pins, a separator and the trash widget.
// Nothing changes unless the dock to switch to is installed (Plasma's knownWidgetTypes) and was
// really added: Plasma adds a placeholder ("Could not find requested component") for a missing one.
// Release eight (R8-3): going to the Aevora Dock also lets windows go below its panel and adds the
// strut panel (Aevora Dock Space) that keeps them clear of the resting dock; classic takes it away.
var AEVORA_DOCK_TO = (typeof AEVORA_DOCK_TO === "undefined") ? "aevora" : AEVORA_DOCK_TO;
// Tall enough for a 64 px icon magnified 1.75 times (magnify.js thickness(); the test checks it).
var AEVORA_DOCK_HEIGHT = 130;
// R8-3: the dock's panel lets windows go below it; a thin invisible panel holding the Aevora Dock
// Space widget reserves the resting dock plus a small gap (magnify.js strutThickness()).
var AEVORA_DOCK_STRUT = 94;

function aevoraDockLaunchers(widget) {
    widget.currentConfigGroup = ["General"];
    var launchers = widget.readConfig("launchers", []);
    if (typeof launchers === "string") launchers = launchers === "" ? [] : launchers.split(",");
    return launchers;
}
function aevoraDockSet(widget, values) {
    widget.currentConfigGroup = ["General"];
    for (var key in values) widget.writeConfig(key, values[key]);
    widget.reloadConfig();
}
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
function aevoraRemoveStruts() {
    aevoraStrutPanels().forEach(function (p) { p.remove(); });
}
function aevoraDockSwap(panel, to) {
    var from = to === "aevora" ? "org.kde.plasma.icontasks" : "org.aevora.dock";
    var type = to === "aevora" ? "org.aevora.dock" : "org.kde.plasma.icontasks";
    var old = panel.widgets(from);
    if (old.length !== 1 || panel.widgets(type).length > 0) {
        return false;
    }
    var launchers = aevoraDockLaunchers(old[0]);
    var at = old[0].index;
    var added = [];
    // The new dock first; the old one and its neighbours go only once it is really there.
    var main = panel.addWidget(type);
    if (!aevoraIsWidget(main, type)) {
        if (main && typeof main.remove === "function") main.remove();
        return false;
    }
    if (to === "aevora") {
        aevoraDockSet(main, {"launchers": launchers});
        added.push(main);
        // The Aevora Dock draws its own trash at the end.
        ["org.kde.plasma.trash", "org.kde.plasma.marginsseparator"].forEach(function (t) {
            panel.widgets(t).forEach(function (w) { w.remove(); });
        });
        panel.height = AEVORA_DOCK_HEIGHT;
        // Windows go below the tall panel only while a strut panel keeps them clear of the dock.
        panel.hiding = aevoraEnsureStrut(panel) ? "windowsgobelow" : "none";
    } else {
        aevoraDockSet(main, {"launchers": launchers, "iconSpacing": 2, "maxStripes": 1});
        added.push(main);
        if (panel.widgets("org.kde.plasma.trash").length === 0) {
            added.push(panel.addWidget("org.kde.plasma.marginsseparator"), panel.addWidget("org.kde.plasma.trash"));
        }
        panel.height = Math.round(gridUnit * 3.6);
        panel.hiding = "none";
        aevoraRemoveStruts();
        // The Aevora Dock gives its panel's own background back (main.qml releasePanel).
        aevoraDockSet(old[0], {"releasePanel": true});
    }
    // Same place in the panel as the widget it replaces.
    if (at >= 0) {
        added.forEach(function (w, i) { w.index = at + i; });
    }
    old[0].remove();
    return true;
}

if (knownWidgetTypes.indexOf(AEVORA_DOCK_TO === "aevora" ? "org.aevora.dock" : "org.kde.plasma.icontasks") < 0) {
    print("aevora-dock: " + AEVORA_DOCK_TO + " unavailable");
} else {
    var aevoraDockChanged = 0;
    panels().forEach(function (panel) {
        if (aevoraIsDockPanel(panel) && aevoraDockSwap(panel, AEVORA_DOCK_TO)) aevoraDockChanged++;
    });
    print("aevora-dock: " + AEVORA_DOCK_TO + " " + aevoraDockChanged);
}
