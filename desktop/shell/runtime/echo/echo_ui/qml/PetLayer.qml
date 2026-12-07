import QtQuick
import QtQuick.Window
import org.kde.layershell 1.0 as LayerShell

// The companion on Wayland (E24): a layer-shell surface above windows that takes no keyboard
// and reserves no space. The surface is only the avatar's size, so clicks outside it reach the
// desktop and the windows underneath. It is anchored top-left and placed by its margins, which
// follow the avatar's px and py as it strolls or is dragged (on the screen it is on).
Window {
    width: avatar.width
    height: avatar.height
    color: "transparent"
    title: qsTr("ECHO companion")
    visible: pet.shown

    LayerShell.Window.scope: "aevora-echo-pet"
    LayerShell.Window.layer: LayerShell.Window.LayerTop
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorLeft
    LayerShell.Window.margins: Qt.rect(Math.round(avatar.px), Math.round(avatar.py), 0, 0)  // left, top, right, bottom
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.activateOnShow: false

    PetAvatar { id: avatar }
}
