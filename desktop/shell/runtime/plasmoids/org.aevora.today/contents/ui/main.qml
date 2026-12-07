// Aevora Today (Release thirteen): the time and date in large type, this month, and clocks for up
// to three other cities (IANA zone names, set in the widget's settings). Times in other zones come
// from Plasma's time data engine, as the stock Digital Clock's did. Calendar events are not shown:
// Aevora ships no calendar events plugin (only holidays and astronomical events).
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

    readonly property var zones: Plasmoid.configuration.worldZones.filter(z => z !== "").slice(0, 3)
    property date now: new Date()

    Plasmoid.icon: "view-calendar-day"
    toolTipMainText: Qt.formatDate(now, Qt.locale().dateFormat(Locale.LongFormat))
    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground | PlasmaCore.Types.ConfigurableBackground

    P5Support.DataSource {
        id: time
        engine: "time"
        connectedSources: ["Local"].concat(root.zones)
        interval: 1000
        intervalAlignment: P5Support.Types.AlignToSecond
        onDataChanged: root.now = new Date()
    }

    // The wall-clock time in an IANA zone: UTC now plus that zone's offset from the time engine.
    function timeIn(zone) {
        const d = time.data[zone];
        if (!d || d["Offset"] === undefined) return null;
        const utc = now.getTime() + now.getTimezoneOffset() * 60000;
        return new Date(utc + d["Offset"] * 1000);
    }
    function cityName(zone) {
        const city = zone.split("/").pop();
        return city.replace(/_/g, " ");
    }
    // The day difference shown beside a city's time ("Tomorrow", "Yesterday"), or "".
    function dayNote(t) {
        const a = new Date(t.getFullYear(), t.getMonth(), t.getDate());
        const b = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const days = Math.round((a - b) / 86400000);
        return days > 0 ? i18n("Tomorrow") : days < 0 ? i18n("Yesterday") : i18n("Today");
    }

    // The month grid: leading blanks up to the locale's first day of the week, then the days.
    readonly property var monthCells: {
        const first = new Date(now.getFullYear(), now.getMonth(), 1);
        const days = new Date(now.getFullYear(), now.getMonth() + 1, 0).getDate();
        const lead = (first.getDay() - Qt.locale().firstDayOfWeek + 7) % 7;
        const cells = [];
        for (let i = 0; i < lead; i++) cells.push(0);
        for (let d = 1; d <= days; d++) cells.push(d);
        return cells;
    }

    compactRepresentation: PlasmaComponents3.Label {
        text: Qt.formatTime(root.now, Qt.locale().timeFormat(Locale.ShortFormat))
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }

    fullRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
        Layout.preferredHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
        Layout.minimumWidth: Kirigami.Units.gridUnit * 14
        Layout.minimumHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2

        ColumnLayout {
            id: content
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            ColumnLayout {
                spacing: 0
                PlasmaComponents3.Label {
                    text: Qt.formatTime(root.now, Qt.locale().timeFormat(Locale.ShortFormat))
                    font.pixelSize: Kirigami.Units.gridUnit * 3
                    font.weight: Font.Light
                    font.features: { "tnum": 1 }
                }
                PlasmaComponents3.Label {
                    text: Qt.formatDate(root.now, "dddd d MMMM")
                    font.weight: Font.DemiBold
                    opacity: 0.85
                }
            }

            // This month.
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                PlasmaComponents3.Label {
                    text: Qt.formatDate(root.now, "MMMM yyyy")
                    opacity: 0.75
                }
                GridLayout {
                    id: grid
                    Layout.fillWidth: true
                    columns: 7
                    rowSpacing: 2
                    columnSpacing: 2
                    Repeater {
                        model: 7
                        PlasmaComponents3.Label {
                            required property int index
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: Qt.locale().dayName((Qt.locale().firstDayOfWeek + index) % 7, Locale.NarrowFormat)
                            opacity: 0.55
                            font: Kirigami.Theme.smallFont
                        }
                    }
                    Repeater {
                        model: root.monthCells
                        Rectangle {
                            required property int modelData
                            readonly property bool today: modelData === root.now.getDate()
                            Layout.fillWidth: true
                            implicitHeight: Kirigami.Units.gridUnit * 1.3
                            radius: height / 2
                            color: today ? Kirigami.Theme.highlightColor : "transparent"
                            PlasmaComponents3.Label {
                                anchors.centerIn: parent
                                visible: parent.modelData > 0
                                text: parent.modelData
                                color: parent.today ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                                font.weight: parent.today ? Font.DemiBold : Font.Normal
                                font.features: { "tnum": 1 }
                            }
                        }
                    }
                }
            }

            // Other cities.
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.zones.length > 0
                spacing: Kirigami.Units.smallSpacing
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Qt.alpha(Kirigami.Theme.textColor, 0.12) }
                Repeater {
                    model: root.zones
                    RowLayout {
                        id: city
                        required property string modelData
                        readonly property var t: root.timeIn(modelData)
                        Layout.fillWidth: true
                        PlasmaComponents3.Label { text: root.cityName(city.modelData); Layout.fillWidth: true; elide: Text.ElideRight }
                        PlasmaComponents3.Label {
                            text: city.t ? root.dayNote(city.t) : ""
                            opacity: 0.55
                            font: Kirigami.Theme.smallFont
                        }
                        PlasmaComponents3.Label {
                            text: city.t ? Qt.formatTime(city.t, Qt.locale().timeFormat(Locale.ShortFormat)) : "–"
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                        }
                    }
                }
            }
        }
    }
}
