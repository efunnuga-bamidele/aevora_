// Aevora Start's category chips: which freedesktop Categories= each chip shows, the shell command
// that reads every installed app's Categories= and the parser of its output (no Qt types, so node
// tests can load it). Original Aevora work.
.pragma library

// In chip order. An app is in a chip when one of its Categories= is in the chip's list; All has
// no list and shows every app. Labels are translated where Start draws them.
var CHIPS = [
    { id: "all", label: "All", categories: [] },
    { id: "internet", label: "Internet", categories: ["Network"] },
    { id: "office", label: "Office", categories: ["Office"] },
    { id: "media", label: "Media", categories: ["AudioVideo", "Audio", "Video", "Graphics"] },
    { id: "development", label: "Development", categories: ["Development"] },
    { id: "ai", label: "AI", categories: ["X-Aevora-AI"] },
    { id: "system", label: "System", categories: ["System", "Settings"] },
    { id: "utilities", label: "Utilities", categories: ["Utility", "FileTools", "Accessibility"] },
    { id: "games", label: "Games", categories: ["Game"] }
];

function chip(id) {
    for (var i = 0; i < CHIPS.length; ++i) {
        if (CHIPS[i].id === id) return CHIPS[i];
    }
    return CHIPS[0];
}

// cats: the app's Categories= as a list (empty when it has none or is unknown).
function matches(id, cats) {
    var want = chip(id).categories;
    if (want.length === 0) return true;
    for (var i = 0; i < (cats || []).length; ++i) {
        if (want.indexOf(cats[i]) >= 0) return true;
    }
    return false;
}

// A Kicker app's favoriteId ("applications:org.kde.kate.desktop") to its desktop id.
function desktopId(favoriteId) {
    var id = String(favoriteId || "");
    return id.indexOf("applications:") === 0 ? id.slice("applications:".length) : id;
}

// Run by Plasma's executable engine (sh): the first Categories= line of every *.desktop file in
// each applications directory, in XDG precedence order (XDG_DATA_HOME, then XDG_DATA_DIRS, then
// the Flatpak exports in case the session's XDG_DATA_DIRS lacks them). grep runs inside each
// directory, so a line reads "./<sub>/<name>.desktop:Categories=..." and the desktop id is the path
// with "/" as "-". -R, not -r: Flatpak's exported entries are symlinks, which -r skips.
var COMMAND = "IFS=:; for d in \"${XDG_DATA_HOME:-$HOME/.local/share}\" ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    + " \"$HOME/.local/share/flatpak/exports/share\" /var/lib/flatpak/exports/share; do"
    + " [ -d \"$d/applications\" ] || continue;"
    + " (cd \"$d/applications\" && grep -RsH -m1 '^Categories=' --include='*.desktop' .); done";

// COMMAND's output to { desktop id: [categories] }. An id seen in an earlier directory wins, as an
// earlier XDG directory hides the same id further down.
function parse(text) {
    var out = {};
    var lines = String(text || "").split("\n");
    for (var i = 0; i < lines.length; ++i) {
        var line = lines[i];
        var at = line.indexOf(":Categories=");
        if (line.indexOf("./") !== 0 || at < 0) continue;
        var id = line.slice(2, at).split("/").join("-");
        if (Object.prototype.hasOwnProperty.call(out, id)) continue;
        out[id] = line.slice(at + ":Categories=".length).trim().split(";").filter(function (c) { return c !== ""; });
    }
    return out;
}
