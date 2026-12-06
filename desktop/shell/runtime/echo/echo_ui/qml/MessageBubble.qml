import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

// One chat message. The person's own messages sit on the right in the accent colour;
// ECHO's answers sit on the left and are shown as Markdown while they stream in.
Item {
    id: bubble
    required property string role
    required property string text
    required property bool pending
    readonly property bool mine: role === "user"
    readonly property real maxWidth: Math.min(width * 0.75, Kirigami.Units.gridUnit * 36)

    implicitHeight: body.implicitHeight + Kirigami.Units.largeSpacing * 2

    Rectangle {
        id: frame
        anchors.top: parent.top
        x: bubble.mine ? bubble.width - width - Kirigami.Units.largeSpacing * 2 : Kirigami.Units.largeSpacing * 2
        width: Math.min(bubble.maxWidth, body.implicitWidth + Kirigami.Units.largeSpacing * 3)
        height: body.implicitHeight + Kirigami.Units.largeSpacing * 2
        radius: Kirigami.Units.largeSpacing * 1.5
        color: bubble.mine ? Kirigami.Theme.highlightColor : Kirigami.Theme.alternateBackgroundColor
        border.width: bubble.mine ? 0 : 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.08)

        TextEdit {
            id: body
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            anchors.leftMargin: Kirigami.Units.largeSpacing * 1.5
            anchors.rightMargin: Kirigami.Units.largeSpacing * 1.5
            readOnly: true
            selectByMouse: true
            wrapMode: TextEdit.Wrap
            textFormat: bubble.mine ? TextEdit.PlainText : TextEdit.MarkdownText
            color: bubble.mine ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
            selectionColor: Kirigami.Theme.highlightColor
            font: Kirigami.Theme.defaultFont
            text: bubble.text === "" && bubble.pending ? "…" : bubble.text
        }
    }
}
