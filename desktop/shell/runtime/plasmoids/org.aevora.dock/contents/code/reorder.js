.pragma library
// Aevora Dock drag to reorder (Release seven, Dele 6 Dec): press an icon and drag it along the
// dock; the others slide aside to show where it lands, as on macOS. Pure functions, no QML:
// main.qml calls them and tools/tests/test-dock-reorder.js checks them under node. Slot
// positions come from magnify.js (restStarts for the resting strip, layout() for the magnified
// one); this file only decides which slot each icon takes. Original Aevora work.

// Rows a dragged row may land on. Plasma's TasksModel.move() (SortManual, separateLaunchers)
// keeps pinned apps, launchers and the windows that stand in their place, before every other
// app: a pinned app moves among the pinned ones, an open app among the open ones. pinned[i] is
// that kind for row i. Returns { lo, hi }, inclusive.
function allowedRange(pinned, from) {
    var kind = !!pinned[from], lo = from, hi = from;
    while (lo > 0 && !!pinned[lo - 1] === kind) lo--;
    while (hi < pinned.length - 1 && !!pinned[hi + 1] === kind) hi++;
    return { lo: lo, hi: hi };
}

// Slot under the pointer: the one whose resting centre is nearest to x (resting-strip
// coordinates; the magnified layout keeps the point under the pointer in place), clamped to
// [lo, hi]. starts: magnify.js restStarts(); slotWidth: magnify.js slot().
function slotAt(starts, slotWidth, x, lo, hi) {
    if (!(hi >= lo)) return lo;
    var best = lo, dist = Infinity;
    for (var i = lo; i <= hi; i++) {
        var d = Math.abs(starts[i] + slotWidth / 2 - x);
        if (d < dist) { dist = d; best = i; }
    }
    return best;
}

// Slot row i takes while row `from` is dragged to slot `to`: the dragged row takes `to`, the
// rows between slide one slot towards where it came from, the rest stay.
function slotOf(i, from, to) {
    if (from < 0 || to < 0 || from === to) return i;
    if (i === from) return to;
    if (from < to && i > from && i <= to) return i - 1;
    if (to < from && i >= to && i < from) return i + 1;
    return i;
}

// Place at a fractional slot s (an icon sliding between two slots): x, width and scale
// interpolated between the layout items around s. Whole slots give the item itself.
function placeAt(items, s) {
    var n = items ? items.length : 0;
    if (n === 0 || !isFinite(s)) return { x: 0, width: 0, scale: 1 };
    var c = Math.max(0, Math.min(n - 1, s));
    var a = Math.floor(c), b = Math.min(n - 1, a + 1), t = c - a;
    if (t === 0) return items[a];
    var p = items[a], q = items[b];
    return { x: p.x + (q.x - p.x) * t, width: p.width + (q.width - p.width) * t,
             scale: p.scale + (q.scale - p.scale) * t };
}
