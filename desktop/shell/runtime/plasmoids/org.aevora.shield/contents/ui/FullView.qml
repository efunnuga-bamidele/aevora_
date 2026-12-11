// The Aevora Shield popup: Security score, Antivirus, Firewall, Encrypted DNS and USB protection.
// Theme colours only. Deleting a quarantined file and turning USB protection on each start only
// from their confirmation dialogs at the end of this file. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami

PlasmaExtras.Representation {
    id: view
    property var store

    readonly property int pad: Kirigami.Units.largeSpacing * 2
    readonly property color trackColor: Kirigami.ColorUtils.linearInterpolation(
        Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.15)
    readonly property color dimText: Kirigami.Theme.disabledTextColor
    readonly property bool busy: store.acting !== "" || store.scanning !== ""

    // In its own window (plasmawindowed) there is no "popup opened": read everything when shown.
    Component.onCompleted: if (store.windowed) store.refreshAll()

    function when(iso) {
        if (!iso) return "";
        const d = new Date(iso);
        return isNaN(d.getTime()) ? iso : d.toLocaleString(Qt.locale(), Locale.ShortFormat);
    }
    function definitionsText() {
        const s = store.avStatus;
        if (s.engine === "missing") return i18n("The virus scanner is not installed.");
        if (s.signatures !== "present") return i18n("Virus definitions have not been downloaded yet.");
        return i18n("Virus definitions from %1", when(s.signatures_updated));
    }
    function lastScanText() {
        const s = store.avStatus;
        if (!s.last_scan) return i18n("No scan yet.");
        const result = { clean: i18n("no threats found"),
                         infected: i18np("%1 threat found", "%1 threats found", parseInt(s.last_scan_infected || "1", 10)),
                         incomplete: i18n("some files could not be read"),
                         error: i18n("the scan could not finish") }[s.last_scan_result] || s.last_scan_result;
        return i18n("Last scan %1: %2", when(s.last_scan), result);
    }
    function fix(item) {
        if (item.fix === "firewall-home") store.setFirewallMode("home");
        else if (item.fix === "dns-on") store.setDns("opportunistic");
        else if (item.fix === "usb-on") confirmUsb.open();
    }

    header: PlasmaExtras.PlasmoidHeading {
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: view.pad - Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing
            PlasmaExtras.Heading {
                Layout.fillWidth: true
                level: 1
                text: i18n("Shield")
            }
            PC3.BusyIndicator {
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                running: visible
                visible: view.busy
            }
            PC3.ToolButton {
                icon.name: "view-refresh"
                text: i18n("Refresh")
                display: PC3.AbstractButton.IconOnly
                PC3.ToolTip.text: text
                PC3.ToolTip.visible: hovered
                onClicked: view.store.refreshAll()
            }
        }
    }

    // A heading for each part of the view.
    component Section: PlasmaExtras.Heading {
        Layout.topMargin: Kirigami.Units.largeSpacing
        Layout.leftMargin: view.pad
        level: 3
    }
    // A line of explanation under a control.
    component Note: PC3.Label {
        Layout.fillWidth: true
        Layout.leftMargin: view.pad
        Layout.rightMargin: view.pad
        wrapMode: Text.Wrap
        color: view.dimText
        font: Kirigami.Theme.smallFont
    }
    // One button of a segmented control: shows as pressed when it is the current choice.
    component Segment: PC3.Button {
        property bool current: false
        Layout.fillWidth: true
        checkable: false
        checked: current
        enabled: !view.busy && !current
    }

    contentItem: PC3.ScrollView {
        id: scroll
        PC3.ScrollBar.horizontal.policy: PC3.ScrollBar.AlwaysOff

        ColumnLayout {
            width: scroll.availableWidth
            spacing: Kirigami.Units.largeSpacing

            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.topMargin: view.pad / 2
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                visible: view.store.message !== ""
                type: view.store.messageOk ? Kirigami.MessageType.Positive : Kirigami.MessageType.Error
                text: view.store.message
                showCloseButton: true
                onVisibleChanged: if (!visible) view.store.message = ""
            }

            // --- Security score -------------------------------------------------------------
            Section { Layout.topMargin: view.pad / 2; text: i18n("Security score") }
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                spacing: Kirigami.Units.largeSpacing * 2
                Item {  // the ring
                    id: ring
                    readonly property real size: Kirigami.Units.gridUnit * 5
                    readonly property real line: Kirigami.Units.gridUnit * 0.5
                    Layout.preferredWidth: size
                    Layout.preferredHeight: size
                    Layout.alignment: Qt.AlignTop
                    Shape {
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: view.trackColor
                            strokeWidth: ring.line
                            PathAngleArc {
                                centerX: ring.size / 2; centerY: ring.size / 2
                                radiusX: (ring.size - ring.line) / 2; radiusY: radiusX
                                startAngle: 0; sweepAngle: 360
                            }
                        }
                        ShapePath {
                            fillColor: "transparent"
                            strokeColor: view.store.scoreColor(view.store.score)
                            strokeWidth: ring.line
                            capStyle: ShapePath.RoundCap
                            PathAngleArc {
                                centerX: ring.size / 2; centerY: ring.size / 2
                                radiusX: (ring.size - ring.line) / 2; radiusY: radiusX
                                startAngle: -90
                                sweepAngle: 360 * Math.max(0, view.store.score) / 100
                            }
                        }
                    }
                    PC3.Label {
                        anchors.centerIn: parent
                        text: view.store.score < 0 ? "…" : view.store.score
                        font.pixelSize: Kirigami.Units.gridUnit * 1.6
                        font.bold: true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: Kirigami.Units.smallSpacing
                    readonly property var failing: view.store.failingChecks()
                    PC3.Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: view.store.score < 0 ? i18n("Checking your security…")
                            : parent.failing.length === 0 ? i18n("Everything is protected.")
                            : i18n("To raise your score:")
                    }
                    Repeater {
                        model: parent.failing
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            PC3.Label {
                                Layout.fillWidth: true
                                text: modelData.text
                                wrapMode: Text.Wrap
                                color: view.dimText
                            }
                            PC3.Button {
                                visible: modelData.fix !== ""
                                text: modelData.label || ""
                                enabled: !view.busy
                                onClicked: view.fix(modelData)
                            }
                        }
                    }
                }
            }

            // --- Antivirus ------------------------------------------------------------------
            Section { text: i18n("Virus protection") }
            Note { text: view.definitionsText() }
            Note { text: view.store.scanning !== "" ? i18n("Scanning… you can keep working.") : view.lastScanText() }
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                PC3.Button {
                    Layout.fillWidth: true
                    icon.name: "security-high"
                    text: view.store.scanning === "quick" ? i18n("Scanning…") : i18n("Quick scan")
                    enabled: view.store.scanning === ""
                    onClicked: view.store.scan("quick")
                }
                PC3.Button {
                    Layout.fillWidth: true
                    icon.name: "drive-harddisk"
                    text: view.store.scanning === "full" ? i18n("Scanning…") : i18n("Full scan")
                    enabled: view.store.scanning === ""
                    onClicked: view.store.scan("full")
                }
            }
            PC3.Switch {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                text: i18n("Check new downloads as they arrive")
                checked: view.store.avStatus.realtime === "on"
                enabled: !view.busy
                onToggled: {
                    const want = checked;
                    checked = Qt.binding(() => view.store.avStatus.realtime === "on");
                    view.store.setRealtime(want);
                }
            }
            PC3.Label {
                Layout.leftMargin: view.pad
                text: i18n("Quarantine")
                font.bold: true
            }
            Note {
                visible: view.store.quarantine.length === 0
                text: i18n("Nothing in quarantine.")
            }
            Repeater {
                model: view.store.quarantine
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: view.pad
                    Layout.rightMargin: view.pad
                    spacing: Kirigami.Units.largeSpacing
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        PC3.Label {
                            Layout.fillWidth: true
                            text: modelData.path.slice(modelData.path.lastIndexOf("/") + 1)
                            font.bold: true
                            elide: Text.ElideMiddle
                        }
                        PC3.Label {
                            Layout.fillWidth: true
                            text: i18n("%1  ·  %2", modelData.threat, view.when(modelData.date))
                            color: view.dimText
                            font: Kirigami.Theme.smallFont
                            elide: Text.ElideRight
                        }
                    }
                    PC3.Button {
                        text: i18n("Restore")
                        enabled: !view.busy
                        onClicked: view.store.restore(modelData.id)
                    }
                    PC3.Button {
                        text: i18n("Delete…")
                        enabled: !view.busy
                        onClicked: {
                            confirmDelete.entry = modelData;
                            confirmDelete.open();
                        }
                    }
                }
            }

            // --- Firewall -------------------------------------------------------------------
            Section { text: i18n("Firewall") }
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                spacing: 0
                Segment {
                    text: i18n("Home")
                    current: view.store.firewall.mode === "home"
                    onClicked: view.store.setFirewallMode("home")
                }
                Segment {
                    text: i18n("Public")
                    current: view.store.firewall.mode === "public"
                    onClicked: view.store.setFirewallMode("public")
                }
            }
            Note {
                text: view.store.firewall.running === "no" ? i18n("The firewall is not running.")
                    : view.store.firewall.mode === "public"
                        ? i18n("Public: other devices on this network cannot see or reach this computer.")
                        : i18n("Home: devices you trust on this network can find this computer.")
            }
            PC3.Switch {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                text: i18n("Use Public mode on open Wi-Fi")
                checked: view.store.firewall.open_wifi !== "off"
                enabled: !view.busy
                onToggled: {
                    const want = checked;
                    checked = Qt.binding(() => view.store.firewall.open_wifi !== "off");
                    view.store.setOpenWifi(want);
                }
            }

            // --- Encrypted DNS --------------------------------------------------------------
            Section { text: i18n("Encrypted DNS") }
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                spacing: 0
                Segment {
                    text: i18n("Off")
                    current: view.store.dns.mode === "off"
                    onClicked: view.store.setDns("off")
                }
                Segment {
                    text: i18n("Standard")
                    current: view.store.dns.mode === "opportunistic"
                    onClicked: view.store.setDns("opportunistic")
                }
                Segment {
                    text: i18n("Strict")
                    current: view.store.dns.mode === "strict"
                    onClicked: view.store.setDns("strict")
                }
            }
            Note {
                text: view.store.dns.mode === "strict"
                    ? i18n("Website lookups are always private. If the private service cannot be reached, websites will not load. Some VPNs' own DNS may stop resolving names.")
                    : view.store.dns.mode === "opportunistic"
                        ? i18n("Website lookups are private whenever the network allows it.")
                        : i18n("Your network can see which websites you look up.")
            }

            // --- USB protection -------------------------------------------------------------
            Section { text: i18n("USB protection") }
            PC3.Switch {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                text: i18n("Blocks unknown USB devices")
                checked: view.store.usb.protection === "on"
                enabled: !view.busy
                onToggled: {
                    const want = checked;
                    checked = Qt.binding(() => view.store.usb.protection === "on");
                    if (want) confirmUsb.open();
                    else view.store.setUsb(false);
                }
            }
            Note { text: i18n("Devices plugged in when you turn this on keep working.") }
            PC3.Label {
                Layout.leftMargin: view.pad
                visible: view.store.usb.protection === "on"
                text: i18n("Blocked devices")
                font.bold: true
            }
            Note {
                visible: view.store.usb.protection === "on" && view.store.usbBlocked.length === 0
                text: i18n("No blocked devices")
            }
            Repeater {
                model: view.store.usb.protection === "on" ? view.store.usbBlocked : []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: view.pad
                    Layout.rightMargin: view.pad
                    spacing: Kirigami.Units.largeSpacing
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        PC3.Label {
                            Layout.fillWidth: true
                            text: modelData.name !== "" ? modelData.name : i18n("Unnamed USB device")
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        PC3.Label {
                            Layout.fillWidth: true
                            text: modelData.product
                            color: view.dimText
                            font: Kirigami.Theme.smallFont
                        }
                    }
                    PC3.Button {
                        text: i18n("Allow")
                        enabled: !view.busy
                        onClicked: view.store.allowUsb(modelData.id)
                    }
                }
            }
            Item { Layout.preferredHeight: view.pad / 2 }
        }
    }

    // The only place a quarantined file is deleted: after the person confirms it.
    Kirigami.PromptDialog {
        id: confirmDelete
        property var entry: null
        title: i18n("Delete this file for good?")
        subtitle: entry ? i18n("%1 (%2) will be deleted. This cannot be undone.", entry.path, entry.threat) : ""
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: confirmDelete.reject()
            },
            Kirigami.Action {
                text: i18n("Delete")
                icon.name: "edit-delete"
                enabled: !view.busy
                onTriggered: confirmDelete.accept()
            }
        ]
        onAccepted: {
            if (confirmDelete.entry) view.store.deleteForGood(confirmDelete.entry.id);
        }
    }

    // The only place USB protection is turned on: after the person reads what it does.
    Kirigami.PromptDialog {
        id: confirmUsb
        title: i18n("Block unknown USB devices?")
        subtitle: i18n("Keyboards and mice are always allowed. Other USB devices are allowed only if they are plugged in now, so plug them in first.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: confirmUsb.reject()
            },
            Kirigami.Action {
                text: i18n("Turn on")
                icon.name: "security-high"
                enabled: !view.busy
                onTriggered: confirmUsb.accept()
            }
        ]
        onAccepted: view.store.setUsb(true)
    }
}
