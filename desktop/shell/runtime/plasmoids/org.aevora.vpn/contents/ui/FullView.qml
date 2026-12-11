// The Aevora VPN popup: the connection, the provider (NordVPN or Surfshark), the location, and
// protection (kill switch, auto-connect on open Wi-Fi). Theme colours only. Deleting a downloaded
// Surfshark config and removing a Surfshark location each start only from their confirmation
// dialogs at the end of this file. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs as QtDialogs
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami

PlasmaExtras.Representation {
    id: view
    property var store

    readonly property int pad: Kirigami.Units.largeSpacing * 2
    readonly property color dimText: Kirigami.Theme.disabledTextColor
    readonly property bool busy: store.acting !== ""
    readonly property var st: store.vpnStatus
    readonly property bool connected: store.vpnState === "connected"
    readonly property string chosen: store.shownProvider
    readonly property string readiness: store.providers[chosen] || ""
    readonly property bool canConnect: chosen === "nordvpn" ? readiness === "Ready"
        : store.profiles.length > 0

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
    function connectedFor() {
        const since = parseInt(st.since || "", 10);
        if (isNaN(since)) return "";
        const minutes = Math.max(0, Math.floor((store.now / 1000 - since) / 60));
        if (minutes < 1) return i18n("Connected for less than a minute");
        if (minutes < 60) return i18np("Connected for %1 min", "Connected for %1 min", minutes);
        return i18n("Connected for %1 h %2 min", Math.floor(minutes / 60), minutes % 60);
    }
    function headline() {
        if (!store.statusRead) return i18n("Checking…");
        if (store.vpnState === "connected") return i18n("Connected");
        if (store.vpnState === "connecting") return i18n("Connecting…");
        return i18n("Not connected");
    }
    function target() {
        if (chosen === "surfshark") return "Surfshark  ·  " + (store.location || store.profiles[0] || i18n("no location yet"));
        return "NordVPN  ·  " + (store.location ? place(store.location) : i18n("Fastest"));
    }

    header: PlasmaExtras.PlasmoidHeading {
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: view.pad - Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing
            PlasmaExtras.Heading {
                Layout.fillWidth: true
                level: 1
                text: i18n("VPN")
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
    // One line of the connection details: a dim name and its value.
    component Detail: RowLayout {
        property string name
        property string value
        Layout.fillWidth: true
        visible: value !== ""
        PC3.Label {
            Layout.preferredWidth: Kirigami.Units.gridUnit * 5
            text: parent.name
            color: view.dimText
        }
        PC3.Label {
            Layout.fillWidth: true
            text: parent.value
            elide: Text.ElideRight
        }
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

            // --- Connection -----------------------------------------------------------------
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: view.pad / 2
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.large
                    Layout.preferredHeight: Kirigami.Units.iconSizes.large
                    source: "aevora-vpn-symbolic"
                    isMask: true
                    color: view.store.iconColor(view.store.vpnState, view.st.killswitch)
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    PlasmaExtras.Heading {
                        Layout.fillWidth: true
                        level: 2
                        text: view.headline()
                    }
                    PC3.Label {
                        Layout.fillWidth: true
                        visible: view.connected
                        text: view.connectedFor()
                        color: view.dimText
                    }
                }
            }
            Note {
                visible: view.store.blocked
                text: i18n("The kill switch is blocking the internet until the VPN connects.")
            }
            Note {
                visible: view.store.statusError !== ""
                text: view.store.statusError
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                visible: view.connected
                spacing: Kirigami.Units.smallSpacing
                Detail { name: i18n("Provider"); value: view.store.providerName(view.st.provider) }
                Detail { name: i18n("Server"); value: view.st.server || "" }
                Detail { name: i18n("Country"); value: view.place(view.st.country || "") }
                Detail { name: i18n("IP address"); value: view.st.ip || "" }
            }
            PC3.Button {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.preferredHeight: Kirigami.Units.gridUnit * 2.5
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.25
                icon.name: view.connected ? "network-disconnect" : "network-connect"
                text: view.store.acting === "connect" ? i18n("Connecting…")
                    : view.connected ? i18n("Disconnect")
                    : view.store.vpnState === "connecting" ? i18n("Stop connecting")
                    : i18n("Connect")
                enabled: !view.busy && (view.store.vpnState !== "disconnected" || view.canConnect)
                onClicked: view.store.vpnState === "disconnected" ? view.store.connect() : view.store.disconnect()
            }
            Note {
                visible: !view.connected
                horizontalAlignment: Text.AlignHCenter
                text: view.target()
            }

            // --- Provider -------------------------------------------------------------------
            Section { text: i18n("Provider") }
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                spacing: 0
                Segment {
                    text: "NordVPN"
                    current: view.chosen === "nordvpn"
                    onClicked: { view.store.provider = "nordvpn"; view.store.location = ""; }
                }
                Segment {
                    text: "Surfshark"
                    current: view.chosen === "surfshark"
                    onClicked: { view.store.provider = "surfshark"; view.store.location = ""; }
                }
            }
            // Each side's readiness, under its half of the selector.
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                spacing: 0
                Repeater {
                    model: ["nordvpn", "surfshark"]
                    delegate: PC3.Label {
                        required property string modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        horizontalAlignment: Text.AlignHCenter
                        text: view.store.providers[modelData] || i18n("Checking…")
                        color: view.store.providers[modelData] === "Ready" ? Kirigami.Theme.positiveTextColor : view.dimText
                        font: Kirigami.Theme.smallFont
                    }
                }
            }
            // NordVPN: signs in and installs through its own app.
            Note {
                visible: view.chosen === "nordvpn" && view.readiness === "Sign in needed"
                text: i18n("Sign in to NordVPN in its app, then come back here.")
            }
            Note {
                visible: view.chosen === "nordvpn" && view.readiness === "Not installed"
                text: i18n("NordVPN is not installed on this computer.")
            }
            PC3.Button {
                Layout.leftMargin: view.pad
                visible: view.chosen === "nordvpn" && view.readiness === "Sign in needed"
                icon.name: "internet-services"
                text: i18n("Open NordVPN")
                onClicked: view.store.openApp("nordvpn")
            }
            // Surfshark: WireGuard configs from the Surfshark account, or its own app.
            Note {
                visible: view.chosen === "surfshark" && view.readiness === "Add a config"
                text: i18n("Add a WireGuard config from your Surfshark account to connect from here.")
            }
            Note {
                visible: view.chosen === "surfshark" && view.readiness === "App only"
                text: i18n("Connect with the Surfshark app, or add a WireGuard config to connect from here.")
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                visible: view.chosen === "surfshark"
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
            }
            PC3.Label {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                visible: view.chosen === "surfshark"
                wrapMode: Text.Wrap
                font: Kirigami.Theme.smallFont
                textFormat: Text.StyledText
                linkColor: Kirigami.Theme.linkColor
                text: "<a href=\"https://my.surfshark.com/vpn/manual-setup/main\">"
                    + i18n("Get a config from your Surfshark account → Manual setup → WireGuard") + "</a>"
                onLinkActivated: link => Qt.openUrlExternally(link)
                HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }

            // --- Location -------------------------------------------------------------------
            Section { text: i18n("Location") }
            Kirigami.SearchField {
                id: search
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                visible: view.chosen === "nordvpn"
                placeholderText: i18n("Search countries")
            }
            Note {
                visible: view.chosen === "surfshark" && view.store.profiles.length === 0
                text: i18n("No Surfshark locations yet. Add a config above.")
            }
            ListView {
                id: places
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.preferredHeight: Kirigami.Units.gridUnit * 10
                visible: count > 0
                clip: true
                // NordVPN: Fastest first, then the countries that match the search.
                model: view.chosen === "nordvpn"
                    ? [""].concat(view.store.countries.filter(c => view.place(c).toLowerCase().includes(search.text.toLowerCase())))
                    : view.store.profiles
                delegate: PC3.ItemDelegate {
                    id: row
                    required property string modelData
                    width: ListView.view.width
                    highlighted: modelData === view.store.location
                        || (view.chosen === "surfshark" && view.store.location === "" && modelData === view.store.profiles[0])
                    onClicked: view.store.location = modelData
                    contentItem: RowLayout {
                        PC3.Label {
                            Layout.fillWidth: true
                            text: row.modelData === "" ? i18n("Fastest") : view.place(row.modelData)
                            font.bold: row.modelData === ""
                            elide: Text.ElideRight
                        }
                        PC3.ToolButton {
                            visible: view.chosen === "surfshark"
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

            // --- Protection -----------------------------------------------------------------
            Section { text: i18n("Protection") }
            PC3.Switch {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                text: i18n("Kill switch")
                checked: view.st.killswitch === "on"
                enabled: !view.busy
                onToggled: {
                    const want = checked;
                    checked = Qt.binding(() => view.st.killswitch === "on");
                    view.store.setKillswitch(want);
                }
            }
            Note { text: i18n("Blocks the internet if the VPN drops") }
            PC3.Switch {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                text: i18n("Auto-connect on open Wi-Fi")
                checked: view.st.autoconnect_untrusted === "on"
                enabled: !view.busy
                onToggled: {
                    const want = checked;
                    checked = Qt.binding(() => view.st.autoconnect_untrusted === "on");
                    view.store.setAutoconnect(want);
                }
            }
            Note { text: i18n("Connects the VPN when you join a Wi-Fi network without a password.") }
            Item { Layout.preferredHeight: view.pad / 2 }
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
