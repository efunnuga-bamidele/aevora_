// Aevora, Release three: docks pinned the Claude and ChatGPT entries that the apps' containers
// export (company logos, e.g. aevora-claude-com.anthropic.Claude.desktop), next to or instead of
// Aevora's own launchers. Those pins move to Aevora's launchers, once each, and ChatGPT joins
// Claude where only Claude is pinned. Plasma runs each update script once per user.
var CLAUDE = "applications:org.aevora.claude-desktop.desktop";
var CHATGPT = "applications:org.aevora.chatgpt-desktop.desktop";
function aevoraAiPin(id) {
    if (id === CLAUDE || id === CHATGPT) return id;
    var name = String(id).toLowerCase();
    if (name.indexOf(".desktop") < 0) return id;
    if (name.indexOf("aevora-claude-code") >= 0) return id;  // Claude Code's launcher is its own app
    if (name.indexOf("chatgpt") >= 0) return CHATGPT;
    if (name.indexOf("anthropic") >= 0 || name.indexOf("claude") >= 0) return CLAUDE;
    return id;
}
function aevoraAiPins(launchers) {
    var seen = {}, out = [];
    launchers.forEach(function (id) {
        var next = aevoraAiPin(id);
        if (seen[next]) return;
        seen[next] = true;
        out.push(next);
    });
    if (seen[CLAUDE] && !seen[CHATGPT]) out.splice(out.indexOf(CLAUDE) + 1, 0, CHATGPT);
    return out;
}
panels().forEach(function (panel) {
    ["org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"].forEach(function (type) {
        panel.widgets(type).forEach(function (tasks) {
            tasks.currentConfigGroup = ["General"];
            var launchers = tasks.readConfig("launchers", []);
            if (typeof launchers === "string") launchers = launchers === "" ? [] : launchers.split(",");
            var out = aevoraAiPins(launchers);
            if (out.join(",") !== launchers.join(",")) tasks.writeConfig("launchers", out);
        });
    });
});
