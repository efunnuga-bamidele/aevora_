import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Window

// ECHO's companion (E24): one pose from the companion's sprite sheet (4 x 2 poses, the art in
// echo/companions), moved only by transforms and opacity, and a small glyph for what ECHO is
// doing. Click: open ECHO. Hold: hide it. Drag: put it anywhere on its screen. Right-click:
// Open ECHO, Hold, Choose companion, Quit.
//
// Where it is: px, py, its window's left and top edge on its screen; the window (PetLayer,
// PetFloating) follows them. When and where it strolls is decided by pet (echo_core/pet.py);
// this only animates it.
Item {
    id: avatar
    readonly property string activity: pet.activity
    readonly property int cell: Math.round(112 * pet.size / 100)  // one pose, in pixels on screen
    width: cell + 8
    height: cell + 16

    property real px: 0
    property real py: 0
    readonly property real screenWidth: Screen.width  // the screen its window is on
    readonly property real screenHeight: Screen.height
    property bool placed: false
    property real lastHeight: height
    property bool dragging: false
    readonly property bool walking: stroll.running
    property int facing: 1  // 1: right (the sheet's side pose), -1: left (mirrored)
    property int step: 0    // the walking frame: 0 standing, 1 mid-stride

    // Where it starts (its remembered spot), and kept wholly on its screen when that or its size changes.
    function settle() {
        if (screenWidth <= 0 || screenHeight <= 0)
            return
        stroll.stop()
        const at = placed ? pet.clamp(px, py, width, height, screenWidth, screenHeight)
                          : pet.home(width, height, screenWidth, screenHeight)
        px = at.x
        py = at.y
        placed = true
    }
    Component.onCompleted: { settle(); rest() }
    onScreenWidthChanged: settle()
    onScreenHeightChanged: settle()
    onWidthChanged: settle()
    onHeightChanged: {
        if (placed)
            py += lastHeight - height  // grown or shrunk where it stands
        lastHeight = height
        settle()
    }

    // Stay put for a while, then ask where to stroll; still while ECHO listens, thinks, speaks.
    function rest() {
        resting.interval = pet.pauseMs()
        resting.restart()
    }
    function strollOn() {
        const to = pet.stroll(px, py, width, height, screenWidth, screenHeight)
        if (!placed || to.ms === undefined || to.ms <= 0) {
            rest()
            return
        }
        if (to.x !== px)  // a straight up or down keeps the way it was facing
            facing = to.x < px ? -1 : 1
        strollX.to = to.x
        strollY.to = to.y
        strollX.duration = to.ms
        strollY.duration = to.ms
        stroll.restart()
    }
    Timer { id: resting; onTriggered: avatar.strollOn() }
    ParallelAnimation {  // across and up or down together, so it walks straight to the spot
        id: stroll
        NumberAnimation { id: strollX; target: avatar; property: "px"; easing.type: Easing.Linear }
        NumberAnimation { id: strollY; target: avatar; property: "py"; easing.type: Easing.Linear }
        onStopped: { avatar.step = 0; avatar.rest() }
    }
    readonly property bool mayWalk: pet.mayWalk
    onMayWalkChanged: if (!mayWalk) stroll.stop()
    Timer {
        running: avatar.walking
        repeat: true
        interval: 260
        onTriggered: avatar.step = 1 - avatar.step
    }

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
        // The sheet scaled so one pose is `cell` square; front pose, three-quarter to listen,
        // and the side pose (standing, mid-stride) to walk.
        sourceSize: Qt.size(avatar.cell * 4, avatar.cell * 2)
        sourceClipRect: Qt.rect((avatar.walking ? 2 : avatar.activity === "listening" ? 1 : 0) * avatar.cell,
                                (avatar.walking ? avatar.step : 0) * avatar.cell, avatar.cell, avatar.cell)
        smooth: true
        opacity: avatar.activity === "sleeping" ? 0.6 : 1.0
        Behavior on opacity { NumberAnimation { duration: 600 } }
        transform: [
            Scale {  // facing the way it walks
                origin.x: avatar.cell / 2
                xScale: avatar.walking ? avatar.facing : 1
            },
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

    // A short press opens ECHO; a long one without moving hides it; pressing and moving past the
    // drag distance drags it. Its window moves under the pointer, so each move is measured from
    // where it was pressed within the avatar, which stays under the pointer.
    MouseArea {
        id: pointer
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: avatar.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        property point pressedAt
        property bool used: false  // dragged or held: the release is not a click
        onPressed: mouse => {
            used = false
            pressedAt = Qt.point(mouse.x, mouse.y)
        }
        onPositionChanged: mouse => {
            if (!(mouse.buttons & Qt.LeftButton) || used && !avatar.dragging)
                return
            const dx = mouse.x - pressedAt.x
            const dy = mouse.y - pressedAt.y
            if (!avatar.dragging) {
                if (Math.abs(dx) < Qt.styleHints.startDragDistance && Math.abs(dy) < Qt.styleHints.startDragDistance)
                    return
                used = true
                avatar.dragging = true
                pet.setDragging(true)  // stops a stroll
                stroll.stop()
            }
            const at = pet.clamp(avatar.px + dx, avatar.py + dy, avatar.width, avatar.height,
                                 avatar.screenWidth, avatar.screenHeight)
            avatar.px = at.x
            avatar.py = at.y
        }
        function drop() {
            if (!avatar.dragging)
                return
            avatar.dragging = false
            pet.setDragging(false)
            pet.place(avatar.px, avatar.py, avatar.width, avatar.height, avatar.screenWidth, avatar.screenHeight)
        }
        onReleased: drop()
        onCanceled: drop()
        onPressAndHold: mouse => {
            if (mouse.button === Qt.LeftButton && !used) {
                used = true
                pet.hold()
            }
        }
        onClicked: mouse => {
            if (used)
                return
            mouse.button === Qt.RightButton ? menu.popup() : pet.tap()
        }
    }

    QQC2.Menu {
        id: menu
        popupType: QQC2.Popup.Window  // its own pop-up window: the companion's window is only avatar-sized
        onOpened: pet.setMenuOpen(true)  // no strolling away from its own menu
        onClosed: pet.setMenuOpen(false)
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
