import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// One chat message. The person's own messages sit on the right in the accent colour;
// ECHO's answers sit on the left and are shown as Markdown while they stream in.
Item {
    id: bubble
    required property string role
    required property string text
    required property bool pending
    required property int index
    required property var attachments  // E13: file names sent with this message
    property bool last: false
    readonly property bool mine: role === "user"
    readonly property real maxWidth: Math.min(width * 0.75, Kirigami.Units.gridUnit * 36)

    implicitHeight: frame.y + frame.height + (tools.visible ? tools.height : 0) + Kirigami.Units.largeSpacing

    // E13: the attachments' chips above the message
    Flow {
        id: chips
        x: bubble.mine ? bubble.width - width - Kirigami.Units.largeSpacing * 2 : Kirigami.Units.largeSpacing * 2
        width: Math.min(bubble.maxWidth, implicitWidth)
        spacing: Kirigami.Units.smallSpacing
        Repeater {
            model: bubble.attachments
            Kirigami.Chip {
                required property string modelData
                text: modelData
                icon.name: "mail-attachment"
                checkable: false
                closable: false
            }
        }
    }

    Rectangle {
        id: frame
        y: bubble.attachments.length > 0 ? chips.height + Kirigami.Units.smallSpacing : 0
        visible: bubble.text !== "" || bubble.pending || bubble.attachments.length === 0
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

    // E13: copy an answer; answer the last question again
    RowLayout {
        id: tools
        anchors.top: frame.bottom
        x: Kirigami.Units.largeSpacing * 2
        visible: !bubble.mine && !bubble.pending && bubble.text !== ""
        spacing: 0
        QQC2.ToolButton {
            icon.name: "edit-copy"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Copy")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: echo.copyText(bubble.text)
        }
        QQC2.ToolButton {  // voice (E16)
            icon.name: "audio-volume-high"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Read aloud")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: echo.readAloud(bubble.text)
        }
        QQC2.ToolButton {
            visible: bubble.last
            enabled: !echo.busy
            icon.name: "view-refresh"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Answer again")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: echo.regenerate()
        }
    }
}
