// Aevora Dock settings page (R8-4, Dele 6 Dec), after macOS's Dock settings: size, magnification,
// the trash, and whether the dock hides itself. Right-click the dock > Configure Aevora Dock.
// Plasma writes the cfg_ properties to the widget's config on Apply; the dock then sizes its
// panels to them (main.qml, through `aevora-dock apply`). Animation speed is not here: the
// dock's motion follows System Settings > Workspace Behaviour > General Behaviour.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property alias cfg_iconSize: sizeSlider.value
    property alias cfg_magnification: magnifyCheck.checked
    property alias cfg_maxScale: scaleSlider.value
    property alias cfg_showTrash: trashCheck.checked
    property alias cfg_autoHide: hideCheck.checked
    // Defaults Plasma's "Defaults" button restores (the same as contents/config/main.xml).
    property int cfg_iconSizeDefault: 64
    property bool cfg_magnificationDefault: true
    property real cfg_maxScaleDefault: 1.75
    property bool cfg_showTrashDefault: true
    property bool cfg_autoHideDefault: false

    Kirigami.FormLayout {
        RowLayout {
            Kirigami.FormData.label: i18n("Size:")
            QQC2.Label { text: i18n("Small") }
            QQC2.Slider {
                id: sizeSlider
                Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                from: 32
                to: 96
                stepSize: 8
                snapMode: QQC2.Slider.SnapAlways
            }
            QQC2.Label { text: i18n("Large") }
            QQC2.Label { text: i18n("%1 px", sizeSlider.value); opacity: 0.7 }
        }

        QQC2.CheckBox {
            id: magnifyCheck
            Kirigami.FormData.label: i18n("Magnification:")
            text: i18n("Magnify icons under the pointer")
        }
        RowLayout {
            enabled: magnifyCheck.checked
            QQC2.Label { text: i18n("Less") }
            QQC2.Slider {
                id: scaleSlider
                Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                from: 1.25
                to: 2
                stepSize: 0.25
                snapMode: QQC2.Slider.SnapAlways
            }
            QQC2.Label { text: i18n("More") }
            QQC2.Label { text: i18n("%1×", scaleSlider.value.toFixed(2)); opacity: 0.7 }
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.CheckBox {
            id: trashCheck
            Kirigami.FormData.label: i18n("Trash:")
            text: i18n("Show the trash at the end of the dock")
        }
        QQC2.CheckBox {
            id: hideCheck
            Kirigami.FormData.label: i18n("Hiding:")
            text: i18n("Automatically hide and show the dock")
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.Label {
            Kirigami.FormData.label: i18n("Animation:")
            text: i18n("Follows System Settings › Workspace Behaviour › General Behaviour › Animation speed")
            wrapMode: Text.Wrap
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            opacity: 0.7
        }
    }
}
