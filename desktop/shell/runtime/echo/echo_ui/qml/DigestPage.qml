import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// Digest (E22): notifications since ECHO started watching, sorted; kept in memory only.
Kirigami.ScrollablePage {
    id: page
    padding: Kirigami.Units.gridUnit  // page padding: text never meets the window edge
    title: qsTr("Notification digest")
    signal summarised()
    readonly property var d: echo.digest
    readonly property var titles: ({ urgent: qsTr("Urgent"), reply: qsTr("Reply needed"), noise: qsTr("Noise") })

    actions: [
        Kirigami.Action {
            text: qsTr("Summarise")
            icon.name: "view-list-text"
            enabled: page.d.running && page.d.items.length > 0 && !echo.busy
            onTriggered: { echo.summariseNotices(); page.summarised() }
        },
        Kirigami.Action {
            text: qsTr("Clear")
            icon.name: "edit-clear-all"
            enabled: page.d.items.length > 0
            onTriggered: echo.clearNotices()
        }
    ]

    ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        QQC2.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.7
            text: !page.d.enabled ? qsTr("Off. Turn it on in Settings › Notification digest.")
                : page.d.error !== "" ? page.d.error
                : qsTr("Watching new notifications. They stay in memory only and are forgotten when ECHO quits. Codes and passwords are hidden.")
        }
        Repeater {
            model: ["urgent", "reply", "noise"]
            delegate: ColumnLayout {
                id: section
                required property string modelData
                Layout.fillWidth: true
                Kirigami.Heading {
                    level: 3
                    text: page.titles[section.modelData] + " (" + page.d.counts[section.modelData] + ")"
                }
                Repeater {
                    model: page.d.items.filter(i => i["class"] === section.modelData)
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 0
                        QQC2.Label {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.bold: true
                            text: modelData.time + "  " + modelData.app + ": " + modelData.summary
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 3
                            opacity: 0.75
                            visible: text !== ""
                            text: modelData.hidden ? qsTr("Hidden: it held a code or a password.") : modelData.body
                        }
                    }
                }
            }
        }
    }
}
