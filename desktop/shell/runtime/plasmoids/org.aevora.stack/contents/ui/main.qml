// Aevora Stack (R21): a folder stack, as on macOS. In a panel it is the folder's icon; a click
// shows the folder's newest files (StackGrid.qml). The folder is the "folder" setting. The Aevora
// Dock draws its own stacks (its "stacks" setting) with the same grid. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import "../code/stack.js" as Stack

PlasmoidItem {
    id: root
    Plasmoid.icon: Stack.icon(Plasmoid.configuration.folder)
    toolTipMainText: Stack.label(Plasmoid.configuration.folder, i18n("Downloads"), i18n("Documents"))
    switchWidth: Kirigami.Units.gridUnit * 10
    switchHeight: Kirigami.Units.gridUnit * 10
    fullRepresentation: StackGrid {
        id: grid
        folder: Plasmoid.configuration.folder
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        onOpened: root.expanded = false
    }
}
