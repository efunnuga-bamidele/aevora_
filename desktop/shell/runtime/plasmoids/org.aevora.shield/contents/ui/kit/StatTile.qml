// Aevora app kit: a summary tile. A small label with its icon, a big value (with an optional
// smaller suffix) and a muted line, on a glass card washed with the tile's accent colour. Anything
// declared inside the tile is placed at its right. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

GlassCard {
    id: tile

    property string label
    property string iconName
    property string value
    property string suffix
    property string subtitle
    default property alias trailing: side.data

    wash: dark ? 0.2 : 0.14
    implicitHeight: body.implicitHeight + 2 * padding

    RowLayout {
        id: body
        anchors.fill: parent
        anchors.margins: tile.padding
        spacing: Kirigami.Units.largeSpacing

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            spacing: Kirigami.Units.smallSpacing

            RowLayout {
                spacing: Kirigami.Units.smallSpacing * 2
                Rectangle {  // the icon on a tinted badge
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 1.6
                    Layout.preferredHeight: Layout.preferredWidth
                    radius: Kirigami.Units.gridUnit * 0.5
                    color: Kirigami.ColorUtils.adjustColor(tile.accent, {"alpha": -200})
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: Kirigami.Units.iconSizes.small
                        height: width
                        source: tile.iconName
                        isMask: true
                        color: tile.accent
                    }
                }
                PC3.Label {
                    text: tile.label
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 1
                    font.weight: Font.DemiBold
                    font.pixelSize: Math.round(Kirigami.Units.gridUnit * 0.68)
                    color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.textColor, Kirigami.Theme.backgroundColor, 0.3)
                }
            }
            RowLayout {
                Layout.topMargin: Kirigami.Units.smallSpacing
                spacing: Kirigami.Units.smallSpacing
                PC3.Label {
                    Layout.fillWidth: tile.suffix === ""
                    text: tile.value
                    font.pixelSize: Math.round(Kirigami.Units.gridUnit * 1.9)
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: Math.round(Kirigami.Units.gridUnit * 1.1)
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }
                PC3.Label {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignBaseline
                    visible: tile.suffix !== ""
                    text: tile.suffix
                    elide: Text.ElideRight
                    font.pixelSize: Math.round(Kirigami.Units.gridUnit * 1.0)
                    font.weight: Font.DemiBold
                    color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.textColor, Kirigami.Theme.backgroundColor, 0.4)
                }
            }
            PC3.Label {
                Layout.fillWidth: true
                text: tile.subtitle
                elide: Text.ElideRight
                color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.textColor, Kirigami.Theme.backgroundColor, 0.35)
            }
        }
        Item {
            id: side
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: childrenRect.width
            implicitHeight: childrenRect.height
            visible: children.length > 0
        }
    }
}
