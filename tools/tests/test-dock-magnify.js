// Checks the Aevora Dock's geometry (plasmoids/org.aevora.dock/contents/code/magnify.js) under
// node: magnification, sideways push, the reserved width and the panel height the layouts use;
// and its other decisions (code/dock.js): reduced motion, the bounce's pace, the pin menu entry.
// Usage: node tools/tests/test-dock-magnify.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const RT = path.join(__dirname, "../../desktop/shell/runtime");
const src = fs.readFileSync(path.join(RT, "plasmoids/org.aevora.dock/contents/code/magnify.js"), "utf8")
    .replace(/^\.pragma library$/m, "");
const M = {};
vm.runInNewContext(src, M);
let fail = 0;
function check(name, ok, detail) {
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok || detail === undefined ? "" : `: ${detail}`}`);
}
const near = (a, b, eps) => Math.abs(a - b) <= eps;
const o = M.options({});
const n = 10, sep = 9;                       // nine apps, then the trash
const len = M.restLength(n, sep, o), slot = M.slot(o);
const starts = M.restStarts(n, sep, o);
const centre = (i) => starts[i] + slot / 2;

check("defaults: 64 px icons, up to 1.75 times", o.iconSize === 64 && o.maxScale === 1.75);

let g = M.layout(n, sep, NaN, 1, o);
check("no pointer: every icon at rest", g.items.every((it, i) => it.scale === 1 && it.x === starts[i]) && g.left === 0 && g.right === len);
g = M.layout(n, sep, centre(4), 0, o);
check("zoom 0: every icon at rest", g.items.every((it) => it.scale === 1));
g = M.layout(n, sep, centre(4), 1, M.options({ maxScale: 1 }));
check("maxScale 1 (reduced motion): every icon at rest", g.items.every((it) => it.scale === 1));

g = M.layout(n, sep, centre(2), 1, o);
const sc = g.items.map((it) => it.scale);
check("icon under the pointer is magnified close to 1.75", near(sc[2], 1.75, 0.03), sc[2]);
check("falloff: neighbours smaller step by step", sc[1] < sc[2] && sc[3] < sc[2] && sc[0] < sc[1] && sc[4] < sc[3] && sc[5] < sc[4], sc.map((s) => s.toFixed(3)).join(" "));
check("falloff ends about three icons away", sc[6] === 1 && sc[9] === 1 && sc[5] > 1 && sc[5] < 1.05, sc[5]);
check("symmetric around the pointer", near(sc[1], sc[3], 1e-9) && near(sc[0], sc[4], 1e-9));
const under = g.items[2];
check("the point under the pointer stays under it", near(under.x + under.width / 2, centre(2), 1e-9));
let touching = true;
for (let i = 1; i < n; i++) {
    const prevEnd = g.items[i - 1].x + g.items[i - 1].width;
    if (i === sep ? g.items[i].x < prevEnd : !near(g.items[i].x, prevEnd, 1e-9)) touching = false;
}
check("neighbours are pushed aside: slots never overlap or open gaps", touching);
check("icons left of the pointer move left, right of it move right",
    g.items[0].x < starts[0] && g.items[5].x > starts[5] && g.items[9].x > starts[9]);

// The reserved width holds wherever the pointer is, including both ends and between icons.
const extra = M.extraWidth(o);
let worstL = 0, worstR = 0, monotonic = true;
for (let c = 0; c <= len; c += 0.5) {
    for (const z of [0.3, 1]) {
        const h = M.layout(n, sep, c, z, o);
        worstL = Math.min(worstL, h.left);
        worstR = Math.max(worstR, h.right - len);
        if (h.items.some((it, i) => i > 0 && it.x < h.items[i - 1].x)) monotonic = false;
    }
}
check("dock never grows past the reserved width on either side", worstL >= -extra / 2 - 1e-9 && worstR <= extra / 2 + 1e-9, `${worstL} ${worstR} of ${extra / 2}`);
check("icons stay in order for every pointer position", monotonic);
check("plasmoid width = resting dock + reserved magnification room", M.length(n, sep, o) === Math.ceil(len + extra));
check("pointer in the middle widens both sides by the same amount",
    (() => { const h = M.layout(n, sep, len / 2, 1, o); return near(-h.left, h.right - len, 1); })());

check("hit test: centre of icon 3 is slot 2; padding and separator gap are none",
    M.indexAt(n, sep, centre(2), o) === 2 && M.indexAt(n, sep, 1, o) === -1 && M.indexAt(n, sep, starts[sep] - 2, o) === -1);

// Height: the panel is exactly tall enough for the largest icon.
const t = M.thickness(o);
check("panel thickness fits a 1.75x icon over the dot row", t === Math.ceil(64 * 1.75 + o.padBottom + o.headroom), t);
check("a panel of that thickness allows the full zoom", M.fittingScale(t, o) === 1.75);
check("a shorter panel lowers the zoom instead of clipping", near(M.fittingScale(100, o), (100 - o.padBottom - o.headroom) / 64, 1e-9));
check("a magnified icon shrinks just enough to bounce half an icon inside the panel",
    near(M.bounceScale(1.73, 32, t, o) * 64 + 32 + o.padBottom + o.headroom, t, 1));
check("a resting icon bounces at full size", M.bounceScale(1, 32, t, o) === 1);
// R8-4: with magnification off the panel is still as tall as the glass (plus the headroom).
const flat = M.options({ maxScale: 1 });
check("no magnification: the panel still holds the whole glass", M.thickness(flat) === M.glassHeight(flat) + flat.headroom, M.thickness(flat));

// The layout scripts set the dock panel to this thickness.
for (const f of ["layouts/signature.js", "plasma-updates/aevora-2026-12-dock.js"]) {
    const text = fs.readFileSync(path.join(RT, f), "utf8");
    const m = text.match(/AEVORA_DOCK_HEIGHT = (\d+);/);
    check(`${f} sets the dock panel to ${t} px`, m !== null && Number(m[1]) === t, m && m[1]);
}
// R8-3: windows stop at the resting dock plus a small gap; the layout and update scripts set the
// strut panel (Aevora Dock Space) to this height.
const strut = M.strutThickness(o);
check("the strut panel is the resting glass plus the gap (94 px)", strut === M.glassHeight(o) + o.strutGap && strut === 94, strut);
check("the strut panel is well below the dock's own panel", strut < t, `${strut} vs ${t}`);
for (const f of ["layouts/signature.js", "plasma-updates/aevora-2026-12-dock.js", "plasma-updates/aevora-2026-12-dock-strut.js"]) {
    const text = fs.readFileSync(path.join(RT, f), "utf8");
    const m = text.match(/AEVORA_DOCK_STRUT = (\d+);/);
    check(`${f} sets the strut panel to ${strut} px`, m !== null && Number(m[1]) === strut, m && m[1]);
}
// dock.js: reduced motion, bounce pace and the pin entry.
const D = {};
vm.runInNewContext(fs.readFileSync(path.join(RT, "plasmoids/org.aevora.dock/contents/code/dock.js"), "utf8")
    .replace(/^\.pragma library$/m, ""), D);
// Plasma's Kirigami units at animation speed "instant" (AnimationDurationFactor=0): longDuration is
// clamped to 1 ms, never 0 (libplasma kirigamiplasmastyle/units.cpp).
check("animation speed instant (longDuration 1 ms) is reduced motion", D.reducedMotion(1) === true && D.reducedMotion(0) === true);
check("default speed (200 ms) and a fast one (2 ms) still move", D.reducedMotion(200) === false && D.reducedMotion(2) === false);
check("reduced motion: no bounce", D.hopDuration(1) === 0 && D.hopDuration(0) === 0);
check("default speed: one hop is three long durations", D.hopDuration(200) === 600, D.hopDuration(200));
let calm = true;
for (let d = 2; d <= 1000; d++) if (D.hopDuration(d) < 300) calm = false;
check("a fast animation speed never makes a hop shorter than 300 ms", calm && D.MIN_HOP === 300);
check("running Dolphin pinned as preferred://filemanager: neither Keep nor Remove",
    D.pinAction("applications:org.kde.dolphin.desktop", true, -1) === "");
check("app pinned under its own URL: Remove from Dock", D.pinAction("applications:org.kde.konsole.desktop", true, 2) === "remove");
check("app not pinned: Keep in Dock", D.pinAction("applications:org.kde.kate.desktop", false, -1) === "keep");
check("no launcher URL: no pin entry", D.pinAction("", false, -1) === "");
// main.qml uses these (and libplasma's destroyedChanged for the panel background).
const qml = fs.readFileSync(path.join(RT, "plasmoids/org.aevora.dock/contents/ui/main.qml"), "utf8");
check("main.qml: reduced motion from dock.js", /reducedMotion: Dock\.reducedMotion\(Kirigami\.Units\.longDuration\)/.test(qml));
check("main.qml: pin entry from the HasLauncher role", /Dock\.pinAction\(url, model\.HasLauncher === true,/.test(qml));
check("main.qml: panel background back on destroyedChanged and releasePanel",
    /function onDestroyedChanged\(destroyed\) \{ root\.removed = destroyed; \}/.test(qml) && /!Plasmoid\.configuration\.releasePanel/.test(qml));
check("main.qml: trash full only when its own folder is listed", /source: trashFiles\.full \?/.test(qml) && /full: watching && count > 0/.test(qml));
console.log(`dock-magnify: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
