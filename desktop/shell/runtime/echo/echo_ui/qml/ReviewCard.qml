import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// E11 Guardian: an action ECHO prepared, waiting for the person's Approve or Reject.
// Approving runs exactly this action once; rejecting (or Stop/Esc) leaves nothing behind.
Item {
    id: review
    required property var card
    property real columnWidth: Kirigami.Units.gridUnit * 48  // the chat's readable column
    readonly property real column: Math.min(width, columnWidth)
    implicitHeight: frame.implicitHeight + Kirigami.Units.largeSpacing

    Kirigami.Card {
        id: frame
        x: (review.width - review.column) / 2 + Kirigami.Units.largeSpacing * 2
        width: Math.min(review.column - Kirigami.Units.largeSpacing * 4, Kirigami.Units.gridUnit * 30)
        banner.title: review.card.cloud ? qsTr("Review before this leaves your computer")
                                        : qsTr("Review before ECHO acts")
        banner.titleIcon: "security-medium"
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                text: review.card.summary || ""
            }
            // cloud (E25): provider, model, the exact text that leaves, the most it can cost
            Kirigami.FormLayout {
                Layout.fillWidth: true
                visible: !!review.card.cloud
                QQC2.Label { Kirigami.FormData.label: qsTr("Provider:"); text: review.card.cloud ? review.card.cloud.provider : "" }
                QQC2.Label { Kirigami.FormData.label: qsTr("Model:"); text: review.card.cloud ? review.card.cloud.model : "" }
                QQC2.Label { Kirigami.FormData.label: qsTr("Up to:"); text: review.card.cloud ? qsTr("%1 (an estimate)").arg(review.card.cloud.estimate) : "" }
            }
            QQC2.TextArea {
                Layout.fillWidth: true
                visible: !!review.card.cloud
                readOnly: true
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                text: review.card.cloud ? review.card.cloud.text : ""
                QQC2.ToolTip.text: qsTr("Exactly this text is sent, nothing else: no chat history, no memory.")
                QQC2.ToolTip.visible: hovered
            }
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.7
                visible: text !== ""
                text: ({ running: qsTr("Working…"), done: review.card.result,
                         failed: review.card.result, rejected: qsTr("Rejected. Nothing was done."),
                         cancelled: qsTr("Stopped. Nothing was done.") })[review.card.state] || ""
            }
        }
        actions: [
            Kirigami.Action {
                text: review.card.cloud ? qsTr("Send to %1").arg(review.card.cloud.provider) : qsTr("Approve")
                icon.name: "dialog-ok-apply"
                visible: review.card.state === "pending"
                onTriggered: echo.approveAction(review.card.id)
            },
            Kirigami.Action {
                text: qsTr("Reject")
                icon.name: "dialog-cancel"
                visible: review.card.state === "pending"
                onTriggered: echo.rejectAction(review.card.id)
            }
        ]
    }
}
