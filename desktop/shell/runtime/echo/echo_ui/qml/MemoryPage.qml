import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Memory (E12): notes and documents ECHO may use in answers, sealed on this computer.
Kirigami.ScrollablePage {
    id: page
    title: qsTr("Memory")

    actions: [
        Kirigami.Action {
            text: qsTr("Add note"); icon.name: "list-add"
            enabled: echo.memoryAvailable
            onTriggered: noteDialog.open()
        },
        Kirigami.Action {
            text: qsTr("Add document"); icon.name: "document-import"
            enabled: echo.memoryAvailable
            onTriggered: documentPicker.open()
        },
        Kirigami.Action {
            text: qsTr("Create backup"); icon.name: "document-save"
            enabled: echo.memoryAvailable
            onTriggered: backupSaver.open()
        },
        Kirigami.Action {
            text: qsTr("Restore backup"); icon.name: "document-open"
            enabled: echo.memoryAvailable
            onTriggered: backupPicker.open()
        }
    ]

    header: ColumnLayout {
        spacing: 0
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            type: Kirigami.MessageType.Warning
            visible: echo.memoryPaused !== ""
            text: echo.memoryPaused
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: echo.memoryStatus !== ""
            text: echo.memoryStatus
            showCloseButton: true
        }
        Kirigami.SearchField {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.largeSpacing * 2
            enabled: echo.memoryAvailable
            onTextChanged: echo.searchMemory(text)
        }
    }

    ListView {
        id: list
        model: echo.memoryItems
        spacing: Kirigami.Units.smallSpacing
        delegate: QQC2.ItemDelegate {
            id: row
            required property var modelData
            // Rows inset from the window edges, as the cards in LibraryPage.
            width: ListView.view.width - Kirigami.Units.largeSpacing * 4
            x: Kirigami.Units.largeSpacing * 2
            contentItem: RowLayout {
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    source: row.modelData.kind === "document" ? "text-x-generic" : "note"
                    implicitWidth: Kirigami.Units.iconSizes.medium
                    implicitHeight: Kirigami.Units.iconSizes.medium
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Kirigami.Heading {
                        Layout.fillWidth: true
                        level: 5
                        elide: Text.ElideRight
                        text: row.modelData.title + (row.modelData.neverLeaves ? qsTr(" · never leaves this computer") : "")
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        opacity: 0.75
                        text: row.modelData.text
                    }
                }
                QQC2.Button {
                    icon.name: "edit-delete"
                    text: qsTr("Forget")
                    onClicked: { forgetDialog.itemId = row.modelData.id; forgetDialog.open() }
                }
            }
        }
        Kirigami.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 4
            visible: list.count === 0
            text: echo.memoryAvailable ? qsTr("Nothing in memory yet") : qsTr("Memory is paused")
            explanation: qsTr("Notes and documents stay sealed on this computer. ECHO cites them when it uses them.")
        }
    }

    Kirigami.PromptDialog {
        id: noteDialog
        title: qsTr("Add a note")
        standardButtons: Kirigami.Dialog.Save | Kirigami.Dialog.Cancel
        ColumnLayout {
            QQC2.TextArea {
                id: noteText
                Layout.fillWidth: true
                Layout.preferredWidth: Kirigami.Units.gridUnit * 24
                wrapMode: TextEdit.Wrap
                placeholderText: qsTr("Up to 320 characters")
            }
            QQC2.CheckBox { id: noteNeverLeaves; text: qsTr("Never leaves this computer") }
        }
        onAccepted: { echo.addNote(noteText.text, noteNeverLeaves.checked); noteText.clear() }
    }

    Kirigami.PromptDialog {
        id: forgetDialog
        property int itemId: -1
        title: qsTr("Forget this?")
        subtitle: qsTr("ECHO deletes it from memory for good. A backup restored later will not bring it back.")
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        onAccepted: echo.forgetMemory(itemId)
    }

    Kirigami.PromptDialog {
        id: keyDialog
        property string recoveryKey: ""
        title: qsTr("Your recovery key")
        subtitle: qsTr("Shown once. Keep this recovery key separately from the backup: without it the backup cannot be opened.")
        standardButtons: Kirigami.Dialog.Ok
        RowLayout {
            QQC2.TextField {
                id: keyField
                Layout.fillWidth: true
                Layout.preferredWidth: Kirigami.Units.gridUnit * 24
                readOnly: true
                font.family: "monospace"
                text: keyDialog.recoveryKey
            }
            QQC2.Button { icon.name: "edit-copy"; text: qsTr("Copy"); onClicked: { keyField.selectAll(); keyField.copy() } }
        }
        onClosed: recoveryKey = ""
    }

    Kirigami.PromptDialog {
        id: restoreDialog
        property string url: ""
        title: qsTr("Restore backup")
        subtitle: qsTr("Enter the recovery key that was shown when the backup was made.")
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        QQC2.TextField { id: restoreKey; implicitWidth: Kirigami.Units.gridUnit * 24; placeholderText: qsTr("Recovery key") }
        onAccepted: { echo.importBackup(url, restoreKey.text); restoreKey.clear() }
    }

    FileDialog {
        id: documentPicker
        title: qsTr("Add a document to memory")
        nameFilters: [qsTr("Text and Markdown (*.txt *.md *.markdown)")]
        onAccepted: echo.importDocument(selectedFile.toString(), false)
    }
    FileDialog {
        id: backupSaver
        title: qsTr("Create memory backup")
        fileMode: FileDialog.SaveFile
        nameFilters: [qsTr("ECHO memory backup (*.echomem)")]
        onAccepted: {
            const key = echo.exportBackup(selectedFile.toString())
            if (key !== "") { keyDialog.recoveryKey = key; keyDialog.open() }
        }
    }
    FileDialog {
        id: backupPicker
        title: qsTr("Restore memory backup")
        nameFilters: [qsTr("ECHO memory backup (*.echomem)")]
        onAccepted: { restoreDialog.url = selectedFile.toString(); restoreDialog.open() }
    }
}
