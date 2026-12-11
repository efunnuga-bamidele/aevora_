// Aevora app kit: a translucent card with rounded corners, a hairline edge and an optional wash of
// an accent colour from its top. Light looks get a faint shadow under it. Theme colours only.
// The kit is shared by copying: every Aevora plasmoid that uses it keeps an identical kit folder
// (tools/tests/test-shield-plasmoid.sh compares them). Original Aevora work.
import QtQuick
import org.kde.kirigami as Kirigami

Rectangle {
    id: card

    property color accent: Kirigami.Theme.highlightColor
    property real wash: 0            // strength of the accent wash, 0 (none) to 1
    property bool selected: false    // an accent edge, for the current choice
    readonly property real padding: Kirigami.Units.gridUnit * 1.2
    readonly property bool dark: Kirigami.ColorUtils.brightnessForColor(Kirigami.Theme.backgroundColor)
        === Kirigami.ColorUtils.Dark

    radius: Kirigami.Units.gridUnit
    color: dark ? Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -238})
                : Kirigami.ColorUtils.adjustColor(Qt.lighter(Kirigami.Theme.backgroundColor, 1.12), {"alpha": -50})
    border.width: selected ? 2 : 1
    border.color: selected ? accent
        : Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": dark ? -228 : -232})

    // A faint shadow in light looks (drawn beneath the card).
    Rectangle {
        z: -1
        visible: !card.dark
        anchors.fill: parent
        anchors.topMargin: 2
        anchors.bottomMargin: -3
        radius: card.radius
        color: Kirigami.ColorUtils.adjustColor(Kirigami.Theme.textColor, {"alpha": -243})
    }
    Rectangle {
        visible: card.wash > 0
        anchors.fill: parent
        anchors.margins: card.border.width
        radius: card.radius - card.border.width
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Kirigami.ColorUtils.adjustColor(card.accent, {"alpha": -255 + Math.round(255 * card.wash)})
            }
            GradientStop {
                position: 0.85
                color: Kirigami.ColorUtils.adjustColor(card.accent, {"alpha": -255})
            }
        }
    }
}
