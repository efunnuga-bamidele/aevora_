// Aevora Files (preview), reference desktop-layout-references-v1 image 04.
// Runs in its own window through `plasmawindowed org.aevora.files` (see org.aevora.files.desktop),
// so it needs no packages beyond the image. The view itself is FilesView.qml; file operations go
// through /usr/bin/aevora-files. `aevora-files open PATH` starts it at a folder: plasmawindowed hands
// its extra arguments to the applet, which PlasmoidItem emits once as externalData (one argument as
// a string, several as a list); they are kept in startArgs for FilesView. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    Plasmoid.icon: "system-file-manager"
    toolTipMainText: "Files"
    preferredRepresentation: fullRepresentation

    // The folder (and file to select) Aevora Files was opened with; see FilesView.openStart().
    property var startArgs: []
    onExternalData: (mimetype, data) => startArgs = Array.isArray(data) ? data : [data]

    fullRepresentation: FilesView {
        startArgs: root.startArgs
        Layout.preferredWidth: Kirigami.Units.gridUnit * 60
        Layout.preferredHeight: Kirigami.Units.gridUnit * 40
        Layout.minimumWidth: Kirigami.Units.gridUnit * 36
        Layout.minimumHeight: Kirigami.Units.gridUnit * 24
    }
}
