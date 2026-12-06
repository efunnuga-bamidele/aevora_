// Aevora Files (preview), reference desktop-layout-references-v1 image 04.
// Runs in its own window through `plasmawindowed org.aevora.files` (see org.aevora.files.desktop),
// so it needs no packages beyond the image. The view itself is FilesView.qml; file operations go
// through /usr/bin/aevora-files. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root
    Plasmoid.icon: "system-file-manager"
    toolTipMainText: "Files"
    preferredRepresentation: fullRepresentation

    fullRepresentation: FilesView {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 60
        Layout.preferredHeight: Kirigami.Units.gridUnit * 40
        Layout.minimumWidth: Kirigami.Units.gridUnit * 36
        Layout.minimumHeight: Kirigami.Units.gridUnit * 24
    }
}
