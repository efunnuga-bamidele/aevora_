// Aevora, Release thirteen: the Aevora desktop widgets (Today, System, Ask ECHO) on desktops that
// already exist; new desktops get them from the Signature and Classic layouts. Plasma runs this
// once per user. A desktop that already has any of the three keeps what it has.

// --- Aevora desktop widgets (Release thirteen; the same block in layouts/signature.js,
// layouts/classic.js and plasma-updates/aevora-2026-12-widgets.js; test-widgets.sh checks that) ---
// Today, System and Ask ECHO stacked at the right of the main screen's desktop, 340 px wide, clear
// of the top bar and of the bottom panel that keeps windows clear (the dock's strut, or Classic's
// taskbar). A desktop that already has any of the three is left alone, so running this again, or
// after a person has arranged or removed some, changes nothing. A widget that would not fit above
// the bottom panel is left for Add Widgets. Widgets this image does not have are skipped.
var AEVORA_WIDGETS = [["org.aevora.today", 410], ["org.aevora.sysmon", 230], ["org.aevora.askecho", 170]];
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
function aevoraAddDesktopWidgets() {
    var known = typeof knownWidgetTypes === "undefined" ? null : knownWidgetTypes;
    var list = desktopsForActivity(currentActivity());
    var main = list.filter(function (d) { return d.screen === 0; });
    if (main.length === 0 && list.length > 0) main = [list[0]];
    var top = aevoraPanelClearance("top"), bottom = aevoraPanelClearance("bottom"), added = 0;
    main.forEach(function (desk) {
        for (var k = 0; k < AEVORA_WIDGETS.length; k++) {
            if (desk.widgets(AEVORA_WIDGETS[k][0]).length > 0) return;
        }
        var screen = null;
        try { screen = screenGeometry(desk.screen >= 0 ? desk.screen : 0); } catch (e) { screen = null; }
        var width = screen && screen.width > 0 ? screen.width : 1920;
        var height = screen && screen.height > 0 ? screen.height : 1080;
        var x = width - AEVORA_WIDGET_WIDTH - AEVORA_WIDGET_MARGIN, y = top;
        for (var w = 0; w < AEVORA_WIDGETS.length; w++) {
            var type = AEVORA_WIDGETS[w][0], tall = AEVORA_WIDGETS[w][1];
            if (known && known.indexOf(type) < 0) continue;
            if (y + tall > height - bottom) continue;
            // addWidget's x and y count from the desktop's available area (the screen less the
            // panels' struts), not from the screen's corner: the stack starts a margin below the top bar.
            desk.addWidget(type, x, y - top + AEVORA_WIDGET_MARGIN, AEVORA_WIDGET_WIDTH, tall);
            y += tall + AEVORA_WIDGET_GAP;
            added++;
        }
    });
    return added;
}
// --- end of the Aevora desktop widgets block ---

print("aevora-widgets: " + aevoraAddDesktopWidgets());
