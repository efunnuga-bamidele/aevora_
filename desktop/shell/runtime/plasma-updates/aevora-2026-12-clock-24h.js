// Aevora, Dec 2026 (R7-10): the top bar clock back to 24-hour on existing desktops. On the Chuwi
// (Plasma 6.8.3, en_GB) the clock's appletsrc held use24hFormat=0 (12-hour) after Digital Clock
// Settings was closed with Time display showing "Use region defaults", and the top bar showed
// "05:55 PM" while Home's clock showed 24-hour time. New desktops get use24hFormat=2 (24-hour)
// from the Signature layout. Changed here only where the clock is at 0 and the session's own short
// time format is 24-hour (13:05 rather than 1:05 PM), so a 12-hour locale keeps its 12-hour clock.
// Only Aevora's top bar is touched: the top panel that holds Aevora Home. Plasma runs each update
// script once per user.
var aevoraLocale24 = /13/.test(new Date(2000, 0, 1, 13, 5).toLocaleTimeString());
var aevoraChanged = 0;
if (aevoraLocale24) panels().forEach(function (panel) {
    if (panel.location !== "top" || panel.widgets("org.aevora.home").length === 0) return;
    panel.widgets("org.kde.plasma.digitalclock").forEach(function (clock) {
        clock.currentConfigGroup = ["Appearance"];
        if (String(clock.readConfig("use24hFormat", "")) !== "0") return;
        clock.writeConfig("use24hFormat", 2);
        clock.reloadConfig();
        aevoraChanged++;
    });
});
print("aevora-clock-24h: " + aevoraChanged);
