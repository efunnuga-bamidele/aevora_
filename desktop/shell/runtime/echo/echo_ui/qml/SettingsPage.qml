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

        // Morning briefing (E20): today's events and reminders at a set time, off by default.
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: qsTr("Morning briefing")
        }
        QQC2.Switch {
            id: briefingOn
            Kirigami.FormData.label: qsTr("Briefing:")
            text: qsTr("Every morning")
            enabled: echo.briefing.available
            checked: echo.briefing.enabled
        }
        QQC2.TextField {
            id: briefingTime
            Kirigami.FormData.label: qsTr("Time:")
            enabled: echo.briefing.available
            text: echo.briefing.time
            inputMask: "99:99"
        }
        QQC2.TextField {
            id: briefingSource
            Kirigami.FormData.label: qsTr("Calendar:")
            Layout.minimumWidth: Kirigami.Units.gridUnit * 18
            enabled: echo.briefing.available
            placeholderText: echo.briefing.source !== ""
                ? qsTr("Saved (%1). Paste another to replace it.").arg(echo.briefing.source)
                : qsTr("An https:// .ics address or a calendar file")
        }
        QQC2.Button {
            text: qsTr("Apply")
            icon.name: "dialog-ok-apply"
            enabled: echo.briefing.available
            onClicked: {
                const error = echo.saveBriefing(briefingOn.checked, briefingTime.text, briefingSource.text)
                if (error === "")
                    briefingSource.text = ""
                briefingNote.text = error !== "" ? error
                    : briefingOn.checked ? qsTr("ECHO will brief you at %1.").arg(briefingTime.text)
                                         : qsTr("The briefing is off.")
            }
        }
        QQC2.Label {
            id: briefingNote
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            wrapMode: Text.Wrap
            visible: text !== ""
            opacity: 0.75
            text: echo.briefing.available ? "" : echo.briefing.paused
        }

        // Cloud providers (E25): off by default; your own key, kept in the wallet; each question reviewed.
        Kirigami.Separator {
            Kirigami.FormData.isSection: true
            Kirigami.FormData.label: qsTr("Cloud providers")
        }
        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            wrapMode: Text.Wrap
            opacity: 0.75
            text: echo.cloud.available
                ? qsTr("Off unless you turn one on. You review every question before it leaves; at most 1,600 characters, never your chats or memory. Prices are estimates: check your provider's pricing.")
                : qsTr("Cloud providers are paused: %1").arg(echo.cloud.paused)
        }
        QQC2.SpinBox {
            id: cloudCap
            Kirigami.FormData.label: qsTr("Monthly cap (USD):")
            enabled: echo.cloud.available
            from: 0; to: 1000
            value: Math.round(echo.cloud.cap || 0)
            onValueModified: cloudNote.text = echo.setCloudCap(value)
        }
        QQC2.Label {
            Kirigami.FormData.label: qsTr("This month:")
            text: qsTr("$%1 of $%2").arg(Number(echo.cloud.spent || 0).toFixed(4)).arg(Number(echo.cloud.cap || 0).toFixed(2))
        }
        Repeater {
            model: echo.cloud.providers
            delegate: ColumnLayout {
                required property var modelData
                Kirigami.FormData.label: modelData.name + ":"
                enabled: echo.cloud.available
                QQC2.Switch {
                    text: qsTr("Use %1").arg(modelData.name)
                    checked: modelData.enabled
                    onToggled: cloudNote.text = echo.setCloudEnabled(modelData.id, checked)
                }
                QQC2.TextField {
                    Layout.minimumWidth: Kirigami.Units.gridUnit * 14
                    text: modelData.model
                    placeholderText: modelData.defaultModel
                    QQC2.ToolTip.text: qsTr("Providers rename models: change it here when they do.")
                    QQC2.ToolTip.visible: hovered
                    onEditingFinished: if (text !== modelData.model) cloudNote.text = echo.setCloudModel(modelData.id, text)
                }
                RowLayout {
                    QQC2.TextField {
                        id: keyField
                        Layout.minimumWidth: Kirigami.Units.gridUnit * 14
                        echoMode: TextInput.Password  // write-only: the saved key is never shown
                        placeholderText: modelData.key !== "" ? qsTr("Key saved %1").arg(modelData.key)
                                                              : qsTr("Paste your API key")
                    }
                    QQC2.Button {
                        text: qsTr("Save key")
                        enabled: keyField.text !== ""
                        onClicked: {
                            cloudNote.text = echo.saveCloudKey(modelData.id, keyField.text)
                            keyField.text = ""
                        }
                    }
                    QQC2.Button {
                        text: qsTr("Forget key")
                        visible: modelData.key !== ""
                        onClicked: cloudNote.text = echo.forgetCloudKey(modelData.id)
                    }
                }
            }
        }
        QQC2.Label {
            id: cloudNote
            Layout.maximumWidth: Kirigami.Units.gridUnit * 24
            wrapMode: Text.Wrap
            visible: text !== ""
            opacity: 0.75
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
