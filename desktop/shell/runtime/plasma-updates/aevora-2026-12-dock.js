// Aevora, Release five (Dele, 6 Dec): the Signature layout's dock becomes the Aevora Dock
// (org.aevora.dock: macOS-style magnification and bounce, trash built in), keeping its pins.
// Plasma runs each update script once per user; it changes only the floating bottom dock of the
// Signature layout (Classic's taskbar is not floating, Developer has no bottom panel).
// `aevora-dock classic` runs this same script with AEVORA_DOCK_TO = "classic" to go back to
// Plasma's Icons-only Task Manager with the same pins, a separator and the trash widget.
var AEVORA_DOCK_TO = (typeof AEVORA_DOCK_TO === "undefined") ? "aevora" : AEVORA_DOCK_TO;
// Tall enough for a 64 px icon magnified 1.75 times (magnify.js thickness(); the test checks it).
var AEVORA_DOCK_HEIGHT = 130;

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
function aevoraIsDockPanel(panel) {
    return panel.location === "bottom" && panel.floating === true && panel.lengthMode !== "fill";
}
function aevoraDockSwap(panel, to) {
    var from = to === "aevora" ? "org.kde.plasma.icontasks" : "org.aevora.dock";
    var old = panel.widgets(from);
    if (old.length !== 1 || panel.widgets(to === "aevora" ? "org.aevora.dock" : "org.kde.plasma.icontasks").length > 0) {
        return false;
    }
    var launchers = aevoraDockLaunchers(old[0]);
    var at = old[0].index;
    var added = [];
    if (to === "aevora") {
        var dock = panel.addWidget("org.aevora.dock");
        aevoraDockSet(dock, {"launchers": launchers});
        added.push(dock);
        // The Aevora Dock draws its own trash at the end.
        ["org.kde.plasma.trash", "org.kde.plasma.marginsseparator"].forEach(function (type) {
            panel.widgets(type).forEach(function (w) { w.remove(); });
        });
        panel.height = AEVORA_DOCK_HEIGHT;
    } else {
        var tasks = panel.addWidget("org.kde.plasma.icontasks");
        aevoraDockSet(tasks, {"launchers": launchers, "iconSpacing": 2, "maxStripes": 1});
        added.push(tasks);
        if (panel.widgets("org.kde.plasma.trash").length === 0) {
            added.push(panel.addWidget("org.kde.plasma.marginsseparator"), panel.addWidget("org.kde.plasma.trash"));
        }
        panel.height = Math.round(gridUnit * 3.6);
    }
    // Same place in the panel as the widget it replaces.
    if (at >= 0) {
        added.forEach(function (w, i) { w.index = at + i; });
    }
    old[0].remove();
    return true;
}

var aevoraDockChanged = 0;
panels().forEach(function (panel) {
    if (aevoraIsDockPanel(panel) && aevoraDockSwap(panel, AEVORA_DOCK_TO)) aevoraDockChanged++;
});
print("aevora-dock: " + AEVORA_DOCK_TO + " " + aevoraDockChanged);
