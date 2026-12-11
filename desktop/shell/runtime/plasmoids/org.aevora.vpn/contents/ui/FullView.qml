// The Aevora VPN view. In its own window (plasmawindowed) it is an app: a slim sidebar and four
// pages (Connect, Locations, Providers, Settings) drawn with the shared kit in ./kit. In the tray
// popup it is compact: a status line, a connect toggle, the location and Open Aevora VPN.
// Theme colours only. Deleting a downloaded Surfshark config and removing a Surfshark location
// each start only from their confirmation dialogs at the end of this file. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs as QtDialogs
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
    readonly property color dimText: Kirigami.ColorUtils.linearInterpolation(
        Kirigami.Theme.textColor, Kirigami.Theme.backgroundColor, 0.35)
    readonly property bool busy: store.acting !== ""
    readonly property var st: store.vpnStatus
    readonly property bool connected: store.vpnState === "connected"
    readonly property bool connecting: store.vpnState === "connecting"
    readonly property string chosen: store.shownProvider
    readonly property string readiness: store.providers[chosen] || ""
    readonly property bool canConnect: chosen === "nordvpn" ? readiness === "Ready"
        : store.profiles.length > 0
    // The state's colour: green connected, amber connecting, the accent otherwise.
    readonly property color stateColor: connected ? Kirigami.Theme.positiveTextColor
        : connecting ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.highlightColor
    property int page: 0
    readonly property var pages: [
        { title: i18n("Connect"), icon: "network-vpn" },
        { title: i18n("Locations"), icon: "globe" },
        { title: i18n("Providers"), icon: "network-connect" },
        { title: i18n("Settings"), icon: "configure" }
    ]

    implicitHeight: compact.implicitHeight + 2 * Kirigami.Units.largeSpacing * 1.5

    // In its own window (plasmawindowed) there is no "popup opened": read everything when shown.
    Component.onCompleted: if (store.windowed) store.refreshAll()

    Connections {
        target: view.store
        function onImported(file) {
            confirmForget.file = file;
            confirmForget.open();
        }
    }

    function place(name) { return name.replace(/_/g, " "); }
    // Surfshark's list locations are "Country – City"; anything else is a profile added by hand.
    function isListLocation(name) { return name.indexOf(" – ") >= 0; }
    function countryOf(name) { return isListLocation(name) ? name.slice(0, name.indexOf(" – ")) : name; }
    function cityOf(name) { return isListLocation(name) ? name.slice(name.indexOf(" – ") + 3) : ""; }
    function connectedFor() {
        const since = parseInt(st.since || "", 10);
        if (isNaN(since)) return i18n("Connected");
        const minutes = Math.max(0, Math.floor((store.now / 1000 - since) / 60));
        if (minutes < 1) return i18n("Connected for less than a minute");
        if (minutes < 60) return i18np("Connected for %1 min", "Connected for %1 min", minutes);
        return i18n("Connected for %1 h %2 min", Math.floor(minutes / 60), minutes % 60);
    }
    function caption() {
        if (connected) return connectedFor();
        if (connecting) return i18n("Connecting…");
        return i18n("Not connected");
    }
    function headline() {
        if (!store.statusRead) return i18n("Checking…");
        if (connected) return i18n("Your connection is private");
        if (connecting) return i18n("Connecting…");
        return i18n("Your connection is not private");
    }
    function detail() {
        if (connected) return i18n("Websites see the VPN's address, not yours.");
        if (connecting) return i18n("This usually takes a few seconds.");
        return i18n("Connect to hide your address and encrypt what you send.");
    }
    // The chosen location, before connecting.
    function chosenPlace() {
        if (chosen === "surfshark") return store.location || store.profiles[0] || "";
        return store.location ? place(store.location) : i18n("Fastest");
    }
    function target() {
        if (connected || connecting)
            return store.providerName(st.provider) + (st.server ? "  ·  " + st.server : "");
        const where = chosenPlace();
        return store.providerName(chosen) + "  ·  " + (where !== "" ? where : i18n("no location yet"));
    }
    function locationValue() {
        if (connected || connecting) return place(st.country || "") || countryOf(st.server || "") || "—";
        return chosen === "surfshark" ? (countryOf(chosenPlace()) || "—") : chosenPlace();
    }
    function locationNote() {
        if (connected || connecting) return cityOf(st.server || "") || st.server || store.providerName(st.provider);
        const city = chosen === "surfshark" ? cityOf(chosenPlace()) : "";
        return store.providerName(chosen) + (city !== "" ? "  ·  " + city : "");
    }
    // Why Connect cannot be pressed, or what stands in the way; "" when nothing does.
    function hint() {
        if (store.statusError !== "") return i18n("The VPN service is not available right now, so the connection cannot be checked or changed.");
        if (store.vpnState !== "disconnected" || canConnect) return "";
        if (chosen === "nordvpn") {
            if (view.readiness === "Sign in needed") return i18n("Sign in to NordVPN in its app, then come back here.");
            if (readiness === "Not installed") return i18n("NordVPN is not installed on this computer. Add a Surfshark config in Providers to connect with Surfshark instead.");
            return "";
        }
        if (view.readiness === "Add a config") return i18n("Add a WireGuard config from your Surfshark account to connect from here.");
        if (readiness === "App only") return i18n("Connect with the Surfshark app, or add a WireGuard config to connect from here.");
        return i18n("No Surfshark locations yet. Add a config in Providers.");
    }
    function toggleConnection() {
        if (store.vpnState === "disconnected") store.connect();
        else store.disconnect();
    }
    function readinessColor(state) {
        return state === "Ready" ? Kirigami.Theme.positiveTextColor
            : state === "" ? view.dimText : Kirigami.Theme.neutralTextColor;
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
    // A small capitalised line in a colour, above a title.
    component Overline: PC3.Label {
        Layout.fillWidth: true
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 1
        font.weight: Font.Bold
        font.pixelSize: Math.round(view.gu * 0.72)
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
    // An icon on a tinted rounded badge.
    component Badge: Rectangle {
        property alias iconName: badgeIcon.source
        property color tint: Kirigami.Theme.highlightColor
        Layout.preferredWidth: view.gu * 2.2
        Layout.preferredHeight: Layout.preferredWidth
        radius: view.gu * 0.65
        color: Kirigami.ColorUtils.adjustColor(tint, {"alpha": -200})
        Kirigami.Icon {
            id: badgeIcon
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.smallMedium
            height: width
            isMask: true
            color: parent.tint
        }
    }
    // A readiness pill: "Ready", "Sign in needed", …
    component Pill: Rectangle {
        property alias text: pillText.text
        property color tint: view.dimText
        implicitWidth: pillText.implicitWidth + view.gu
        implicitHeight: pillText.implicitHeight + view.gu * 0.35
        radius: height / 2
        color: Kirigami.ColorUtils.adjustColor(tint, {"alpha": -210})
        PC3.Label {
            id: pillText
            anchors.centerIn: parent
            color: parent.tint
            font.weight: Font.DemiBold
            font.pixelSize: Math.round(view.gu * 0.72)
        }
    }
    // A line that explains what stands in the way, with an optional way forward.
    component HintCard: Kit.GlassCard {
        id: hintCard
        property alias text: hintText.text
        property string iconName: "dialog-information"
        property string actionText: ""
        signal action()
        Layout.fillWidth: true
        implicitHeight: hintRow.implicitHeight + 2 * padding
        wash: dark ? 0.16 : 0.1
        RowLayout {
            id: hintRow
            anchors.fill: parent
            anchors.margins: parent.padding
            spacing: Kirigami.Units.largeSpacing
            Badge { iconName: hintCard.iconName; tint: hintCard.accent }
            PC3.Label {
                id: hintText
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            PC3.Button {
                visible: hintCard.actionText !== ""
                text: hintCard.actionText
                onClicked: hintCard.action()
            }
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
                source: "aevora-vpn-symbolic"
                isMask: true
                color: view.store.iconColor(view.store.vpnState, view.st.killswitch)
            }
            PlasmaExtras.Heading {
                Layout.fillWidth: true
                level: 2
                text: i18n("VPN")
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
            accent: view.stateColor
            wash: view.connected || view.connecting ? 0.18 : 0
            RowLayout {
                id: statusRow
                anchors.fill: parent
                anchors.margins: parent.padding
                spacing: Kirigami.Units.largeSpacing
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    PC3.Label {
                        Layout.fillWidth: true
                        text: view.store.statusRead ? view.caption() : i18n("Checking…")
                        font.pixelSize: Math.round(view.gu * 1.0)
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                    }
                    Note {
                        text: view.target()
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                    }
                }
                PC3.Switch {
                    Accessible.name: view.connected ? i18n("Disconnect") : i18n("Connect")
                    checked: view.store.vpnState !== "disconnected"
                    enabled: !view.busy && (view.store.vpnState !== "disconnected" || view.canConnect)
                    onToggled: {
                        checked = Qt.binding(() => view.store.vpnState !== "disconnected");
                        view.toggleConnection();
                    }
                }
            }
        }
        Note {
            visible: text !== ""
            text: view.store.blocked ? i18n("The kill switch is blocking the internet until the VPN connects.") : view.hint()
        }
        PC3.Button {
            Layout.fillWidth: true
            icon.name: "window-new"
            text: i18n("Open Aevora VPN")
            onClicked: {
                view.store.openWindow();
                view.store.expanded = false;
            }
        }
    }

    // ===== Window: the app ==============================================================
    Kit.Backdrop {
        anchors.fill: parent
        visible: view.appMode
        accent: view.connected ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.highlightColor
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
                        source: "aevora-vpn-symbolic"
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

                // --- Connect --------------------------------------------------------------
                Page {
                    title: i18n("Connect")
                    subtitle: view.store.statusError !== "" ? i18n("Status not available") : view.caption()
                    // The hero: the round Connect button, where it connects, and for how long.
                    Kit.GlassCard {
                        Layout.fillWidth: true
                        implicitHeight: heroRow.implicitHeight + 2 * padding
                        accent: view.stateColor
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
                                Overline {
                                    text: view.target()
                                    color: view.stateColor
                                }
                                PC3.Label {
                                    Layout.fillWidth: true
                                    text: view.headline()
                                    font.pixelSize: Math.round(view.gu * 1.55)
                                    font.weight: Font.Bold
                                    wrapMode: Text.Wrap
                                }
                                PC3.Label {
                                    Layout.fillWidth: true
                                    text: view.detail()
                                    wrapMode: Text.Wrap
                                }
                                Note {
                                    visible: view.store.blocked
                                    text: i18n("The kill switch is blocking the internet until the VPN connects.")
                                }
                            }
                            ColumnLayout {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 0
                                Kit.HeroButton {
                                    id: hero
                                    Layout.alignment: Qt.AlignHCenter
                                    accent: view.stateColor
                                    text: view.store.vpnState === "disconnected" ? i18n("Connect") : i18n("Disconnect")
                                    busy: view.connecting
                                    enabled: !view.busy && (view.store.vpnState !== "disconnected" || view.canConnect)
                                    onClicked: view.toggleConnection()
                                    // An icon over the word, sized for "Disconnect" to fit the face.
                                    contentItem: Item {
                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: Kirigami.Units.smallSpacing
                                            Kirigami.Icon {
                                                Layout.alignment: Qt.AlignHCenter
                                                Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                                                Layout.preferredHeight: Layout.preferredWidth
                                                source: "network-vpn"
                                                isMask: true
                                                color: Kirigami.Theme.highlightedTextColor
                                            }
                                            PC3.Label {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: hero.text
                                                color: Kirigami.Theme.highlightedTextColor
                                                font.pixelSize: Math.round(view.gu * 0.78)
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                }
                                PC3.Label {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: view.caption()
                                    color: view.connected ? Kirigami.Theme.positiveTextColor : view.dimText
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.gu
                        Kit.StatTile {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "globe"
                            accent: Kirigami.Theme.highlightColor
                            label: i18n("Location")
                            value: view.locationValue()
                            subtitle: view.locationNote()
                        }
                        Kit.StatTile {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "network-connect"
                            accent: view.connected ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.visitedLinkColor
                            label: i18n("IP address")
                            value: view.connected ? (view.st.ip || i18n("Hidden")) : view.store.statusRead && view.store.statusError === "" ? i18n("Visible") : "—"
                            subtitle: view.connected ? i18n("What websites see")
                                : view.store.statusError !== "" ? i18n("Not available") : i18n("Websites see your own address")
                        }
                        Kit.StatTile {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            iconName: "security-high"
                            accent: view.store.blocked ? Kirigami.Theme.negativeTextColor
                                : view.st.killswitch === "on" ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.neutralTextColor
                            label: i18n("Protection")
                            value: view.st.killswitch === "on" ? i18n("On") : view.st.killswitch === "off" ? i18n("Off") : "—"
                            suffix: view.st.killswitch ? i18n("kill switch") : ""
                            subtitle: view.st.killswitch === "on" ? i18n("Kill switch on") : i18n("Kill switch off")
                        }
                    }
                    HintCard {
                        visible: text !== ""
                        accent: view.store.statusError !== "" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.neutralTextColor
                        iconName: view.store.statusError !== "" ? "dialog-warning" : "dialog-information"
                        text: view.hint()
                        actionText: view.store.statusError === "" ? i18n("Providers") : ""
                        onAction: view.page = 2
                    }
                }

                // --- Locations ------------------------------------------------------------
                Page {
                    id: locationsPage
                    title: i18n("Locations")
                    subtitle: view.chosen === "surfshark"
                        ? i18np("%1 Surfshark location", "%1 Surfshark locations", view.store.profiles.length)
                        : i18n("NordVPN picks the fastest server, or choose a country.")
                    readonly property var shown: {
                        const q = search.text.toLowerCase();
                        const names = view.chosen === "nordvpn" ? view.store.countries : view.store.profiles;
                        const hits = names.filter(c => view.place(c).toLowerCase().includes(q));
                        return view.chosen === "nordvpn" ? [""].concat(hits) : hits;
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.gu
                        Kirigami.SearchField {
                            id: search
                            Layout.fillWidth: true
                            placeholderText: view.chosen === "surfshark" ? i18n("Search locations") : i18n("Search countries")
                        }
                        PC3.Button {
                            text: "NordVPN"
                            checkable: true
                            checked: view.chosen === "nordvpn"
                            enabled: !view.busy
                            onClicked: { view.store.provider = "nordvpn"; view.store.location = ""; checked = Qt.binding(() => view.chosen === "nordvpn"); }
                        }
                        PC3.Button {
                            text: "Surfshark"
                            checkable: true
                            checked: view.chosen === "surfshark"
                            enabled: !view.busy
                            onClicked: { view.store.provider = "surfshark"; view.store.location = ""; checked = Qt.binding(() => view.chosen === "surfshark"); }
                        }
                    }
                    Card {
                        Layout.fillWidth: true
                        RowLayout {
                            Layout.fillWidth: true
                            visible: locationsPage.shown.length === 0
                            spacing: Kirigami.Units.largeSpacing
                            Kirigami.Icon {
                                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                Layout.preferredHeight: Layout.preferredWidth
                                source: "globe"
                                isMask: true
                                color: view.dimText
                            }
                            PC3.Label {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                color: view.dimText
                                text: search.text !== "" ? i18n("Nothing matches “%1”.", search.text)
                                    : i18n("No Surfshark locations yet. Add a config in Providers.")
                            }
                        }
                        Repeater {
                            model: locationsPage.shown
                            delegate: PC3.ItemDelegate {
                                id: row
                                required property string modelData
                                readonly property bool current: modelData === view.store.location
                                    || (view.chosen === "surfshark" && view.store.location === "" && modelData === view.store.profiles[0])
                                Layout.fillWidth: true
                                highlighted: current
                                onClicked: view.store.location = modelData
                                contentItem: RowLayout {
                                    spacing: Kirigami.Units.largeSpacing
                                    Kirigami.Icon {
                                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                        Layout.preferredHeight: Layout.preferredWidth
                                        source: row.modelData === "" ? "speedometer" : "globe"
                                        isMask: true
                                        color: row.current ? Kirigami.Theme.highlightColor : view.dimText
                                    }
                                    PC3.Label {
                                        text: row.modelData === "" ? i18n("Fastest") : view.place(view.countryOf(row.modelData))
                                        font.bold: row.modelData === "" || row.current
                                        elide: Text.ElideRight
                                        Layout.maximumWidth: implicitWidth
                                        Layout.fillWidth: true
                                    }
                                    PC3.Label {
                                        Layout.fillWidth: true
                                        text: row.modelData === "" ? i18n("The quickest server for where you are")
                                            : view.isListLocation(row.modelData) ? view.cityOf(row.modelData)
                                            : view.chosen === "surfshark" ? i18n("Added by hand") : ""
                                        color: view.dimText
                                        elide: Text.ElideRight
                                    }
                                    PC3.Button {
                                        visible: row.current && view.store.vpnState === "disconnected"
                                        icon.name: "network-connect"
                                        text: i18n("Connect")
                                        enabled: !view.busy && view.canConnect
                                        onClicked: view.store.connect()
                                    }
                                    PC3.ToolButton {
                                        // Only profiles added by hand can be removed; list locations come from the saved key.
                                        visible: view.chosen === "surfshark" && !view.isListLocation(row.modelData)
                                        icon.name: "edit-delete-remove"
                                        text: i18n("Remove…")
                                        display: PC3.AbstractButton.IconOnly
                                        PC3.ToolTip.text: text
                                        PC3.ToolTip.visible: hovered
                                        enabled: !view.busy
                                        onClicked: {
                                            confirmRemove.profile = row.modelData;
                                            confirmRemove.open();
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // --- Providers ------------------------------------------------------------
                Page {
                    title: i18n("Providers")
                    subtitle: i18n("Connect with NordVPN or Surfshark. The one in use is marked.")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: view.gu
                        // NordVPN: signs in and installs through its own app.
                        Card {
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            selected: view.chosen === "nordvpn"
                            wash: selected ? 0.14 : 0
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.largeSpacing
                                Badge { iconName: "network-vpn" }
                                CardTitle { text: "NordVPN" }
                                Pill {
                                    text: view.store.providers.nordvpn || i18n("Checking…")
                                    tint: view.readinessColor(view.store.providers.nordvpn || "")
                                }
                            }
                            Note {
                                text: view.store.providers.nordvpn === "Sign in needed" ? i18n("Sign in to NordVPN in its app, then come back here.")
                                    : view.store.providers.nordvpn === "Not installed" ? i18n("NordVPN is not installed on this computer.")
                                    : view.store.providers.nordvpn === "Ready" ? i18n("Signed in. Pick the fastest server or a country in Locations.")
                                    : i18n("NordVPN connects through its own app once you are signed in.")
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                PC3.Button {
                                    visible: view.store.providers.nordvpn === "Sign in needed"
                                    icon.name: "internet-services"
                                    text: i18n("Open NordVPN")
                                    onClicked: view.store.openApp("nordvpn")
                                }
                                Item { Layout.fillWidth: true }
                                PC3.Button {
                                    icon.name: view.chosen === "nordvpn" ? "checkmark" : ""
                                    text: view.chosen === "nordvpn" ? i18n("In use") : i18n("Use NordVPN")
                                    enabled: !view.busy && view.chosen !== "nordvpn"
                                    onClicked: { view.store.provider = "nordvpn"; view.store.location = ""; }
                                }
                            }
                        }
                        // Surfshark: WireGuard configs from the Surfshark account, or its own app.
                        Card {
                            Layout.preferredWidth: 1
                            Layout.fillHeight: true
                            selected: view.chosen === "surfshark"
                            wash: selected ? 0.14 : 0
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.largeSpacing
                                Badge { iconName: "security-high"; tint: Kirigami.Theme.positiveTextColor }
                                CardTitle { text: "Surfshark" }
                                Pill {
                                    text: view.store.providers.surfshark || i18n("Checking…")
                                    tint: view.readinessColor(view.store.providers.surfshark || "")
                                }
                            }
                            Note {
                                text: view.store.providers.surfshark === "App only" ? i18n("Connect with the Surfshark app, or add a WireGuard config to connect from here.")
                                    : i18n("Add one config and every Surfshark location appears in Locations.")
                            }
                            PC3.Label {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                textFormat: Text.StyledText
                                linkColor: Kirigami.Theme.linkColor
                                text: "<a href=\"https://my.surfshark.com/vpn/manual-setup/main\">"
                                    + i18n("Get a config from your Surfshark account → Manual setup → WireGuard") + "</a>"
                                onLinkActivated: link => Qt.openUrlExternally(link)
                                HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: Kirigami.Units.smallSpacing * 2
                                PC3.Button {
                                    icon.name: "list-add"
                                    text: i18n("Add Surfshark config…")
                                    enabled: !view.busy
                                    onClicked: configPicker.open()
                                }
                                PC3.Button {
                                    icon.name: "internet-services"
                                    text: i18n("Open Surfshark app")
                                    onClicked: view.store.openApp("surfshark")
                                }
                                PC3.Button {
                                    icon.name: view.chosen === "surfshark" ? "checkmark" : ""
                                    text: view.chosen === "surfshark" ? i18n("In use") : i18n("Use Surfshark")
                                    enabled: !view.busy && view.chosen !== "surfshark"
                                    onClicked: { view.store.provider = "surfshark"; view.store.location = ""; }
                                }
                            }
                        }
                    }
                }

                // --- Settings -------------------------------------------------------------
                Page {
                    title: i18n("Settings")
                    subtitle: i18n("How the VPN protects you when the connection changes.")
                    Card {
                        accent: Kirigami.Theme.positiveTextColor
                        wash: view.st.killswitch === "on" ? 0.14 : 0
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.largeSpacing
                            Badge { iconName: "security-high"; tint: Kirigami.Theme.positiveTextColor }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                CardTitle { text: i18n("Kill switch") }
                                Note { text: i18n("Blocks the internet if the VPN drops") }
                            }
                            PC3.Switch {
                                Accessible.name: i18n("Kill switch")
                                checked: view.st.killswitch === "on"
                                enabled: !view.busy
                                onToggled: {
                                    const want = checked;
                                    checked = Qt.binding(() => view.st.killswitch === "on");
                                    view.store.setKillswitch(want);
                                }
                            }
                        }
                        Note {
                            visible: view.store.blocked
                            text: i18n("The kill switch is blocking the internet until the VPN connects.")
                        }
                    }
                    Card {
                        accent: Kirigami.Theme.highlightColor
                        wash: view.st.autoconnect_untrusted === "on" ? 0.14 : 0
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.largeSpacing
                            Badge { iconName: "network-connect" }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                CardTitle { text: i18n("Auto-connect on open Wi-Fi") }
                                Note { text: i18n("Connects the VPN when you join a Wi-Fi network without a password.") }
                            }
                            PC3.Switch {
                                Accessible.name: i18n("Auto-connect on open Wi-Fi")
                                checked: view.st.autoconnect_untrusted === "on"
                                enabled: !view.busy
                                onToggled: {
                                    const want = checked;
                                    checked = Qt.binding(() => view.st.autoconnect_untrusted === "on");
                                    view.store.setAutoconnect(want);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Picks a downloaded Surfshark WireGuard config.
    QtDialogs.FileDialog {
        id: configPicker
        title: i18n("Add Surfshark config")
        nameFilters: [i18n("WireGuard configs (*.conf)")]
        onAccepted: view.store.importConfig(decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, "")))
    }

    // The only place a downloaded config is deleted: after a successful import, when the person agrees.
    Kirigami.PromptDialog {
        id: confirmForget
        property string file: ""
        title: i18n("Delete the downloaded file?")
        subtitle: i18n("It contains your private key.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Keep it")
                icon.name: "dialog-cancel"
                onTriggered: confirmForget.reject()
            },
            Kirigami.Action {
                text: i18n("Delete")
                icon.name: "edit-delete"
                enabled: !view.busy
                onTriggered: confirmForget.accept()
            }
        ]
        onAccepted: if (confirmForget.file !== "") view.store.forgetFile(confirmForget.file)
    }

    // The only place a Surfshark location is removed: after the person confirms it.
    Kirigami.PromptDialog {
        id: confirmRemove
        property string profile: ""
        title: i18n("Remove %1?", confirmRemove.profile)
        subtitle: i18n("To use this location again, you will need to add its config again.")
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: confirmRemove.reject()
            },
            Kirigami.Action {
                text: i18n("Remove")
                icon.name: "edit-delete-remove"
                enabled: !view.busy
                onTriggered: confirmRemove.accept()
            }
        ]
        onAccepted: if (confirmRemove.profile !== "") view.store.removeProfile(confirmRemove.profile)
    }
}
