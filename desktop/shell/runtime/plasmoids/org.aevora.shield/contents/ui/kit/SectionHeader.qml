// Aevora app kit: a page's title in large, confident type with a muted line under it.
// Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: header

    property string title
    property string subtitle

    spacing: Kirigami.Units.smallSpacing

    PC3.Label {
        Layout.fillWidth: true
        text: header.title
        font.pixelSize: Math.round(Kirigami.Units.gridUnit * 1.8)
        font.weight: Font.Bold
        elide: Text.ElideRight
    }
    PC3.Label {
        Layout.fillWidth: true
        visible: header.subtitle !== ""
        text: header.subtitle
        wrapMode: Text.Wrap
        color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.textColor, Kirigami.Theme.backgroundColor, 0.35)
    }
}
