// Checks the Aevora Dock's drag to reorder (plasmoids/org.aevora.dock/contents/code/reorder.js)
// under node: which slots a dragged icon may take, the slot under the pointer, where the other
// icons slide, and the sliding positions; and how main.qml uses them (TasksModel.move, pins
// saved only for pinned apps, Escape, reduced motion, the trash).
// Usage: node tools/tests/test-dock-reorder.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const CODE = path.join(__dirname, "../../desktop/shell/runtime/plasmoids/org.aevora.dock/contents");
const load = (f) => {
    const ctx = {};
    vm.runInNewContext(fs.readFileSync(path.join(CODE, "code", f), "utf8").replace(/^\.pragma library$/m, ""), ctx);
    return ctx;
};
const M = load("magnify.js"), R = load("reorder.js");
let fail = 0;
function check(name, ok, detail) {
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok || detail === undefined ? "" : `: ${JSON.stringify(detail)}`}`);
}
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// Six pinned apps (one of them open in its place), then two open apps that are not pinned.
const pinned = [true, true, true, true, true, true, false, false];
check("a pinned app moves among the pinned apps", same(R.allowedRange(pinned, 2), { lo: 0, hi: 5 }), R.allowedRange(pinned, 2));
check("an open app moves among the open apps only", same(R.allowedRange(pinned, 7), { lo: 6, hi: 7 }), R.allowedRange(pinned, 7));
check("only pinned apps: the whole dock but the trash", same(R.allowedRange([true, true, true], 0), { lo: 0, hi: 2 }));
check("a lone open app stays where it is", same(R.allowedRange([true, false], 1), { lo: 1, hi: 1 }));

// Slot under the pointer, on the resting strip of nine apps and the trash after its gap.
const o = M.options({}), n = 10, sep = 9;
const starts = M.restStarts(n, sep, o), slot = M.slot(o);
const centre = (i) => starts[i] + slot / 2;
let exact = true;
for (let i = 0; i < 9; i++) if (R.slotAt(starts, slot, centre(i), 0, 8) !== i) exact = false;
check("pointer over an icon's centre: that slot", exact);
check("just past half way to the next icon: the next slot", R.slotAt(starts, slot, centre(3) + slot / 2 + 1, 0, 8) === 4);
check("just before half way: still this slot", R.slotAt(starts, slot, centre(3) + slot / 2 - 1, 0, 8) === 3);
check("over the trash: the last app slot (the trash stays at the end)", R.slotAt(starts, slot, centre(9), 0, 8) === 8);
check("left of the dock: the first slot", R.slotAt(starts, slot, -500, 0, 8) === 0);
check("a pinned app dragged over the open apps stops at the last pinned slot", R.slotAt(starts, slot, centre(7), 0, 5) === 5);
check("an open app dragged over the pins stops at the first open slot", R.slotAt(starts, slot, centre(1), 6, 8) === 6);

// The others slide aside: every slot is taken exactly once, the dragged icon takes the target.
function slots(count, from, to) {
    const out = [];
    for (let i = 0; i < count; i++) out.push(R.slotOf(i, from, to));
    return out;
}
check("drag right 1 -> 4: icons 2..4 slide left", same(slots(6, 1, 4), [0, 4, 1, 2, 3, 5]), slots(6, 1, 4));
check("drag left 4 -> 1: icons 1..3 slide right", same(slots(6, 4, 1), [0, 2, 3, 4, 1, 5]), slots(6, 4, 1));
check("no drag or no move: everyone in place", same(slots(4, -1, -1), [0, 1, 2, 3]) && same(slots(4, 2, 2), [0, 1, 2, 3]));
let bijective = true;
for (let f = 0; f < 7; f++) for (let t = 0; t < 7; t++) {
    const s = slots(7, f, t).slice().sort((a, b) => a - b);
    if (!same(s, [0, 1, 2, 3, 4, 5, 6]) || R.slotOf(f, f, t) !== t) bijective = false;
}
check("every from/to: each slot is taken once and the dragged icon lands on its target", bijective);
// The slots are the model's new order: TasksModel.move(from, to) puts row `from` at `to` and
// shifts the rows between, so after the drop each icon's row is the slot it already shows in.
let matchesMove = true;
for (let f = 0; f < 6; f++) for (let t = 0; t < 6; t++) {
    const rows = [0, 1, 2, 3, 4, 5], moved = rows.slice();
    moved.splice(t, 0, moved.splice(f, 1)[0]);
    for (let i = 0; i < 6; i++) if (moved[R.slotOf(i, f, t)] !== i) matchesMove = false;
}
check("the slots shown while dragging are the order TasksModel.move() gives", matchesMove);

// Positions: the magnified layout's slots, interpolated while an icon slides between two.
const g = M.layout(n, sep, centre(4), 1, o);
check("a whole slot is the layout item itself", R.placeAt(g.items, 3) === g.items[3]);
const mid = R.placeAt(g.items, 3.5);
check("half way between two slots: half way in x, width and scale",
    Math.abs(mid.x - (g.items[3].x + g.items[4].x) / 2) < 1e-9 && Math.abs(mid.scale - (g.items[3].scale + g.items[4].scale) / 2) < 1e-9);
check("no items: an empty place", same(R.placeAt([], 0), { x: 0, width: 0, scale: 1 }));
check("past the end: the last slot", R.placeAt(g.items, 42) === g.items[9]);

// main.qml and DockIcon.qml use the helper as intended.
const qml = fs.readFileSync(path.join(CODE, "ui/main.qml"), "utf8");
const icon = fs.readFileSync(path.join(CODE, "ui/DockIcon.qml"), "utf8");
check("main.qml: drop moves the row in the task model", /tasksModel\.move\(from, to\)/.test(qml));
check("main.qml: pins are saved (syncLaunchers) only when a pinned app moved",
    /if \(moved && pinnedMove\) tasksModel\.syncLaunchers\(\);/.test(qml));
check("main.qml: the allowed range comes from the pinned kind of each row", /Reorder\.allowedRange\(/.test(qml));
check("main.qml: Escape cancels the drag", /Keys\.onEscapePressed:[^\n]*endDrag\(false\)/.test(qml));
check("main.qml: the slide is off with reduced motion", /enabled: dock\.sliding && !root\.reducedMotion/.test(qml));
check("main.qml: the trash is not draggable", /id: trash[\s\S]*draggable: false/.test(qml));
check("DockIcon.qml: a drag starts only past the system drag distance", /Application\.styleHints\.startDragDistance/.test(icon));
check("DockIcon.qml: a drag is not also a click", /if \(pointer\.dragged\) return;/.test(icon));
console.log(`dock-reorder: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
