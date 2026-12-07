// Aevora System (Release thirteen): CPU, memory, the disks and the network at a glance, read from
// KSysGuard's sensors (ksystemstats). A click opens Task Manager (plasma-systemmonitor).
// The card is the look's own desktop widget glass (the Plasma theme's widget background); every
// colour inside comes from Kirigami's theme, so it reads in light and dark looks alike.
// Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors

PlasmoidItem {
    id: root

    // The last minute of CPU use (one sample every two seconds), oldest first, for the sparkline.
    property var cpuHistory: []
    readonly property int historyLength: 30

    Plasmoid.icon: "utilities-system-monitor"
    toolTipMainText: i18n("System")
    toolTipSubText: i18n("Click to open Task Manager")
    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground | PlasmaCore.Types.ConfigurableBackground

    // Sensor ids as ksystemstats names them (kstatsviewer --list, Plasma 6.8).
    Sensors.Sensor { id: cpu; sensorId: "cpu/all/usage"; updateRateLimit: 2000
        onValueChanged: root.pushCpu(value) }
    Sensors.Sensor { id: memUsed; sensorId: "memory/physical/used"; updateRateLimit: 2000 }
    Sensors.Sensor { id: memTotal; sensorId: "memory/physical/total"; updateRateLimit: 2000 }
    Sensors.Sensor { id: memPercent; sensorId: "memory/physical/usedPercent"; updateRateLimit: 2000 }
    Sensors.Sensor { id: diskUsed; sensorId: "disk/all/used"; updateRateLimit: 10000 }
    Sensors.Sensor { id: diskFree; sensorId: "disk/all/free"; updateRateLimit: 10000 }
    Sensors.Sensor { id: diskPercent; sensorId: "disk/all/usedPercent"; updateRateLimit: 10000 }
    Sensors.Sensor { id: netDown; sensorId: "network/all/download"; updateRateLimit: 2000 }
    Sensors.Sensor { id: netUp; sensorId: "network/all/upload"; updateRateLimit: 2000 }

    function pushCpu(v) {
        const n = Number(v);
        if (!isFinite(n)) return;
        const h = cpuHistory.slice(-(historyLength - 1));
        h.push(Math.max(0, Math.min(100, n)));
        cpuHistory = h;
    }
    function known(sensor) { return sensor.value !== undefined && sensor.value !== null && sensor.formattedValue !== ""; }
    function shown(sensor) { return known(sensor) ? sensor.formattedValue : "–"; }
    function fraction(sensor) { const n = Number(sensor.value); return isFinite(n) ? Math.max(0, Math.min(1, n / 100)) : 0; }

    P5Support.DataSource { id: shell; engine: "executable"; onNewData: source => disconnectSource(source) }
    function openTaskManager() { shell.connectSource("plasma-systemmonitor"); }

    compactRepresentation: Kirigami.Icon {
        source: Plasmoid.icon
        active: compactMouse.containsMouse
        MouseArea { id: compactMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.openTaskManager() }
    }

    // One reading: a label, its value at the right, and a thin bar under them.
    component Meter: ColumnLayout {
        id: meter
        property string label
        property string value
        property real fill: 0
        property bool barShown: true
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing
        RowLayout {
            Layout.fillWidth: true
            PlasmaComponents3.Label { text: meter.label; opacity: 0.75; Layout.fillWidth: true; elide: Text.ElideRight }
            PlasmaComponents3.Label { text: meter.value; font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
        }
        Rectangle {
            visible: meter.barShown
            Layout.fillWidth: true
            implicitHeight: Math.round(Kirigami.Units.smallSpacing * 1.5)
            radius: height / 2
            color: Qt.alpha(Kirigami.Theme.textColor, 0.12)
            Rectangle {
                width: parent.width * meter.fill
                height: parent.height
                radius: parent.radius
                color: meter.fill > 0.9 ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.highlightColor
                Behavior on width { NumberAnimation { duration: Kirigami.Units.longDuration } }
            }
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
        Accessible.name: i18n("System: open Task Manager")
        onClicked: root.openTaskManager()
        Keys.onReturnPressed: root.openTaskManager()

        ColumnLayout {
            id: content
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                Layout.fillWidth: true
                Kirigami.Icon { source: Plasmoid.icon; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                PlasmaComponents3.Label { text: i18n("System"); font.weight: Font.DemiBold; Layout.fillWidth: true }
                PlasmaComponents3.Label {
                    text: i18n("Task Manager ›")
                    opacity: card.containsMouse ? 1 : 0.6
                    color: Kirigami.Theme.linkColor
                }
            }

            // CPU: the figure and a one-minute sparkline of bars.
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents3.Label { text: i18n("CPU"); opacity: 0.75; Layout.fillWidth: true }
                    PlasmaComponents3.Label { text: root.shown(cpu); font.weight: Font.DemiBold; font.features: { "tnum": 1 } }
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: Kirigami.Units.gridUnit * 1.6
                    Rectangle { anchors.fill: parent; radius: Kirigami.Units.cornerRadius; color: Qt.alpha(Kirigami.Theme.textColor, 0.06) }
                    Row {
                        id: spark
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 1
                        layoutDirection: Qt.RightToLeft
                        readonly property real barWidth: (width - (root.historyLength - 1) * spacing) / root.historyLength
                        Repeater {
                            model: root.cpuHistory.slice().reverse()
                            Rectangle {
                                required property var modelData
                                width: spark.barWidth
                                height: Math.max(1, spark.height * modelData / 100)
                                anchors.bottom: parent ? parent.bottom : undefined
                                radius: 1
                                color: Qt.alpha(Kirigami.Theme.highlightColor, 0.85)
                            }
                        }
                    }
                }
            }

            Meter {
                label: i18n("Memory")
                value: root.known(memUsed) ? i18nc("used of total", "%1 of %2", memUsed.formattedValue, root.shown(memTotal)) : "–"
                fill: root.fraction(memPercent)
            }
            Meter {
                label: i18n("Disk")
                value: root.known(diskFree) ? i18nc("disk space", "%1 used, %2 free", root.shown(diskUsed), diskFree.formattedValue) : "–"
                fill: root.fraction(diskPercent)
            }
            RowLayout {
                Layout.fillWidth: true
                PlasmaComponents3.Label { text: i18n("Network"); opacity: 0.75; Layout.fillWidth: true }
                PlasmaComponents3.Label { text: "↓ " + root.shown(netDown); font.features: { "tnum": 1 } }
                PlasmaComponents3.Label { text: "↑ " + root.shown(netUp); font.features: { "tnum": 1 } }
            }
        }
    }
}
