// Aevora, Dec 2026: the Claude and ChatGPT web launchers were replaced by the desktop apps.
// Existing docks and taskbars that pinned the old launchers get the new ones in the same place
// (new desktops get them from the layouts). Plasma runs each update script once per user.
var RENAMED = {
    "applications:org.aevora.ai.claude.desktop": "applications:org.aevora.claude-desktop.desktop",
    "applications:org.aevora.ai.chatgpt.desktop": "applications:org.aevora.chatgpt-desktop.desktop"
};
panels().forEach(function (panel) {
    ["org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"].forEach(function (type) {
        panel.widgets(type).forEach(function (tasks) {
            tasks.currentConfigGroup = ["General"];
            var launchers = tasks.readConfig("launchers", []);
            if (typeof launchers === "string") launchers = launchers === "" ? [] : launchers.split(",");
            var changed = false, seen = {}, out = [];
            launchers.forEach(function (id) {
                var next = RENAMED[id] || id;
                if (next !== id) changed = true;
                if (seen[next]) { changed = true; return; }
                seen[next] = true;
                out.push(next);
            });
            if (changed) tasks.writeConfig("launchers", out);
        });
    });
});
