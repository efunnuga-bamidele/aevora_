// Aevora Start's category chips and Recent files (R21): chips.js maps each chip to freedesktop
// Categories=, its shell command run over fixture XDG directories (precedence, sub-directories,
// Flatpak's symlinked entries) and parsed, and main.qml's use of both.
// Usage: node tools/tests/test-start-chips.js
"use strict";
const fs = require("fs"), os = require("os"), path = require("path"), vm = require("vm");
const { execFileSync } = require("child_process");
const PKG = path.join(__dirname, "../../desktop/shell/runtime/plasmoids/org.aevora.start");
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
const read = (p) => fs.readFileSync(path.join(PKG, p), "utf8");
const ctx = {};
vm.runInNewContext(read("contents/code/chips.js").replace(".pragma library", ""), ctx);

// --- the mapping --------------------------------------------------------------------------------
check("chips in order: All, Internet, Office, Media, Development, AI, System, Utilities, Games",
    ctx.CHIPS.map((c) => c.label), ["All", "Internet", "Office", "Media", "Development", "AI", "System", "Utilities", "Games"]);
check("each chip's Categories=",
    Object.fromEntries(ctx.CHIPS.map((c) => [c.id, c.categories])),
    { all: [], internet: ["Network"], office: ["Office"], media: ["AudioVideo", "Audio", "Video", "Graphics"],
      development: ["Development"], ai: ["X-Aevora-AI"], system: ["System", "Settings"],
      utilities: ["Utility", "FileTools", "Accessibility"], games: ["Game"] });
const apps = {
    firefox: ["Network", "WebBrowser"], writer: ["Office", "WordProcessor"], vlc: ["AudioVideo", "Player"],
    elisa: ["Qt", "KDE", "Audio"], kdenlive: ["Video", "AudioVideo"], gimp: ["Graphics", "2DGraphics"],
    kate: ["Qt", "KDE", "Utility", "TextEditor", "Development"], konsole: ["System", "TerminalEmulator"],
    settings: ["Qt", "KDE", "Settings"], chess: ["Game", "BoardGame"], none: [],
    gemini: ["Network", "X-Aevora-AI"], calc: ["Qt", "KDE", "Utility", "Calculator"], ark: ["Utility", "Archiving"],
    krusader: ["System", "FileTools", "FileManager"], magnifier: ["Accessibility"],
};
const inChip = (id) => Object.keys(apps).filter((a) => ctx.matches(id, apps[a]));
check("All shows every app, also one without categories", inChip("all"), Object.keys(apps));
check("Internet", inChip("internet"), ["firefox", "gemini"]);
check("Office", inChip("office"), ["writer"]);
check("Media: audio, video and graphics apps", inChip("media"), ["vlc", "elisa", "kdenlive", "gimp"]);
// R21: the Netflix web app's own entry lands in Media (and only there besides All).
const netflix = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/applications/org.aevora.netflix.desktop"), "utf8")
    .match(/^Categories=(.*)$/m)[1].split(";").filter(Boolean);
check("Netflix's entry is in Media", ctx.CHIPS.filter((c) => c.id !== "all" && ctx.matches(c.id, netflix)).map((c) => c.id), ["media"]);
check("Development", inChip("development"), ["kate"]);
check("AI: apps with X-Aevora-AI", inChip("ai"), ["gemini"]);
check("Utilities: Utility, FileTools and Accessibility", inChip("utilities"), ["kate", "calc", "ark", "krusader", "magnifier"]);
// The web AI apps carry X-Aevora-AI (so they land in AI); VS Code is an editor, not in AI.
const rt = path.join(__dirname, "../../desktop/shell/runtime");
const catsOf = (rel) => fs.readFileSync(path.join(rt, rel), "utf8").match(/^Categories=(.*)$/m)[1].split(";").filter(Boolean);
for (const n of ["gemini", "deepseek", "copilot", "perplexity"]) {
    check(`${n} web app is in the AI chip`, ctx.matches("ai", catsOf(`ai/applications/org.aevora.ai.${n}.desktop`)), true);
}
check("VS Code is not in the AI chip", ctx.matches("ai", catsOf("applications/org.aevora.vscode.desktop")), false);
check("System: system tools and settings", inChip("system"), ["konsole", "settings", "krusader"]);
check("Games", inChip("games"), ["chess"]);
check("an unknown chip is All; no categories match no chip but All",
    [ctx.matches("nope", []), ctx.matches("media", undefined)], [true, false]);

check("Kicker's favoriteId to the desktop id",
    ["applications:org.kde.kate.desktop", "org.kde.kate.desktop", undefined].map(ctx.desktopId),
    ["org.kde.kate.desktop", "org.kde.kate.desktop", ""]);

// --- the command over fixture XDG directories, then parse ------------------------------------
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "aevora-start-chips-"));
try {
    const entry = (dir, rel, cats) => {
        const f = path.join(dir, "applications", rel);
        fs.mkdirSync(path.dirname(f), { recursive: true });
        // An action's own Categories= after the entry's: -m1 keeps the entry's.
        fs.writeFileSync(f, `[Desktop Entry]\nType=Application\nName=${rel}\n`
            + (cats === null ? "" : `Categories=${cats}\n\n[Desktop Action new]\nCategories=Game;\n`));
        return f;
    };
    const home = path.join(tmp, "home"), local = path.join(home, ".local/share");
    const usr = path.join(tmp, "usr/share"), extra = path.join(tmp, "opt/share");
    const flat = path.join(local, "flatpak/exports/share"), store = path.join(tmp, "flatpak-app");
    entry(local, "org.kde.kate.desktop", "Office;");                       // the person's own copy wins
    entry(usr, "org.kde.kate.desktop", "Qt;KDE;Utility;TextEditor;Development;");
    entry(usr, "org.mozilla.firefox.desktop", "Network;WebBrowser;");
    entry(usr, "kde4/oldapp.desktop", "Game;");                            // id kde4-oldapp.desktop
    entry(usr, "nocats.desktop", null);
    fs.writeFileSync(path.join(usr, "applications/readme.txt"), "Categories=Network;\n");
    entry(extra, "org.kde.konsole.desktop", "System;TerminalEmulator;");
    // Flatpak exports its entries as symlinks into the app's own tree.
    const target = entry(store, "org.videolan.VLC.desktop", "AudioVideo;Player;");
    fs.mkdirSync(path.join(flat, "applications"), { recursive: true });
    fs.symlinkSync(target, path.join(flat, "applications/org.videolan.VLC.desktop"));
    const out = execFileSync("sh", ["-c", ctx.COMMAND], {
        env: { PATH: process.env.PATH, HOME: home, XDG_DATA_DIRS: `${usr}:${extra}` }, encoding: "utf8" });
    const parsed = ctx.parse(out);
    check("the command reads XDG_DATA_HOME (default ~/.local/share), XDG_DATA_DIRS and Flatpak's symlinks",
        Object.keys(parsed).sort(),
        ["kde4-oldapp.desktop", "org.kde.kate.desktop", "org.kde.konsole.desktop", "org.mozilla.firefox.desktop",
         "org.videolan.VLC.desktop"]);
    check("first Categories= line of the entry, split on ';'",
        [parsed["org.mozilla.firefox.desktop"], parsed["org.videolan.VLC.desktop"]],
        [["Network", "WebBrowser"], ["AudioVideo", "Player"]]);
    check("an earlier XDG directory's entry wins; a sub-directory's id joins with '-'",
        [parsed["org.kde.kate.desktop"], parsed["kde4-oldapp.desktop"]], [["Office"], ["Game"]]);
    const own = path.join(tmp, "data");
    entry(own, "org.kde.kate.desktop", "Development;");
    const out2 = execFileSync("sh", ["-c", ctx.COMMAND], {
        env: { PATH: process.env.PATH, HOME: home, XDG_DATA_HOME: own, XDG_DATA_DIRS: usr }, encoding: "utf8" });
    check("XDG_DATA_HOME is honoured when set", ctx.parse(out2)["org.kde.kate.desktop"], ["Development"]);
    check("Media from the parsed map", ctx.matches("media", parsed["org.videolan.VLC.desktop"]), true);
} finally {
    fs.rmSync(tmp, { recursive: true, force: true });
}
check("parse ignores other output", ctx.parse("grep: x: Permission denied\n\n/abs/a.desktop:Categories=X;\n"), {});

// --- main.qml ----------------------------------------------------------------------------------
const qml = read("contents/ui/main.qml");
const has = (s) => qml.includes(s);
check("Start reads the categories with the executable engine and chips.js's command",
    [has('import "../code/chips.js" as Chips'), has('engine: "executable"'), has("connectSource(Chips.COMMAND)"),
     has("Chips.parse(")], [true, true, true, true]);
check("a chip filters the apps through KSortFilterProxyModel and filterRowCallback, launched via mapToSource",
    [has("KItemModels.KSortFilterProxyModel"), has("filterRowCallback:"), has("Chips.matches(root.chip, root.appCategories[Chips.desktopId(id)])"),
     has("chipApps.mapToSource(")], [true, true, true, true]);
check("the chip row is a Repeater over Chips.CHIPS, hidden while searching, reset to All on open",
    [has("model: Chips.CHIPS"), /id: chipRow\s*\n\s*visible: search\.text === "" && !root\.showAll/.test(qml),
     has('root.chip = "all";')], [true, true, true]);
check("Recent files: documents only, newest first, at most 6",
    [has("shownItems: Kicker.RecentUsageModel.OnlyDocs"), has('i18n("Recent files")'),
     has("Math.min(recentDocs.count, root.recentMax)")], [true, true, true]);
check("Start: no hard-coded colours", /#[0-9a-fA-F]{6}\b|"(white|black)"/.test(qml), false);

console.log(`start chips: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
