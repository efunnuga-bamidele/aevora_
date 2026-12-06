// Aevora Workspaces: one pill per named workspace (Work, Personal, Studio). The current
// workspace is filled with the accent colour; click a pill or scroll to switch. Names are
// never cut short: each pill is as wide as its name. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    TaskManager.VirtualDesktopInfo { id: desktops }
    // VirtualDesktopInfo.requestActivate is not Q_INVOKABLE (plasma-workspace 6.8) and the Pager's
    // QML module is private to its applet plugin, so switching goes through KWin's D-Bus property:
    // `aevora-quick desktop <id>` (R8-2). The id comes from VirtualDesktopInfo, never from the user.
    function switchTo(index) {
        const id = desktops.desktopIds[index];
        if (id)  desktopShell.connectSource("aevora-quick desktop " + id);
    }
    P5Support.DataSource {
        id: desktopShell
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
    }

    function step(delta) {
        const ids = desktops.desktopIds;
        const at = ids.indexOf(desktops.currentDesktop);
        const next = (at + delta + ids.length) % ids.length;
        root.switchTo(next);
    }

    fullRepresentation: Item {
        id: strip
        readonly property real pillHeight: Math.max(Kirigami.Units.gridUnit, Math.min(height - 6, Kirigami.Units.gridUnit * 1.4))
        Layout.minimumWidth: row.implicitWidth
        Layout.preferredWidth: row.implicitWidth
        Layout.maximumWidth: row.implicitWidth
        Layout.fillHeight: true

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => root.step(event.angleDelta.y < 0 ? 1 : -1)
        }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            Repeater {
                model: desktops.numberOfDesktops

                delegate: Rectangle {
                    id: pill
                    readonly property var desktopId: desktops.desktopIds[index]
                    readonly property bool current: desktopId === desktops.currentDesktop
                    width: label.implicitWidth + Kirigami.Units.gridUnit * 1.2
                    height: strip.pillHeight
                    radius: height / 2
                    color: current ? Kirigami.Theme.highlightColor
                         : hover.hovered ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent"
                    border.width: activeFocus ? 2 : 0
                    border.color: Kirigami.Theme.focusColor
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: label.text
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) {
                            root.switchTo(index);
                            event.accepted = true;
                        }
                    }

                    Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }

                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: desktops.desktopNames[index] || (index + 1)
                        color: pill.current ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                        font.weight: pill.current ? Font.DemiBold : Font.Normal
                        renderType: Text.NativeRendering
                    }

                    HoverHandler { id: hover }
                    // MouseArea, not TapHandler: inside a Plasma panel a TapHandler never received
                    // the click (found in the VM: only the current pill responded).
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.switchTo(index)
                    }
                }
            }
        }
    }
}
