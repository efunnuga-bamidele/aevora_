// Aevora Stack helpers, shared by the stack widget and the Aevora Dock's stacks (no Qt types, so
// node tests can load it). Original Aevora work.
.pragma library

// Files shown in a stack's grid, newest first.
var MAX_FILES = 12;

// A folder setting to an absolute path. places: {home, download, documents} (StandardPaths).
function resolve(folder, places) {
    var f = String(folder || "xdg:DOWNLOAD");
    if (f === "xdg:DOWNLOAD") return places.download;
    if (f === "xdg:DOCUMENTS") return places.documents;
    if (f === "~") return places.home;
    if (f.indexOf("~/") === 0) return places.home + f.slice(1);
    return f;
}
// The icon of a stack in the dock or a panel.
function icon(folder) {
    var f = String(folder || "xdg:DOWNLOAD");
    if (f === "xdg:DOWNLOAD") return "folder-download";
    if (f === "xdg:DOCUMENTS") return "folder-documents";
    return "folder";
}
function toPath(u) {
    var s = String(u);
    if (s.indexOf("file://") === 0) s = s.slice(7);
    return decodeURIComponent(s);
}
function baseName(p) {
    var s = String(p).replace(/\/+$/, "");
    return s.slice(s.lastIndexOf("/") + 1);
}
// A file's icon from its name's suffix (freedesktop icon names); others are generic.
var ICONS = {
    pdf: "application-pdf", odt: "x-office-document", doc: "x-office-document", docx: "x-office-document",
    txt: "text-plain", md: "text-markdown", ods: "x-office-spreadsheet", xls: "x-office-spreadsheet",
    xlsx: "x-office-spreadsheet", csv: "text-csv", odp: "x-office-presentation", pptx: "x-office-presentation",
    png: "image-x-generic", jpg: "image-x-generic", jpeg: "image-x-generic", gif: "image-x-generic",
    webp: "image-x-generic", svg: "image-svg+xml", mp3: "audio-x-generic", ogg: "audio-x-generic",
    flac: "audio-x-generic", wav: "audio-x-generic", mp4: "video-x-generic", mkv: "video-x-generic",
    webm: "video-x-generic", zip: "application-zip", gz: "application-x-compressed-tar",
    xz: "application-x-compressed-tar", iso: "application-x-cd-image", rpm: "application-x-rpm",
    flatpakref: "application-vnd.flatpak.ref", html: "text-html", sh: "application-x-shellscript"
};
function iconFor(name) {
    var s = String(name), dot = s.lastIndexOf(".");
    var ext = dot > 0 ? s.slice(dot + 1).toLowerCase() : "";
    return ICONS[ext] || "text-x-generic";
}
// A stack's name: the translated Downloads or Documents, else the folder's own name.
function label(folder, downloads, documents) {
    var f = String(folder || "xdg:DOWNLOAD");
    if (f === "xdg:DOWNLOAD") return downloads;
    if (f === "xdg:DOCUMENTS") return documents;
    return baseName(f);
}
