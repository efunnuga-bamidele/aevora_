// The stack's pop-up: the folder's 12 newest files, newest first, as icons with names; a click
// opens one, and "Open in Dolphin" sits at the bottom. Also loaded by the Aevora Dock's stacks.
// Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtCore
import Qt.labs.folderlistmodel
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "../code/stack.js" as Stack

ColumnLayout {
    id: grid
    property string folder: "xdg:DOWNLOAD"     // the folder setting (stack.js resolve)
    signal opened()                            // a file or Dolphin was opened: close the pop-up
    readonly property string path: Stack.resolve(folder, {
        home: Stack.toPath(StandardPaths.writableLocation(StandardPaths.HomeLocation)),
        download: Stack.toPath(StandardPaths.writableLocation(StandardPaths.DownloadLocation)),
        documents: Stack.toPath(StandardPaths.writableLocation(StandardPaths.DocumentsLocation)) })
    readonly property int cell: Kirigami.Units.gridUnit * 5
    spacing: Kirigami.Units.smallSpacing
    implicitWidth: cell * 4 + Kirigami.Units.largeSpacing * 2

    FolderListModel {
        id: files
        folder: "file://" + grid.path
        showDirs: false
        showHidden: false
        sortField: FolderListModel.Time    // last modified, newest first (Qt has no LastModified)
    }

    Kirigami.Heading {
        level: 4
        text: Stack.baseName(grid.path)
        Layout.margins: Kirigami.Units.largeSpacing
    }
    PC3.Label {
        visible: files.count === 0
        text: i18n("No files")
        opacity: 0.7
        Layout.margins: Kirigami.Units.largeSpacing
    }
    GridView {
        id: view
        visible: files.count > 0
        Layout.fillWidth: true
        Layout.preferredHeight: Math.ceil(Math.min(files.count, Stack.MAX_FILES) / 4) * cellHeight
        interactive: false
        clip: true
        model: files
        cellWidth: grid.cell
        cellHeight: grid.cell
        delegate: MouseArea {
            id: tile
            required property int index
            required property string fileName
            required property url fileUrl
            visible: index < Stack.MAX_FILES
            width: view.cellWidth
            height: view.cellHeight
            hoverEnabled: true
            onClicked: { Qt.openUrlExternally(fileUrl); grid.opened(); }
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: 6
                color: Kirigami.Theme.textColor
                opacity: tile.containsMouse ? 0.08 : 0
            }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.smallSpacing
                Kirigami.Icon {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Kirigami.Units.iconSizes.large
                    Layout.preferredHeight: Kirigami.Units.iconSizes.large
                    source: Stack.iconFor(tile.fileName)
                    fallback: "text-x-generic"
                }
                PC3.Label {
                    Layout.fillWidth: true
                    text: tile.fileName
                    font: Kirigami.Theme.smallFont
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
        }
    }
    PC3.ToolButton {
        Layout.alignment: Qt.AlignRight
        Layout.margins: Kirigami.Units.smallSpacing
        icon.name: "system-file-manager"
        text: i18n("Open in Dolphin")
        onClicked: { Qt.openUrlExternally("file://" + grid.path); grid.opened(); }
    }
}
