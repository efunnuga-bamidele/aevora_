// A wide Control Centre card with a title and a slider (sound, brightness).
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Rectangle {
    id: card
    property string title
    property string lowIcon
    property string highIcon
    property alias value: slider.value
    signal moved(real value)

    implicitHeight: Kirigami.Units.gridUnit * 3.6
    radius: Kirigami.Units.gridUnit * 1.1
    color: Qt.alpha(Kirigami.Theme.textColor, 0.08)
    border.width: 1
    border.color: Qt.alpha("#ffffff", 0.22)

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        // Wider at the sides: the card's rounded corners would otherwise crowd the title.
        anchors.leftMargin: Kirigami.Units.largeSpacing * 2
        anchors.rightMargin: Kirigami.Units.largeSpacing * 2
        spacing: Kirigami.Units.smallSpacing
        Text {
            text: card.title
            color: Kirigami.Theme.textColor
            font.weight: Font.DemiBold
        }
        RowLayout {
            Layout.fillWidth: true
            Kirigami.Icon { source: card.lowIcon; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
            QQC2.Slider {
                id: slider
                Layout.fillWidth: true
                from: 0; to: 1; stepSize: 0.01
                Accessible.name: card.title
                onMoved: card.moved(value)
            }
            Kirigami.Icon { source: card.highIcon; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
        }
    }
}
