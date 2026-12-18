// Novrin Control Centre (references desktop-layout-references-v1, images 06 and 07):
// themes from design/tokens.json.
// a top-bar button that opens one glass panel of quick controls. Wi-Fi, Bluetooth and
// Dawn/Dusk are tiles; sound and brightness are slider cards. The system work is done by
// novrin-quick; this file only shows state and sends requests. Original Novrin work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property string wifi: ""
    property string ssid: ""
    property string bluetooth: ""
    property string theme: "dawn"
    property int volume: -1
    property int brightness: -1
    property string phone: ""
    // Animation speed (novrin-quick status): "off" at System Settings' Instant, "on" otherwise.
    property string animations: "on"
    // Motion style (R39-3, design/glass-tokens.json motionStyles): novrin-quick status motion=.
    property string motion: "fluid"
    // Novrin Lucent's Glass, Solid (0) to Clear (100): novrin-quick status glass=.
    property int glass: 60
    // Novrin Lucent's icon mode, auto light dark tinted clear: novrin-quick status icons=.
    property string icons: "auto"
    // Novrin Updates (novrin-update status): auto is "on", "off" or "" (no updater).
    property string updAuto: ""
    property string updState: "idle"
    property bool updStaged: false
    property string updVersion: ""
    property bool updRequested: false
    // Novrin Agent (novrin-agent status): "on", "off" or "" (not installed).
    property string agent: ""
    // Why "novrin-agent on" failed (its message), shown on the tile until the next toggle.
    property string agentError: ""
    // Battery care (novrin-power status): empty when the computer has no battery, or the battery
    // no charge threshold; the profile is tuned-ppd's (power-saver, balanced, performance).
    property string powerProfile: ""
    property string powerBattery: ""
    property string chargeLimit: ""
    // The six Novrin themes (design/tokens.json): surface colour and accent for the picker dots.
    readonly property var themes: [
        { id: "dawn", name: i18n("Dawn"), surface: "#F5F5F7", accent: "#2F6FEB" },
        { id: "dusk", name: i18n("Dusk"), surface: "#171719", accent: "#7AA7FF" },
        { id: "coast", name: i18n("Coast"), surface: "#E8F1F0", accent: "#0F766E" },
        { id: "sage", name: i18n("Sage"), surface: "#E6E8E4", accent: "#465B50" },
        { id: "ember", name: i18n("Ember"), surface: "#130E11", accent: "#F2A65A" },
        { id: "graphite", name: i18n("Graphite"), surface: "#111214", accent: "#D1D5DB" }
    ]
    // The four Novrin Glass looks (design/glass-tokens.json, R39), all dark: the second row of
    // dots, each filled with its style's 135deg accent gradient (accent g1, g2, g3).
    readonly property var glassLooks: [
        { id: "glass-navy", name: i18n("Navy"), label: i18n("Glass Navy"), accent: ["#4a6cf0", "#3554d1", "#14a89a"] },
        { id: "glass-violet", name: i18n("Violet"), label: i18n("Glass Violet"), accent: ["#8b5cf6", "#a21caf", "#ec4899"] },
        { id: "glass-emerald", name: i18n("Emerald"), label: i18n("Glass Emerald"), accent: ["#34d399", "#059669", "#0891b2"] },
        { id: "glass-ember", name: i18n("Ember"), label: i18n("Glass Ember"), accent: ["#fb923c", "#ea580c", "#e11d48"] }
    ]
    // The two Novrin Lucent looks (Release A): the third row of dots, frosted white and deep
    // navy glass (the Lucent mockups' bar tints, rgb(248 250 255) and rgb(22 28 66)).
    readonly property var lucentLooks: [
        { id: "lucent", name: i18n("Light"), label: i18n("Lucent Light"), accent: ["#ffffff", "#f8faff", "#d5def2"] },
        { id: "lucent-dark", name: i18n("Dark"), label: i18n("Lucent Dark"), accent: ["#3a44a0", "#232a66", "#161c42"] }
    ]
    // Tile colours when on (macOS Tahoe's Control Centre): Apple's system colours, with their
    // dark-appearance values on dark surfaces (Dusk, Ember, Graphite).
    // The four motion styles, offered as pills under the Glass dots (novrin-quick motion <id>).
    readonly property var motionStyles: [
        { id: "fluid", name: i18n("Fluid") },
        { id: "calm", name: i18n("Calm") },
        { id: "snappy", name: i18n("Snappy") },
        { id: "minimal", name: i18n("Minimal") }
    ]
    // The four Golden Gate icon modes, pills under the Glass slider (novrin-quick icons <id>);
    // auto is the Lucent look's own, so it lights the pill of that look's light or dark.
    readonly property var iconModes: [
        { id: "light", name: i18n("Light") },
        { id: "dark", name: i18n("Dark") },
        { id: "tinted", name: i18n("Tinted") },
        { id: "clear", name: i18n("Clear") }
    ]
    readonly property string iconsShown: icons !== "auto" ? icons : (theme === "lucent-dark" ? "dark" : "light")
    readonly property bool darkSurface: Kirigami.Theme.backgroundColor.hslLightness < 0.5
    readonly property var tileColours: darkSurface
        ? { blue: "#0A84FF", green: "#30D158", orange: "#FF9F0A", redOrange: "#FF453A" }
        : { blue: "#007AFF", green: "#34C759", orange: "#FF9500", redOrange: "#FF3B30" }
    function themeLabel(id) {
        for (let i = 0; i < themes.length; i++) if (themes[i].id === id) return themes[i].name;
        for (let i = 0; i < glassLooks.length; i++) if (glassLooks[i].id === id) return glassLooks[i].label;
        for (let i = 0; i < lucentLooks.length; i++) if (lucentLooks[i].id === id) return lucentLooks[i].label;
        // Looks chosen in System Settings, not in the six-dot picker (Release five).
        if (id === "mac") return i18n("Mac Dawn");
        if (id === "macdusk") return i18n("Mac Dusk");
        if (id === "eleven") return i18n("Eleven");
        return i18n("Dawn");
    }

    switchWidth: Kirigami.Units.gridUnit * 20
    switchHeight: Kirigami.Units.gridUnit * 18
    Plasmoid.icon: "preferences-system"
    toolTipMainText: i18n("Control Centre")
    toolTipSubText: i18n("Wi-Fi, Bluetooth, theme, sound, brightness, phone, battery, updates and Novrin Agent")

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            if (source === "novrin-quick status") {
                root.read(data["stdout"] || "");
            } else if (source === "novrin-update status") {
                root.readUpdates(data["stdout"] || "");
            } else if (source === "novrin-power status") {
                root.readPower(data["stdout"] || "");
            } else if (source === "novrin-agent status") {
                const out = (data["stdout"] || "").trim();
                root.agent = out.startsWith("agent=") ? out.slice(6) : "";
            } else if (source === "novrin-agent on") {
                root.agentError = data["exit code"] === 0 ? ""
                    : ((data["stderr"] || "").trim() || i18n("Could not switch on"));
                Qt.callLater(root.refresh);
            } else {
                Qt.callLater(root.refresh);
            }
            disconnectSource(source);
        }
    }

    function run(command) { shell.connectSource(command); }
    function refresh() { run("novrin-quick status"); run("novrin-update status"); run("novrin-agent status"); run("novrin-power status"); }
    function readPower(text) {
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            const at = lines[i].indexOf("=");
            if (at < 0) continue;
            const key = lines[i].slice(0, at);
            const value = lines[i].slice(at + 1);
            if (key === "profile") powerProfile = value;
            else if (key === "battery") powerBattery = value;
            else if (key === "charge_limit") chargeLimit = value;
        }
    }
    function profileLabel(id) {
        if (id === "power-saver") return i18n("Power saver");
        if (id === "performance") return i18n("Performance");
        if (id === "balanced") return i18n("Balanced");
        return id;
    }
    function readUpdates(text) {
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            const at = lines[i].indexOf("=");
            if (at < 0) continue;
            const key = lines[i].slice(0, at);
            const value = lines[i].slice(at + 1);
            if (key === "auto") updAuto = value;
            else if (key === "state") updState = value;
            else if (key === "staged") updStaged = value === "yes";
            else if (key === "version") updVersion = value;
        }
        if (updState === "checking") updRequested = false;
    }
    // While a download runs (or was just asked for), keep the Updates tiles current.
    Timer {
        interval: 3000
        repeat: true
        running: root.expanded && (root.updState === "checking" || root.updRequested)
        onTriggered: root.run("novrin-update status")
    }
    // While the panel is open, keep the Novrin Agent tile current: its tray entry can switch it
    // off, and it is off again if that entry has gone.
    Timer {
        interval: 2000
        repeat: true
        running: root.expanded && root.agent !== ""
        onTriggered: root.run("novrin-agent status")
    }
    function read(text) {
        const lines = text.split("\n");
        for (let i = 0; i < lines.length; i++) {
            const at = lines[i].indexOf("=");
            if (at < 0) continue;
            const key = lines[i].slice(0, at);
            const value = lines[i].slice(at + 1);
            if (key === "wifi") wifi = value;
            else if (key === "ssid") ssid = value;
            else if (key === "bluetooth") bluetooth = value;
            else if (key === "theme") theme = value;
            else if (key === "volume") volume = value === "" ? -1 : parseInt(value);
            else if (key === "brightness") brightness = value === "" ? -1 : parseInt(value);
            else if (key === "phone") phone = value;
            else if (key === "animations") animations = value;
            else if (key === "motion") motion = value;
            else if (key === "glass" && value !== "") glass = parseInt(value);
            else if (key === "icons" && value !== "") icons = value;
        }
    }

    onExpandedChanged: {
        if (root.expanded) root.refresh();
    }
    Component.onCompleted: refresh()

    compactRepresentation: MouseArea {
        id: button
        Layout.minimumWidth: Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 4
        hoverEnabled: true
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: i18n("Control Centre")
        onClicked: root.expanded = !root.expanded
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) { root.expanded = !root.expanded; event.accepted = true; }
        }

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: Math.min(parent.height - 4, Kirigami.Units.gridUnit * 1.4)
            radius: height / 2
            color: root.expanded ? Qt.alpha(Kirigami.Theme.highlightColor, 0.9)
                 : button.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent"
            border.width: button.activeFocus ? 2 : 0
            border.color: Kirigami.Theme.focusColor

            // Two small switches: the Control Centre mark.
            Column {
                anchors.centerIn: parent
                spacing: 2
                Repeater {
                    model: 2
                    Rectangle {
                        width: 13; height: 6; radius: 3
                        color: "transparent"
                        border.width: 1.2
                        border.color: root.expanded ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                        Rectangle {
                            width: 4; height: 4; radius: 2
                            y: 1
                            x: index === 0 ? 1 : parent.width - width - 1
                            color: parent.border.color
                        }
                    }
                }
            }
        }
    }

    // R49-1: the panel is never taller than the screen. It leaves room for the top bar and the dock
    // (which floats and reserves no space, so it is not taken off desktopAvailableHeight) and
    // scrolls past that, so the last rows are not cut off behind the dock.
    fullRepresentation: Item {
        readonly property real fullHeight: grid.implicitHeight + Kirigami.Units.largeSpacing * 2
        readonly property real screenRoom: Math.max(Kirigami.Units.gridUnit * 12,
            Screen.desktopAvailableHeight - Kirigami.Units.gridUnit * 10)
        Layout.preferredWidth: Kirigami.Units.gridUnit * 21
        Layout.preferredHeight: Math.min(fullHeight, screenRoom)
        Layout.minimumWidth: Layout.preferredWidth
        Layout.minimumHeight: Layout.preferredHeight
        Layout.maximumHeight: Layout.preferredHeight

        QQC2.ScrollView {
            id: scroller
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            contentWidth: availableWidth
            contentHeight: grid.implicitHeight
            QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff

            GridLayout {
                id: grid
                width: scroller.availableWidth
                columns: 2
                columnSpacing: Kirigami.Units.largeSpacing
                rowSpacing: Kirigami.Units.largeSpacing

                Tile {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    iconName: "network-wireless-symbolic"
                    title: i18n("Wi-Fi")
                    onColor: root.tileColours.blue
                    visible: root.wifi !== ""
                    on: root.wifi === "enabled"
                    detail: !on ? i18n("Off") : (root.ssid !== "" ? root.ssid : i18n("Not connected"))
                    onToggled: root.run("novrin-quick wifi " + (on ? "off" : "on"))
                }
                Tile {
                    Layout.fillWidth: true
                    iconName: "network-bluetooth-symbolic"
                    title: i18n("Bluetooth")
                    onColor: root.tileColours.blue
                    visible: root.bluetooth !== ""
                    on: root.bluetooth === "yes"
                    detail: on ? i18n("On") : i18n("Off")
                    onToggled: root.run("novrin-quick bluetooth " + (on ? "off" : "on"))
                }
                Tile {
                    Layout.fillWidth: true
                    Layout.columnSpan: root.bluetooth === "" ? 2 : 1
                    readonly property bool dark: root.theme === "dusk" || root.theme === "ember" || root.theme === "graphite" || root.theme === "macdusk"
                        || root.theme.startsWith("glass-") || root.theme === "lucent-dark"
                    iconName: dark ? "weather-clear-night-symbolic" : "weather-clear-symbolic"
                    title: dark ? i18n("Dark") : i18n("Light")
                    onColor: root.tileColours.orange
                    detail: root.themeLabel(root.theme)
                    on: dark
                    onToggled: root.run("novrin-quick theme " + (dark ? "dawn" : "dusk"))
                }
                // Themes: one dot per Novrin theme (its surface with its accent inside).
                Rectangle {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    implicitHeight: themesColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
                    radius: Kirigami.Units.gridUnit * 1.1
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.08)
                    border.width: 1
                    border.color: Qt.alpha("#ffffff", 0.22)
                    ColumnLayout {
                        id: themesColumn
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.largeSpacing
                        anchors.leftMargin: Kirigami.Units.largeSpacing * 2
                        anchors.rightMargin: Kirigami.Units.largeSpacing * 2
                        spacing: Kirigami.Units.smallSpacing
                        Text {
                            text: i18n("Theme")
                            color: Kirigami.Theme.textColor
                            font.weight: Font.DemiBold
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: root.themes
                                delegate: Item {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: Kirigami.Units.gridUnit * 3.2
                                    Rectangle {
                                        id: dot
                                        readonly property bool current: root.theme === modelData.id
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Kirigami.Units.gridUnit * 2; height: width; radius: width / 2
                                        color: modelData.surface
                                        border.width: current ? 3 : (dotFocus.activeFocus ? 2 : 1)
                                        border.color: current || dotFocus.activeFocus ? Kirigami.Theme.highlightColor
                                                                                      : Qt.alpha(Kirigami.Theme.textColor, 0.25)
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: parent.width * 0.45; height: width; radius: width / 2
                                            color: modelData.accent
                                        }
                                    }
                                    Text {
                                        anchors.top: dot.bottom
                                        anchors.topMargin: 2
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.name
                                        color: Kirigami.Theme.textColor
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    }
                                    FocusScope {
                                        id: dotFocus
                                        anchors.fill: parent
                                        activeFocusOnTab: true
                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: modelData.name
                                        Accessible.checked: root.theme === modelData.id
                                        Keys.onPressed: event => {
                                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) {
                                                root.run("novrin-quick theme " + modelData.id); event.accepted = true;
                                            }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.run("novrin-quick theme " + modelData.id)
                                    }
                                }
                            }
                        }
                        // Glass: one dot per Novrin Glass look, its accent gradient at 135deg (a vertical
                        // gradient turned -45deg: top left to bottom right), same ring and command as above.
                        Text {
                            text: i18n("Glass")
                            color: Kirigami.Theme.textColor
                            font.weight: Font.DemiBold
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: root.glassLooks
                                delegate: Item {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: Kirigami.Units.gridUnit * 3.2
                                    Rectangle {
                                        id: glassDot
                                        readonly property bool current: root.theme === modelData.id
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Kirigami.Units.gridUnit * 2; height: width; radius: width / 2
                                        rotation: -45
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: modelData.accent[0] }
                                            GradientStop { position: 0.5; color: modelData.accent[1] }
                                            GradientStop { position: 1.0; color: modelData.accent[2] }
                                        }
                                        border.width: current ? 3 : (glassFocus.activeFocus ? 2 : 1)
                                        border.color: current || glassFocus.activeFocus ? Kirigami.Theme.highlightColor
                                                                                        : Qt.alpha(Kirigami.Theme.textColor, 0.25)
                                    }
                                    Text {
                                        anchors.top: glassDot.bottom
                                        anchors.topMargin: 2
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: modelData.name
                                        color: Kirigami.Theme.textColor
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    }
                                    FocusScope {
                                        id: glassFocus
                                        anchors.fill: parent
                                        activeFocusOnTab: true
                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: modelData.label
                                        Accessible.checked: root.theme === modelData.id
                                        Keys.onPressed: event => {
                                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) {
                                                root.run("novrin-quick theme " + modelData.id); event.accepted = true;
                                            }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.run("novrin-quick theme " + modelData.id)
                                    }
                                }
                            }
                        }
                        // Lucent: the two Novrin Lucent looks, drawn as the Glass dots are.
                        Text {
                            text: i18n("Lucent")
                            color: Kirigami.Theme.textColor
                            font.weight: Font.DemiBold
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: root.lucentLooks
                                delegate: Item {
                                    id: lucentItem
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: Kirigami.Units.gridUnit * 3.2
                                    Rectangle {
                                        id: lucentDot
                                        readonly property bool current: root.theme === lucentItem.modelData.id
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: Kirigami.Units.gridUnit * 2; height: width; radius: width / 2
                                        rotation: -45
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: lucentItem.modelData.accent[0] }
                                            GradientStop { position: 0.5; color: lucentItem.modelData.accent[1] }
                                            GradientStop { position: 1.0; color: lucentItem.modelData.accent[2] }
                                        }
                                        border.width: current ? 3 : (lucentFocus.activeFocus ? 2 : 1)
                                        border.color: current || lucentFocus.activeFocus ? Kirigami.Theme.highlightColor
                                                                                         : Qt.alpha(Kirigami.Theme.textColor, 0.25)
                                    }
                                    Text {
                                        anchors.top: lucentDot.bottom
                                        anchors.topMargin: 2
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: lucentItem.modelData.name
                                        color: Kirigami.Theme.textColor
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    }
                                    FocusScope {
                                        id: lucentFocus
                                        anchors.fill: parent
                                        activeFocusOnTab: true
                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: lucentItem.modelData.label
                                        Accessible.checked: root.theme === lucentItem.modelData.id
                                        Keys.onPressed: event => {
                                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) {
                                                root.run("novrin-quick theme " + lucentItem.modelData.id); event.accepted = true;
                                            }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.run("novrin-quick theme " + lucentItem.modelData.id)
                                    }
                                }
                            }
                        }
                        // Motion: one pill per motion style; the picked one is filled with the accent.
                        Text {
                            text: i18n("Motion")
                            color: Kirigami.Theme.textColor
                            font.weight: Font.DemiBold
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.bottomMargin: Kirigami.Units.smallSpacing
                            spacing: Kirigami.Units.smallSpacing
                            Repeater {
                                model: root.motionStyles
                                delegate: Rectangle {
                                    id: pill
                                    required property var modelData
                                    readonly property bool current: root.motion === modelData.id
                                    Layout.fillWidth: true
                                    implicitHeight: Kirigami.Units.gridUnit * 1.6
                                    radius: height / 2
                                    color: current ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.08)
                                    border.width: motionFocus.activeFocus ? 2 : 1
                                    border.color: current || motionFocus.activeFocus ? Kirigami.Theme.highlightColor
                                                                                     : Qt.alpha(Kirigami.Theme.textColor, 0.25)
                                    Text {
                                        anchors.centerIn: parent
                                        text: pill.modelData.name
                                        color: pill.current ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                        font.weight: pill.current ? Font.DemiBold : Font.Normal
                                    }
                                    FocusScope {
                                        id: motionFocus
                                        anchors.fill: parent
                                        activeFocusOnTab: true
                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: i18n("Motion: %1", pill.modelData.name)
                                        Accessible.checked: pill.current
                                        Keys.onPressed: event => {
                                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) {
                                                root.run("novrin-quick motion " + pill.modelData.id); event.accepted = true;
                                            }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.run("novrin-quick motion " + pill.modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
                // Glass (Novrin Lucent only): how see-through menus and windows are, Solid to Clear.
                // novrin-quick glass runs when the slider is let go (or moved with the keys), not on
                // every step of a drag.
                Rectangle {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: root.theme.startsWith("lucent")
                    implicitHeight: glassColumn.implicitHeight + Kirigami.Units.largeSpacing * 2
                    radius: Kirigami.Units.gridUnit * 1.1
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.08)
                    border.width: 1
                    border.color: Qt.alpha("#ffffff", 0.22)
                    ColumnLayout {
                        id: glassColumn
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.largeSpacing
                        anchors.leftMargin: Kirigami.Units.largeSpacing * 2
                        anchors.rightMargin: Kirigami.Units.largeSpacing * 2
                        spacing: Kirigami.Units.smallSpacing
                        Text {
                            text: i18n("Glass")
                            color: Kirigami.Theme.textColor
                            font.weight: Font.DemiBold
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: i18n("Solid")
                                color: Kirigami.Theme.textColor
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                            }
                            QQC2.Slider {
                                id: glassSlider
                                Layout.fillWidth: true
                                from: 0; to: 100; stepSize: 10
                                snapMode: QQC2.Slider.SnapAlways
                                value: root.glass
                                Accessible.name: i18n("Glass")
                                onPressedChanged: if (!pressed) root.run("novrin-quick glass " + Math.round(value))
                                onMoved: if (!pressed) root.run("novrin-quick glass " + Math.round(value))
                            }
                            Text {
                                text: i18n("Clear")
                                color: Kirigami.Theme.textColor
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: i18n("New windows use the new glass.")
                            color: Qt.alpha(Kirigami.Theme.textColor, 0.7)
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            wrapMode: Text.Wrap
                        }
                        // Icons: one pill per Golden Gate icon mode, drawn as the Motion pills are.
                        Text {
                            Layout.topMargin: Kirigami.Units.smallSpacing
                            text: i18n("Icons")
                            color: Kirigami.Theme.textColor
                            font.weight: Font.DemiBold
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Kirigami.Units.smallSpacing
                            Repeater {
                                model: root.iconModes
                                delegate: Rectangle {
                                    id: iconPill
                                    required property var modelData
                                    readonly property bool current: root.iconsShown === modelData.id
                                    Layout.fillWidth: true
                                    implicitHeight: Kirigami.Units.gridUnit * 1.6
                                    radius: height / 2
                                    color: current ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.08)
                                    border.width: iconsFocus.activeFocus ? 2 : 1
                                    border.color: current || iconsFocus.activeFocus ? Kirigami.Theme.highlightColor
                                                                                    : Qt.alpha(Kirigami.Theme.textColor, 0.25)
                                    Text {
                                        anchors.centerIn: parent
                                        text: iconPill.modelData.name
                                        color: iconPill.current ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                        font.weight: iconPill.current ? Font.DemiBold : Font.Normal
                                    }
                                    FocusScope {
                                        id: iconsFocus
                                        anchors.fill: parent
                                        activeFocusOnTab: true
                                        Accessible.role: Accessible.RadioButton
                                        Accessible.name: i18n("Icons: %1", iconPill.modelData.name)
                                        Accessible.checked: iconPill.current
                                        Keys.onPressed: event => {
                                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) {
                                                root.run("novrin-quick icons " + iconPill.modelData.id); event.accepted = true;
                                            }
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.run("novrin-quick icons " + iconPill.modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
                SliderCard {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: root.volume >= 0
                    title: i18n("Sound")
                    lowIcon: "audio-volume-low-symbolic"
                    highIcon: "audio-volume-high-symbolic"
                    value: Math.max(0, root.volume) / 100
                    onMoved: v => root.run("novrin-quick volume " + Math.round(v * 100))
                }
                SliderCard {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: root.brightness >= 0
                    title: i18n("Display")
                    lowIcon: "brightness-low-symbolic"
                    highIcon: "brightness-high-symbolic"
                    value: Math.max(0, root.brightness) / 100
                    onMoved: v => root.run("novrin-quick brightness " + Math.round(v * 100))
                }
                // Phone: opens Novrin Link (KDE Connect) to pair a phone, send files or find it.
                Tile {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: root.phone !== ""
                    iconName: "smartphone-symbolic"
                    title: i18n("Phone")
                    // Green while a paired phone is reachable (novrin-quick: phone=connected).
                    on: root.phone === "connected"
                    onColor: root.tileColours.green
                    detail: on ? i18n("Connected") : i18n("Novrin Link")
                    onToggled: { root.expanded = false; root.run("novrin-quick phone"); }
                }
                // Updates: automatic on or off, and download now or restart when one is ready.
                Tile {
                    Layout.fillWidth: true
                    visible: root.updAuto !== ""
                    iconName: "system-software-update-symbolic"
                    title: i18n("Auto updates")
                    onColor: root.tileColours.green
                    detail: on ? i18n("On") : i18n("Off")
                    on: root.updAuto === "on"
                    onToggled: root.run("novrin-update auto " + (on ? "off" : "on"))
                }
                Tile {
                    Layout.fillWidth: true
                    visible: root.updAuto !== ""
                    readonly property bool checking: root.updState === "checking" || root.updRequested
                    iconName: root.updStaged ? "system-reboot-symbolic" : "view-refresh-symbolic"
                    title: root.updStaged ? i18n("Restart to update")
                         : checking ? i18n("Checking…") : i18n("Check now")
                    detail: root.updStaged ? (root.updVersion !== "" ? root.updVersion : i18n("Ready"))
                          : checking ? i18n("Downloading if new") : i18n("For updates")
                    on: root.updStaged
                    busy: checking && !root.updStaged
                    onToggled: {
                        if (root.updStaged) root.run("systemctl reboot");
                        else if (!checking) { root.updRequested = true; root.run("novrin-update check"); }
                    }
                }
                // Power: battery care (stop charging at 80 %) and the current power profile. Laptops
                // only; on a battery without a charge threshold the tile still shows the profile and
                // charge, but is disabled (no tap, no keys) and says the limit is not supported.
                Tile {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: root.powerBattery !== ""
                    enabled: root.chargeLimit !== ""
                    opacity: enabled ? 1 : 0.7
                    iconName: "battery-good-symbolic"
                    title: i18n("Limit charge to 80%")
                    onColor: root.tileColours.green
                    detail: [root.profileLabel(root.powerProfile), root.powerBattery + "%",
                             root.chargeLimit === "" ? i18n("Not supported on this laptop") : ""]
                            .filter(s => s !== "").join(" · ")
                    on: root.chargeLimit !== "" && parseInt(root.chargeLimit) <= 80
                    onToggled: if (root.chargeLimit !== "") root.run("novrin-power charge-limit " + (on ? "100" : "80"))
                }
                // Novrin Agent: lets Claude see and control the screen, for this session only. While on,
                // a red tray entry shows it; clicking that entry or this tile switches it off.
                Tile {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: root.agent !== ""
                    iconName: "media-record-symbolic"
                    title: i18n("Novrin Agent")
                    onColor: root.tileColours.redOrange
                    detail: root.agentError !== "" ? root.agentError
                          : on ? i18n("On: Claude can see and use the screen") : i18n("Off")
                    on: root.agent === "on"
                    onToggled: { root.agentError = ""; root.run("novrin-agent " + (on ? "off" : "on")); }
                }
                // Shown only at animation speed Instant (R7-5): Novrin's motion (dock zoom and bounce,
                // window effects) is off then. Tapping sets the speed back to normal; nothing changes
                // it otherwise.
                Tile {
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: root.animations === "off"
                    iconName: "preferences-desktop-effects-symbolic"
                    title: i18n("Animations: Instant")
                    detail: i18n("Dock zoom and bounce are off. Tap to turn animations on")
                    onToggled: root.run("novrin-quick animations on")
                }
                // R22: which tray icons sit on the bar and which behind the arrow (novrin-tray edit).
                Tile {
                    Layout.fillWidth: true
                    implicitHeight: Kirigami.Units.gridUnit * 2.4
                    iconName: "view-more-horizontal-symbolic"
                    title: i18n("Edit tray icons…")
                    onToggled: { root.expanded = false; root.run("novrin-tray edit"); }
                }
                Tile {
                    Layout.fillWidth: true
                    implicitHeight: Kirigami.Units.gridUnit * 2.4
                    iconName: "configure-symbolic"
                    title: i18n("All settings")
                    onToggled: { root.expanded = false; root.run("systemsettings"); }
                }
            }
        }
    }
}
