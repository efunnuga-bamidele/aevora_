// Aevora Storage: a system tray entry (Hardware) for how full the drives are, disk health,
// what uses space in the home folder and a few safe cleanups. All work is done by
// /usr/bin/aevora-storage, which prints JSON; this file runs it and keeps the results.
// Scans run only while the popup is open, except a light drives check (no home scan) every
// ten minutes for the tray icon. Opened on its own by `plasmawindowed org.aevora.storage`
// (org.aevora.storage.desktop). Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property var drives: []
    property string drivesError: ""
    property bool drivesBusy: false
    property var health: null
    property bool healthBusy: false
    property var largest: null
    property bool largestBusy: false
    property var cleanable: null
    property bool cleanableBusy: false
    property string cleaningId: ""
    property string cleanMessage: ""
    property bool cleanOk: true
    // Requests in flight: source name -> function that takes the parsed JSON.
    property var pending: ({})
    property int runs: 0

    readonly property bool windowed: Plasmoid.formFactor === PlasmaCore.Types.Planar || Plasmoid.formFactor === PlasmaCore.Types.Application
    readonly property bool anyFull: drives.some(d => d.percent > 90)
    readonly property var systemDrive: drives.find(d => d.role === "system") || drives[0] || null

    Plasmoid.icon: "aevora-storage-symbolic"
    Plasmoid.status: anyFull ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus
    toolTipMainText: i18n("Storage")
    toolTipSubText: systemDrive
        ? i18n("%1 free of %2 on the system drive", formatBytes(systemDrive.free_bytes), formatBytes(systemDrive.total_bytes))
        : (drivesError || i18n("Checking drives…"))

    switchWidth: Kirigami.Units.gridUnit * 20
    switchHeight: Kirigami.Units.gridUnit * 20
    preferredRepresentation: windowed ? fullRepresentation : compactRepresentation

    // Single-quote a value for the shell (the executable engine runs a command line).
    function sq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    // Run aevora-storage with these arguments; done(json) gets its answer (or {error}).
    function run(args, done) {
        runs += 1;
        const source = "aevora-storage " + args.map(sq).join(" ") + " #" + runs;  // unique per request
        pending[source] = done;
        shell.connectSource(source);
    }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            const done = root.pending[source];
            delete root.pending[source];
            disconnectSource(source);
            let answer;
            try {
                answer = JSON.parse(data["stdout"] || "");
            } catch (e) {
                answer = { error: (data["stderr"] || "").trim() || i18n("Aevora Storage did not answer") };
            }
            if (done) done(answer);
        }
    }

    function checkDrives() {
        if (drivesBusy) return;
        drivesBusy = true;
        run(["overview", "--drives-only"], gotDrives);
    }
    function gotDrives(answer) {
        root.drivesBusy = false;
        root.drivesError = answer.error || "";
        if (!answer.error) root.drives = answer.drives || [];
    }
    function refreshAll() {
        checkDrives();
        if (!healthBusy) { healthBusy = true; run(["health"], gotHealth); }
        if (!largestBusy) { largestBusy = true; run(["largest", "--limit", "8"], gotLargest); }
        if (!cleanableBusy) { cleanableBusy = true; run(["cleanable"], gotCleanable); }
    }
    function gotHealth(answer) { root.healthBusy = false; root.health = answer; }
    function gotLargest(answer) { root.largestBusy = false; root.largest = answer; }
    function gotCleanable(answer) { root.cleanableBusy = false; root.cleanable = answer; }
    // The answer to a confirmed cleanup (started only by the confirmation dialog in FullView).
    function cleaned(answer) {
        root.cleanOk = !answer.error && answer.ok !== false;
        root.cleanMessage = answer.error ? answer.error
            : !root.cleanOk ? i18n("The cleanup did not finish")
            : answer.freed_bytes > 0 ? i18n("Freed %1", formatBytes(answer.freed_bytes))
            : i18n("Done");
        root.cleaningId = "";
        refreshAll();
    }

    function formatBytes(bytes) {
        if (bytes === null || bytes === undefined) return i18n("unknown size");
        const units = ["B", "KB", "MB", "GB", "TB", "PB"];
        let value = bytes, i = 0;
        while (value >= 1000 && i < units.length - 1) { value /= 1000; i += 1; }
        return (i > 0 && value < 10 ? value.toFixed(1) : Math.round(value)) + " " + units[i];
    }
    function fillColor(percent) {
        if (percent > 90) return Kirigami.Theme.negativeTextColor;
        if (percent >= 75) return Kirigami.Theme.neutralTextColor;
        return Kirigami.Theme.positiveTextColor;
    }
    function toUrl(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
    function parentOf(p) { const i = p.lastIndexOf("/"); return i <= 0 ? "/" : p.slice(0, i); }
    // Opens a folder in the file manager (Dolphin).
    function openFolder(path) { Qt.openUrlExternally(toUrl(path)); }

    // Exactly what a cleanup removes, for its confirmation dialog.
    function describeCleanup(item) {
        let what;
        if (item.id === "user-cache") {
            what = i18n("Everything inside %1 except the thumbnails folder: data apps keep to start and load faster. They make it again, so they may be slower the next time.", item.path);
            const parts = (item.parts || []).slice(0, 3).map(p => p.name + " (" + formatBytes(p.bytes) + ")");
            if (parts.length) what += " " + i18n("Largest parts: %1.", parts.join(", "));
        } else if (item.id === "thumbnails") {
            what = i18n("All thumbnail pictures in %1. They are made again when you browse folders.", item.path);
        } else if (item.id === "trash") {
            // aevora-storage empties exactly these folders (TRASH_PARTS), nothing else.
            what = i18n("Everything inside %1: the files in your Trash and the notes on where they came from. Those files are deleted for good. Trash on other drives is not touched.",
                        (item.paths || []).join(i18n(" and ")));
        } else if (item.id === "flatpak-unused") {
            what = i18np("%1 Flatpak runtime installed for you that no app uses: %2. One that an app starts using before you clean is kept.",
                         "%1 Flatpak runtimes installed for you that no app uses: %2. Any that an app starts using before you clean is kept.",
                         item.count || 0, (item.refs || []).join(", "));
        } else if (item.id === "podman-images") {
            // podman image prune: every untagged image no container uses, when it runs.
            what = i18n("Every container image with no tag that no container uses (%1 now).", item.count || 0);
        } else {
            what = item.label + (item.path ? " (" + item.path + ")" : "");
        }
        return what + "\n\n" + i18n("This frees about %1 and cannot be undone.", formatBytes(item.bytes));
    }

    // The light check for the tray icon and tooltip: drives only, every ten minutes.
    Timer {
        interval: 10 * 60 * 1000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.checkDrives()
    }
    onExpandedChanged: if (root.expanded) refreshAll()

    compactRepresentation: MouseArea {
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded
        Kirigami.Icon {
            anchors.fill: parent
            source: "aevora-storage-symbolic"
            active: parent.containsMouse
            isMask: true
            // A drive over 90% full turns the icon the theme's warning colour.
            color: root.anyFull ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.textColor
        }
    }

    fullRepresentation: FullView {
        store: root
        Layout.preferredWidth: Kirigami.Units.gridUnit * 24
        Layout.preferredHeight: Kirigami.Units.gridUnit * 34
        Layout.minimumWidth: Kirigami.Units.gridUnit * 20
        Layout.minimumHeight: Kirigami.Units.gridUnit * 20
    }
}
