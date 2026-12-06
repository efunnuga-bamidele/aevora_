// Runs plasma-updates/aevora-2026-12-ai-pins.js against stand-in docks (node, no Plasma).
"use strict";
const fs = require("fs"), path = require("path"), vm = require("vm");
const src = fs.readFileSync(path.join(__dirname, "../../desktop/shell/runtime/plasma-updates/aevora-2026-12-ai-pins.js"), "utf8");
const C = "applications:org.aevora.claude-desktop.desktop", G = "applications:org.aevora.chatgpt-desktop.desktop";
let fail = 0;
function run(launchers) {
    const tasks = { cfg: { launchers }, written: null, currentConfigGroup: null,
        readConfig(k, d) { return k in this.cfg ? this.cfg[k] : d; },
        writeConfig(k, v) { this.written = v; } };
    const panel = { widgets: (t) => (t === "org.kde.plasma.icontasks" ? [tasks] : []) };
    vm.runInNewContext(src, { panels: () => [panel] });
    return tasks.written;
}
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}`}`);
}
const D = "applications:org.kde.dolphin.desktop";
check("exported Claude and ChatGPT pins become Aevora's, kept in place, no duplicates",
    run([D, "applications:aevora-claude-com.anthropic.Claude.desktop", "applications:aevora-chatgpt-chatgpt.desktop", C]),
    [D, C, G]);
check("only Claude pinned: ChatGPT joins right after it", run([D, C, "applications:systemsettings.desktop"]),
    [D, C, G, "applications:systemsettings.desktop"]);
check("a dock that is already right is not rewritten", run([D, C, G]), null);
check("a dock without Claude is left alone", run([D, "applications:org.kde.konsole.desktop"]), null);
check("comma-separated config string is handled", run(`${D},applications:aevora-chatgpt-chatgpt.desktop`), [D, G]);
check("Claude Code's own launcher is never turned into Claude Desktop",
    run([D, "applications:aevora-claude-code.desktop", C, G]), null);
console.log(`ai-pins: ${fail ? "FAIL" : "ok"}`);
process.exit(fail ? 1 : 0);
