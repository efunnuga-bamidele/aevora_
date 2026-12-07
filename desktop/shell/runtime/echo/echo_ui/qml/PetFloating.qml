import QtQuick
import QtQuick.Window

// The companion without Wayland (E24): a frameless, always-on-top tool window of the avatar's
// size that never takes the keyboard focus, placed where the avatar's px and py say on its screen.
Window {
    width: avatar.width
    height: avatar.height
    x: Screen.virtualX + Math.round(avatar.px)
    y: Screen.virtualY + Math.round(avatar.py)
    color: "transparent"
    title: qsTr("ECHO companion")
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
    visible: pet.shown

    PetAvatar { id: avatar }
}
