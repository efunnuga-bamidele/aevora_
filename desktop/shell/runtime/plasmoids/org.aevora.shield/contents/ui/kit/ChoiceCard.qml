// Aevora app kit: one option of a choice (Home or Public, Off, Standard or Strict) as a card: an
// icon, a title, what it means, and a round mark on the current one. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

T.AbstractButton {
    id: control

    property string iconName
    property string description
    property bool current: false
    property color accent: Kirigami.Theme.highlightColor

    hoverEnabled: true
    padding: card.padding
    implicitWidth: implicitContentWidth + leftPadding + rightPadding
    implicitHeight: implicitContentHeight + topPadding + bottomPadding
    Accessible.name: text
    Accessible.description: description
    Accessible.role: Accessible.RadioButton
    Accessible.checked: current

    background: GlassCard {
        id: card
        accent: control.accent
        selected: control.current
        wash: control.current ? 0.2 : control.hovered && control.enabled ? 0.08 : 0
        opacity: control.enabled || control.current ? 1 : 0.6
    }

    contentItem: ColumnLayout {
        spacing: Kirigami.Units.smallSpacing * 2
        RowLayout {
            Layout.fillWidth: true
            Rectangle {
                Layout.preferredWidth: Kirigami.Units.gridUnit * 2.2
                Layout.preferredHeight: Layout.preferredWidth
                radius: Kirigami.Units.gridUnit * 0.65
                color: Kirigami.ColorUtils.adjustColor(control.accent, {"alpha": control.current ? -175 : -215})
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: Kirigami.Units.iconSizes.smallMedium
                    height: width
                    source: control.iconName
                    isMask: true
                    color: control.accent
                }
            }
            Item { Layout.fillWidth: true }
            Rectangle {  // the radio mark
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: Kirigami.Units.gridUnit * 1.1
                Layout.preferredHeight: Layout.preferredWidth
                radius: width / 2
                color: control.current ? control.accent
                    : Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -255})
                border.width: control.current ? 0 : 2
                border.color: Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -160})
                Rectangle {
                    anchors.centerIn: parent
                    visible: control.current
                    width: parent.width * 0.4
                    height: width
                    radius: width / 2
                    color: Kirigami.Theme.highlightedTextColor
                }
            }
        }
        PC3.Label {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            text: control.text
            font.pixelSize: Math.round(Kirigami.Units.gridUnit * 1.1)
            font.weight: Font.Bold
            elide: Text.ElideRight
        }
        PC3.Label {
            Layout.fillWidth: true
            Layout.fillHeight: true
            verticalAlignment: Text.AlignTop
            text: control.description
            wrapMode: Text.Wrap
            color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.textColor, Kirigami.Theme.backgroundColor, 0.35)
        }
    }
}
