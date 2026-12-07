import QtQuick
import QtQuick.Window

// The companion without Wayland (E24): a frameless, always-on-top tool window of the avatar's
// size that never takes the keyboard focus, placed where the avatar's px and py say on its screen.
// px and py come from the whole screen, so the window is kept inside the desktop's available area:
// the default bottom-right spot would otherwise sit under an X11 taskbar. (Screen's available
// size is the whole desktop's; QML has no available x or y, so a top panel is not allowed for.)
Window {
    width: avatar.width
    height: avatar.height
    x: Screen.virtualX + Math.max(0, Math.min(Math.round(avatar.px), Screen.desktopAvailableWidth - width))
    y: Screen.virtualY + Math.max(0, Math.min(Math.round(avatar.py), Screen.desktopAvailableHeight - height))
    color: "transparent"
    title: qsTr("ECHO companion")
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
    visible: pet.shown

    PetAvatar { id: avatar }
}
