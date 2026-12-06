// One Control Centre tile: a round icon well and a label, filled with the accent colour
// when on. Wide tiles show a second line (for example the Wi-Fi network name).
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Rectangle {
    id: tile
    property string iconName
    property string title
    property string detail
    property bool on: false
    property bool busy: false
    signal toggled()

    implicitHeight: Kirigami.Units.gridUnit * 3.4
    radius: height / 2
    color: hover.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.14) : Qt.alpha(Kirigami.Theme.textColor, 0.08)
    border.width: activeFocus ? 2 : 1
    border.color: activeFocus ? Kirigami.Theme.focusColor : Qt.alpha("#ffffff", 0.22)
    activeFocusOnTab: true
    Accessible.role: Accessible.CheckBox
    Accessible.name: title
    Accessible.checked: on
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) { tile.toggled(); event.accepted = true; }
    }
    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Kirigami.Units.smallSpacing * 2
        anchors.rightMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        Rectangle {
            Layout.preferredWidth: tile.height - Kirigami.Units.smallSpacing * 4
            Layout.preferredHeight: Layout.preferredWidth
            radius: width / 2
            color: tile.on ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.12)
            Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
            Kirigami.Icon {
                anchors.centerIn: parent
                width: Kirigami.Units.iconSizes.smallMedium
                height: width
                source: tile.iconName
                color: tile.on ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                isMask: true
                opacity: tile.busy ? 0.5 : 1
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
                Layout.fillWidth: true
                text: tile.title
                color: Kirigami.Theme.textColor
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: tile.detail
                color: Qt.alpha(Kirigami.Theme.textColor, 0.7)
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                elide: Text.ElideRight
            }
        }
    }
    HoverHandler { id: hover }
    TapHandler { onTapped: tile.toggled() }
}
