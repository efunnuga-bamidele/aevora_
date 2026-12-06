.pragma library
// Aevora Dock geometry: resting layout, macOS-style magnification and the panel size it needs.
// Pure functions, no QML: the dock (main.qml) calls them and tools/tests/test-dock-magnify.js
// checks them under node. Original Aevora work.
//
// Model. Every icon has a slot (icon + spacing) on a resting strip of length L. While the
// pointer is over the dock, each point x of that strip is stretched by
//     s(x) = 1 + amount * g(x - cursor),   g(t) = (1 + cos(pi * t / R)) / 2 for |t| < R, else 0
// (a raised-cosine bump R = range slots wide on each side, amount = (maxScale - 1) * zoom).
// warp(x) integrates s from 0 to x, so slots grow without ever overlapping and neighbours are
// pushed sideways. The strip is then shifted so that the point under the pointer stays under
// the pointer. The bump's area is fixed, so the dock never grows by more than
// (maxScale - 1) * R: the plasmoid reserves that much width once and never resizes the panel.

var DEFAULTS = {
    iconSize: 64,      // resting icon size, px (Dele, 6 Dec)
    spacing: 8,        // between icons, px; part of each slot, so it grows with the icon
    maxScale: 1.75,    // icon under the pointer
    range: 3,          // falloff, in slots each side of the pointer
    sidePadding: 10,   // glass beyond the first and last icon
    separator: 18,     // gap before the trash
    padTop: 8,         // glass above a resting icon
    padBottom: 14,     // glass below the icons; the running dot sits here
    headroom: 4,       // above the largest icon, inside the panel
    strutGap: 8        // between a maximised window and the resting dock (R8-3)
};

function options(o) {
    var out = {};
    for (var k in DEFAULTS) out[k] = DEFAULTS[k];
    if (o) for (var j in o) if (o[j] !== undefined && o[j] !== null) out[j] = o[j];
    if (!(out.maxScale >= 1)) out.maxScale = 1;
    return out;
}

function slot(o) {
    return o.iconSize + o.spacing;
}

// Left edge of each slot on the resting strip (strip starts at 0). The separator gap comes
// before slot sepIndex (pass -1 for none).
function restStarts(n, sepIndex, o) {
    var xs = [], x = o.sidePadding;
    for (var i = 0; i < n; i++) {
        if (i === sepIndex && i > 0) x += o.separator;
        xs.push(x);
        x += slot(o);
    }
    return xs;
}

function restLength(n, sepIndex, o) {
    if (n <= 0) return 2 * o.sidePadding;
    return o.sidePadding * 2 + n * slot(o) + (sepIndex > 0 && sepIndex < n ? o.separator : 0);
}

// Most the dock grows while magnified; the plasmoid keeps half of it free on each side.
function extraWidth(o) {
    return (o.maxScale - 1) * o.range * slot(o);
}

// Width the plasmoid asks the panel for: resting dock plus room to magnify. Constant while
// hovering, so the panel window is never resized under the pointer.
function length(n, sepIndex, o) {
    return Math.ceil(restLength(n, sepIndex, o) + extraWidth(o));
}

// Integral of g from -infinity to t.
function bump(t, r) {
    if (t <= -r) return 0;
    if (t >= r) return r;
    return (t + r) / 2 + r / (2 * Math.PI) * Math.sin(Math.PI * t / r);
}

function warp(x, cursor, amount, r) {
    return x + amount * (bump(x - cursor, r) - bump(-cursor, r));
}

// Layout of n slots for a pointer at `cursor` (resting-strip coordinates) and zoom in [0, 1].
// Returns { left, right, items: [{ x, width, scale }] } in resting-strip coordinates: x and width
// are the slot's magnified extent, scale the icon's size relative to iconSize.
function layout(n, sepIndex, cursor, zoom, o) {
    var starts = restStarts(n, sepIndex, o);
    var len = restLength(n, sepIndex, o);
    var s = slot(o);
    var z = Math.max(0, Math.min(1, Number(zoom) || 0));
    var amount = (o.maxScale - 1) * z;
    var r = o.range * s;
    var items = [];
    if (!(amount > 0) || !isFinite(cursor)) {
        for (var i = 0; i < n; i++) items.push({ x: starts[i], width: s, scale: 1 });
        return { left: 0, right: len, items: items };
    }
    var c = Math.max(0, Math.min(len, cursor));
    var offset = c - warp(c, c, amount, r);
    for (var j = 0; j < n; j++) {
        var a = warp(starts[j], c, amount, r) + offset;
        var b = warp(starts[j] + s, c, amount, r) + offset;
        items.push({ x: a, width: b - a, scale: (b - a) / s });
    }
    return { left: offset, right: warp(len, c, amount, r) + offset, items: items };
}

// Slot under a resting-strip x, or -1 (padding, separator gap or outside).
function indexAt(n, sepIndex, x, o) {
    var starts = restStarts(n, sepIndex, o);
    for (var i = 0; i < n; i++) {
        if (x >= starts[i] && x < starts[i] + slot(o)) return i;
    }
    return -1;
}

// Height of the visible glass dock.
function glassHeight(o) {
    return o.iconSize + o.padTop + o.padBottom;
}

// Height windows keep clear of the dock (R8-3): the resting glass and a small gap. The dock's own
// panel is thickness() tall but lets windows go below it; a second, invisible panel of this height
// (org.aevora.dockstrut) reserves the room. The layout and update scripts set this height.
function strutThickness(o) {
    return glassHeight(o) + o.strutGap;
}

// Panel thickness that fits the largest icon: the dock layout script sets this height.
function thickness(o) {
    return Math.max(Math.ceil(o.iconSize * o.maxScale + o.padBottom + o.headroom), glassHeight(o) + o.headroom);
}

// Largest magnification a panel of the given thickness has room for (never below 1).
function fittingScale(panelHeight, o) {
    var room = (panelHeight - o.padBottom - o.headroom) / o.iconSize;
    return Math.max(1, Math.min(o.maxScale, room));
}

// Icon scale while bouncing: a magnified icon gives up just enough size for the bounce to stay
// inside the panel (the panel only reserves the height of the zoom, Dele 6 Dec).
function bounceScale(scale, bounceHeight, panelHeight, o) {
    var cap = (panelHeight - o.padBottom - o.headroom - bounceHeight) / o.iconSize;
    return Math.min(scale, Math.max(cap, 1));
}
