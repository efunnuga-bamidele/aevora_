.pragma library
// Aevora Dock decisions that are not geometry: reduced motion, the bounce's pace and the pin entry
// of an app's menu. Pure functions, no QML: main.qml and DockIcon.qml call them and
// tools/tests/test-dock-magnify.js checks them under node. Original Aevora work.

// System Settings' animation speed "instant" (kdeglobals [KDE] AnimationDurationFactor=0) leaves
// Kirigami.Units.longDuration at 1 ms, not 0: Plasma's Kirigami units clamp it to at least 1
// (libplasma 6.8 src/declarativeimports/kirigamiplasmastyle/units.cpp:45). Plasma's own QML
// treats `longDuration > 1` as "animations on" (BusyIndicator.qml, NotificationPopup.qml).
function reducedMotion(longDuration) {
    return !(longDuration > 1);
}

// Shortest hop of the bounce (up, down and the pause), in ms: a fast animation speed shortens the
// bounce, but never into a frantic flutter.
var MIN_HOP = 300;

// One hop of the bounce, in ms (three long durations, 600 ms at the default speed); 0: no bounce.
function hopDuration(longDuration) {
    if (reducedMotion(longDuration)) return 0;
    return Math.max(MIN_HOP, longDuration * 3);
}

// The pin entry of an app's menu: "keep" (Keep in Dock), "remove" (Remove from Dock) or "" (none).
// hasLauncher is the task model's HasLauncher role: true for a running app that is pinned under
// another launcher URL too, such as Dolphin pinned as preferred://filemanager. Its own URL is not
// in the pins then (launcherPosition -1) and cannot unpin it, so the menu offers neither.
function pinAction(url, hasLauncher, launcherPosition) {
    if (!url) return "";
    if (launcherPosition >= 0) return "remove";
    return hasLauncher ? "" : "keep";
}
