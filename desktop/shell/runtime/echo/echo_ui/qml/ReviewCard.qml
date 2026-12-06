import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// E11 Guardian: an action ECHO prepared, waiting for the person's Approve or Reject.
// Approving runs exactly this action once; rejecting (or Stop/Esc) leaves nothing behind.
Item {
    id: review
    required property var card
    implicitHeight: frame.implicitHeight + Kirigami.Units.largeSpacing

    Kirigami.Card {
        id: frame
        x: Kirigami.Units.largeSpacing * 2
        width: Math.min(review.width - Kirigami.Units.largeSpacing * 4, Kirigami.Units.gridUnit * 30)
        banner.title: qsTr("Review before ECHO acts")
        banner.titleIcon: "security-medium"
        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: review.card.summary || ""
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
                text: qsTr("Approve")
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
