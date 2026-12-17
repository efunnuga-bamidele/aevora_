// Novrin Server's Cockpit page (R44-20 onward): commands.js builds every novrin-server command the
// page runs (argv, superuser, stdin), refuses bad input, keeps secrets out of argv, lists the
// destructive actions and parses the text and JSON output; the page's files load nothing from
// elsewhere, never put command output in innerHTML, and fit a phone.
// Usage: node tools/tests/test-server-cockpit.js
"use strict";
const fs = require("fs"), path = require("path");
const PKG = path.join(__dirname, "../../desktop/shell/runtime/server/cockpit/novrin-server");
const C = require(path.join(PKG, "commands.js"));
let fail = 0;
function check(name, got, want) {
    const ok = JSON.stringify(got) === JSON.stringify(want);
    if (!ok) fail++;
    console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : `: got ${JSON.stringify(got)}, want ${JSON.stringify(want)}`}`);
}
const throws = (f) => { try { f(); return false; } catch (e) { return e instanceof Error && e.message !== ""; } };
const B = C.build;
const shape = (c) => [c.argv, c.superuser, c.input];
const N = "novrin-server", R = "require", T = "try";

// --- every builder: argv, superuser, stdin ------------------------------------------------------
const cases = [
    ["list", B.list(), [[N, "list", "--json"], T, null]],
    ["overview", B.overview(), [[N, "overview", "--json"], T, null]],
    ["enable dry run", B.enableDryRun("nextcloud"), [[N, "enable", "nextcloud", "--dry-run", "--json"], T, null]],
    ["enable", B.enable("nextcloud"), [[N, "enable", "nextcloud"], R, null]],
    ["disable", B.disable("immich"), [[N, "disable", "immich"], R, null]],
    ["bans list", B.bansList(), [[N, "bans", "list", "--json"], R, null]],
    ["unban IPv4", B.unban("203.0.113.7"), [[N, "bans", "unban", "203.0.113.7"], R, null]],
    ["unban IPv6", B.unban("2001:db8::1"), [[N, "bans", "unban", "2001:db8::1"], R, null]],
    ["samba list", B.sambaList(), [[N, "samba-user", "list", "--json"], R, null]],
    ["samba add", B.sambaAdd("ada", "s3cret pass"), [[N, "samba-user", "add", "ada"], R, "s3cret pass\n"]],
    ["samba remove", B.sambaRemove("ada"), [[N, "samba-user", "remove", "ada"], R, null]],
    ["vpn add-device", B.vpnAddDevice("phone"), [[N, "vpn", "add-device", "phone", "--json"], R, null]],
    ["vpn remove-device", B.vpnRemoveDevice("phone"), [[N, "vpn", "remove-device", "phone"], R, null]],
    ["vpn status", B.vpnStatus(), [[N, "vpn", "status"], T, null]],
    ["vpn list", B.vpnList(), [[N, "vpn", "list", "--json"], R, null]],
    ["backup now", B.backupNow(), [[N, "backup", "now"], R, null]],
    ["backup status", B.backupStatus(), [[N, "backup", "status"], R, null]],
    ["backup setup usb", B.backupSetupUsb(), [[N, "backup", "setup", "usb"], R, null]],
    ["backup setup usb UUID", B.backupSetupUsb("1234-ABCD"), [[N, "backup", "setup", "usb", "1234-ABCD"], R, null]],
    ["backup setup rest", B.backupSetupRest("https://nas.local:8000/novrin", "borg", "pw"),
        [[N, "backup", "setup", "rest", "https://nas.local:8000/novrin"], R, "borg\npw\n"]],
    ["backup setup sftp", B.backupSetupSftp("me@nas.local:/backups/novrin"), [[N, "backup", "setup", "sftp", "me@nas.local:/backups/novrin"], R, null]],
    ["restore dry run", B.restoreDryRun("immich"), [[N, "restore", "immich"], R, null]],
    ["restore dry run snapshot", B.restoreDryRun("immich", "a1b2c3d4"), [[N, "restore", "immich", "--snapshot", "a1b2c3d4"], R, null]],
    ["restore", B.restore("immich", "a1b2c3d4"), [[N, "restore", "immich", "--snapshot", "a1b2c3d4", "--yes"], R, null]],
    ["restore latest", B.restore("immich"), [[N, "restore", "immich", "--yes"], R, null]],
    ["public-name", B.publicName("home.example.com"), [[N, "public-name", "home.example.com"], R, null]],
    ["public-name clear", B.publicNameClear(), [[N, "public-name", "clear"], R, null]],
    ["public-name show", B.publicNameShow(), [[N, "public-name", "show"], R, null]],
    ["duckdns", B.duckdns("myhome", "0f1e2d3c-aaaa-bbbb-cccc-1234567890ab"), [[N, "duckdns", "myhome"], R, "0f1e2d3c-aaaa-bbbb-cccc-1234567890ab\n"]],
    ["duckdns off", B.duckdnsOff(), [[N, "duckdns", "off"], R, null]],
    ["duckdns status", B.duckdnsStatus(), [[N, "duckdns", "status"], R, null]],
    ["expose on", B.expose("jellyfin", "on"), [[N, "expose", "jellyfin", "on"], R, null]],
    ["expose off", B.expose("jellyfin", "off"), [[N, "expose", "jellyfin", "off"], R, null]],
    ["expose list", B.exposeList(), [[N, "expose", "list"], R, null]],
    ["ssh on", B.sshOn(), [[N, "ssh", "on"], R, null]],
    ["ssh off", B.sshOff(), [[N, "ssh", "off"], R, null]],
    ["ssh status", B.sshStatus(), [[N, "ssh", "status"], T, null]],
    ["remote on", B.remoteOn(), [[N, "remote", "on"], R, null]],
    ["remote off", B.remoteOff(), [[N, "remote", "off"], R, null]],
    ["exit-node on", B.exitNodeOn(), [[N, "exit-node", "on"], R, null]],
    ["exit-node off", B.exitNodeOff(), [[N, "exit-node", "off"], R, null]],
    ["exit-node status", B.exitNodeStatus(), [[N, "exit-node", "status"], T, null]],
    ["headscale user add", B.headscaleUserAdd("family"), [[N, "headscale", "user", "add", "family"], R, null]],
    ["headscale key", B.headscaleKey("family"), [[N, "headscale", "key", "family"], R, null]],
    ["headscale apikey", B.headscaleApikey(), [[N, "headscale", "apikey"], R, null]],
    ["headscale nodes", B.headscaleNodes(), [[N, "headscale", "nodes"], R, null]],
    ["garage init", B.garageInit(), [[N, "garage", "init"], R, null]],
    ["garage init capacity buckets", B.garageInit("500G", ["photos", "backups"]), [[N, "garage", "init", "--capacity", "500G", "photos", "backups"], R, null]],
    ["reach-check", B.reachCheck(), [[N, "reach-check"], R, null]],
    ["autoupdate status", B.autoupdateStatus(), [[N, "autoupdate", "status"], T, null]],
    ["autoupdate now", B.autoupdateNow(), [[N, "autoupdate", "now"], R, null]],
    ["pin", B.pin("immich"), [[N, "pin", "immich"], R, null]],
    ["unpin", B.unpin("immich"), [[N, "unpin", "immich"], R, null]],
    ["ca", B.ca(), [[N, "ca"], T, null]],
];
for (const [name, got, want] of cases) check(`builds ${name}`, shape(got), want);
cases.push(["open link (local window)", B.openLink("https://novrin.local:8415/"), [["xdg-open", "https://novrin.local:8415/"], null, null]]);
check("open link: xdg-open as the person, no superuser, no stdin", shape(B.openLink("https://novrin.local:8415/")),
    [["xdg-open", "https://novrin.local:8415/"], null, null]);
check("open link: only http(s), never javascript:, data:, file: or an option",
    ["javascript:alert(1)", "data:text/html,x", "file:///etc/passwd", "--help", "", null, "https://a b/"].map((u) => throws(() => B.openLink(u))),
    [true, true, true, true, true, true, true]);
check("the local window is cockpit-desktop's 127.0.0.90 only",
    ["127.0.0.90", "127.0.0.9", "novrin.local", "localhost", "127.0.0.900"].map(C.isLocalWindow), [true, false, false, false, false]);
const built = new Set(cases.map(([, c]) => c.action));
check("every builder is covered above", Object.keys(B).filter((k) => !built.has(k)), []);
check("every command names its action", cases.every(([, c]) => typeof c.action === "string" && c.action in B), true);
check("target names what it acts on", [B.disable("immich").target, B.unban("203.0.113.7").target, B.vpnRemoveDevice("phone").target],
    ["immich", "203.0.113.7", "phone"]);

// --- validators refuse bad input ----------------------------------------------------------------
const meta = [";", "|", "&", "$(id)", "`id`", ">", "<", " ", "\n", "'", "\"", "\\", "*"];
const bad = (good) => [
    "", "..", "../etc", `${good}/..`, "x".repeat(300), undefined, null, 7, ["a"],
    ...meta.map((m) => `${good}${m}`), ...meta.map((m) => `${m}${good}`),
];
// optional: "", undefined and null mean "not given" there (no UUID, latest snapshot, no capacity).
const refuses = (label, f, good, more, optional) => {
    const all = [...bad(good), ...(more || [])].filter((v) => !optional || (v !== "" && v != null));
    const passed = all.filter((v) => !throws(() => f(v)));
    check(`${label} refuses bad input`, passed, []);
    check(`${label} accepts ${JSON.stringify(good)}`, throws(() => f(good)), false);
};
refuses("app id (enable)", B.enable, "nextcloud", ["-rf", "--help", "Nextcloud", "next_cloud", "a".repeat(65)]);
refuses("app id (dry run)", B.enableDryRun, "home-assistant", ["-x"]);
refuses("app id (disable)", B.disable, "immich");
refuses("app id (expose)", (v) => B.expose(v, "on"), "jellyfin");
refuses("app id (pin)", B.pin, "immich");
refuses("app id (restore)", B.restore, "immich");
refuses("device name", B.vpnAddDevice, "phone", ["-phone", "a b", "a;b", "a".repeat(33)]);
refuses("device name (remove)", B.vpnRemoveDevice, "laptop_2", ["-x", "a b", "a;b"]);
check("VPN device names follow vpn_name_ok (capitals, digits first, dots)",
    ["Phone", "pixel.8", "1phone", "_x"].filter((v) => throws(() => B.vpnRemoveDevice(v)) || throws(() => B.vpnAddDevice(v))), []);
refuses("samba user", (v) => B.sambaAdd(v, "pw"), "ada", ["Ada", "a".repeat(33)]);
refuses("samba user (remove)", B.sambaRemove, "ada");
refuses("headscale user", B.headscaleUserAdd, "family");
refuses("headscale key user", B.headscaleKey, "family");
refuses("unban address", B.unban, "192.0.2.1",
    ["256.1.1.1", "1.2.3", "1.2.3.4.5", "01.2.3.4", "1.2.3.4/24", "2001:db8:::1", "1:2:3:4:5:6:7:8:9", "gggg::1", "::ffff:1.2.3.999", "::ffff:192.0.2.1", "64:ff9b::192.0.2.1"]);
check("unban accepts IPv6 forms", ["::1", "::", "fe80::1", "2001:db8:0:0:0:0:0:1", "2001:DB8::A"].filter((v) => throws(() => B.unban(v))), []);
refuses("DuckDNS name", (v) => B.duckdns(v, "abc-123"), "myhome", ["MyHome", "-x", "my.home", "a".repeat(64)]);
refuses("public name", B.publicName, "home.example.com",
    ["localhost", "-x.example.com", "x-.example.com", "a..b.com", ".example.com", "example.com.", "ex_ample.com", `${"a".repeat(64)}.com`, `${"a.".repeat(127)}com`]);
refuses("USB UUID", B.backupSetupUsb, "1234-ABCD", ["-1234", "zzzz-zzzz"], true);
refuses("rest address", (v) => B.backupSetupRest(v, "u", "p"), "https://nas.local:8000/novrin",
    ["ftp://nas.local/", "https://user:pw@nas.local/", "https://nas.local/a b", "rest:https://nas.local/", "https://nas.local/../x"]);
refuses("sftp target", B.backupSetupSftp, "me@nas.local:/backups",
    ["nas.local:/backups", "me@nas.local:backups", "me@nas.local:/a/../b", "-oProxyCommand=x@h:/p", "Me@nas:/p"]);
refuses("snapshot", (v) => B.restore("immich", v), "a1b2c3d4", ["abc", "LATEST", "--yes"], true);
refuses("capacity", (v) => B.garageInit(v), "500G", ["0G", "500X", "-1G", "1.5T"], true);
refuses("bucket", (v) => B.garageInit(null, [v]), "photos", ["ab", "Photos", "a..b", "-photos", "photos-"]);
check("optional values left out build without them", [B.backupSetupUsb("").argv.length, B.restore("immich", "").argv.length, B.garageInit("", []).argv.length], [4, 4, 3]);
check("expose refuses a state other than on/off", [throws(() => B.expose("jellyfin", "maybe")), throws(() => B.expose("jellyfin", ""))], [true, true]);
check("a password with a line break is refused", [throws(() => B.sambaAdd("ada", "a\nb")), throws(() => B.sambaAdd("ada", "")),
    throws(() => B.backupSetupRest("https://nas.local/", "u\nx", "p")), throws(() => B.sambaAdd("ada", "x".repeat(1025)))], [true, true, true, true]);
check("a DuckDNS token is refused when not one", [throws(() => B.duckdns("myhome", "tok;en")), throws(() => B.duckdns("myhome", ""))], [true, true]);

// --- secrets only ever on stdin -----------------------------------------------------------------
const SECRET = "Pa55-word-XYZ";
const withSecrets = [
    B.sambaAdd("ada", SECRET),
    B.backupSetupRest("https://nas.local:8000/novrin", "restuser-" + SECRET, SECRET),
    B.duckdns("myhome", SECRET),
];
check("secrets are never in argv", withSecrets.filter((c) => c.argv.some((a) => a.includes(SECRET))).length, 0);
check("secrets are on stdin, one line each", withSecrets.map((c) => c.input.split("\n").filter((l) => l.includes(SECRET)).length), [1, 2, 1]);
check("only the secret-taking commands have stdin", cases.filter(([, c]) => c.input !== null).map(([, c]) => c.action).sort(),
    ["backupSetupRest", "duckdns", "sambaAdd"]);

// --- destructive actions ------------------------------------------------------------------------
const WANT_DESTRUCTIVE = ["disable", "restore", "vpnRemoveDevice", "sambaRemove", "unban", "sshOff", "publicNameClear", "duckdnsOff", "exitNodeOff", "remoteOff", "autoupdateNow",
    "publicName", "expose", "duckdns", "backupSetupUsb", "backupSetupRest", "backupSetupSftp"];
check("DESTRUCTIVE holds every destructive action", WANT_DESTRUCTIVE.filter((a) => !C.DESTRUCTIVE.has(a)), []);
check("DESTRUCTIVE holds nothing else", [...C.DESTRUCTIVE].filter((a) => !WANT_DESTRUCTIVE.includes(a)), []);
check("the restore dry run is not destructive, the --yes one is", [C.DESTRUCTIVE.has(B.restoreDryRun("immich").action), C.DESTRUCTIVE.has(B.restore("immich").action)], [false, true]);
check("every destructive action has a confirm label", WANT_DESTRUCTIVE.filter((a) => typeof C.LABELS[a] !== "string" || !C.LABELS[a]), []);

// --- parsers ------------------------------------------------------------------------------------
check("parseKV", C.parseKV("enabled=yes\nport=51820\n\nendpoint=home.example.com:51820\nnot a pair\nurl=https://x/?a=b\n"),
    { enabled: "yes", port: "51820", endpoint: "home.example.com:51820", url: "https://x/?a=b" });
check("parseKV of nothing", C.parseKV(""), {});
const reach = "lan=ok\ntailscale=ok\npublic_http=fail\ndns=home.example.com -> 198.51.100.4\n\nThe router does not forward port 80.\nForward 80 and 443 to this server.\n";
check("parseReach", C.parseReach(reach), {
    checks: { lan: "ok", tailscale: "ok", public_http: "fail", dns: "home.example.com -> 198.51.100.4" },
    prose: "The router does not forward port 80.\nForward 80 and 443 to this server." });
check("parseReach without prose", C.parseReach("lan=ok\n"), { checks: { lan: "ok" }, prose: "" });
check("parseReach keeps a key=value line in the prose as prose", C.parseReach("a=1\n\nsee x=y\n").checks, { a: "1" });
check("parse.list", C.parse.list('{"apps":[{"id":"immich","on":true}]}').apps[0].id, "immich");
check("parse.list refuses non-JSON with a clear error", (() => { try { C.parse.list("Error: oops"); } catch (e) { return /novrin-server list: the output is not JSON/.test(e.message); } return false; })(), true);
check("parse.list refuses JSON without apps", throws(() => C.parse.list('{"x":1}')), true);
check("parse.dryRun", C.parse.dryRun('{"id":"immich","pulls":["postgres"],"already_on":["caddy"]}').pulls, ["postgres"]);
check("parse.bans", C.parse.bans('{"jails":[{"name":"sshd","banned":["203.0.113.7"]}]}').jails[0].banned, ["203.0.113.7"]);
check("parse.sambaUsers", C.parse.sambaUsers('{"users":["ada"]}').users, ["ada"]);
check("parse.vpnDevice needs conf, conf_text and qr_svg", [throws(() => C.parse.vpnDevice('{"name":"p"}')),
    throws(() => C.parse.vpnDevice('{"name":"p","conf":"/home/u/p.conf","qr_svg":"<svg/>"}')),
    C.parse.vpnDevice('{"name":"p","conf":"/home/u/p.conf","conf_text":"[Interface]","qr_svg":"<svg/>"}').name], [true, true, "p"]);
check("parse.vpnDevices", [C.parse.vpnDevices('{"devices":[{"name":"phone","ipv4":"10.66.0.2","ipv6":"fd00:1:2:66::2"}]}').devices[0].name,
    throws(() => C.parse.vpnDevices('{"names":[]}')), throws(() => C.parse.vpnDevices("phone 10.66.0.2"))], ["phone", true, true]);
check("parseJSON refuses a bare value", throws(() => C.parseJSON("3", "x")), true);
check("safeHttpUrl", ["https://h.local:8420/", "javascript:alert(1)", "data:text/html,x", "http://h/\"onx", null, "HTTP://h/"].map(C.safeHttpUrl),
    ["https://h.local:8420/", null, null, null, null, "HTTP://h/"]);
check("caLink", [C.caLink({ ca: { url: "https://srv.local/novrin-ca.crt" } }), C.caLink({ server_name: "srv" }),
    C.caLink({ server_name: "srv.example.com" }), C.caLink({ server_name: "bad name" }), C.caLink({ ca: { url: "javascript:x" }, server_name: "srv" })],
    ["https://srv.local/novrin-ca.crt", "https://srv.local/novrin-ca.crt", "https://srv.example.com/novrin-ca.crt", null, "https://srv.local/novrin-ca.crt"]);

// --- the page's files -----------------------------------------------------------------------------
const read = (f) => fs.readFileSync(path.join(PKG, f), "utf8");
let manifest = null;
try { manifest = JSON.parse(read("manifest.json")); } catch (e) { manifest = null; }
const entry = manifest && manifest.menu && manifest.menu.index;
check("manifest.json is JSON, version 0", manifest && manifest.version, 0);
check("manifest.json: a main-menu entry labelled Novrin Server at index.html (URL /novrin-server)", entry && [entry.label, entry.path], ["Novrin Server", "index.html"]);
check("manifest.json lets the VPN QR load from a Blob URL", /img-src[^;]*\bblob:/.test((manifest && manifest["content-security-policy"]) || ""), true);
const html = read("index.html");
const js = read("novrin-server.js"), cj = read("commands.js"), css = read("novrin-server.css");
check("index.html loads Cockpit, commands.js and the page script, in order",
    [...html.matchAll(/<script\b[^>]*\bsrc="([^"]+)"/g)].map((m) => m[1]), ["../base1/cockpit.js", "commands.js", "novrin-server.js"]);
check("index.html: no inline <script> code", [...html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/g)].filter((m) => !/\bsrc=/.test(m[1]) || m[2].trim() !== "").length, 0);
check("index.html: no inline handlers or style attributes", /\son[a-z]+=|\sstyle=/i.test(html), false);
check("index.html: no external URLs", (html.match(/(?:src|href)="(?:https?:)?\/\/[^"]*"|https?:\/\/[A-Za-z0-9]/g) || []), []);
check("index.html: a panel for every section", ["apps", "overview", "backups", "vpn", "names", "expose", "security", "samba", "headscale", "garage", "exitnode", "reach", "updates", "trust"]
    .filter((p) => !html.includes(`id="p-${p}"`) || !html.includes(`data-panel="${p}">`)), []);
// R45-10: a side menu in place of the tab pills; a drawer behind a menu button under 900px (R45-12).
const panels = [...html.matchAll(/<section class="panel" id="p-([a-z]+)" data-panel="([a-z]+)"/g)].map((m) => [m[1], m[2]]);
const navHtml = (html.match(/<nav class="sidebar" id="sidebar"[^>]*>([\s\S]*?)<\/nav>/) || ["", ""])[1];
const navItems = [...navHtml.matchAll(/<button type="button" class="nav-item" data-panel="([a-z]+)"[^>]*>([\s\S]*?)<\/button>/g)].map((m) => [m[1], m[2]]);
check("sidebar: there are panels and a sidebar (nav#sidebar)", [panels.length > 10, panels.every(([a, b]) => a === b), navItems.length > 10], [true, true, true]);
check("sidebar: every panel has exactly one item", panels.filter(([p]) => navItems.filter(([n]) => n === p).length !== 1).map(([p]) => p), []);
check("sidebar: every item points at an existing panel", navItems.filter(([n]) => !panels.some(([p]) => p === n)).map(([n]) => n), []);
check("sidebar: every button in it is an item", (navHtml.match(/<button\b/g) || []).length, navItems.length);
const groups = [...navHtml.matchAll(/<div class="nav-group" role="group" aria-labelledby="(nav-[a-z]+)">\s*<h2 class="nav-head" id="([^"]+)">([^<]+)<\/h2>([\s\S]*?)<\/div>/g)];
check("sidebar: items sit in labelled groups (Apps, Network, Security, Storage, System)",
    [groups.map((g) => g[3]), groups.every((g) => g[1] === g[2]), groups.reduce((n, g) => n + (g[4].match(/class="nav-item"/g) || []).length, 0)],
    [["Apps", "Network", "Security", "Storage", "System"], true, navItems.length]);
check("sidebar: the Apps item starts current", /class="nav-item" data-panel="apps" aria-current="page"/.test(navHtml), true);
check("sidebar: each item has an inline SVG line icon in currentColor and a label",
    navItems.filter(([, b]) => !/^<svg class="ico" viewBox="0 0 24 24" fill="none" stroke="currentColor"[^>]*aria-hidden="true"[^>]*>[\s\S]+<\/svg><span>[^<]+<\/span>$/.test(b)).map(([n]) => n), []);
check("sidebar: the icons reference nothing outside (no href, use, image, url(), xmlns)",
    /\b(href|xlink:href|src)=|<use\b|<image\b|url\(|xmlns/.test(navHtml + (html.match(/<button[^>]*id="menu-btn"[\s\S]*?<\/button>/) || [""])[0]), false);
check("sidebar: the old tab bar is gone", [/class="tabs"|id="tabs"/.test(html), /#tabs\b/.test(js), /\.tabs\b/.test(css)], [false, false, false]);
check("sidebar: show() marks the current item, the items open their panels, and loaders has one per panel",
    [/\$\$\("#sidebar \[data-panel\]"\)\) \{\s*if \(b\.dataset\.panel === name\) b\.setAttribute\("aria-current", "page"\)/.test(js),
     /show\(b\.dataset\.panel\);/.test(js), [...((js.match(/const loaders = \{([\s\S]*?)\n    \};/) || ["", ""])[1]).matchAll(/\b([a-z]+):/g)].map((m) => m[1]).sort()],
    [true, true, panels.map(([p]) => p).sort()]);
const menuBtn = (html.match(/<button[^>]*id="menu-btn"[^>]*>/) || [""])[0];
check("sidebar: the menu button is in the header, with aria-expanded and aria-controls the sidebar",
    [/<header class="top">\s*<button type="button" class="menu-btn" id="menu-btn"/.test(html), /aria-expanded="false"/.test(menuBtn), /aria-controls="sidebar"/.test(menuBtn), /aria-label="[^"]+"/.test(menuBtn)],
    [true, true, true, true]);
const block = (src, at) => { const i = src.indexOf(at); if (i < 0) return ""; let d = 0, j = src.indexOf("{", i); for (let k = j; k < src.length; k++) { if (src[k] === "{") d++; else if (src[k] === "}" && --d === 0) return src.slice(j, k + 1); } return ""; };
const phone = block(css, "@media (max-width: 899px)");
check("CSS: under 900px the sidebar is a hidden drawer and the menu button shows; above it the button is hidden",
    [/\.menu-btn \{ display: inline-flex; \}/.test(phone), /\.sidebar \{[^}]*position: fixed;[^}]*transform: translateX\(-105%\);[^}]*visibility: hidden;/.test(phone),
     /\.sidebar\.open \{[^}]*transform: none; visibility: visible;/.test(phone), /\.scrim \{ display: block;/.test(phone),
     /^\.menu-btn \{\s*display: none;/m.test(css), /^\.scrim \{ display: none; \}/m.test(css)],
    [true, true, true, true, true, true]);
check("JS: the drawer toggles aria-expanded and closes on Esc, the backdrop and choosing an item",
    [/menuBtn\.setAttribute\("aria-expanded", String\(open\)\)/.test(js), /ev\.key === "Escape" && sidebar\.classList\.contains\("open"\)\) drawer\(false/.test(js),
     /scrim\.addEventListener\("click", \(\) => drawer\(false/.test(js), /show\(b\.dataset\.panel\);\s*if \(sidebar\.classList\.contains\("open"\)\) drawer\(false/.test(js)],
    [true, true, true, true]);
// R45-12: the page sits in Cockpit's shell beside Cockpit's own menu, about 1000px wide in a 1280px window.
check("CSS: the side menu is compact (at most 190px, 13px type, icons kept) and a drawer below 900px, not 768px",
    [(+((css.match(/\.layout \{[^}]*grid-template-columns: (\d+)px minmax/) || [])[1] || 999)) <= 190,
     /\.nav-item \{[^}]*font-size: 13px;/.test(css), /\.nav-item \.ico \{ width: 18px; height: 18px; \}/.test(css),
     phone !== "", !css.includes("767px") && !css.includes("768px")],
    [true, true, true, true, true]);
// Review of R45-10: focus must not leave the open drawer, and a drawer left open by widening must not strand focus.
const drawerFn = block(js, "function drawer(open, refocus)");
check("JS: the drawer's width in JS is the CSS's (matchMedia on the same query)",
    (js.match(/const DRAWER = window\.matchMedia\("(\(max-width: \d+px\))"\);/) || [])[1], "(max-width: 899px)");
check("JS: while the drawer is open the content and the header (but its menu button) are inert",
    [/const behind = \[\$\("\.content"\), \.\.\.\[\.\.\.\$\("header\.top"\)\.children\]\.filter\(\(n\) => n !== menuBtn\)\];/.test(js),
     /for \(const n of behind\) n\.inert = open;/.test(drawerFn)],
    [true, true]);
check("JS: widening past the drawer width closes it, and focus returns to the menu button only while it shows",
    [/DRAWER\.addEventListener\("change", \(\) => \{ if \(!DRAWER\.matches && sidebar\.classList\.contains\("open"\)\) drawer\(false\); \}\);/.test(js),
     /else if \(refocus && menuBtn\.getClientRects\(\)\.length\) menuBtn\.focus\(\);/.test(drawerFn), /else if \(refocus\) menuBtn\.focus\(\)/.test(drawerFn)],
    [true, true, false]);
check("CSS: the sidebar items show keyboard focus", /\.nav-item:focus-visible/.test(css), true);
check("index.html: one confirm dialog", (html.match(/<dialog\b/g) || []).length, 1);
check("no innerHTML/outerHTML/insertAdjacentHTML/document.write in the JS",
    [js, cj].map((t) => /\.(innerHTML|outerHTML)\s*=|insertAdjacentHTML|document\.write/.test(t)), [false, false]);
check("no innerHTML = assignment with a variable", [js, cj].some((t) => /innerHTML\s*\+?=\s*[A-Za-z_$`]/.test(t)), false);
check("the page spawns in one place, and runs commands only through act()",
    [(js.match(/cockpit\.spawn\(/g) || []).length, (js.match(/\brun\(/g) || []).length], [1, 2]);
check("the VPN download and shown text use conf_text, not the path", [/new Blob\(\[dev\.conf_text\]/.test(js), /textContent = dev\.conf_text/.test(js), /new Blob\(\[dev\.conf\]/.test(js)], [true, true, false]);
check("turnOn always confirms", /async function turnOn[\s\S]*?const ok = await ask\(\{ title: `Turn on \$\{a\.name\}\?`[\s\S]*?if \(!ok\) return;[\s\S]*?B\.enable\(a\.id\)/.test(js), true);
check("local window: links leave through act(B.openLink(...)), only when LOCAL",
    [/const LOCAL = C\.isLocalWindow\(window\.location\.hostname\);/.test(js),
     /function wireLocal\(\) \{\s*if \(!LOCAL\) return;/.test(js), /act\(B\.openLink\(href\)\)/.test(js), /\n    wireLocal\(\);/.test(js)],
    [true, true, true, true]);
check("local window: administrative access through the superuser bridge pkexec, then a reload",
    [/proxy\("cockpit\.Superuser", "\/superuser"\)/.test(js), /su\.Start\("pkexec"\)/.test(js), /su\.Current !== "none"/.test(js)],
    [true, true, true]);
check("local window: no VPN download (it would vanish with the window), the saved file is named instead",
    [/link\.hidden = LOCAL;/.test(js), /saved\.hidden = !LOCAL;/.test(js), /Saved on this computer: \$\{dev\.conf\}/.test(js),
     /<p class="sub" id="vpn-conf-saved" hidden><\/p>/.test(html)], [true, true, true, true]);
check("index.html: the administrative-access bar, hidden until needed",
    [/<section class="card admin-bar" id="admin-bar" hidden/.test(html), /id="admin-on"/.test(html)], [true, true]);
check("the Public name panel has the Remote access card; its buttons go through act()",
    [/r == null \? "Unknown \(needs administrative access\)" : r\.on \? `On: \$\{r\.url\}` : "Off"/.test(js),
     /\} finally \{\s*loadNames\(\);/.test(js.slice(js.indexOf("function wireRemote"))),
     html.includes('id="remote-state"'), html.includes('id="remote-on"'), html.includes('id="remote-off"'), /\bwireRemote\(\);/.test(js),
        /act\(build\(\)\)/.test(js.slice(js.indexOf("function wireRemote"))), /\["#remote-on", B\.remoteOn\], \["#remote-off", B\.remoteOff\]/.test(js)],
    [true, true, true, true, true, true, true, true]);
check("act() confirms DESTRUCTIVE actions", /async function act\(cmd\) \{\s*if \(C\.DESTRUCTIVE\.has\(cmd\.action\)\)/.test(js), true);
check("the VPN QR is an image from a Blob URL", /new Blob\(\[dev\.qr_svg\]/.test(js) && /URL\.createObjectURL/.test(js), true);
check("the VPN panel lists vpn list's devices, each with a Remove that goes through act()",
    [html.includes('id="vpn-devices"'), /C\.parse\.vpnDevices\(await act\(B\.vpnList\(\)\)\)/.test(js),
        /\$\("#vpn-devices"\)/.test(js), /act\(B\.vpnRemoveDevice\(d\.name\)\)/.test(js)], [true, true, true, true]);
check("commands.js uses no DOM or cockpit", /\b(document|window|cockpit)\./.test(cj.replace(/^\s*\/\/.*$/gm, "")), false);
check("CSS: one column under 640px", /@media \(max-width: 640px\)[\s\S]*grid-template-columns: 1fr/.test(css), true);
check("CSS: a reduced-motion rule", /@media \(prefers-reduced-motion: reduce\)\s*\{[\s\S]*(animation|transition): none/.test(css), true);
check("CSS: the navy glass tokens", ["165deg", "#4a6cf0", "#3554d1", "#eef2ff", "rgba(226, 232, 255, 0.76)", "rgba(255, 255, 255, 0.085)",
    "rgba(255, 255, 255, 0.035)", "rgba(255, 255, 255, 0.11)", "cubic-bezier(.32, 1.22, .48, 1)", "backdrop-filter", "--nv-r-card: 20px", "--nv-r-button: 12px", "--nv-r-row: 10px"]
    .filter((t) => !css.includes(t)), []);
check("CSS: 44px touch targets", /--nv-touch: 44px/.test(css) && /min-height: var\(--nv-touch\)/.test(css), true);
check("CSS: no external fonts or imports", /@import|@font-face|url\(\s*["']?(https?:)?\/\//.test(css), false);
// The old brand and another browser's name, spelled so this file holds neither word (test-brand-name.sh).
const FORBIDDEN = new RegExp(["MemoryHigh", "MemoryMax", "aev" + "ora", "bra" + "ve"].join("|"), "i");
for (const [f, t] of [["index.html", html], ["novrin-server.js", js], ["commands.js", cj], ["novrin-server.css", css], ["manifest.json", read("manifest.json")]])
    check(`${f}: no Memory limits or other brands`, FORBIDDEN.test(t), false);

console.log(fail ? `${fail} failed` : "all passed");
process.exit(fail ? 1 : 0);
