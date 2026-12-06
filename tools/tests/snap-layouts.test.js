// Unit tests for the Aevora Snap Layouts geometry (layouts.js). Run by
// tools/tests/test-snap-layouts.sh: node tools/tests/snap-layouts.test.js [path-to-layouts.js]
// Prints one "ok  ..." or "FAIL ..." line per case; exits non-zero on any failure.
"use strict";
const path = require("path");
const L = require(path.resolve(process.argv[2] ||
    path.join(__dirname, "../../desktop/shell/runtime/kwin-scripts/org.aevora.snaplayouts/contents/code/layouts.js")));

let failed = 0;
function check(name, cond, detail) {
    if (cond) { console.log("ok   " + name); }
    else { console.log("FAIL " + name + (detail ? ": " + detail : "")); failed++; }
}
const fmt = (r) => `${r.x},${r.y} ${r.width}x${r.height}`;
function overlap(a, b) {
    const w = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x);
    const h = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
    return w > 0 && h > 0 ? w * h : 0;
}

// Work areas: common laptop and desktop sizes with a top bar (Aevora's panel), a second
// screen to the right, a bottom panel, odd sizes, and a fractional area (fractional scaling).
const AREAS = [
    { name: "1366x768 top bar 36", a: { x: 0, y: 36, width: 1366, height: 732 } },
    { name: "1920x1080 top bar 32", a: { x: 0, y: 32, width: 1920, height: 1048 } },
    { name: "1920x1080 no panel", a: { x: 0, y: 0, width: 1920, height: 1080 } },
    { name: "2560x1440 second screen at x=1920", a: { x: 1920, y: 0, width: 2560, height: 1440 } },
    { name: "1280x800 bottom panel 44", a: { x: 0, y: 0, width: 1280, height: 756 } },
    { name: "3840x2160 top bar 40", a: { x: 0, y: 40, width: 3840, height: 2120 } },
    { name: "1001x777 odd, offset -500,13", a: { x: -500, y: 13, width: 1001, height: 777 } },
    { name: "portrait 1080x1920 top bar 32", a: { x: 0, y: 32, width: 1080, height: 1888 } },
];

check("there are 4 to 6 layouts", L.LAYOUTS.length >= 4 && L.LAYOUTS.length <= 6, L.LAYOUTS.length);
check("layout ids are unique", new Set(L.LAYOUTS.map((l) => l.id)).size === L.LAYOUTS.length);

// Zones fill the work area exactly: inside it, whole pixels, no overlap, areas add up.
for (const { name, a } of AREAS) {
    for (const layout of L.LAYOUTS) {
        const rects = L.layoutRects(a, layout);
        const label = `${layout.id} on ${name}`;
        const inside = rects.every((r) => r.width > 0 && r.height > 0 && r.x >= a.x && r.y >= a.y
            && r.x + r.width <= a.x + a.width && r.y + r.height <= a.y + a.height);
        const whole = rects.every((r) => [r.x, r.y, r.width, r.height].every(Number.isInteger));
        let overlaps = 0;
        for (let i = 0; i < rects.length; i++)
            for (let j = i + 1; j < rects.length; j++) overlaps += overlap(rects[i], rects[j]);
        const total = rects.reduce((s, r) => s + r.width * r.height, 0);
        check(`${label}: zones inside the work area`, inside, rects.map(fmt).join(" | "));
        check(`${label}: zones on whole pixels`, whole, rects.map(fmt).join(" | "));
        check(`${label}: no overlap`, overlaps === 0, `${overlaps} px overlap`);
        check(`${label}: no gaps (areas add up)`, total === a.width * a.height, `${total} vs ${a.width * a.height}`);
    }
}

// Fractional work area (fractional scaling): outer edges stay on the area, nothing spills.
{
    const a = { x: 0, y: 30.5, width: 1366.5, height: 737.5 };
    for (const layout of L.LAYOUTS) {
        const rects = L.layoutRects(a, layout);
        const total = rects.reduce((s, r) => s + r.width * r.height, 0);
        let overlaps = 0;
        for (let i = 0; i < rects.length; i++)
            for (let j = i + 1; j < rects.length; j++) overlaps += overlap(rects[i], rects[j]);
        const inside = rects.every((r) => r.x >= a.x && r.y >= a.y
            && r.x + r.width <= a.x + a.width + 1e-9 && r.y + r.height <= a.y + a.height + 1e-9);
        check(`${layout.id} on a fractional area: inside, no overlap, no gaps`,
            inside && overlaps === 0 && Math.abs(total - a.width * a.height) < 1e-6,
            `${rects.map(fmt).join(" | ")} total ${total}`);
    }
}

// Exact expected zones for one known case (catches symmetric mistakes the sums would miss).
{
    const a = { x: 0, y: 36, width: 1366, height: 732 };
    const cols = L.layoutRects(a, L.LAYOUTS.find((l) => l.id === "columns")).map(fmt).join(" | ");
    check("three columns on 1366x732+36 are 455/456/455 wide", cols === "0,36 455x732 | 455,36 456x732 | 911,36 455x732", cols);
    const q = L.layoutRects(a, L.LAYOUTS.find((l) => l.id === "quarters")).map(fmt).join(" | ");
    check("quarters on 1366x732+36", q === "0,36 683x366 | 683,36 683x366 | 0,402 683x366 | 683,402 683x366", q);
}

// Hot zone: central third, below KWin's 5 px maximise band, never inside it.
for (const { name, a } of AREAS) {
    const hz = L.hotZone(a);
    const cx = Math.round(a.x + a.width / 2);
    check(`${name}: hot zone starts below the maximise band`, hz.y > a.y + L.MAXIMISE_BAND, fmt(hz));
    check(`${name}: top-middle point opens the picker`, L.pickerVisible(a, { x: cx, y: a.y + 20 }, false));
    check(`${name}: top edge (maximise) never opens the picker`,
        !L.pickerVisible(a, { x: cx, y: a.y }, false) && !L.pickerVisible(a, { x: cx, y: a.y + L.MAXIMISE_BAND }, true));
    check(`${name}: pointer over a top panel (above the work area) does not open it`,
        !L.pickerVisible(a, { x: cx, y: a.y - 10 }, true));
    check(`${name}: top-left and top-right (quarter tiling) do not open it`,
        !L.pickerVisible(a, { x: a.x + 10, y: a.y + 20 }, false) && !L.pickerVisible(a, { x: a.x + a.width - 10, y: a.y + 20 }, false));
    check(`${name}: centre of the screen does not open it`, !L.pickerVisible(a, { x: cx, y: Math.round(a.y + a.height / 2) }, true));
    check(`${name}: hot zone is the central third`,
        hz.x === Math.round(a.x + a.width / 3) && hz.x + hz.width === Math.round(a.x + 2 * a.width / 3), fmt(hz));
}

// Stickiness: once open, moving down onto the picker keeps it; leaving it closes it.
{
    const a = { x: 0, y: 32, width: 1920, height: 1048 };
    const g = L.pickerGeometry(a);
    const below = { x: g.minis[0].x + 2, y: g.panel.y + g.panel.height - 2 };
    check("picker panel is centred and inside the work area",
        Math.abs((g.panel.x - a.x) - (a.x + a.width - g.panel.x - g.panel.width)) <= 1 && g.panel.y > a.y + L.MAXIMISE_BAND
        && g.panel.x >= a.x && g.panel.x + g.panel.width <= a.x + a.width, fmt(g.panel));
    check("one miniature per layout, none overlapping", g.minis.length === L.LAYOUTS.length
        && g.minis.every((m, i) => i === 0 || m.x >= g.minis[i - 1].x + g.minis[i - 1].width));
    check("open picker stays while the pointer is over a far miniature", L.pickerVisible(a, below, true));
    check("closed picker does not open from outside the hot zone", !L.pickerVisible(a, { x: g.minis[0].x + 2, y: g.panel.y + g.panel.height + 30 }, false));
    check("open picker closes once the pointer leaves it",
        !L.pickerVisible(a, { x: g.panel.x - L.STICKY_MARGIN - 1, y: g.panel.y + 10 }, true));
}

// Hit tests: every zone of every miniature is reachable and maps back to itself.
for (const { name, a } of AREAS) {
    const g = L.pickerGeometry(a);
    let ok = true, detail = "";
    L.LAYOUTS.forEach((layout, i) => {
        L.layoutRects(g.minis[i], layout).forEach((r, j) => {
            const p = { x: r.x + Math.floor(r.width / 2), y: r.y + Math.floor(r.height / 2) };
            const hit = L.pickerHit(a, p);
            if (!hit || hit.layout !== i || hit.zone !== j) { ok = false; detail = `${layout.id}/${j} -> ${JSON.stringify(hit)}`; }
        });
    });
    check(`${name}: each miniature zone hit-tests to itself`, ok, detail);
    check(`${name}: gap between miniatures hits nothing`,
        L.pickerHit(a, { x: g.minis[0].x + g.minis[0].width + 1, y: g.minis[0].y + 5 }) === null);
    check(`${name}: picker padding hits nothing`, L.pickerHit(a, { x: g.panel.x + 1, y: g.panel.y + 1 }) === null);
}
{
    const a = { x: 0, y: 32, width: 1920, height: 1048 };
    const m = L.pickerGeometry(a).minis[0];
    const left = L.pickerHit(a, { x: m.x + Math.floor(m.width / 2) - 1, y: m.y + 3 });
    const right = L.pickerHit(a, { x: m.x + Math.floor(m.width / 2) + 1, y: m.y + 3 });
    check("halves miniature: left of centre is zone 0, right is zone 1",
        left && right && left.zone === 0 && right.zone === 1, JSON.stringify([left, right]));
}

// Remaining space for snap assist.
{
    const idx = (id) => L.LAYOUTS.findIndex((l) => l.id === id);
    check("halves, left placed: right half remains", JSON.stringify(L.remainingZones(idx("halves"), [0])) === "[1]");
    check("quarters, top right placed: the other three remain in order",
        JSON.stringify(L.remainingZones(idx("quarters"), [1])) === "[0,2,3]");
    check("columns, all placed: nothing remains", L.remainingZones(idx("columns"), [0, 1, 2]).length === 0);
    const a = { x: 0, y: 32, width: 1920, height: 1048 };
    const rects = L.layoutRects(a, L.LAYOUTS[idx("wide-left")]);
    const rest = L.remainingZones(idx("wide-left"), [0]).map((j) => rects[j]);
    check("wide-left, wide zone placed: the right third remains, flush with it",
        rest.length === 1 && rest[0].x === rects[0].x + rects[0].width && rest[0].x + rest[0].width === a.x + a.width, rest.map(fmt).join());
}

// Candidates for snap assist: topmost first, only ordinary windows on this desktop.
{
    const w = (id, extra) => Object.assign({ id, normalWindow: true, moveable: true, resizeable: true,
        specialWindow: false, skipSwitcher: false, deleted: false, desk: 1 }, extra);
    const placed = w("placed");
    const stack = [w("bottom"), w("dock", { normalWindow: false }), w("other-desk", { desk: 2 }),
        w("fixed", { resizeable: false }), w("switcher-skip", { skipSwitcher: true }), placed,
        w("minimised", { minimized: true }), w("top")];
    const got = L.assistCandidates(stack, [placed], (x) => x.desk === 1).map((x) => x.id).join(",");
    check("assist offers ordinary windows on this desktop, topmost first, minimised included",
        got === "top,minimised,bottom", got);
    const counts = L.assistExclusionCounts(stack.concat([null, w("closed", { deleted: true })]), [placed], (x) => x.desk === 1);
    check("left-out windows are counted by reason for the log",
        JSON.stringify(counts) === JSON.stringify({ "not a normal window": 1, "on another desktop": 1,
            "fixed size or position": 1, "skips the switcher": 1, "already placed": 1, "gone": 2 }), JSON.stringify(counts));
    check("a window closed since (null or deleted) is left out, not an error",
        L.assistExclusion(null, [], () => true) === "gone" && L.assistExclusion(w("x", { deleted: true }), [], () => true) === "gone");
    check("a window on all desktops is offered", L.assistExclusion(w("all", { desk: 0 }), [], () => true) === "");
}

// What snap assist does after each step (quarters: four zones).
{
    check("zones free and windows to offer: offer the first free zone",
        JSON.stringify(L.assistNext([1, 2, 3], 4)) === JSON.stringify({ zone: 1, why: "" }));
    check("quarters after one pick, two windows left: next zone is offered",
        L.assistNext([2, 3], 2).zone === 2);
    check("every zone filled: assist ends", L.assistNext([], 3).zone === -1 && L.assistNext([], 3).why === "layout full");
    check("zones free but nothing left to offer: assist ends on purpose",
        L.assistNext([3], 0).zone === -1 && L.assistNext([3], 0).why === "no windows left to offer");
}

// A drag cancelled with Escape (window back where it started) is not placed.
{
    const start = { x: 100, y: 200, width: 800, height: 600 };
    check("drag ending where it started is a cancel", L.isCancelledDrag(start, { x: 100, y: 200, width: 800, height: 600 }));
    check("drag that moved the window is not a cancel", !L.isCancelledDrag(start, { x: 700, y: 40, width: 800, height: 600 }));
    check("drag that only resized is not a cancel", !L.isCancelledDrag(start, { x: 100, y: 200, width: 801, height: 600 }));
    check("no start geometry recorded counts as a cancel", L.isCancelledDrag(null, start));
}

// Closing the offer: the placed windows are focused only when the user finished with it here.
{
    check("closing after the last pick, Escape or a click outside focuses the layout",
        ["done", "escape", "click"].every(L.closeActivatesPlaced));
    check("switching desktop, starting a new drag or activating another window does not",
        !["desktop", "drag", "activated"].some(L.closeActivatesPlaced));
    check("an unknown reason does not focus anything", !L.closeActivatesPlaced("something else"));
}

// Another window becoming active (Alt+Tab, taskbar, a new app) closes the offer.
{
    const a = { id: "a" }, b = { id: "b" }, other = { id: "other" };
    check("another window activated while the offer is open closes it", L.dismissOnActivation(true, other, [a, b]));
    check("a window the offer placed being activated does not close it", !L.dismissOnActivation(true, b, [a, b]));
    check("no window active does not close it", !L.dismissOnActivation(true, null, [a]));
    check("nothing to close when the offer is not open", !L.dismissOnActivation(false, other, [a]));
}

// Gaps (Dele, 6 Dec): every snapped window keeps GAP px from its neighbours and from the
// work area's edges, never overlaps another, and stays inside the work area.
for (const { name, a } of AREAS) {
    for (const layout of L.LAYOUTS) {
        const wins = L.windowRects(a, layout);
        const zones = L.layoutRects(a, layout);
        let ok = true, why = "";
        wins.forEach((w, i) => {
            const z = layout.zones[i], r = zones[i];
            const expect = {
                left: z[0] <= 0 ? L.GAP : L.GAP / 2, top: z[1] <= 0 ? L.GAP : L.GAP / 2,
                right: z[2] >= 1 ? L.GAP : L.GAP / 2, bottom: z[3] >= 1 ? L.GAP : L.GAP / 2,
            };
            const got = {
                left: w.x - r.x, top: w.y - r.y,
                right: (r.x + r.width) - (w.x + w.width), bottom: (r.y + r.height) - (w.y + w.height),
            };
            for (const k of Object.keys(expect)) {
                if (Math.abs(got[k] - expect[k]) > 1e-9) { ok = false; why = `${layout.id} zone ${i} ${k} ${got[k]}`; }
            }
            if (w.x < a.x + L.GAP - 1e-9 || w.y < a.y + L.GAP - 1e-9
                || w.x + w.width > a.x + a.width - L.GAP + 1e-9 || w.y + w.height > a.y + a.height - L.GAP + 1e-9) {
                ok = false; why = `${layout.id} zone ${i} leaves the work area`;
            }
            wins.forEach((o, j) => { if (j > i && overlap(w, o) > 0) { ok = false; why = `${layout.id} ${i}/${j} overlap`; } });
        });
        check(`${name}: ${layout.id} windows keep an ${L.GAP} px gap`, ok, why);
    }
}
{   // Two halves on 1920x1080 under a 40 px bar: 8 px at the edges, 8 px between.
    const [l, r] = L.windowRects({ x: 0, y: 40, width: 1920, height: 1040 }, L.LAYOUTS[0]);
    check("halves on 1920x1080: 8 px at the edges and 8 px between",
        l.x === 8 && l.y === 48 && r.x - (l.x + l.width) === 8 && 1920 - (r.x + r.width) === 8 && 1080 - (l.y + l.height) === 8,
        `${fmt(l)} | ${fmt(r)}`);
}

console.log(`snap-layouts geometry: ${failed === 0 ? "all passed" : failed + " failed"}`);
process.exit(failed > 0 ? 1 : 0);
