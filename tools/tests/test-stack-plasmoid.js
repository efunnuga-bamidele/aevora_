// Novrin Stack (R21): metadata, the folder setting, the stack.js helpers (folder to path, name,
// icons), the grid (12 newest files, newest first, Open in Dolphin) and the layouts' stacks.
// Usage: node tools/tests/test-stack-plasmoid.js
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const RT = path.join(__dirname, "../../desktop/shell/runtime");
const PKG = path.join(RT, "plasmoids/org.novrin.stack");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
const read = (p) => fs.readFileSync(path.join(PKG, p), "utf8");
const meta = JSON.parse(read("metadata.json"));
check("metadata: Plasma applet org.novrin.stack, Plasma 6",
    [meta.KPackageStructure, meta.KPlugin.Id, meta["X-Plasma-API-Minimum-Version"]], ["Plasma/Applet", "org.novrin.stack", "6.0"]);
const xml = read("contents/config/main.xml");
check("config: a String 'folder' key in General, Downloads by default",
    /<group name="General">[\s\S]*<entry name="folder" type="String">\s*<default>xdg:DOWNLOAD<\/default>/.test(xml), true);

const ctx = {};
vm.runInNewContext(read("contents/code/stack.js").replace(".pragma library", ""), ctx);
const places = { home: "/home/a", download: "/home/a/Téléchargements", documents: "/home/a/Documents" };
check("resolve: xdg names to the person's own folders, ~ to home, paths kept, empty is Downloads",
    ["xdg:DOWNLOAD", "xdg:DOCUMENTS", "~/Projects", "/srv/share", ""].map((f) => ctx.resolve(f, places)),
    ["/home/a/Téléchargements", "/home/a/Documents", "/home/a/Projects", "/srv/share", "/home/a/Téléchargements"]);
check("names and icons", [ctx.label("xdg:DOWNLOAD", "Downloads", "Documents"), ctx.label("/srv/share/", "D", "D"),
    ctx.icon("xdg:DOWNLOAD"), ctx.icon("xdg:DOCUMENTS"), ctx.icon("/srv")],
    ["Downloads", "share", "folder-download", "folder-documents", "folder"]);
check("file icons by suffix", ["a.PDF", "b.png", "c", "d.unknown"].map(ctx.iconFor),
    ["application-pdf", "image-x-generic", "text-x-generic", "text-x-generic"]);
check("12 files at most", ctx.MAX_FILES, 12);

const grid = read("contents/ui/StackGrid.qml");
check("grid: FolderListModel by last modified (newest first), files only, 12 shown, Open in Dolphin",
    [grid.includes("sortField: FolderListModel.Time"), grid.includes("showDirs: false"),
     grid.includes("visible: index < Stack.MAX_FILES"), grid.includes('i18n("Open in Dolphin")'),
     grid.includes("Qt.openUrlExternally(fileUrl)")], [true, true, true, true, true]);
const main = read("contents/ui/main.qml");
check("widget: its folder setting feeds the grid", main.includes("folder: Plasmoid.configuration.folder"), true);

// The dock's stacks setting and the Signature layout's default.
const dockXml = fs.readFileSync(path.join(RT, "plasmoids/org.novrin.dock/contents/config/main.xml"), "utf8");
check("the Novrin Dock has a 'stacks' StringList setting", /<entry name="stacks" type="StringList">/.test(dockXml), true);
const sig = fs.readFileSync(path.join(RT, "layouts/signature.js"), "utf8");
check("Signature: a new dock gets the Downloads and Documents stacks",
    [sig.includes('var NOVRIN_STACKS = ["xdg:DOWNLOAD", "xdg:DOCUMENTS"];'), sig.includes('"stacks": novrinStacks')], [true, true]);

// R22: the dock draws a stack on a faint rounded plate in theme colours, so the pale folder glyph weighs like an app icon.
const dockUi = p => fs.readFileSync(path.join(RT, "plasmoids/org.novrin.dock/contents/ui", p), "utf8");
const dockIcon = dockUi("DockIcon.qml"), dockMain = dockUi("main.qml");
check("dock: stacks use the themed folder icons and sit on a plate; app icons do not",
    [/source: Stack\.icon\(modelData\)\s*\n\s*plate: true/.test(dockMain), (dockMain.match(/plate: true/g) || []).length,
     /Rectangle \{\s*visible: icon\.plate[\s\S]*?Kirigami\.Theme\.textColor[\s\S]*?opacity: 0\.12[\s\S]*?\}/.test(dockIcon),
     /property bool plate: false/.test(dockIcon)], [true, 1, true, true]);

console.log(`stack plasmoid: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
