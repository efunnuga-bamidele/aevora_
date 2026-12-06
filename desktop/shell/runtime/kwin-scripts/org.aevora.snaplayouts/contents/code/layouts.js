// Aevora Snap Layouts: geometry and decisions for the layout picker (D10) and snap
// assist (D11), kept out of QML so they can be unit-tested.
// Plain JavaScript with no QML or KWin dependency, so the same file is imported by the
// KWin script (contents/ui/main.qml) and loaded by node in tools/tests/test-snap-layouts.sh.
// Rectangles are plain objects {x, y, width, height} in KWin's logical coordinates; points
// are {x, y}. Original Aevora work, GPL-2.0-or-later.

// The layouts offered, in picker order. A zone is [left, top, right, bottom] as fractions
// of the work area. Shared edges use the same fraction, so neighbours meet exactly.
var LAYOUTS = [
    { id: "halves", name: "Halves",
      zones: [[0, 0, 1 / 2, 1], [1 / 2, 0, 1, 1]] },
    { id: "wide-left", name: "Two thirds and one third",
      zones: [[0, 0, 2 / 3, 1], [2 / 3, 0, 1, 1]] },
    { id: "wide-right", name: "One third and two thirds",
      zones: [[0, 0, 1 / 3, 1], [1 / 3, 0, 1, 1]] },
    { id: "columns", name: "Three columns",
      zones: [[0, 0, 1 / 3, 1], [1 / 3, 0, 2 / 3, 1], [2 / 3, 0, 1, 1]] },
    { id: "main-stack", name: "Half and two quarters",
      zones: [[0, 0, 1 / 2, 1], [1 / 2, 0, 1, 1 / 2], [1 / 2, 1 / 2, 1, 1]] },
    { id: "quarters", name: "Quarters",
      zones: [[0, 0, 1 / 2, 1 / 2], [1 / 2, 0, 1, 1 / 2], [0, 1 / 2, 1 / 2, 1], [1 / 2, 1 / 2, 1, 1]] }
];

// KWin maximises a dragged window when the pointer is within 5 px of the top of the
// maximise area (ElectricBorderMaximize). The picker never shows in that band, and a small
// gap below it keeps the two from flickering against each other.
var MAXIMISE_BAND = 5;
var HOT_GAP = 3;
// The picker appears when the pointer is in the central third of the work area, in a band
// HOT_DEPTH px deep just below the maximise band.
var HOT_DEPTH = 56;
// Once shown, the picker stays while the pointer is over it or within this margin of it.
var STICKY_MARGIN = 24;
// Picker look: miniature size limit, gap between miniatures, padding round them.
var MINI_MAX_WIDTH = 120;
var MINI_GAP = 12;
var PICKER_PADDING = 12;

// One edge of a zone: outer edges are the work area's own, inner edges whole pixels.
function edge(start, length, fraction) {
    if (fraction <= 0) return start;
    if (fraction >= 1) return start + length;
    return Math.round(start + length * fraction);
}

function zoneRect(area, zone) {
    var left = edge(area.x, area.width, zone[0]);
    var top = edge(area.y, area.height, zone[1]);
    var right = edge(area.x, area.width, zone[2]);
    var bottom = edge(area.y, area.height, zone[3]);
    return { x: left, y: top, width: right - left, height: bottom - top };
}

function layoutRects(area, layout) {
    return layout.zones.map(function (zone) { return zoneRect(area, zone); });
}

// Space round snapped windows (Dele, 6 Dec: "hard to see the border separating" them): GAP px
// between neighbours and at the work area's edges, as on Windows 11 and macOS. Each window
// gives up half a gap on inner edges and a whole gap on outer ones, so every gap is GAP wide.
var GAP = 8;
function windowRect(area, zone) {
    var r = zoneRect(area, zone);
    var left = zone[0] <= 0 ? GAP : GAP / 2;
    var top = zone[1] <= 0 ? GAP : GAP / 2;
    var right = zone[2] >= 1 ? GAP : GAP / 2;
    var bottom = zone[3] >= 1 ? GAP : GAP / 2;
    return { x: r.x + left, y: r.y + top, width: r.width - left - right, height: r.height - top - bottom };
}
function windowRects(area, layout) {
    return layout.zones.map(function (zone) { return windowRect(area, zone); });
}

function contains(rect, point) {
    return point.x >= rect.x && point.x < rect.x + rect.width
        && point.y >= rect.y && point.y < rect.y + rect.height;
}

function inflate(rect, margin) {
    return { x: rect.x - margin, y: rect.y - margin,
             width: rect.width + 2 * margin, height: rect.height + 2 * margin };
}

// Where the pointer must be, while dragging a window, for the picker to appear.
function hotZone(area) {
    var left = edge(area.x, area.width, 1 / 3);
    var right = edge(area.x, area.width, 2 / 3);
    return { x: left, y: area.y + MAXIMISE_BAND + 1 + HOT_GAP, width: right - left, height: HOT_DEPTH };
}

// True when the pointer is where KWin will maximise the dragged window on release.
function inMaximiseBand(area, point) {
    return point.y <= area.y + MAXIMISE_BAND;
}

// The picker panel and one miniature per layout, centred at the top of the work area
// (inside the hot zone, below the maximise band). Miniatures keep the work area's shape.
function pickerGeometry(area, count) {
    var n = count === undefined ? LAYOUTS.length : count;
    var fit = Math.floor((area.width * 0.9 - 2 * PICKER_PADDING - (n - 1) * MINI_GAP) / n);
    var miniWidth = Math.max(24, Math.min(MINI_MAX_WIDTH, fit));
    var miniHeight = Math.max(16, Math.round(miniWidth * area.height / area.width));
    var width = n * miniWidth + (n - 1) * MINI_GAP + 2 * PICKER_PADDING;
    var height = miniHeight + 2 * PICKER_PADDING;
    var panel = { x: Math.round(area.x + (area.width - width) / 2),
                  y: Math.round(area.y + MAXIMISE_BAND + 1 + HOT_GAP), width: width, height: height };
    var minis = [];
    for (var i = 0; i < n; ++i) {
        minis.push({ x: panel.x + PICKER_PADDING + i * (miniWidth + MINI_GAP),
                     y: panel.y + PICKER_PADDING, width: miniWidth, height: miniHeight });
    }
    return { panel: panel, minis: minis };
}

// Whether the picker should be showing for this pointer position. `wasVisible` gives the
// picker some stickiness: once open, it stays while the pointer is on or near it.
function pickerVisible(area, point, wasVisible) {
    if (inMaximiseBand(area, point)) return false;
    if (point.x < area.x || point.x >= area.x + area.width) return false;
    if (contains(hotZone(area), point)) return true;
    return !!wasVisible && contains(inflate(pickerGeometry(area).panel, STICKY_MARGIN), point);
}

// The layout and zone under the pointer in the picker, or null.
function pickerHit(area, point) {
    var minis = pickerGeometry(area).minis;
    for (var i = 0; i < minis.length; ++i) {
        if (!contains(minis[i], point)) continue;
        var rects = layoutRects(minis[i], LAYOUTS[i]);
        for (var j = 0; j < rects.length; ++j) {
            if (contains(rects[j], point)) return { layout: i, zone: j };
        }
    }
    return null;
}

// The zones of a layout still free, in order, given the indices already filled.
function remainingZones(layoutIndex, filled) {
    var out = [];
    for (var j = 0; j < LAYOUTS[layoutIndex].zones.length; ++j) {
        if (filled.indexOf(j) < 0) out.push(j);
    }
    return out;
}

// Why snap assist leaves a window out of the offer, or "" when it may offer it. It offers
// ordinary, movable, resizable windows on this desktop not already placed (minimised too).
function assistExclusion(w, placed, onDesktop) {
    if (!w || w.deleted) return "gone";
    if (!w.normalWindow || w.specialWindow) return "not a normal window";
    if (w.skipSwitcher) return "skips the switcher";
    if (!w.moveable || !w.resizeable) return "fixed size or position";
    if (placed.indexOf(w) >= 0) return "already placed";
    if (!onDesktop(w)) return "on another desktop";
    return "";
}

// Windows snap assist may offer, topmost first. `stacking` is bottom-to-top as KWin gives it.
function assistCandidates(stacking, placed, onDesktop) {
    var out = [];
    for (var i = stacking.length - 1; i >= 0; --i) {
        if (assistExclusion(stacking[i], placed, onDesktop) === "") out.push(stacking[i]);
    }
    return out;
}

// How many windows were left out of the offer, by reason (for the script's log line).
function assistExclusionCounts(stacking, placed, onDesktop) {
    var counts = {};
    for (var i = 0; i < stacking.length; ++i) {
        var why = assistExclusion(stacking[i], placed, onDesktop);
        if (why !== "") counts[why] = (counts[why] || 0) + 1;
    }
    return counts;
}

// What snap assist does next: offer the first free zone, or end. It ends when every zone is
// filled, or, on purpose, when zones are free but no window is left to offer: that space
// then stays empty.
function assistNext(freeZones, candidateCount) {
    if (freeZones.length === 0) return { zone: -1, why: "layout full" };
    if (candidateCount === 0) return { zone: -1, why: "no windows left to offer" };
    return { zone: freeZones[0], why: "" };
}

// A drag cancelled with Escape: KWin puts the window back where it started and then reports
// the move as finished, so a frame geometry unchanged since the drag began means cancelled,
// and the window is not placed in a layout.
function isCancelledDrag(startGeom, endGeom) {
    if (!startGeom || !endGeom) return true;
    return startGeom.x === endGeom.x && startGeom.y === endGeom.y
        && startGeom.width === endGeom.width && startGeom.height === endGeom.height;
}

// Whether closing snap assist for `reason` raises and focuses the windows it placed: only
// when the user finished with the offer itself (the last pick, Escape, a click outside it).
// Not when they went elsewhere (another desktop, a new drag, another window activated by
// Alt+Tab or the taskbar): focusing the layout then would pull them back.
var CLOSE_ACTIVATES = { done: true, escape: true, click: true, desktop: false, drag: false, activated: false };
function closeActivatesPlaced(reason) {
    return CLOSE_ACTIVATES[reason] === true;
}

// Whether a window becoming active closes the offer: the user switched to a window. The
// windows the offer placed do not count (the script focuses them itself on closing), nor
// does "no window active".
function dismissOnActivation(assistOpen, activated, placed) {
    if (!assistOpen || !activated) return false;
    return placed.indexOf(activated) < 0;
}

if (typeof module !== "undefined") {
    module.exports = {
        LAYOUTS: LAYOUTS, MAXIMISE_BAND: MAXIMISE_BAND, HOT_GAP: HOT_GAP, HOT_DEPTH: HOT_DEPTH,
        STICKY_MARGIN: STICKY_MARGIN, edge: edge, zoneRect: zoneRect, layoutRects: layoutRects,
        GAP: GAP, windowRect: windowRect, windowRects: windowRects,
        contains: contains, inflate: inflate, hotZone: hotZone, inMaximiseBand: inMaximiseBand,
        pickerGeometry: pickerGeometry, pickerVisible: pickerVisible, pickerHit: pickerHit,
        remainingZones: remainingZones, assistExclusion: assistExclusion,
        assistCandidates: assistCandidates, assistExclusionCounts: assistExclusionCounts,
        assistNext: assistNext, isCancelledDrag: isCancelledDrag,
        closeActivatesPlaced: closeActivatesPlaced, dismissOnActivation: dismissOnActivation
    };
}
