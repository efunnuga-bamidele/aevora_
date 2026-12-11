// The Aevora Shield view. In its own window (plasmawindowed) it is an app: a slim sidebar and five
// pages (Overview, Virus protection, Firewall, Encrypted DNS, USB protection) drawn with the shared
// kit in ./kit. In the tray popup it is compact: a status line, Quick scan and Open Shield.
// Theme colours only. Deleting a quarantined file and turning USB protection on each start only
// from their confirmation dialogs at the end of this file. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import "kit" as Kit

Item {
    id: view
    property var store

    readonly property bool appMode: store.windowed && width >= 720
    readonly property real gu: Kirigami.Units.gridUnit
    readonly property real pad: gu * 2
    readonly property color trackColor: Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -215})
    readonly property color dimText: Kirigami.ColorUtils.linearInterpolation(
        Kirigami.Theme.textColor, Kirigami.Theme.backgroundColor, 0.35)
    readonly property bool busy: store.acting !== "" || store.scanning !== ""
    readonly property var failing: store.failingChecks()
    property int page: 0
    readonly property var pages: [
        { title: i18n("Overview"), icon: "speedometer" },
        { title: i18n("Virus protection"), icon: "security-high" },
        { title: i18n("Firewall"), icon: "network-connect" },
        { title: i18n("Encrypted DNS"), icon: "globe" },
        { title: i18n("USB protection"), icon: "drive-removable-media-usb" }
    ]

    implicitHeight: compact.implicitHeight + 2 * Kirigami.Units.largeSpacing * 1.5

    // In its own window (plasmawindowed) there is no "popup opened": read everything when shown.
    Component.onCompleted: if (store.windowed) store.refreshAll()

    function known(o) { return o !== undefined && Object.keys(o).length > 0; }
    function when(iso) {
        if (!iso) return "";
        const d = new Date(iso);
        return isNaN(d.getTime()) ? iso : d.toLocaleString(Qt.locale(), Locale.ShortFormat);
    }
    function definitionsText() {
        const s = store.avStatus;
        if (!known(s)) return i18n("Virus protection status is not available right now.");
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
    // The status line: the score, then what it means.
    function statusTitle() {
        if (store.score >= 0) return i18n("Security score: %1 of 100", store.score);
        return store.scoreRead ? i18n("Security score not available") : i18n("Checking your security…");
    }
    function statusDetail() {
        if (store.score < 0) return store.scoreRead ? i18n("The security checks could not be read.") : "";
        return failing.length === 0 ? i18n("Everything is protected.")
            : i18np("%1 thing could be safer.", "%1 things could be safer.", failing.length);
    }
    // The three tiles of the overview.
    function protectionValue() {
        return known(store.avStatus) ? i18np("%1 threat", "%1 threats", store.quarantine.length) : "—";
    }
    function protectionNote() {
        const s = store.avStatus;
        if (!known(s)) return i18n("Status not available");
        if (s.engine === "missing") return i18n("Scanner not installed");
        return s.signatures === "present" ? i18n("Up to date") : i18n("No definitions yet");
    }
    function firewallName() {
        if (!known(store.firewall)) return "—";
        if (store.firewall.running === "no") return i18n("Off");
        return store.firewall.mode === "public" ? i18n("Public") : store.firewall.mode === "home" ? i18n("Home") : i18n("Custom");
    }
    function dnsNote() {
        if (!known(store.dns)) return i18n("Status not available");
        return store.dns.mode === "strict" ? i18n("Strict encrypted DNS")
            : store.dns.mode === "opportunistic" ? i18n("Encrypted DNS") : i18n("DNS not encrypted");
    }

    // The score ring: its track, and an arc in the score's colour.
    component ScoreRing: Item {
        id: ring
        property real size: view.gu * 5
        property bool showValue: true
        readonly property real line: size / 9
        implicitWidth: size
        implicitHeight: size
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
            visible: ring.showValue
            text: view.store.score < 0 ? "–" : view.store.score
            font.pixelSize: Math.round(ring.size * 0.3)
            font.weight: Font.Bold
        }
    }
    // What happened after a change; closed with its button.
    component Message: Kirigami.InlineMessage {
        Layout.fillWidth: true
        visible: view.store.message !== ""
        type: view.store.messageOk ? Kirigami.MessageType.Positive : Kirigami.MessageType.Error
        text: view.store.message
        actions: [
            Kirigami.Action {
                icon.name: "dialog-close"
                text: i18n("Close")
                displayHint: Kirigami.DisplayHint.IconOnly
                onTriggered: view.store.message = ""
            }
        ]
    }
    // A muted line of explanation.
    component Note: PC3.Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: view.dimText
    }
    // A card's title.
    component CardTitle: PC3.Label {
        Layout.fillWidth: true
        font.pixelSize: Math.round(view.gu * 1.05)
        font.weight: Font.Bold
        elide: Text.ElideRight
    }
    // A glass card holding a column; its height follows the column.
    component Card: Kit.GlassCard {
        default property alias content: column.data
        Layout.fillWidth: true
        implicitHeight: column.implicitHeight + 2 * padding
        ColumnLayout {
            id: column
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: parent.padding
            spacing: Kirigami.Units.largeSpacing
        }
    }
    // An empty or unknown state inside a card: a quiet icon and a line.
    component EmptyState: RowLayout {
        property alias iconName: emptyIcon.source
        property alias text: emptyText.text
        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing
        Kirigami.Icon {
            id: emptyIcon
            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
            Layout.preferredHeight: Layout.preferredWidth
            isMask: true
            color: view.dimText
        }
        PC3.Label {
            id: emptyText
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: view.dimText
        }
    }
    // One page of the app: a header, then its cards, scrolling when the window is short.
    component Page: PC3.ScrollView {
        id: pageScroll
        property string title
        property string subtitle
        default property alias content: pageBody.data
        PC3.ScrollBar.horizontal.policy: PC3.ScrollBar.AlwaysOff
        contentWidth: availableWidth
        ColumnLayout {
            x: view.pad
            width: pageScroll.availableWidth - 2 * view.pad
            spacing: view.gu * 1.2
            Item { implicitHeight: view.pad - view.gu * 1.2 }
            Kit.SectionHeader {
                Layout.fillWidth: true
                Layout.bottomMargin: view.gu * 0.3
                title: pageScroll.title
                subtitle: pageScroll.subtitle
            }
            ColumnLayout {
                id: pageBody
                Layout.fillWidth: true
                spacing: view.gu
            }
            Item { implicitHeight: view.pad - view.gu * 1.2 }
        }
    }

    // ===== Tray popup: compact ==========================================================
    ColumnLayout {
        id: compact
        visible: !view.appMode
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Kirigami.Units.largeSpacing * 1.5
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.smallSpacing * 2
            Kirigami.Icon {
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Layout.preferredWidth
                source: "aevora-shield-symbolic"
                isMask: true
                color: view.store.scoreColor(view.store.score)
            }
            PlasmaExtras.Heading {
                Layout.fillWidth: true
                level: 2
                text: i18n("Shield")
            }
            PC3.BusyIndicator {
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Layout.preferredWidth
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
        Message {}
        Kit.GlassCard {
            Layout.fillWidth: true
            implicitHeight: statusRow.implicitHeight + 2 * padding
            accent: view.store.scoreColor(view.store.score)
            wash: view.store.score < 0 ? 0 : 0.15
            RowLayout {
                id: statusRow
                anchors.fill: parent
                anchors.margins: parent.padding
                spacing: Kirigami.Units.largeSpacing * 1.5
                ScoreRing { size: view.gu * 3.4 }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    PC3.Label {
                        Layout.fillWidth: true
                        text: view.statusTitle()
                        font.pixelSize: Math.round(view.gu * 1.0)
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                    }
                    Note {
                        visible: text !== ""
                        text: view.statusDetail()
                    }
                }
            }
        }
        Note {
            text: view.store.scanning !== "" ? i18n("Scanning… you can keep working.") : view.lastScanText()
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing
            PC3.Button {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                icon.name: "security-high"
                text: view.store.scanning === "quick" ? i18n("Scanning…") : i18n("Quick scan")
                enabled: view.store.scanning === ""
                onClicked: view.store.scan("quick")
            }
            PC3.Button {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                icon.name: "window-new"
                text: i18n("Open Shield")
                onClicked: {
                    view.store.openWindow();
                    view.store.expanded = false;
                }
            }
        }
    }

    // ===== Window: the app ==============================================================
    Kit.Backdrop {
        anchors.fill: parent
        visible: view.appMode
    }
    RowLayout {
        anchors.fill: parent
        visible: view.appMode
        spacing: 0

        // The slim sidebar: the app's mark, a button per page, refresh at the foot.
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: view.gu * 4.4
            color: Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -246})
            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 1
                color: Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -230})
            }
            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: view.gu * 1.4
                anchors.bottomMargin: view.gu
                spacing: view.gu * 0.55
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.bottomMargin: view.gu * 0.9
                    Layout.preferredWidth: view.gu * 2.6
                    Layout.preferredHeight: Layout.preferredWidth
                    radius: view.gu * 0.8
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.lighter(Kirigami.Theme.highlightColor, 1.25) }
                        GradientStop { position: 1; color: Qt.darker(Kirigami.Theme.highlightColor, 1.2) }
                    }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: Kirigami.Units.iconSizes.smallMedium
                        height: width
                        source: "aevora-shield-symbolic"
                        isMask: true
                        color: Kirigami.Theme.highlightedTextColor
                    }
                }
                Repeater {
                    model: view.pages
                    delegate: Kit.SidebarButton {
                        required property var modelData
                        required property int index
                        Layout.alignment: Qt.AlignHCenter
                        iconName: modelData.icon
                        text: modelData.title
                        checked: view.page === index
                        onClicked: view.page = index
                    }
                }
                Item { Layout.fillHeight: true }
                PC3.BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                    Layout.preferredHeight: Layout.preferredWidth
                    running: visible
                    visible: view.busy
                }
                Kit.SidebarButton {
                    Layout.alignment: Qt.AlignHCenter
                    iconName: "view-refresh"
                    text: i18n("Refresh")
                    onClicked: view.store.refreshAll()
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0
            Message {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.topMargin: view.gu
            }
            StackLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: view.page

                // --- Overview -------------------------------------------------------------
                Page {
                    title: i18n("Overview")
                    subtitle: view.store.score >= 0 ? view.statusDetail() : i18n("Your protection at a glance.")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.gu
                        Kit.StatTile {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "security-high"
                            accent: view.store.quarantine.length > 0 ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.positiveTextColor
                            label: i18n("Protection")
                            value: view.protectionValue()
                            subtitle: view.protectionNote()
                        }
                        Kit.StatTile {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "network-connect"
                            accent: Kirigami.Theme.highlightColor
                            label: i18n("Network")
                            value: view.firewallName()
                            subtitle: view.dnsNote()
                        }
                        Kit.StatTile {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "speedometer"
                            accent: view.store.score < 0 ? Kirigami.Theme.visitedLinkColor : view.store.scoreColor(view.store.score)
                            label: i18n("Score")
                            value: view.store.score < 0 ? "—" : view.store.score
                            suffix: view.store.score < 0 ? "" : i18n("/ 100")
                            subtitle: view.store.score < 0 ? (view.store.scoreRead ? i18n("Not available") : i18n("Checking…"))
                                : view.failing.length === 0 ? i18n("All checks pass")
                                : i18np("%1 to improve", "%1 to improve", view.failing.length)
                            ScoreRing { size: view.gu * 2.6; showValue: false }
                        }
                    }
                    // The hero: the quick scan, with its live state and last result.
                    Kit.GlassCard {
                        Layout.fillWidth: true
                        implicitHeight: heroRow.implicitHeight + 2 * padding
                        wash: dark ? 0.26 : 0.18
                        RowLayout {
                            id: heroRow
                            anchors.fill: parent
                            anchors.margins: parent.padding
                            anchors.leftMargin: parent.padding * 1.5
                            spacing: view.gu * 1.5
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: Kirigami.Units.smallSpacing * 2
                                PC3.Label {
                                    text: i18n("Smart Scan")
                                    color: Kirigami.Theme.highlightColor
                                    font.capitalization: Font.AllUppercase
                                    font.letterSpacing: 1
                                    font.weight: Font.Bold
                                    font.pixelSize: Math.round(view.gu * 0.72)
                                }
                                PC3.Label {
                                    Layout.fillWidth: true
                                    text: view.store.scanning !== "" ? i18n("Looking for threats…") : i18n("Check this computer for threats")
                                    font.pixelSize: Math.round(view.gu * 1.55)
                                    font.weight: Font.Bold
                                    wrapMode: Text.Wrap
                                }
                                PC3.Label {
                                    Layout.fillWidth: true
                                    text: view.store.scanning !== "" ? i18n("Scanning… you can keep working.") : view.lastScanText()
                                    wrapMode: Text.Wrap
                                }
                                Note {
                                    text: view.definitionsText()
                                }
                            }
                            Kit.HeroButton {
                                Layout.alignment: Qt.AlignVCenter
                                text: view.store.scanning !== "" ? i18n("Scanning") : i18n("Scan")
                                busy: view.store.scanning !== ""
                                enabled: view.store.scanning === ""
                                onClicked: view.store.scan("quick")
                            }
                        }
                    }
                    // The failing checks of the score, each with its fix.
                    Card {
                        RowLayout {
                            Layout.fillWidth: true
                            CardTitle { text: i18n("Recommendations") }
                            PC3.Label {
                                visible: view.failing.length > 0
                                text: view.failing.length
                                color: view.dimText
                                font.weight: Font.Bold
                            }
                        }
                        EmptyState {
                            visible: view.failing.length === 0
                            iconName: view.store.score >= 0 ? "checkmark" : "dialog-information"
                            text: view.store.score >= 0 ? i18n("Everything is protected.")
                                : view.store.scoreRead ? i18n("The security checks are not available right now.")
                                : i18n("Checking your security…")
                        }
                        Repeater {
                            model: view.failing
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.largeSpacing
                                Rectangle {
                                    Layout.preferredWidth: Kirigami.Units.smallSpacing * 2
                                    Layout.preferredHeight: Layout.preferredWidth
                                    radius: width / 2
                                    color: Kirigami.Theme.neutralTextColor
                                }
                                PC3.Label {
                                    Layout.fillWidth: true
                                    text: modelData.text
                                    wrapMode: Text.Wrap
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

                // --- Virus protection -----------------------------------------------------
                Page {
                    title: i18n("Virus protection")
                    subtitle: view.definitionsText()
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.gu
                        Card {
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            accent: Kirigami.Theme.highlightColor
                            wash: 0.12
                            CardTitle { text: i18n("Scans") }
                            Note { text: view.store.scanning !== "" ? i18n("Scanning… you can keep working.") : view.lastScanText() }
                            RowLayout {
                                Layout.fillWidth: true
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
                        }
                        Card {
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            accent: Kirigami.Theme.positiveTextColor
                            wash: 0.12
                            CardTitle { text: i18n("Real-time protection") }
                            PC3.Switch {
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
                        }
                    }
                    Card {
                        RowLayout {
                            Layout.fillWidth: true
                            CardTitle { text: i18n("Quarantine") }
                            PC3.Label {
                                visible: view.store.quarantine.length > 0
                                text: view.store.quarantine.length
                                color: view.dimText
                                font.weight: Font.Bold
                            }
                        }
                        EmptyState {
                            visible: view.store.quarantine.length === 0
                            iconName: "security-high"
                            text: i18n("Nothing in quarantine.")
                        }
                        Repeater {
                            model: view.store.quarantine
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Layout.preferredWidth
                                    source: "dialog-warning"
                                    isMask: true
                                    color: Kirigami.Theme.negativeTextColor
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    PC3.Label {
                                        Layout.fillWidth: true
                                        text: modelData.path.slice(modelData.path.lastIndexOf("/") + 1)
                                        font.weight: Font.Bold
                                        elide: Text.ElideMiddle
                                    }
                                    PC3.Label {
                                        Layout.fillWidth: true
                                        text: i18n("%1  ·  %2", modelData.threat, view.when(modelData.date))
                                        color: view.dimText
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
                    }
                }

                // --- Firewall -------------------------------------------------------------
                Page {
                    title: i18n("Firewall")
                    subtitle: !view.known(view.store.firewall) ? i18n("Firewall status is not available right now.")
                        : view.store.firewall.running === "no" ? i18n("The firewall is not running.")
                        : i18n("Choose how this computer shows itself on the network you are on.")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.gu
                        Kit.ChoiceCard {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "go-home"
                            text: i18n("Home")
                            description: i18n("Home: devices you trust on this network can find this computer.")
                            current: view.store.firewall.mode === "home"
                            enabled: !view.busy
                            onClicked: if (!current) view.store.setFirewallMode("home")
                        }
                        Kit.ChoiceCard {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "globe"
                            text: i18n("Public")
                            description: i18n("Public: other devices on this network cannot see or reach this computer.")
                            current: view.store.firewall.mode === "public"
                            enabled: !view.busy
                            onClicked: if (!current) view.store.setFirewallMode("public")
                        }
                    }
                    Card {
                        CardTitle { text: i18n("Open Wi-Fi") }
                        PC3.Switch {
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
                        Note { text: i18n("Networks without a password are shared with strangers, so this computer hides itself on them.") }
                    }
                }

                // --- Encrypted DNS --------------------------------------------------------
                Page {
                    title: i18n("Encrypted DNS")
                    subtitle: !view.known(view.store.dns) ? i18n("Encrypted DNS status is not available right now.")
                        : i18n("Keeps the websites you look up private from the network you are on.")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.gu
                        Kit.ChoiceCard {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "network-connect"
                            accent: Kirigami.Theme.neutralTextColor
                            text: i18n("Off")
                            description: i18n("Your network can see which websites you look up.")
                            current: view.store.dns.mode === "off"
                            enabled: !view.busy
                            onClicked: if (!current) view.store.setDns("off")
                        }
                        Kit.ChoiceCard {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "globe"
                            text: i18n("Standard")
                            description: i18n("Website lookups are private whenever the network allows it.")
                            current: view.store.dns.mode === "opportunistic"
                            enabled: !view.busy
                            onClicked: if (!current) view.store.setDns("opportunistic")
                        }
                        Kit.ChoiceCard {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "security-high"
                            accent: Kirigami.Theme.positiveTextColor
                            text: i18n("Strict")
                            description: i18n("Website lookups are always private. If the private service cannot be reached, websites will not load. Some VPNs' own DNS may stop resolving names.")
                            current: view.store.dns.mode === "strict"
                            enabled: !view.busy
                            onClicked: if (!current) view.store.setDns("strict")
                        }
                    }
                }

                // --- USB protection -------------------------------------------------------
                Page {
                    title: i18n("USB protection")
                    subtitle: !view.known(view.store.usb) ? i18n("USB protection status is not available right now.")
                        : i18n("Stops USB devices you have not allowed from working on this computer.")
                    Card {
                        accent: Kirigami.Theme.highlightColor
                        wash: view.store.usb.protection === "on" ? 0.14 : 0
                        PC3.Switch {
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
                    }
                    Card {
                        visible: view.store.usb.protection === "on"
                        CardTitle { text: i18n("Blocked devices") }
                        EmptyState {
                            visible: view.store.usb.protection === "on" && view.store.usbBlocked.length === 0
                            iconName: "drive-removable-media-usb"
                            text: i18n("No blocked devices")
                        }
                        Repeater {
                            model: view.store.usb.protection === "on" ? view.store.usbBlocked : []
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                    Layout.preferredHeight: Layout.preferredWidth
                                    source: "drive-removable-media-usb"
                                    isMask: true
                                    color: view.dimText
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    PC3.Label {
                                        Layout.fillWidth: true
                                        text: modelData.name !== "" ? modelData.name : i18n("Unnamed USB device")
                                        font.weight: Font.Bold
                                        elide: Text.ElideRight
                                    }
                                    PC3.Label {
                                        Layout.fillWidth: true
                                        text: modelData.product
                                        color: view.dimText
                                    }
                                }
                                PC3.Button {
                                    text: i18n("Allow")
                                    enabled: !view.busy
                                    onClicked: view.store.allowUsb(modelData.id)
                                }
                            }
                        }
                    }
                }
            }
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
