import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// E11 Guardian: how much ECHO may do, the kill switch, and every recent decision.
Kirigami.ScrollablePage {
    id: page
    padding: Kirigami.Units.gridUnit  // page padding: text never meets the window edge
    title: qsTr("Guardian")

    actions: [
        Kirigami.Action {
            text: qsTr("Stop ECHO")
            icon.name: "process-stop"
            onTriggered: echo.stop()
        }
    ]

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        Kirigami.Heading { level: 3; text: qsTr("What ECHO may do") }
        QQC2.ButtonGroup { id: presets }
        Repeater {
            model: echo.guardianPresets
            delegate: QQC2.RadioDelegate {
                required property var modelData
                Layout.fillWidth: true
                QQC2.ButtonGroup.group: presets
                enabled: modelData.available
                checked: modelData.id === echo.guardianPreset
                text: modelData.name
                contentItem: ColumnLayout {
                    spacing: 0
                    QQC2.Label { text: modelData.name; font.bold: true }
                    QQC2.Label {
                        Layout.fillWidth: true
                        text: modelData.description
                        wrapMode: Text.Wrap
                        opacity: 0.7
                    }
                }
                onClicked: echo.setGuardianPreset(modelData.id)
            }
        }
        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.7
            text: qsTr("Purchases, password, wallet and banking apps, and anything that looks like a password or card number are always blocked.")
        }

        Kirigami.Heading { level: 3; text: qsTr("Recent activity") }
        QQC2.Label {
            visible: echo.guardianActivity.length === 0
            text: qsTr("Nothing yet.")
            opacity: 0.6
        }
        Repeater {
            model: echo.guardianActivity
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                QQC2.Label { text: modelData.when; opacity: 0.6 }
                QQC2.Label { text: modelData.event; font.bold: true }
                QQC2.Label {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: modelData.summary !== "" ? modelData.summary : modelData.reason
                }
            }
        }
    }
}
