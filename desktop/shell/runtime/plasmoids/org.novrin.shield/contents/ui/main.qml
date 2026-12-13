// Novrin Shield: a system tray entry for the security score, virus scans and quarantine, the
// firewall, encrypted DNS and USB protection. The work is done by /usr/bin/novrin-shield (the
// antivirus, as the person) and /usr/bin/novrin-shield-net (status as the person; changes through
// pkexec /usr/libexec/novrin-shield-net), which print key=value lines; this file runs them through
// the wrappers av, net and netRoot only, and keeps the results. Status is read when the
// plasmoid loads, when the popup opens and every 60 s while it is open; never while it is closed.
// Opened on its own by `plasmawindowed org.novrin.shield` (org.novrin.shield.desktop, or the popup's
// Open Shield button, which runs it through openWindow); there it is a full app window.
// Original Novrin work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property var avStatus: ({})        // novrin-shield av-status
    property var quarantine: []        // [{id, date, threat, path}]
    property var scoreChecks: ({})     // novrin-shield-net score (without score=)
    property int score: -1             // -1 until the first answer, or when it had none
    property bool scoreRead: false     // an answer came (with or without a score)
    property var firewall: ({})        // novrin-shield-net firewall status
    property var dns: ({})             // novrin-shield-net dns status
    property var usb: ({})             // novrin-shield-net usb status
    property var usbBlocked: []        // novrin-shield-net usb blocked: [{id, product, name}]
    property string scanning: ""       // "quick" or "full" while a scan runs
    property string acting: ""         // a change in progress (its name), "" when none
    property string message: ""
    property bool messageOk: true
    property var pending: ({})         // source name -> function(answer)
    property int runs: 0

    readonly property bool windowed: Plasmoid.formFactor === PlasmaCore.Types.Planar || Plasmoid.formFactor === PlasmaCore.Types.Application
    readonly property bool viewOpen: expanded || windowed

    Plasmoid.icon: "security-high-symbolic"
    Plasmoid.status: score >= 0 && score < 50 ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
    toolTipMainText: i18n("Shield")
    toolTipSubText: score < 0 ? i18n("Checking your security…")
        : scanning !== "" ? i18n("Scanning for viruses…")
        : i18n("Security score: %1 of 100", score)

    switchWidth: Kirigami.Units.gridUnit * 20
    switchHeight: Kirigami.Units.gridUnit * 20
    preferredRepresentation: windowed ? fullRepresentation : compactRepresentation

    // Green from 80, amber from 50 to 79, red below 50; the text colour until the score is known.
    function scoreColor(value) {
        if (value < 0) return Kirigami.Theme.textColor;
        if (value >= 80) return Kirigami.Theme.positiveTextColor;
        if (value >= 50) return Kirigami.Theme.neutralTextColor;
        return Kirigami.Theme.negativeTextColor;
    }

    // Single-quote a value for the shell (the executable engine runs a command line).
    function sq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    function run(argv, done) {
        runs += 1;
        const source = argv.map(sq).join(" ") + " #" + runs;  // unique per request
        pending[source] = done;
        shell.connectSource(source);
    }
    // The only ways a command is run: the three wrappers, and opening the window.
    function av(args, done) { run(["novrin-shield"].concat(args), done); }
    function net(args, done) { run(["novrin-shield-net"].concat(args), done); }
    function netRoot(args, done) { run(["pkexec", "/usr/libexec/novrin-shield-net"].concat(args), done); }
    // The popup's Open Shield button: the same plasmoid in its own window.
    function openWindow() { run(["plasmawindowed", "org.novrin.shield"], () => {}); }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            const done = root.pending[source];
            delete root.pending[source];
            disconnectSource(source);
            if (done) done({ code: data["exit code"], stdout: data["stdout"] || "", stderr: (data["stderr"] || "").trim() });
        }
    }

    function keyValues(text) {
        const out = {};
        text.split("\n").forEach(line => {
            const i = line.indexOf("=");
            if (i > 0) out[line.slice(0, i)] = line.slice(i + 1);
        });
        return out;
    }

    function refreshScore() {
        net(["score"], answer => {
            const kv = keyValues(answer.stdout);
            root.score = kv.score !== undefined ? parseInt(kv.score, 10) : -1;
            root.scoreRead = true;
            delete kv.score;
            root.scoreChecks = kv;
        });
    }
    function refreshAll() {
        refreshScore();
        av(["av-status"], answer => root.avStatus = keyValues(answer.stdout));
        av(["quarantine", "list"], answer => {
            root.quarantine = answer.stdout.split("\n").filter(l => l !== "").map(l => {
                const f = l.split("\t");
                return { id: f[0], date: f[1], threat: f[2], path: f.slice(3).join("\t") };
            });
        });
        net(["firewall", "status"], answer => root.firewall = keyValues(answer.stdout));
        net(["dns", "status"], answer => root.dns = keyValues(answer.stdout));
        net(["usb", "status"], answer => root.usb = keyValues(answer.stdout));
        net(["usb", "blocked"], answer => {
            root.usbBlocked = answer.code !== 0 ? [] : answer.stdout.split("\n").filter(l => l !== "").map(l => {
                const f = l.split("\t");
                return { id: f[0], product: f[1] || "", name: f[2] || "" };
            });
        });
    }

    // After a change: say how it went (pkexec cancelled is 126/127), then read everything again.
    function finished(what, okText) {
        return answer => {
            root.acting = "";
            root.messageOk = answer.code === 0;
            root.message = answer.code === 0 ? okText
                : answer.code === 126 || answer.code === 127 ? i18n("%1 was not changed: permission was not given.", what)
                : (answer.stderr || i18n("%1 could not be changed.", what));
            refreshAll();
        };
    }
    function act(name) {
        if (acting !== "") return false;
        acting = name;
        message = "";
        return true;
    }

    // --- Antivirus ---
    function scan(kind) {
        if (scanning !== "") return;
        scanning = kind;
        message = "";
        const done = answer => {
            root.scanning = "";
            const kv = keyValues(answer.stdout);
            root.messageOk = answer.code === 0;
            root.message = answer.code === 1 ? i18np("Found %1 threat and moved it to quarantine.",
                                                     "Found %1 threats and moved them to quarantine.",
                                                     parseInt(kv.infected || "1", 10))
                : answer.code === 0 ? i18n("Scan finished. No threats found.")
                : (answer.stderr || i18n("The scan could not finish."));
            refreshAll();
        };
        if (kind === "full") av(["scan", "full"], done);
        else av(["scan", "quick"], done);
    }
    function setRealtime(on) {
        if (!act("realtime")) return;
        const done = finished(i18n("Real-time protection"), on ? i18n("New downloads are now checked as they arrive.")
                                                              : i18n("New downloads are no longer checked as they arrive."));
        if (on) av(["realtime", "on"], done);
        else av(["realtime", "off"], done);
    }
    function restore(id) {
        if (!act("restore")) return;
        av(["quarantine", "restore", id], finished(i18n("The file"), i18n("The file was put back where it was.")));
    }
    // Called only from the Delete confirmation dialog in FullView.
    function deleteForGood(id) {
        if (!act("delete")) return;
        av(["quarantine", "delete", id], finished(i18n("The file"), i18n("The file was deleted for good.")));
    }

    // --- Network (changes run as root through pkexec) ---
    function setFirewallMode(mode) {
        if (!act("firewall")) return;
        const done = finished(i18n("The firewall"), mode === "public" ? i18n("Public mode is on.") : i18n("Home mode is on."));
        if (mode === "public") netRoot(["firewall", "mode", "public"], done);
        else netRoot(["firewall", "mode", "home"], done);
    }
    function setOpenWifi(on) {
        if (!act("open-wifi")) return;
        const done = finished(i18n("The open Wi-Fi setting"), on ? i18n("Open Wi-Fi networks will use Public mode.")
                                                                 : i18n("Open Wi-Fi networks will use your usual mode."));
        if (on) netRoot(["firewall", "open-wifi", "on"], done);
        else netRoot(["firewall", "open-wifi", "off"], done);
    }
    function setDns(mode) {
        if (!act("dns")) return;
        const done = finished(i18n("Encrypted DNS"), mode === "off" ? i18n("Encrypted DNS is off.") : i18n("Encrypted DNS is on."));
        if (mode === "strict") netRoot(["dns", "strict"], done);
        else if (mode === "opportunistic") netRoot(["dns", "opportunistic"], done);
        else netRoot(["dns", "off"], done);
    }
    // Turning it on is called only from the USB confirmation dialog in FullView.
    function setUsb(on) {
        if (!act("usb")) return;
        const done = finished(i18n("USB protection"), on ? i18n("Unknown USB devices are now blocked.")
                                                       : i18n("All USB devices are allowed again."));
        if (on) netRoot(["usb", "on"], done);
        else netRoot(["usb", "off"], done);
    }

    // Allowing a blocked device asks for the administrator's password (polkit).
    function allowUsb(id) {
        if (!act("usb-allow")) return;
        netRoot(["usb", "allow", id], finished(i18n("The USB device"), i18n("The USB device is allowed.")));
    }

    // The failing checks of the score, in plain words; fix names what FullView offers.
    function failingChecks() {
        const c = scoreChecks, out = [];
        if (c.firewall === "no") out.push({ text: i18n("The firewall is not running"), fix: "" });
        if (c.firewall_mode !== undefined && c.firewall_mode !== "home" && c.firewall_mode !== "public")
            out.push({ text: i18n("The firewall is not set to Home or Public"), fix: "firewall-home", label: i18n("Use Home") });
        if (c.dns_encrypted === "no") out.push({ text: i18n("Encrypted DNS is off"), fix: "dns-on", label: i18n("Turn on") });
        if (c.usbguard === "no") out.push({ text: i18n("Unknown USB devices are not blocked"), fix: "usb-on", label: i18n("Turn on") });
        if (c.hardening === "no") out.push({ text: i18n("Extra system protections are not active"), fix: "" });
        if (c.selinux_enforcing === "no") out.push({ text: i18n("App confinement (SELinux) is not enforcing"), fix: "" });
        if (c.secure_boot === "no") out.push({ text: i18n("Secure Boot is off"), fix: "" });
        if (c.secure_boot === "unknown") out.push({ text: i18n("Secure Boot could not be checked"), fix: "" });
        if (c.auto_updates === "no") out.push({ text: i18n("Automatic updates are off"), fix: "" });
        return out;
    }

    // While the popup is open: every 60 s. Closed: nothing runs.
    Timer {
        interval: 60 * 1000
        repeat: true
        running: root.viewOpen
        onTriggered: root.refreshAll()
    }
    onExpandedChanged: if (root.expanded) refreshAll()
    Component.onCompleted: refreshScore()  // once, for the tray icon's colour

    // The tray icon's right-click menu (the tray builds it from these, after emitting
    // contextualActionsAboutToShow): open the window, a quick scan, and the firewall's state.
    // The firewall item only reports (no on/off command exists; its mode is set in the window).
    readonly property string firewallOn: firewall.running !== undefined ? firewall.running
        : scoreChecks.firewall !== undefined ? scoreChecks.firewall : ""
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Open Shield")
            icon.name: "security-high-symbolic"
            onTriggered: root.openWindow()
        },
        PlasmaCore.Action {
            text: root.scanning !== "" ? i18n("Scanning…") : i18n("Quick scan")
            icon.name: "system-search-symbolic"
            enabled: root.scanning === ""
            onTriggered: root.scan("quick")
        },
        PlasmaCore.Action {
            text: root.firewallOn === "yes" ? i18n("Firewall: On")
                : root.firewallOn === "no" ? i18n("Firewall: Off") : i18n("Firewall: checking…")
            icon.name: "security-high-symbolic"
            enabled: false
        }
    ]
    // Read the firewall's state as the menu opens; the item updates when the answer comes.
    Connections {
        target: Plasmoid
        function onContextualActionsAboutToShow() {
            root.net(["firewall", "status"], answer => root.firewall = root.keyValues(answer.stdout));
        }
    }

    compactRepresentation: MouseArea {
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded
        // A double click opens the app window; the first click's popup is closed again.
        onDoubleClicked: {
            root.expanded = false;
            root.openWindow();
        }
        Kirigami.Icon {
            anchors.fill: parent
            source: "security-high-symbolic"
            active: parent.containsMouse
            isMask: true
            // The score's colour: green from 80, amber from 50, red below.
            color: root.scoreColor(root.score)
        }
    }

    fullRepresentation: FullView {
        store: root
        // In its own window: an app with a sidebar. In the tray: a compact popup.
        Layout.preferredWidth: root.windowed ? Kirigami.Units.gridUnit * 54 : Kirigami.Units.gridUnit * 22
        Layout.preferredHeight: root.windowed ? Kirigami.Units.gridUnit * 36 : Math.max(Kirigami.Units.gridUnit * 14, implicitHeight)
        Layout.minimumWidth: root.windowed ? Kirigami.Units.gridUnit * 52 : Kirigami.Units.gridUnit * 18
        Layout.minimumHeight: root.windowed ? Kirigami.Units.gridUnit * 34 : Kirigami.Units.gridUnit * 12
    }
}
