// Novrin Server desktop (Jan 2027): a desktop made by the Normal edition, moved over to Server.
// Installed in the Server edition only (build.sh); Plasma runs it once per user. Server has no ECHO
// and, on the desktop, only Plasma's CPU and Memory monitors, as its layouts make them:
//  - every Ask ECHO widget (org.novrin.askecho) goes, on panels and desktops;
//  - ECHO's pin (applications:org.novrin.echo.desktop) leaves every launcher list (the Novrin Dock,
//    Plasma's task managers) and Novrin Start's favourites;
//  - the Novrin desktop cards (Today, System, Weather, Battery and Devices) leave the desktops;
//  - the main screen's desktop gets the CPU and Memory monitors at the right, where the cards were,
//    unless it already has either (a person's own choice is kept; Plasma runs this once anyway);
//  - the Novrin Stack and Weather applets leave the panels, and the Novrin Dock its stacks.
// Panels, the launcher (Home, Start), the dock and task managers, the tray and its items (Storage
// included) and the clock stay. Prints what it did.
var NOVRIN_ECHO_PIN = "org.novrin.echo.desktop";
var NOVRIN_DESKTOP_CARDS = ["org.novrin.today", "org.novrin.sysmon", "org.novrin.askecho",
                            "org.novrin.weather", "org.novrin.power-widget"];
var NOVRIN_PANEL_EXTRAS = ["org.novrin.stack", "org.novrin.weather"];
var NOVRIN_SERVER_WIDGETS = [["org.kde.plasma.systemmonitor.cpu", 230], ["org.kde.plasma.systemmonitor.memory", 230]];
var NOVRIN_WIDGET_WIDTH = 340, NOVRIN_WIDGET_GAP = 12, NOVRIN_WIDGET_MARGIN = 24;
var novrinReport = { askecho: 0, pins: 0, cards: 0, added: 0, panel: 0 };

function novrinList(v) {
    if (typeof v === "string") return v === "" ? [] : v.split(",");
    return (v || []).slice();
}
// Drops ECHO's pin from one config key of a widget, if the key is there.
function novrinUnpin(w, key) {
    w.currentConfigGroup = ["General"];
    if ((w.configKeys || []).indexOf(key) < 0) return;
    var before = novrinList(w.readConfig(key, []));
    var after = before.filter(function (p) { return p.replace(/^applications:/, "") !== NOVRIN_ECHO_PIN; });
    if (after.length === before.length) return;
    w.writeConfig(key, after);
    w.reloadConfig();
    novrinReport.pins += before.length - after.length;
}

panels().concat(desktops()).forEach(function (c) {
    c.widgets().forEach(function (w) {
        if (w.type === "org.novrin.askecho") { w.remove(); novrinReport.askecho++; return; }
        if (w.type === "org.novrin.dock" || w.type === "org.kde.plasma.icontasks" || w.type === "org.kde.plasma.taskmanager") {
            novrinUnpin(w, "launchers");
        }
        if (w.type === "org.novrin.start") novrinUnpin(w, "favorites");
    });
});
panels().forEach(function (p) {
    p.widgets().forEach(function (w) {
        if (NOVRIN_PANEL_EXTRAS.indexOf(w.type) >= 0) { w.remove(); novrinReport.panel++; return; }
        if (w.type !== "org.novrin.dock") return;
        w.currentConfigGroup = ["General"];
        if ((w.configKeys || []).indexOf("stacks") < 0) return;
        var stacks = novrinList(w.readConfig("stacks", []));
        if (stacks.length === 0) return;
        w.writeConfig("stacks", []);
        w.reloadConfig();
        novrinReport.panel += stacks.length;
    });
});
desktops().forEach(function (d) {
    NOVRIN_DESKTOP_CARDS.forEach(function (t) {
        d.widgets(t).forEach(function (w) { w.remove(); novrinReport.cards++; });
    });
});

var novrinKnown = typeof knownWidgetTypes === "undefined" ? null : knownWidgetTypes;
var novrinMain = desktopsForActivity(currentActivity()).filter(function (d) { return d.screen === 0; });
if (novrinMain.length === 0) {  // as the layouts do: no desktop on screen 0 yet, so the first one
    var novrinAll = desktopsForActivity(currentActivity());
    if (novrinAll.length) novrinMain = [novrinAll[0]];
}
novrinMain.forEach(function (desk) {
    var has = NOVRIN_SERVER_WIDGETS.some(function (s) { return desk.widgets(s[0]).length > 0; });
    if (has) return;
    var screen = null;
    try { screen = screenGeometry(desk.screen >= 0 ? desk.screen : 0); } catch (e) { screen = null; }
    var width = screen && screen.width > 0 ? screen.width : 1920;
    // x and y count from the desktop's available area (below the top bar), as in the layouts.
    var x = width - NOVRIN_WIDGET_WIDTH - NOVRIN_WIDGET_MARGIN, y = NOVRIN_WIDGET_MARGIN;
    NOVRIN_SERVER_WIDGETS.forEach(function (s) {
        if (novrinKnown && novrinKnown.indexOf(s[0]) < 0) return;
        desk.addWidget(s[0], x, y, NOVRIN_WIDGET_WIDTH, s[1]);
        novrinReport.added++;
        y += s[1] + NOVRIN_WIDGET_GAP;
    });
});
print("novrin-server-desktop: " + JSON.stringify(novrinReport));
