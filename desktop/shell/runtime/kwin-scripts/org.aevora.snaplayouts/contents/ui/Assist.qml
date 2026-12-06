// Snap assist: after a window is placed in a layout, the zone still free shows the other
// open windows (live thumbnail, icon and title). Clicking one places it there. Escape, a
// click anywhere else, or switching away closes the offer. Original Aevora work.
import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin
import "../code/layouts.js" as Layouts

Window {
    id: assist

    property rect area: Qt.rect(0, 0, 0, 0)
    property int layout: -1
    property int zone: -1
    property var windows: []

    signal picked(var window)
    signal dismissed()

    readonly property var zoneRect: layout >= 0 && zone >= 0
        ? Layouts.layoutRects({ x: area.x, y: area.y, width: area.width, height: area.height }, Layouts.LAYOUTS[layout])[zone]
        : { x: 0, y: 0, width: 0, height: 0 }

    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"
    transientParent: null  // a top-level overlay: the script has no window of its own to wait for
    x: area.x
    y: area.y
    width: Math.max(1, area.width)
    height: Math.max(1, area.height)
    title: "Snap assist"

    Kirigami.Theme.colorSet: Kirigami.Theme.View
    Kirigami.Theme.inherit: false

    onVisibleChanged: if (visible) requestActivate()
    onActiveChanged: if (visible && !active) dismissed()

    // A click anywhere outside the offer closes it.
    MouseArea {
        anchors.fill: parent
        onClicked: assist.dismissed()
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: assist.dismissed()
    }

    Rectangle {
        id: panel
        x: assist.zoneRect.x - assist.area.x + 8
        y: assist.zoneRect.y - assist.area.y + 8
        width: Math.max(0, assist.zoneRect.width - 16)
        height: Math.max(0, assist.zoneRect.height - 16)
        radius: 14
        color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.92)
        border.color: Kirigami.Theme.highlightColor
        border.width: 2

        MouseArea { anchors.fill: parent }  // clicks between tiles do not close the offer

        GridView {
            id: grid
            readonly property int columns: Math.max(1, Math.min(assist.windows.length, Math.floor((panel.width - 24) / 220)))
            anchors.fill: parent
            anchors.margins: 12
            clip: true
            cellWidth: Math.floor(width / columns)
            cellHeight: Math.round(cellWidth * 0.75)
            model: assist.windows

            delegate: Item {
                id: tile
                required property var modelData
                width: grid.cellWidth
                height: grid.cellHeight

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 6
                    radius: 10
                    color: hover.hovered ? Qt.alpha(Kirigami.Theme.highlightColor, 0.22) : Qt.alpha(Kirigami.Theme.textColor, 0.06)

                    KWin.WindowThumbnail {
                        anchors.fill: parent
                        anchors.margins: 8
                        anchors.bottomMargin: 36
                        wId: tile.modelData.internalId
                    }

                    Row {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 8
                        height: 22
                        spacing: 6

                        Kirigami.Icon {
                            width: 22
                            height: 22
                            source: tile.modelData.icon
                        }
                        Text {
                            width: parent.width - 28
                            anchors.verticalCenter: parent.verticalCenter
                            text: tile.modelData.caption
                            color: Kirigami.Theme.textColor
                            elide: Text.ElideRight
                        }
                    }

                    HoverHandler { id: hover }
                    TapHandler { onTapped: assist.picked(tile.modelData) }
                }
            }
        }
    }
}
