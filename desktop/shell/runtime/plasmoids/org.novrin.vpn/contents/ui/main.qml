// Novrin VPN: a system tray entry to connect NordVPN or Surfshark (WireGuard configs), pick a
// location, and set the kill switch and auto-connect on open Wi-Fi. The work is done by
// /usr/bin/novrin-vpn, which prints key=value lines (status) or one item per line; this file runs
// it through the wrapper vpn only, and keeps the results. Status is read once when the plasmoid
// loads (for the tray icon's colour), when the popup opens, and while it is open every 5 s when
// connecting, otherwise every 30 s; never while it is closed.
// Opened on its own by `plasmawindowed org.novrin.vpn` (org.novrin.vpn.desktop, or the popup's
// Open Novrin VPN button, which runs it through openWindow); there it is a full app window.
// Original Novrin work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property var vpnStatus: ({})       // novrin-vpn status
    property bool statusRead: false    // an answer has come (even an error)
    property string statusError: ""
    property var providers: ({})       // novrin-vpn providers: name -> readiness
    property var countries: []         // novrin-vpn countries nordvpn
    property var profiles: []          // novrin-vpn countries surfshark
    property string provider: ""       // the side of the selector shown; "" until chosen
    property string location: ""       // the chosen country or profile; "" is Fastest (NordVPN)
    property string acting: ""         // a command in progress (its name), "" when none
    property string message: ""
    property bool messageOk: true
    property var pending: ({})         // source name -> function(answer)
    property int runs: 0
    property double now: Date.now()

    readonly property bool windowed: Plasmoid.formFactor === PlasmaCore.Types.Planar || Plasmoid.formFactor === PlasmaCore.Types.Application
    readonly property bool viewOpen: expanded || windowed
    // While our own connect runs the backend may not say "connecting" yet.
    readonly property string vpnState: acting === "connect" && vpnStatus.state !== "connected" ? "connecting"
        : (vpnStatus.state || "disconnected")
    readonly property bool blocked: vpnState === "disconnected" && vpnStatus.killswitch === "on"
    readonly property string shownProvider: provider !== "" ? provider
        : vpnStatus.provider === "nordvpn" || vpnStatus.provider === "surfshark" ? vpnStatus.provider
        : providers.surfshark === "Ready" && providers.nordvpn !== "Ready" ? "surfshark" : "nordvpn"
    // Whether Connect can go: NordVPN signed in, or a Surfshark config to connect with.
    readonly property bool canConnect: shownProvider === "nordvpn" ? providers.nordvpn === "Ready"
        : profiles.length > 0

    Plasmoid.icon: vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"
    Plasmoid.status: blocked ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
    toolTipMainText: i18n("VPN")
    toolTipSubText: vpnState === "connected" ? i18n("Connected to %1", providerName(vpnStatus.provider))
        : vpnState === "connecting" ? i18n("Connecting…")
        : blocked ? i18n("Not connected. The kill switch is blocking the internet.")
        : i18n("Not connected")

    switchWidth: Kirigami.Units.gridUnit * 20
    switchHeight: Kirigami.Units.gridUnit * 20
    preferredRepresentation: windowed ? fullRepresentation : compactRepresentation

    // Green when connected, amber while connecting, red when the kill switch blocks the internet
    // (on, and the VPN down); the plain text colour when simply not connected.
    function iconColor(state, killswitch) {
        if (state === "connected") return Kirigami.Theme.positiveTextColor;
        if (state === "connecting") return Kirigami.Theme.neutralTextColor;
        if (killswitch === "on") return Kirigami.Theme.negativeTextColor;
        return Kirigami.Theme.textColor;
    }
    function providerName(id) {
        return id === "nordvpn" ? "NordVPN" : id === "surfshark" ? "Surfshark" : "";
    }

    // Single-quote a value for the shell (the executable engine runs a command line).
    function sq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    function run(argv, done) {
        runs += 1;
        const source = argv.map(sq).join(" ") + " #" + runs;  // unique per request
        pending[source] = done;
        shell.connectSource(source);
    }
    // The only ways a command is run: the wrapper vpn, and opening the window.
    function vpn(args, done) { run(["novrin-vpn"].concat(args), done); }
    // The popup's Open Novrin VPN button: the same plasmoid in its own window.
    function openWindow() { run(["plasmawindowed", "org.novrin.vpn"], () => {}); }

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
    function lines(text) { return text.split("\n").map(l => l.trim()).filter(l => l !== ""); }

    function refreshStatus() {
        vpn(["status"], answer => {
            root.statusRead = true;
            root.statusError = answer.code === 0 ? "" : i18n("The VPN status could not be read.");
            root.vpnStatus = answer.code === 0 ? keyValues(answer.stdout) : {};
            root.now = Date.now();
        });
    }
    function refreshAll() {
        refreshStatus();
        vpn(["providers"], answer => {
            const out = {};
            lines(answer.stdout).forEach(l => {
                const f = l.split("\t");
                if (f.length >= 2) out[f[0]] = f[1];
            });
            root.providers = out;
        });
        vpn(["countries", "nordvpn"], answer => root.countries = answer.code === 0 ? lines(answer.stdout) : []);
        vpn(["countries", "surfshark"], answer => root.profiles = answer.code === 0 ? lines(answer.stdout) : []);
    }

    // After a command: say how it went (a cancelled password prompt is 126/127), then read again.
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

    // --- Connection ---
    function connect() {
        const which = shownProvider;
        const country = location;
        const profile = location !== "" ? location : (profiles[0] || "");
        if (!act("connect")) return;
        const done = answer => {
            root.acting = "";
            root.messageOk = answer.code === 0;
            root.message = answer.code === 0 ? "" : (answer.stderr || i18n("The VPN could not connect."));
            root.refreshAll();
        };
        if (which === "surfshark") vpn(["connect", "surfshark", profile], done);
        else if (country === "") vpn(["connect", "nordvpn"], done);
        else vpn(["connect", "nordvpn", country], done);
    }
    function disconnect() {
        if (!act("disconnect")) return;
        vpn(["disconnect"], finished(i18n("The VPN"), i18n("The VPN is disconnected.")));
    }
    function openApp(which) {
        const done = answer => {
            if (answer.code !== 0) {
                root.messageOk = false;
                root.message = answer.stderr || i18n("The app could not be opened.");
            }
        };
        if (which === "surfshark") vpn(["open-app", "surfshark"], done);
        else vpn(["open-app", "nordvpn"], done);
    }

    // --- Surfshark configs ---
    // On success, onImported(file) is called: FullView then asks whether to delete the download.
    signal imported(string file)
    function importConfig(file) {
        if (!act("import")) return;
        vpn(["surfshark", "import", file], answer => {
            root.acting = "";
            root.messageOk = answer.code === 0;
            root.message = answer.code === 0 ? i18n("The Surfshark config was added.")
                : (answer.stderr || i18n("The Surfshark config could not be added."));
            root.refreshAll();
            if (answer.code === 0) root.imported(file);
        });
    }
    // Called only from the "Delete the downloaded file?" dialog in FullView.
    function forgetFile(file) {
        if (!act("forget-file")) return;
        vpn(["surfshark", "forget-file", file], finished(i18n("The downloaded file"), i18n("The downloaded file was deleted.")));
    }
    // Called only from the remove confirmation dialog in FullView.
    function removeProfile(profile) {
        if (!act("remove")) return;
        if (location === profile) location = "";
        vpn(["surfshark", "remove", profile], finished(i18n("The Surfshark location"), i18n("%1 was removed.", profile)));
    }

    // --- Protection ---
    function setKillswitch(on) {
        if (!act("killswitch")) return;
        const done = finished(i18n("The kill switch"), on ? i18n("The internet is blocked whenever the VPN is not connected.")
                                                          : i18n("The internet works without the VPN again."));
        if (on) vpn(["killswitch", "on"], done);
        else vpn(["killswitch", "off"], done);
    }
    function setAutoconnect(on) {
        if (!act("autoconnect")) return;
        const done = finished(i18n("Auto-connect"), on ? i18n("The VPN will connect on open Wi-Fi networks.")
                                                     : i18n("The VPN will not connect on its own on open Wi-Fi."));
        if (on) vpn(["autoconnect-untrusted", "on"], done);
        else vpn(["autoconnect-untrusted", "off"], done);
    }

    // While the popup is open: every 5 s while connecting, otherwise every 30 s. Closed: nothing runs.
    Timer {
        interval: root.vpnState === "connecting" ? 5 * 1000 : 30 * 1000
        repeat: true
        running: root.viewOpen
        onTriggered: root.refreshStatus()
    }
    // The "Connected for" counter: only the clock moves, no command runs.
    Timer {
        interval: 30 * 1000
        repeat: true
        running: root.viewOpen && root.vpnState === "connected"
        onTriggered: root.now = Date.now()
    }
    onExpandedChanged: if (root.expanded) refreshAll()
    Component.onCompleted: refreshStatus()  // once, for the tray icon's colour

    // The tray icon's right-click menu (the tray builds it from these, after emitting
    // contextualActionsAboutToShow): open the window, Connect or Disconnect, and the kill switch.
    // Connect goes where the view's Connect goes (connect(): the chosen or default provider and place).
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Open Novrin VPN")
            icon.name: "network-vpn-symbolic"
            onTriggered: root.openWindow()
        },
        PlasmaCore.Action {
            text: root.vpnState === "disconnected" ? i18n("Connect") : i18n("Disconnect")
            icon.name: root.vpnState === "disconnected" ? "network-connect-symbolic" : "network-disconnect-symbolic"
            enabled: root.acting === "" && root.statusError === "" && (root.vpnState !== "disconnected" || root.canConnect)
            onTriggered: root.vpnState === "disconnected" ? root.connect() : root.disconnect()
        },
        PlasmaCore.Action {
            text: root.vpnStatus.killswitch === "on" ? i18n("Kill switch: On") : i18n("Kill switch: Off")
            icon.name: "security-high-symbolic"
            checkable: true
            checked: root.vpnStatus.killswitch === "on"
            enabled: root.acting === "" && root.statusRead && root.statusError === ""
            onTriggered: root.setKillswitch(root.vpnStatus.killswitch !== "on")
        }
    ]
    // Read what the popup reads when it opens, so Connect knows the provider and its places;
    // the items update when the answers come.
    Connections {
        target: Plasmoid
        function onContextualActionsAboutToShow() { root.refreshAll(); }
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
            source: root.vpnState === "disconnected" ? "network-vpn-disconnected-symbolic" : "network-vpn-symbolic"
            active: parent.containsMouse
            isMask: true
            // Green connected, amber connecting, red when the kill switch blocks the internet.
            color: root.iconColor(root.vpnState, root.vpnStatus.killswitch)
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
