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
            text: qsTr("Each model is downloaded once from Hugging Face and checked against its fingerprint before use. All of them are free to use (Apache 2.0 licence) and run on this computer only.")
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
                    onClicked: card.modelData.downloading ? echo.cancelDownload(card.modelData.id)
                                                          : echo.downloadModel(card.modelData.id)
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
}
