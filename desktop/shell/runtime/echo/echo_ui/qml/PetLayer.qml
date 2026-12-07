import QtQuick
import QtQuick.Window
import org.kde.layershell 1.0 as LayerShell

// The companion on Wayland (E24): a layer-shell surface above windows, bottom-right, that
// takes no keyboard and reserves no space. The surface is only the avatar's size, so clicks
// outside it reach the desktop and the windows underneath.
Window {
    width: avatar.width
    height: avatar.height
    color: "transparent"
    title: qsTr("ECHO companion")
    visible: pet.shown

    LayerShell.Window.scope: "aevora-echo-pet"
    LayerShell.Window.layer: LayerShell.Window.LayerTop
    LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorRight
    LayerShell.Window.margins: Qt.rect(0, 0, 24, 24)  // left, top, right, bottom
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.activateOnShow: false

    PetAvatar { id: avatar }
}
