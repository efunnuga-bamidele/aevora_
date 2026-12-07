import QtQuick
import QtQuick.Window

// The companion without Wayland (E24): a frameless, always-on-top tool window of the avatar's
// size, bottom-right of the screen, that never takes the keyboard focus.
Window {
    width: avatar.width
    height: avatar.height
    x: Screen.desktopAvailableWidth - width - 24
    y: Screen.desktopAvailableHeight - height - 24
    color: "transparent"
    title: qsTr("ECHO companion")
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
    visible: pet.shown

    PetAvatar { id: avatar }
}
