// Aevora, Dec 2026: existing desktops get the 40 px top bar and a clock in Inter 7 Regular (new
// desktops get both from the Signature layout). Plasma runs each update script once per user. Only Aevora's top bar is touched: the top panel that holds Aevora Home.
panels().forEach(function (panel) {
    if (panel.location !== "top" || panel.widgets("org.aevora.home").length === 0) return;
    if (panel.height < 40) panel.height = 40;
    panel.widgets("org.kde.plasma.digitalclock").forEach(function (clock) {
        clock.currentConfigGroup = ["Appearance"];
        clock.writeConfig("autoFontAndSize", false);
        clock.writeConfig("fontFamily", "Inter");
        clock.writeConfig("fontSize", 7);
        clock.writeConfig("fontStyleName", "Regular");
        clock.writeConfig("fontWeight", 400);
    });
});
