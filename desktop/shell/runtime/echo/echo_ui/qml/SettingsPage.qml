import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Settings (E14): the model in use, engine options, history, about.
Kirigami.ScrollablePage {
    id: page
    title: qsTr("Settings")
    readonly property var installed: echo.models.filter(m => m.installed)
    readonly property var opts: echo.engineOptions

    Kirigami.FormLayout {
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: qsTr("Model")
        }
        QQC2.ComboBox {
            Kirigami.FormData.label: qsTr("Model in use:")
            enabled: !echo.busy && page.installed.length > 0
            textRole: "name"
            model: page.installed
            currentIndex: page.installed.findIndex(m => m.active)
            displayText: page.installed.length > 0 ? currentText : qsTr("None downloaded yet")
            onActivated: index => echo.activateModel(page.installed[index].id)
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: qsTr("Engine")
        }
        QQC2.ComboBox {
            id: contextBox
            Kirigami.FormData.label: qsTr("Context size:")
            readonly property var sizes: [2048, 4096, 8192, 16384, 32768]
            model: sizes.map(n => qsTr("%1 tokens").arg(n))
            currentIndex: Math.max(0, sizes.indexOf(page.opts.context))
        }
        QQC2.SpinBox {
            id: threadsBox
            Kirigami.FormData.label: qsTr("Threads:")
            from: 0
            to: 64
            value: page.opts.threads
            textFromValue: v => v === 0 ? qsTr("Automatic (%1)").arg(page.opts.autoThreads) : String(v)
            valueFromText: t => parseInt(t) || 0
        }
        RowLayout {
            Kirigami.FormData.label: qsTr("Temperature:")
            QQC2.CheckBox {
                id: modelDefault
                text: qsTr("Model's default")
                checked: page.opts.temperature < 0
            }
            QQC2.Slider {
                id: temperature
                enabled: !modelDefault.checked
                from: 0
                to: 2
                stepSize: 0.1
                value: page.opts.temperature < 0 ? 0.8 : page.opts.temperature
            }
            QQC2.Label { text: modelDefault.checked ? "" : temperature.value.toFixed(1) }
        }
        QQC2.Button {
            text: qsTr("Apply")
            icon.name: "dialog-ok-apply"
            enabled: !echo.busy
            onClicked: {
                const error = echo.saveEngineOptions(contextBox.sizes[contextBox.currentIndex], threadsBox.value,
                                                     modelDefault.checked ? -1 : temperature.value)
                applied.text = error === "" ? qsTr("Saved. ECHO uses them from the next question.") : error
            }
        }
        QQC2.Label {
            id: applied
            visible: text !== ""
            opacity: 0.75
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: qsTr("History")
        }
        QQC2.Button {
            Kirigami.FormData.label: qsTr("Chats:")
            text: qsTr("Delete all chats…")
            icon.name: "edit-clear-history"
            enabled: !echo.busy
            onClicked: clearDialog.open()
        }
        QQC2.Button {
            Kirigami.FormData.label: qsTr("Data folder:")
            text: qsTr("Open")
            icon.name: "folder-open"
            onClicked: Qt.openUrlExternally(echo.dataFolder)
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: qsTr("Shortcut")
        }
        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            wrapMode: Text.Wrap
            text: qsTr("To open ECHO from anywhere, give it a shortcut in System Settings › Keyboard › Shortcuts › Add New › Application › ECHO.")
        }

        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: qsTr("About")
        }
        QQC2.Label { Kirigami.FormData.label: qsTr("Engine:"); text: echo.versions.engine }
        QQC2.Label { Kirigami.FormData.label: qsTr("Qt:"); text: echo.versions.qt }
        QQC2.Label { Kirigami.FormData.label: qsTr("PySide6:"); text: echo.versions.pyside }
        QQC2.Label { Kirigami.FormData.label: qsTr("Python:"); text: echo.versions.python }
    }

    Kirigami.PromptDialog {
        id: clearDialog
        title: qsTr("Delete all chats?")
        subtitle: qsTr("Every chat and its attachments are deleted from this computer. Projects and their instructions stay. This cannot be undone.")
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        onAccepted: echo.clearHistory()
    }
}
