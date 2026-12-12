// Aevora Battery and Devices (Release twenty-one): the laptop's charge and time left, and the
// charge of devices that report a battery through UPower (Bluetooth mice, keyboards, headsets,
// phones). Read from Plasma's own powermanagement data engine, as the stock Battery widget's data
// comes from; the device list is hidden when there are none. A click opens Power Management settings.
// The card is the look's own desktop widget glass; every colour inside comes from Kirigami's theme.
// Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // The engine's "Battery" source: the laptop's batteries together.
    readonly property var overall: pm.data["Battery"] || ({})
    readonly property bool hasBattery: overall["Has Cumulative"] === true
    readonly property int percent: Number(overall["Percent"]) || 0
    readonly property bool pluggedIn: (pm.data["AC Adapter"] || {})["Plugged in"] === true
    readonly property string chargeState: overall["State"] || ""
    readonly property real remaining: Number(overall["Smoothed Remaining msec"] || overall["Remaining msec"]) || 0
    // Every other battery the engine reports that is not the laptop's own ("Is Power Supply" false):
    // { name, percent, icon }, by name.
    readonly property var devices: {
        const list = [];
        for (const s of pm.sources) {
            const d = pm.data[s];
            if (!/^Battery\d+$/.test(s) || !d || d["Is Power Supply"] !== false || !isFinite(d["Percent"])) continue;
            list.push({ name: d["Pretty Name"] || d["Product"] || i18n("Device"), percent: Number(d["Percent"]), icon: deviceIcon(d["Type"]) });
        }
        return list.sort((a, b) => a.name.localeCompare(b.name));
    }

    function deviceIcon(type) {
        return { Mouse: "input-mouse", Keyboard: "input-keyboard", Headset: "audio-headset", Headphone: "audio-headphones",
                 Phone: "phone", GamingInput: "input-gaming", Tablet: "input-tablet", Touchpad: "input-touchpad" }[type]
               || "preferences-system-bluetooth";
    }
    // The Breeze battery icon for a charge, in steps of ten, as Plasma's own battery icon names it.
    function batteryIcon(p, charging) {
        const step = Math.max(0, Math.min(100, Math.round(p / 10) * 10));
        return "battery-" + String(step).padStart(3, "0") + (charging ? "-charging" : "");
    }
    function duration(msec) {
        const min = Math.round(msec / 60000);
        return min >= 60 ? i18nc("hours and minutes", "%1 h %2 min", Math.floor(min / 60), min % 60) : i18nc("minutes", "%1 min", min);
    }
    readonly property string status: !hasBattery ? i18n("No battery; on mains power")
        : chargeState === "FullyCharged" ? i18n("Fully charged")
        : chargeState === "Charging" ? (remaining > 0 ? i18n("%1 until full", duration(remaining)) : i18n("Charging"))
        : pluggedIn ? i18n("Plugged in, not charging")
        : remaining > 0 ? i18n("%1 left", duration(remaining)) : i18n("On battery")

    Plasmoid.icon: hasBattery ? batteryIcon(percent, chargeState === "Charging") : "battery-ac-adapter"
    toolTipMainText: hasBattery ? i18n("Battery %1%", percent) : i18n("Battery and Devices")
    toolTipSubText: status
    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground | PlasmaCore.Types.ConfigurableBackground

    P5Support.DataSource {
        id: pm
        engine: "powermanagement"
        connectedSources: sources
        onSourceAdded: source => connectSource(source)
    }
    P5Support.DataSource { id: shell; engine: "executable"; onNewData: source => disconnectSource(source) }
    function openSettings() { shell.connectSource("systemsettings kcm_powerdevilprofilesconfig"); }

    compactRepresentation: Kirigami.Icon {
        source: Plasmoid.icon
        active: compactMouse.containsMouse
        MouseArea { id: compactMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.openSettings() }
    }

    // A charge bar, as the System widget's meters draw theirs.
    component Bar: Rectangle {
        property real fill: 0
        Layout.fillWidth: true
        implicitHeight: Math.round(Kirigami.Units.smallSpacing * 1.5)
        radius: height / 2
        color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, parent.fill))
            height: parent.height
            radius: parent.radius
            color: parent.fill <= 0.1 ? Kirigami.Theme.negativeTextColor
                 : parent.fill <= 0.2 ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.positiveTextColor
            Behavior on width { NumberAnimation { duration: Kirigami.Units.longDuration } }
        }
    }

    fullRepresentation: MouseArea {
        id: card
        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
        Layout.preferredHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
        Layout.minimumWidth: Kirigami.Units.gridUnit * 12
        Layout.minimumHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: i18n("Battery and Devices: open Power Management settings")
        onClicked: root.openSettings()
        Keys.onReturnPressed: root.openSettings()

        ColumnLayout {
            id: content
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                Layout.fillWidth: true
                Kirigami.Icon { source: Plasmoid.icon; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                PlasmaComponents3.Label { text: i18n("Battery"); font.weight: Font.DemiBold; Layout.fillWidth: true }
                PlasmaComponents3.Label {
                    visible: root.hasBattery
                    text: i18nc("battery charge", "%1%", root.percent)
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                PlasmaComponents3.Label { text: root.status; opacity: 0.75; elide: Text.ElideRight; Layout.fillWidth: true }
                Bar { visible: root.hasBattery; fill: root.percent / 100 }
            }

            // Devices with a battery of their own; hidden when there are none.
            Repeater {
                model: root.devices
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Kirigami.Icon { source: modelData.icon; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                    PlasmaComponents3.Label { text: modelData.name; opacity: 0.75; elide: Text.ElideRight; Layout.fillWidth: true }
                    PlasmaComponents3.Label { text: i18nc("battery charge", "%1%", modelData.percent); font.features: { "tnum": 1 } }
                }
            }
        }
    }
}
