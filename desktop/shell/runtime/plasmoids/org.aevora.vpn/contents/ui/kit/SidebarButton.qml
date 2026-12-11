// Aevora app kit: one icon of the slim sidebar. The current page is shown by an accent pill and a
// bar at the edge; the name is its tooltip and accessible name. Original Aevora work.
import QtQuick
import QtQuick.Templates as T
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

T.AbstractButton {
    id: control

    property string iconName
    property color accent: Kirigami.Theme.highlightColor

    implicitWidth: Kirigami.Units.gridUnit * 2.6
    implicitHeight: implicitWidth
    hoverEnabled: true
    Accessible.name: text
    PC3.ToolTip.text: text
    PC3.ToolTip.visible: hovered && text !== ""
    PC3.ToolTip.delay: Kirigami.Units.toolTipDelay

    background: Item {
        Rectangle {
            anchors.fill: parent
            radius: Kirigami.Units.gridUnit * 0.7
            opacity: control.checked || control.hovered || control.visualFocus ? 1 : 0
            color: control.checked ? Kirigami.ColorUtils.adjustColor(control.accent, {"alpha": -195})
                                   : Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -232})
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        }
        Rectangle {  // the edge bar of the current page
            visible: control.checked
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.left
            anchors.rightMargin: Kirigami.Units.smallSpacing
            width: 3
            height: parent.height * 0.5
            radius: width / 2
            color: control.accent
        }
    }
    contentItem: Item {
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.smallMedium
            height: width
            source: control.iconName
            isMask: true
            color: control.checked ? control.accent : Kirigami.Theme.textColor
            opacity: control.checked || control.hovered ? 1 : 0.75
        }
    }
}
