import QtQuick
import QtQuick.Controls as QQC2

// ECHO's companion (E24): one pose from the companion's sprite sheet (4 x 2 poses, the art in
// echo/companions), moved only by transforms and opacity, and a small glyph for what ECHO is
// doing. Click: open ECHO. Right-click: Open ECHO, Hold, Choose companion, Quit.
Item {
    id: avatar
    readonly property string activity: pet.activity
    readonly property int cell: 112  // one pose, in pixels on screen
    width: cell + 8
    height: cell + 16

    // How much and how fast it moves, per activity.
    readonly property var bobBy: ({ idle: 3, listening: 2, thinking: 2, speaking: 4, sleeping: 0 })
    readonly property var bobMs: ({ idle: 1400, listening: 900, thinking: 1800, speaking: 320, sleeping: 2600 })
    readonly property var glyphs: ({ idle: "", listening: "♪", thinking: "…", speaking: "»", sleeping: "z" })

    Image {
        id: sprite
        x: 4
        y: 12
        width: avatar.cell
        height: avatar.cell
        source: pet.companionUrl
        // The sheet scaled so one pose is `cell` square; front pose, or three-quarter to listen.
        sourceSize: Qt.size(avatar.cell * 4, avatar.cell * 2)
        sourceClipRect: Qt.rect(avatar.activity === "listening" ? avatar.cell : 0, 0, avatar.cell, avatar.cell)
        smooth: true
        opacity: avatar.activity === "sleeping" ? 0.6 : 1.0
        Behavior on opacity { NumberAnimation { duration: 600 } }
        transform: [
            Translate { id: bob },
            Rotation {
                id: tilt
                origin.x: avatar.cell / 2
                origin.y: avatar.cell
                angle: avatar.activity === "sleeping" ? -8 : avatar.activity === "listening" ? 5 : 0
                Behavior on angle { NumberAnimation { duration: 400; easing.type: Easing.InOutQuad } }
            },
            Scale {
                id: squash
                origin.x: avatar.cell / 2
                origin.y: avatar.cell
            }
        ]
    }

    // Idle bob (a slow breath while asleep, quick while speaking).
    SequentialAnimation {
        id: bobbing
        running: true
        loops: Animation.Infinite
        NumberAnimation { target: bob; property: "y"; to: -avatar.bobBy[avatar.activity]; duration: avatar.bobMs[avatar.activity] / 2; easing.type: Easing.InOutSine }
        NumberAnimation { target: bob; property: "y"; to: 0; duration: avatar.bobMs[avatar.activity] / 2; easing.type: Easing.InOutSine }
    }
    // Thinking: a slow sway.
    SequentialAnimation {
        running: avatar.activity === "thinking"
        loops: Animation.Infinite
        onStopped: tilt.angle = Qt.binding(() => avatar.activity === "sleeping" ? -8 : avatar.activity === "listening" ? 5 : 0)
        NumberAnimation { target: tilt; property: "angle"; to: 4; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { target: tilt; property: "angle"; to: -4; duration: 1800; easing.type: Easing.InOutSine }
        NumberAnimation { target: tilt; property: "angle"; to: 0; duration: 900; easing.type: Easing.InOutSine }
    }
    // Blink: a quick squash every few seconds while awake; a slow breath while asleep.
    SequentialAnimation {
        running: avatar.activity !== "sleeping"
        loops: Animation.Infinite
        PauseAnimation { duration: 4200 }
        NumberAnimation { target: squash; property: "yScale"; to: 0.95; duration: 80 }
        NumberAnimation { target: squash; property: "yScale"; to: 1.0; duration: 120 }
    }
    SequentialAnimation {
        running: avatar.activity === "sleeping"
        loops: Animation.Infinite
        onStopped: squash.yScale = 1.0
        NumberAnimation { target: squash; property: "yScale"; to: 0.96; duration: 1800; easing.type: Easing.InOutSine }
        NumberAnimation { target: squash; property: "yScale"; to: 1.0; duration: 1800; easing.type: Easing.InOutSine }
    }
    onActivityChanged: bobbing.restart()

    // What ECHO is doing, top right.
    Rectangle {
        id: badge
        visible: glyph.text !== ""
        anchors.right: parent.right
        anchors.top: parent.top
        width: 24
        height: 24
        radius: 12
        color: "#2F6FEB"
        border.color: "#8BD6F3"
        Text {
            id: glyph
            anchors.centerIn: parent
            text: avatar.glyphs[avatar.activity] || ""
            color: "white"
            font.bold: true
            font.pixelSize: 14
        }
        SequentialAnimation on opacity {
            running: badge.visible
            loops: Animation.Infinite
            NumberAnimation { to: 0.55; duration: 700 }
            NumberAnimation { to: 1.0; duration: 700 }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => mouse.button === Qt.RightButton ? menu.popup() : pet.tap()
    }

    QQC2.Menu {
        id: menu
        popupType: QQC2.Popup.Window  // its own pop-up window: the companion's window is only avatar-sized
        QQC2.MenuItem { text: qsTr("Open ECHO"); onTriggered: pet.tap() }
        QQC2.MenuItem { text: qsTr("Hold (hide until shown again in ECHO's Settings)"); onTriggered: pet.hold() }
        QQC2.Menu {
            id: chooser
            title: qsTr("Choose companion")
            popupType: QQC2.Popup.Window
            Instantiator {
                model: pet.companions
                delegate: QQC2.MenuItem {
                    required property var modelData
                    text: modelData.label
                    checkable: true
                    checked: modelData.name === pet.companion
                    onTriggered: pet.choose(modelData.name)
                }
                onObjectAdded: (index, object) => chooser.insertItem(index, object)
                onObjectRemoved: (index, object) => chooser.removeItem(object)
            }
        }
        QQC2.MenuSeparator {}
        QQC2.MenuItem { text: qsTr("Quit"); onTriggered: pet.quit() }
    }
}
