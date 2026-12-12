// Aevora, Dec 2026 (R21): Downloads and Documents stacks at the right end of the Aevora Dock,
// before the trash, as on macOS (the dock's "stacks" setting; Aevora Stack's grid). Plasma runs
// this once per user; a stack the dock already has is not added again, so running it twice changes
// nothing. Only the floating bottom dock of the Signature layout holding the Aevora Dock.
var AEVORA_STACKS = ["xdg:DOWNLOAD", "xdg:DOCUMENTS"];
var aevoraStacked = 0;
panels().forEach(function (panel) {
    if (panel.location !== "bottom" || panel.floating !== true || panel.lengthMode === "fill") return;
    panel.widgets("org.aevora.dock").forEach(function (dock) {
        dock.currentConfigGroup = ["General"];
        var have = dock.readConfig("stacks", []);
        if (typeof have === "string") have = have === "" ? [] : have.split(",");
        var want = have.slice();
        AEVORA_STACKS.forEach(function (s) { if (want.indexOf(s) < 0) want.push(s); });
        if (want.length === have.length) return;
        dock.writeConfig("stacks", want);
        dock.reloadConfig();
        aevoraStacked++;
    });
});
print("aevora-stacks: " + aevoraStacked);
