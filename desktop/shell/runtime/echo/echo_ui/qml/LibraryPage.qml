import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

Kirigami.ScrollablePage {
    id: page
    title: qsTr("Models")

    ListView {
        id: list
        model: echo.models
        spacing: Kirigami.Units.largeSpacing
        topMargin: Kirigami.Units.largeSpacing * 2
        header: QQC2.Label {
            width: list.width
            padding: Kirigami.Units.largeSpacing * 2
            wrapMode: Text.Wrap
            opacity: 0.75
            text: qsTr("Each model is downloaded once from Hugging Face and checked against its fingerprint before use. They are free to use and run on this computer only. Most use the Apache 2.0 licence; a model with its own licence asks you to accept it once before it downloads.")
        }
        delegate: Rectangle {
            id: card
            required property var modelData
            width: ListView.view.width - Kirigami.Units.largeSpacing * 4
            x: Kirigami.Units.largeSpacing * 2
            implicitHeight: row.implicitHeight + Kirigami.Units.largeSpacing * 3
            radius: Kirigami.Units.largeSpacing * 1.5
            color: Kirigami.Theme.alternateBackgroundColor
            border.width: modelData.active ? 2 : 1
            border.color: modelData.active ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.1)

            RowLayout {
                id: row
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing * 1.5
                spacing: Kirigami.Units.largeSpacing * 2

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Heading { level: 4; text: card.modelData.name }
                        QQC2.Label {
                            text: card.modelData.role + (card.modelData.isDefault ? qsTr(" · recommended") : "")
                            opacity: 0.7
                        }
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: card.modelData.description
                    }
                    QQC2.Label {
                        opacity: 0.7
                        text: card.modelData.sizeText + " · " + card.modelData.licence
                              + (card.modelData.active ? qsTr(" · in use") : card.modelData.installed ? qsTr(" · downloaded") : "")
                    }
                    QQC2.ProgressBar {
                        Layout.fillWidth: true
                        visible: card.modelData.downloading || (!card.modelData.installed && card.modelData.progress > 0)
                        value: card.modelData.progress
                    }
                }

                QQC2.Button {
                    visible: !card.modelData.installed
                    icon.name: card.modelData.downloading ? "media-playback-pause" : "download"
                    text: card.modelData.downloading ? qsTr("Pause")
                          : card.modelData.progress > 0 ? qsTr("Resume") : qsTr("Download")
                    onClicked: {
                        if (card.modelData.downloading)
                            echo.cancelDownload(card.modelData.id)
                        else if (card.modelData.requiresAcceptance && !card.modelData.licenceAccepted)
                            licenceDialog.ask(card.modelData)  // E26: once, before the first download
                        else
                            echo.downloadModel(card.modelData.id)
                    }
                }
                QQC2.Button {
                    visible: card.modelData.installed && !card.modelData.active
                    icon.name: "checkmark"
                    text: qsTr("Use")
                    enabled: !echo.busy
                    onClicked: echo.activateModel(card.modelData.id)
                }
            }
        }
    }

    // E26: a model with its own licence (Llama, Gemma, LFM, Qwen Research) is accepted once; ECHO's
    // core refuses the download until then and keeps the acceptance, with its time, in settings.json.
    // The dialog shows the catalogue's licence_summary for that model.
    Kirigami.PromptDialog {
        id: licenceDialog
        property string modelId: ""
        property string licence: ""
        property string licenceUrl: ""
        property string useUrl: ""
        property string summary: ""
        function ask(row) {
            modelId = row.id
            licence = row.licence
            licenceUrl = row.licenceUrl
            useUrl = row.acceptableUseUrl
            summary = row.licenceSummary
            title = qsTr("Download %1?").arg(row.name)
            open()
        }
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: qsTr("Accept and download")
                icon.name: "download"
                onTriggered: {
                    echo.acceptLicence(licenceDialog.modelId)
                    echo.downloadModel(licenceDialog.modelId)
                    licenceDialog.close()
                }
            },
            Kirigami.Action {
                text: qsTr("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: licenceDialog.close()
            }
        ]
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            QQC2.Label {
                Layout.fillWidth: true
                Layout.preferredWidth: Kirigami.Units.gridUnit * 24
                wrapMode: Text.Wrap
                font.bold: true
                text: licenceDialog.licence
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: licenceDialog.summary
            }
            QQC2.Button {
                flat: true
                icon.name: "internet-web-browser"
                text: qsTr("Read the licence")
                onClicked: Qt.openUrlExternally(licenceDialog.licenceUrl)
            }
            QQC2.Button {
                flat: true
                icon.name: "internet-web-browser"
                text: qsTr("Read the acceptable-use policy")
                visible: licenceDialog.useUrl !== licenceDialog.licenceUrl  // some licences hold their own use terms
                onClicked: Qt.openUrlExternally(licenceDialog.useUrl)
            }
        }
    }
}
