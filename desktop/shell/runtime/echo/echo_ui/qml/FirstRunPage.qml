import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// First launch: explain what ECHO needs and offer the recommended model.
Kirigami.Page {
    id: page
    padding: Kirigami.Units.gridUnit  // page padding: text never meets the window edge
    signal openLibrary()
    title: qsTr("Welcome")
    readonly property var model: echo.defaultModel
    readonly property string stage: echo.setupStage

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 30)
        spacing: Kirigami.Units.largeSpacing * 2

        Kirigami.Icon {
            Layout.alignment: Qt.AlignHCenter
            source: "org.aevora.echo"
            fallback: "aevora"
            implicitWidth: Kirigami.Units.iconSizes.huge * 1.5
            implicitHeight: Kirigami.Units.iconSizes.huge * 1.5
        }
        Kirigami.Heading {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("Welcome to ECHO")
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("ECHO is your private assistant. It answers on this computer, so it works without the internet and nothing you type leaves it.")
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            opacity: 0.8
            text: qsTr("To think, ECHO needs a model. We recommend %1 by Google (%2 licence, free to use): a one-time download of %3, checked against its fingerprint. Afterwards ECHO measures how fast this computer runs it, and if it is too slow, switches to the lighter %4 (%5) by itself.")
                  .arg(page.model.name).arg(page.model.licence).arg(page.model.sizeText)
                  .arg(page.model.fallbackName).arg(page.model.fallbackSizeText)
        }

        QQC2.ProgressBar {
            Layout.fillWidth: true
            visible: page.stage === "downloading" || page.stage === "fallback" || page.stage === "checking"
            indeterminate: page.stage === "checking"
            value: echo.setupProgress
        }
        QQC2.Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: text !== ""
            opacity: 0.8
            text: page.stage === "downloading" ? qsTr("Downloading %1… %2%").arg(page.model.name).arg(Math.floor(echo.setupProgress * 100))
                : page.stage === "checking" ? qsTr("Checking how fast this computer runs it…")
                : echo.status
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Kirigami.Units.largeSpacing
            QQC2.Button {
                visible: page.stage === "" || page.stage === "error"
                icon.name: "download"
                text: qsTr("Download %1 (%2)").arg(page.model.name).arg(page.model.sizeText)
                onClicked: echo.startFirstRun()
            }
            QQC2.Button {
                visible: page.stage === "downloading" || page.stage === "fallback"
                icon.name: "media-playback-pause"
                text: qsTr("Pause")
                onClicked: echo.pauseFirstRun()
            }
            QQC2.Button {
                flat: true
                text: qsTr("Choose another model")
                enabled: page.stage !== "checking"
                onClicked: page.openLibrary()
            }
        }
    }
}
