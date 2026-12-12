// Aevora, Release twenty-one: the Weather and Battery and Devices cards on desktops that already
// exist, under the Release thirteen cards (Today, System, Ask ECHO) or, where they would reach the
// bottom panel, in a column to their left; new desktops get them from the Signature and Classic
// layouts. Plasma runs this once per user. Nothing already on the desktop is moved, and a desktop
// that already has either card keeps what it has, so a second run adds nothing.

// --- Aevora desktop widgets (Releases thirteen and twenty-one; the same block in layouts/signature.js,
// layouts/classic.js and plasma-updates/aevora-2026-12-weather-power.js; test-widgets.sh checks that.
// plasma-updates/aevora-2026-12-widgets.js keeps the Release thirteen block: Plasma has already run
// it on existing installs, so the twenty-one cards reach those only through the new script) ---
// Today, System and Ask ECHO (Release thirteen), then Weather and Battery and Devices (Release
// twenty-one), stacked at the right of the main screen's desktop, 340 px wide, clear of the top bar
// and of the bottom panel that keeps windows clear (the dock's strut, or Classic's taskbar). A card
// that would reach the bottom panel starts a new column to the left, at the top, as long as that
// column stays in the right half of the screen; otherwise it is left for Add Widgets. Widgets this
// image does not have are skipped. The cards come in two sets (thirteen, twenty-one): a desktop that
// already has any card of a set keeps that set as it is, so running this again, or after a person
// has arranged or removed some, changes nothing, and nothing already on the desktop is moved.
// The slots are the same whichever sets are added, so the later set lands under the earlier one.
var AEVORA_WIDGETS = [["org.aevora.today", 410, 13], ["org.aevora.sysmon", 230, 13], ["org.aevora.askecho", 170, 13],
                      ["org.aevora.weather", 190, 21], ["org.aevora.power-widget", 150, 21]];
var AEVORA_WIDGET_WIDTH = 340, AEVORA_WIDGET_GAP = 12, AEVORA_WIDGET_MARGIN = 24;
function aevoraPanelClearance(location) {
    var most = 0, all = panels();
    for (var i = 0; i < all.length; i++) {
        // The dock's tall panel lets windows go below it and sits centred, away from the widgets.
        if (all[i].location !== location || all[i].widgets("org.aevora.dock").length > 0) continue;
        most = Math.max(most, Number(all[i].height) || 0);
    }
    return most + AEVORA_WIDGET_MARGIN;
}
// Adds the cards of the given set (13 or 21), or of both when none is given; returns how many.
function aevoraAddDesktopWidgets(onlySet) {
    var known = typeof knownWidgetTypes === "undefined" ? null : knownWidgetTypes;
    var list = desktopsForActivity(currentActivity());
    var main = list.filter(function (d) { return d.screen === 0; });
    if (main.length === 0 && list.length > 0) main = [list[0]];
    var top = aevoraPanelClearance("top"), bottom = aevoraPanelClearance("bottom"), added = 0;
    main.forEach(function (desk) {
        var keep = {};
        for (var k = 0; k < AEVORA_WIDGETS.length; k++) {
            if (desk.widgets(AEVORA_WIDGETS[k][0]).length > 0) keep[AEVORA_WIDGETS[k][2]] = true;
        }
        var screen = null;
        try { screen = screenGeometry(desk.screen >= 0 ? desk.screen : 0); } catch (e) { screen = null; }
        var width = screen && screen.width > 0 ? screen.width : 1920;
        var height = screen && screen.height > 0 ? screen.height : 1080;
        var x = width - AEVORA_WIDGET_WIDTH - AEVORA_WIDGET_MARGIN, y = top;
        for (var w = 0; w < AEVORA_WIDGETS.length; w++) {
            var type = AEVORA_WIDGETS[w][0], tall = AEVORA_WIDGETS[w][1], set = AEVORA_WIDGETS[w][2];
            if (known && known.indexOf(type) < 0) continue;
            if (y + tall > height - bottom) {
                var left = x - AEVORA_WIDGET_WIDTH - AEVORA_WIDGET_GAP;
                if (left < width / 2 || top + tall > height - bottom) continue;
                x = left;
                y = top;
            }
            // addWidget's x and y count from the desktop's available area (the screen less the
            // panels' struts), not from the screen's corner: the stack starts a margin below the top bar.
            if (!keep[set] && (onlySet === undefined || onlySet === set)) {
                desk.addWidget(type, x, y - top + AEVORA_WIDGET_MARGIN, AEVORA_WIDGET_WIDTH, tall);
                added++;
            }
            y += tall + AEVORA_WIDGET_GAP;
        }
    });
    return added;
}
// --- end of the Aevora desktop widgets block ---

print("aevora-weather-power: " + aevoraAddDesktopWidgets(21));
