.pragma library
// Aevora Dock decisions that are not geometry: reduced motion, the bounce's pace, the pin entry
// of an app's menu, and what a click does to an app with several windows (window picker). Pure functions, no QML: main.qml and DockIcon.qml call them and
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

// Several windows of one app (window picker, Dele 7 Dec: "when multiple windows are open i cant
// see them differently"). What a click on an icon does. m: the row's task model roles; windows:
// the app's windows when it has several ([{ active }], one per window; [] for one window);
// windowView: KWin's Window View effect is there (its D-Bus service is registered).
//   "none"     still starting
//   "launch"   a pinned app that is not open: start it
//   "activate" one window, not in front: bring it forward
//   "minimize" one window, in front: minimise it (the toggle)
//   "raiseAll" several windows, none in front: bring all of them forward (as before)
//   "pick"     several windows, one in front: show just them side by side (KWin Window View, as
//              Plasma's task manager does) to pick one
//   "cycle"    the same without Window View: bring the app's next window forward
function clickAction(m, windows, windowView) {
    if (m.IsStartup) return "none";
    if (m.IsLauncher) return "launch";
    if (m.IsGroupParent && windows.length >= 2) {
        if (activeWindow(windows) < 0) return "raiseAll";
        return windowView ? "pick" : "cycle";
    }
    return m.IsActive ? "minimize" : "activate";
}

// Index of the window in front, -1: none.
function activeWindow(windows) {
    for (var i = 0; i < windows.length; i++) if (windows[i].active) return i;
    return -1;
}

// The window after the one in front, wrapping round (the first when none is in front); -1: none.
function nextWindow(windows) {
    if (windows.length === 0) return -1;
    return (activeWindow(windows) + 1) % windows.length;
}

// Longest window title in the menu, in characters, before it is cut with an ellipsis.
var MENU_TITLE_MAX = 48;

// A window's entry in its app's menu: the title without the trailing " — App" (as Plasma's task
// manager tooltip does, keeping KWin's <2> that tells equal titles apart), the app's name when
// nothing is left, cut to MENU_TITLE_MAX characters, and "&" doubled (a menu reads it as a
// keyboard accelerator).
function windowMenuText(title, appName) {
    var text = String(title || "");
    if (/\s+(—|-|–)/.test(text)) {
        var counter = (text.match(/<\d+>/) || [""]).pop();
        text = (text.match(/.*(?=\s+(—|-|–))/) || [""])[0] + counter;
    }
    text = text.trim();
    if (text === "") text = String(appName || "");
    if (text.length > MENU_TITLE_MAX) text = text.slice(0, MENU_TITLE_MAX - 1).trim() + "…";
    return text.replace(/&/g, "&&");
}

// Dots under an open app: one per window, up to three (a starting app shows its one faded dot).
var MAX_DOTS = 3;
function dotCount(windowCount) {
    return Math.max(1, Math.min(MAX_DOTS, windowCount || 0));
}
