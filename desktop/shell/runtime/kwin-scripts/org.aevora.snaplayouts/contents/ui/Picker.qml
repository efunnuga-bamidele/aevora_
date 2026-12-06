// The layout picker shown while a window is dragged near the top middle of a screen: a row
// of layout miniatures, and an outline of the zone the window will fill if released now.
// It covers the screen's work area but takes no input: KWin keeps the pointer during a
// drag, and main.qml hit-tests the pointer with layouts.js. Original Aevora work.
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import "../code/layouts.js" as Layouts

Window {
    id: picker

    property rect area: Qt.rect(0, 0, 0, 0)
    property int hoverLayout: -1
    property int hoverZone: -1

    readonly property var plainArea: ({ x: area.x, y: area.y, width: area.width, height: area.height })
    readonly property var geometry: Layouts.pickerGeometry(plainArea)

    flags: Qt.BypassWindowManagerHint | Qt.FramelessWindowHint | Qt.WindowTransparentForInput
           | Qt.WindowDoesNotAcceptFocus | Qt.WindowStaysOnTopHint
    color: "transparent"
    transientParent: null  // a top-level overlay: the script has no window of its own to wait for
    x: area.x
    y: area.y
    width: Math.max(1, area.width)
    height: Math.max(1, area.height)

    Kirigami.Theme.colorSet: Kirigami.Theme.View
    Kirigami.Theme.inherit: false

    // Where the window will go.
    Rectangle {
        readonly property var target: picker.hoverLayout >= 0 && picker.hoverZone >= 0
            ? Layouts.windowRects(picker.plainArea, Layouts.LAYOUTS[picker.hoverLayout])[picker.hoverZone] : null
        visible: target !== null
        // Exactly where the window will land, gaps included.
        x: target ? target.x - picker.area.x : 0
        y: target ? target.y - picker.area.y : 0
        width: target ? target.width : 0
        height: target ? target.height : 0
        radius: 14
        color: Qt.alpha(Kirigami.Theme.highlightColor, 0.18)
        border.color: Kirigami.Theme.highlightColor
        border.width: 2
    }

    // The row of layouts.
    Rectangle {
        x: picker.geometry.panel.x - picker.area.x
        y: picker.geometry.panel.y - picker.area.y
        width: picker.geometry.panel.width
        height: picker.geometry.panel.height
        radius: 14
        color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.94)
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.14)
        border.width: 1

        Repeater {
            model: Layouts.LAYOUTS.length

            Item {
                id: mini
                required property int index
                readonly property var rect: picker.geometry.minis[index]
                readonly property var zones: Layouts.layoutRects(rect, Layouts.LAYOUTS[index])
                x: rect.x - picker.geometry.panel.x
                y: rect.y - picker.geometry.panel.y
                width: rect.width
                height: rect.height

                Repeater {
                    model: mini.zones.length

                    Rectangle {
                        required property int index
                        readonly property var zone: mini.zones[index]
                        readonly property bool hovered: picker.hoverLayout === mini.index && picker.hoverZone === index
                        x: zone.x - mini.rect.x + 2
                        y: zone.y - mini.rect.y + 2
                        width: zone.width - 4
                        height: zone.height - 4
                        radius: 5
                        color: hovered ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.12)
                        border.color: hovered ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.28)
                        border.width: 1
                    }
                }
            }
        }
    }
}
